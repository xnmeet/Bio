import Darwin
import Foundation
import os

/// Immutable telemetry frame pushed from the single `.utility` GCD sampling queue to the main UI thread.
public struct TelemetryFrame: Sendable {
    public let snapshot: SystemSnapshot
    public let processes: ProcessSnapshot
    public let cpuHistory: [Double]
    public let cpuPeak: Double
    public let networkDownHistory: [Double]
    public let sampleCount: Int

    public static let empty = TelemetryFrame(
        snapshot: .empty,
        processes: .empty,
        cpuHistory: [],
        cpuPeak: 0,
        networkDownHistory: [],
        sampleCount: 0
    )
}

/// Ultra-low-overhead telemetry engine built on ONE dedicated serial `.utility` DispatchQueue
/// and ONE coalesced DispatchSourceTimer (zero Swift Concurrency task churn, zero Observable graph).
public final class TelemetryEngine: @unchecked Sendable {
    public let settings: AppSettings

    /// Latest immutable telemetry frame (read on MainActor).
    @MainActor
    public private(set) var currentFrame: TelemetryFrame = .empty

    /// Main-thread callbacks invoked ONLY when relevant values change.
    @MainActor
    public var onStatusBarFrame: ((TelemetryFrame) -> Void)?

    @MainActor
    public var onDashboardFrame: ((TelemetryFrame) -> Void)?

    private struct Policy: Sendable {
        var isDashboardVisible: Bool = false
        var activeSection: InspectSection = .overview
        var intervalSeconds: Double = 2.0
        var isPaused: Bool = false
        var showGPUInStatusBar: Bool = false
        var showNetworkInStatusBar: Bool = false
    }

    private let policyLock = OSAllocatedUnfairLock<Policy>(initialState: Policy())
    private let sampleQueue = DispatchQueue(label: "com.bio.telemetry.serial", qos: .utility)

    private var timer: DispatchSourceTimer?
    private var scheduledIntervalMs: Int = 0
    private var isRunning = false

    // Owned exclusively by `sampleQueue` once started (zero lock contention!)
    private let cpuCollector: CPUCollector
    private let memoryCollector: MemoryCollector
    private let gpuCollector: GPUCollector
    private let networkCollector: NetworkCollector
    private let diskCollector: DiskCollector
    private let powerCollector: PowerThermalCollector
    private let processCollector: ProcessCollector

    private var cpuHistory = RingBuffer<Double>(capacity: 60)
    private var networkDownHistory = RingBuffer<Double>(capacity: 60)
    private var cachedGPU: GPUMetrics = .unavailable
    private var cachedDisk: DiskMetrics = .empty
    private var cachedPower: PowerAndThermalMetrics = .empty
    private var cachedNetwork: NetworkMetrics = .empty
    private var cachedProcesses: ProcessSnapshot = .empty
    private var lastProcessSampleNs: UInt64 = 0
    private var lastGPUSampleNs: UInt64 = 0
    private var lastDiskSampleNs: UInt64 = 0
    private var lastPowerSampleNs: UInt64 = 0
    private var tickCount: Int = 0

    @MainActor
    public init(
        settings: AppSettings,
        cpuCollector: CPUCollector = CPUCollector(),
        memoryCollector: MemoryCollector = MemoryCollector(),
        gpuCollector: GPUCollector = GPUCollector(),
        networkCollector: NetworkCollector = NetworkCollector(),
        diskCollector: DiskCollector = DiskCollector(),
        powerCollector: PowerThermalCollector = PowerThermalCollector(),
        processCollector: ProcessCollector = ProcessCollector()
    ) {
        self.settings = settings
        self.cpuCollector = cpuCollector
        self.memoryCollector = memoryCollector
        self.gpuCollector = gpuCollector
        self.networkCollector = networkCollector
        self.diskCollector = diskCollector
        self.powerCollector = powerCollector
        self.processCollector = processCollector

        syncPolicyFromSettings()
        settings.onSamplingPolicyChanged = { [weak self] in
            self?.syncPolicyFromSettings()
        }
    }

    @MainActor
    public func syncPolicyFromSettings() {
        let interval = settings.refreshInterval.rawValue
        let paused = settings.isPaused
        let showGPU = settings.showGPUInStatusBar
        let showNet = settings.showNetworkInStatusBar
        policyLock.withLock { p in
            p.intervalSeconds = interval
            p.isPaused = paused
            p.showGPUInStatusBar = showGPU
            p.showNetworkInStatusBar = showNet
        }
        sampleQueue.async { [weak self] in
            self?.rescheduleTimerIfNeeded()
        }
    }

    @MainActor
    public func setDashboardVisible(_ visible: Bool, section: InspectSection) {
        let wasVisible = policyLock.withLock { p -> Bool in
            let old = p.isDashboardVisible
            p.isDashboardVisible = visible
            p.activeSection = section
            return old
        }

        if visible && !wasVisible {
            // Immediately deliver latest cached frame synchronously for instant zero-blank open.
            onDashboardFrame?(currentFrame)
            sampleQueue.async { [weak self] in
                guard let self else { return }
                self.rescheduleTimerIfNeeded()
                self.refreshStaleDashboardData(for: section)
            }
        } else if !visible && wasVisible {
            sampleQueue.async { [weak self] in
                self?.rescheduleTimerIfNeeded()
            }
        }
    }

    @MainActor
    public func setActiveSection(_ section: InspectSection) {
        let visible = policyLock.withLock { p -> Bool in
            p.activeSection = section
            return p.isDashboardVisible
        }
        if visible {
            sampleQueue.async { [weak self] in
                self?.refreshStaleDashboardData(for: section)
            }
        }
    }

    @MainActor
    public func start() {
        sampleQueue.async { [weak self] in
            guard let self, !self.isRunning else { return }
            self.isRunning = true

            // Prime delta baselines once (fast ~0.1ms)
            _ = self.cpuCollector.sample()
            _ = self.networkCollector.sample()
            self.cachedDisk = self.diskCollector.sample()
            self.cachedPower = self.powerCollector.sample()
            self.lastDiskSampleNs = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            self.lastPowerSampleNs = self.lastDiskSampleNs

            // Fire first clean tick after 220ms so initial CPU delta is real.
            self.sampleQueue.asyncAfter(deadline: .now() + .milliseconds(220)) { [weak self] in
                guard let self, self.isRunning else { return }
                self.performTick(forceGPU: true)
                self.installTimer()
            }
        }
    }

    @MainActor
    public func stop() {
        sampleQueue.async { [weak self] in
            guard let self else { return }
            self.isRunning = false
            self.timer?.cancel()
            self.timer = nil
            self.scheduledIntervalMs = 0
        }
    }

    /// Synchronous full sample for CLI snapshots & preview renders (runs directly on caller thread).
    @MainActor
    public func collectOnceSynchronously(includeProcesses: Bool = false) -> TelemetryFrame {
        let cpu = cpuCollector.sample()
        let memory = memoryCollector.sample()
        let gpu = gpuCollector.sample()
        let network = networkCollector.sample()
        let disk = diskCollector.sample()
        let power = powerCollector.sample()
        let procs = includeProcesses ? processCollector.sampleSync(limit: 8, allowBootstrapSleep: true) : cachedProcesses

        cachedGPU = gpu
        cachedNetwork = network
        cachedDisk = disk
        cachedPower = power
        cachedProcesses = procs
        tickCount += 1

        cpuHistory.append(cpu.totalUsage)
        networkDownHistory.append(network.downloadBytesPerSec)

        let snap = SystemSnapshot(
            timestamp: Date(),
            cpu: cpu,
            memory: memory,
            gpu: gpu,
            network: network,
            disk: disk,
            power: power
        )
        let frame = TelemetryFrame(
            snapshot: snap,
            processes: procs,
            cpuHistory: cpuHistory.values,
            cpuPeak: cpuHistory.maxValue,
            networkDownHistory: networkDownHistory.values,
            sampleCount: tickCount
        )
        currentFrame = frame
        return frame
    }

    // MARK: - Private Serial Utility Queue Internals

    private func installTimer() {
        guard isRunning else { return }
        let intervalMs = desiredIntervalMs()
        scheduledIntervalMs = intervalMs

        let t = DispatchSource.makeTimerSource(flags: [], queue: sampleQueue)
        let leewayMs = max(250, intervalMs / 4)
        t.schedule(
            deadline: .now() + .milliseconds(intervalMs),
            repeating: .milliseconds(intervalMs),
            leeway: .milliseconds(leewayMs)
        )
        t.setEventHandler { [weak self] in
            self?.performTick(forceGPU: false)
        }
        timer?.cancel()
        timer = t
        t.resume()
    }

    private func rescheduleTimerIfNeeded() {
        guard isRunning, let t = timer else { return }
        let targetMs = desiredIntervalMs()
        guard targetMs != scheduledIntervalMs else { return }
        scheduledIntervalMs = targetMs
        let leewayMs = max(250, targetMs / 4)
        t.schedule(
            deadline: .now() + .milliseconds(targetMs),
            repeating: .milliseconds(targetMs),
            leeway: .milliseconds(leewayMs)
        )
    }

    private func desiredIntervalMs() -> Int {
        let p = policyLock.withLock { $0 }
        let seconds = p.isDashboardVisible ? p.intervalSeconds : max(2.0, p.intervalSeconds)
        return max(1000, Int((seconds * 1000.0).rounded()))
    }

    private func refreshStaleDashboardData(for section: InspectSection) {
        let nowNs = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        var changed = false

        if section == .overview {
            if nowNs &- lastGPUSampleNs >= 3_000_000_000 {
                cachedGPU = gpuCollector.sample()
                lastGPUSampleNs = nowNs
                changed = true
            }
            if nowNs &- lastDiskSampleNs >= 20_000_000_000 {
                cachedDisk = diskCollector.sample()
                lastDiskSampleNs = nowNs
                changed = true
            }
        } else if section == .processes {
            if cachedProcesses.topByCPU.isEmpty || (nowNs &- lastProcessSampleNs >= 3_000_000_000) {
                cachedProcesses = processCollector.sampleSync(limit: 8, allowBootstrapSleep: cachedProcesses.topByCPU.isEmpty)
                lastProcessSampleNs = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
                changed = true
            }
        } else if section == .details {
            if nowNs &- lastPowerSampleNs >= 15_000_000_000 {
                cachedPower = powerCollector.sample()
                lastPowerSampleNs = nowNs
                changed = true
            }
        }

        if changed {
            publishCurrentStateToMain(notifyStatusBar: false)
        }
    }

    private func performTick(forceGPU: Bool) {
        let policy = policyLock.withLock { $0 }
        guard !policy.isPaused else { return }

        let nowNs = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)

        // Core Mach counters (~0.05ms combined!)
        let cpu = cpuCollector.sample()
        let memory = memoryCollector.sample()

        let needNet = (policy.isDashboardVisible && policy.activeSection == .overview) || policy.showNetworkInStatusBar
        if needNet || tickCount == 0 {
            cachedNetwork = networkCollector.sample()
            networkDownHistory.append(cachedNetwork.downloadBytesPerSec)
        }

        let needGPU = forceGPU
            || (policy.isDashboardVisible && policy.activeSection == .overview)
            || policy.showGPUInStatusBar
        if needGPU && (forceGPU || nowNs &- lastGPUSampleNs >= 2_500_000_000) {
            cachedGPU = gpuCollector.sample()
            lastGPUSampleNs = nowNs
        }

        if nowNs &- lastDiskSampleNs >= 30_000_000_000 {
            cachedDisk = diskCollector.sample()
            lastDiskSampleNs = nowNs
        }

        if nowNs &- lastPowerSampleNs >= 40_000_000_000 {
            cachedPower = powerCollector.sample()
            lastPowerSampleNs = nowNs
        }

        // Sample processes ONLY while user is actively viewing the Processes tab (every >= 3.0s).
        if policy.isDashboardVisible && policy.activeSection == .processes {
            if cachedProcesses.topByCPU.isEmpty || (nowNs &- lastProcessSampleNs >= 3_000_000_000) {
                cachedProcesses = processCollector.sampleSync(limit: 8, allowBootstrapSleep: cachedProcesses.topByCPU.isEmpty)
                lastProcessSampleNs = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            }
        }

        tickCount += 1
        cpuHistory.append(cpu.totalUsage)

        let snap = SystemSnapshot(
            timestamp: Date(),
            cpu: cpu,
            memory: memory,
            gpu: cachedGPU,
            network: cachedNetwork,
            disk: cachedDisk,
            power: cachedPower
        )

        let frame = TelemetryFrame(
            snapshot: snap,
            processes: cachedProcesses,
            cpuHistory: cpuHistory.values,
            cpuPeak: cpuHistory.maxValue,
            networkDownHistory: networkDownHistory.values,
            sampleCount: tickCount
        )

        let visible = policy.isDashboardVisible
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.currentFrame = frame
            self.onStatusBarFrame?(frame)
            if visible {
                self.onDashboardFrame?(frame)
            }
        }
    }

    private func publishCurrentStateToMain(notifyStatusBar: Bool) {
        let cpu = cpuCollector.sample()
        let memory = memoryCollector.sample()
        let snap = SystemSnapshot(
            timestamp: Date(),
            cpu: cpu,
            memory: memory,
            gpu: cachedGPU,
            network: cachedNetwork,
            disk: cachedDisk,
            power: cachedPower
        )
        let frame = TelemetryFrame(
            snapshot: snap,
            processes: cachedProcesses,
            cpuHistory: cpuHistory.values,
            cpuPeak: cpuHistory.maxValue,
            networkDownHistory: networkDownHistory.values,
            sampleCount: tickCount
        )
        let visible = policyLock.withLock { $0.isDashboardVisible }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.currentFrame = frame
            if notifyStatusBar {
                self.onStatusBarFrame?(frame)
            }
            if visible {
                self.onDashboardFrame?(frame)
            }
        }
    }
}

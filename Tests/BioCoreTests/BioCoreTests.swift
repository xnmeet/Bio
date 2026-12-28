import Foundation
import Testing
@testable import BioCore

@Suite("BioCore Unit & Hardware Telemetry Tests")
struct BioCoreTests {
    @Test("Dashboard and menu labels use English independently of system language")
    func englishInterfaceLabels() {
        #expect(InspectSection.allCases.map(\.title) == ["Hardware", "Device", "Processes", "60s History"])
        #expect(AppearanceMode.allCases.map(\.displayName) == ["System", "Light", "Dark"])
        #expect(StatusBarStyle.allCases.map(\.displayName) == ["Sparkline", "Kuma", "Digits", "Two Lines"])
        #expect(HUDThemePreset.allCases.map(\.displayName) == ["Signal Red", "Cobalt Blue", "Pure White"])
        #expect(BearMoodState.allCases.map(\.badgeText) == ["Idle", "Working", "Busy", "Hot"])
    }

    @Test("RingBuffer maintains capacity and computes statistics")
    func testRingBuffer() {
        var buf = RingBuffer<Double>(capacity: 4)
        for v in [10.0, 20.0, 30.0, 40.0, 50.0, 60.0] {
            buf.append(v)
        }
        #expect(buf.count == 4)
        #expect(buf.values == [30.0, 40.0, 50.0, 60.0])
        #expect(buf.latest == 60.0)
        #expect(buf.minValue == 30.0)
        #expect(buf.maxValue == 60.0)
        #expect(buf.averageValue == 45.0)
    }

    @Test("TelemetryFormatter formats memory, storage, speeds, and uptime accurately")
    func testFormatters() {
        let gib: UInt64 = 1024 * 1024 * 1024
        #expect(TelemetryFormatter.formatMemoryBytes(16 * gib, decimals: 0) == "16 GB")
        #expect(TelemetryFormatter.formatMemoryBytes(512 * 1024 * 1024) == "512 MB")

        let decimalGB: UInt64 = 1_000_000_000
        #expect(TelemetryFormatter.formatStorageBytes(500 * decimalGB, decimals: 0) == "500 GB")

        #expect(TelemetryFormatter.formatSpeed(0) == "0 B/s")
        #expect(TelemetryFormatter.formatSpeed(2048) == "2 KB/s")
        #expect(TelemetryFormatter.formatSpeed(2.5 * 1024 * 1024) == "2.5 MB/s")
        #expect(TelemetryFormatter.formatCompactSpeed(1.5 * 1024 * 1024) == "1.5M")
        #expect(TelemetryFormatter.formatCompactSpeed(512 * 1024) == "512K")

        #expect(TelemetryFormatter.formatUptime(90_060) == "1d 1h 1m")
        #expect(TelemetryFormatter.formatUptime(7_320) == "2h 2m")
        #expect(TelemetryFormatter.formatPercent(125.0) == "100%")
        #expect(TelemetryFormatter.formatPercent(-10.0) == "0%")
    }

    @Test("CPUCollector computes accurate per-core and aggregate tick deltas")
    func testCPUDeltaComputation() {
        let prev = [
            CPUCoreTicks(user: 100, system: 50, idle: 850, nice: 0),
            CPUCoreTicks(user: 200, system: 100, idle: 700, nice: 0)
        ]
        let curr = [
            CPUCoreTicks(user: 130, system: 70, idle: 900, nice: 0), // +30u +20s +50i = 50% active
            CPUCoreTicks(user: 270, system: 110, idle: 720, nice: 0) // +70u +10s +20i = 80% active
        ]

        let result = CPUCollector.computeDelta(previous: prev, current: curr)
        #expect(abs(result.perCoreUsage[0] - 50.0) < 0.01)
        #expect(abs(result.perCoreUsage[1] - 80.0) < 0.01)
        #expect(abs(result.userUsage - 50.0) < 0.01)
        #expect(abs(result.systemUsage - 15.0) < 0.01)
        #expect(abs(result.totalUsage - 65.0) < 0.01)
        #expect(abs(result.idleUsage - 35.0) < 0.01)
    }

    @Test("CPUCollector handles zero-delta safely without NaN")
    func testCPUZeroDelta() {
        let ticks = [CPUCoreTicks(user: 10, system: 10, idle: 10, nice: 0)]
        let result = CPUCollector.computeDelta(previous: ticks, current: ticks)
        #expect(result.totalUsage == 0)
        #expect(result.idleUsage == 100)
        #expect(result.perCoreUsage == [0])
    }

    @Test("MemoryCollector computes Activity Monitor-aligned breakdown")
    func testMemoryCalculation() {
        let pageSize: UInt64 = 16_384
        let totalBytes: UInt64 = 16 * 1024 * 1024 * 1024
        let stats = VMStatsSnapshot(
            internalPages: 300_000,
            externalPages: 100_000,
            purgeablePages: 20_000,
            wiredPages: 120_000,
            compressedPages: 80_000,
            activePages: 200_000,
            inactivePages: 100_000,
            freePages: 50_000
        )

        let metrics = MemoryCollector.calculate(
            totalBytes: totalBytes,
            pageSize: pageSize,
            vmStats: stats,
            swapTotal: 2 * 1024 * 1024 * 1024,
            swapUsed: 512 * 1024 * 1024,
            pressureLevel: 2
        )

        #expect(metrics.appBytes == 280_000 * pageSize)
        #expect(metrics.wiredBytes == 120_000 * pageSize)
        #expect(metrics.compressedBytes == 80_000 * pageSize)
        #expect(metrics.cachedBytes == 120_000 * pageSize)
        #expect(metrics.usedBytes == (280_000 + 120_000 + 80_000) * pageSize)
        #expect(metrics.freeBytes == totalBytes - metrics.usedBytes)
        #expect(metrics.pressure == .warning)
        #expect(abs(metrics.swapUsagePercent - 25.0) < 0.01)
    }

    @Test("NetworkCollector and DiskCollector handle counter deltas and wraparound safely")
    func testThroughputDeltas() {
        let net = NetworkCollector.computeThroughput(
            previousRx: 1_000,
            previousTx: 500,
            currentRx: 11_000,
            currentTx: 2_500,
            elapsedSeconds: 2.0
        )
        #expect(abs(net.download - 5_000.0) < 0.01)
        #expect(abs(net.upload - 1_000.0) < 0.01)

        // Wraparound / reset protection
        let reset = NetworkCollector.computeThroughput(
            previousRx: 50_000,
            previousTx: 20_000,
            currentRx: 100,
            currentTx: 100,
            elapsedSeconds: 1.0
        )
        #expect(reset.download == 0)
        #expect(reset.upload == 0)

        let disk = DiskCollector.computeIORate(
            previousRead: 0,
            previousWrite: 1_000,
            currentRead: 4_000,
            currentWrite: 9_000,
            elapsedSeconds: 2.0
        )
        #expect(abs(disk.read - 2_000.0) < 0.01)
        #expect(abs(disk.write - 4_000.0) < 0.01)
    }

    @Test("ProcessCollector parses ps output including paths with spaces")
    func testProcessParser() {
        let sampleOutput = """
          123  42.5 524288 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome
          456   3.1 102400 /usr/libexec/WindowServer
        badline
        """
        let parsed = ProcessCollector.parsePSOutput(sampleOutput)
        #expect(parsed.count == 2)
        #expect(parsed[0].pid == 123)
        #expect(parsed[0].name == "Google Chrome")
        #expect(abs(parsed[0].cpuPercent - 42.5) < 0.01)
        #expect(parsed[0].memoryBytes == 524_288 * 1024)
        #expect(parsed[1].pid == 456)
        #expect(parsed[1].name == "WindowServer")
    }

    @Test("Native process enumeration counts every PID written by libproc")
    func nativePIDCount() {
        var buffer = [pid_t](repeating: -1, count: 128)
        let count = ProcessCollector.listPIDs(into: &buffer)
        #expect(count > 0)
        #expect(buffer.prefix(count).allSatisfy { $0 >= 0 })
        #expect(buffer.dropFirst(count).allSatisfy { $0 == -1 })
        var empty: [pid_t] = []
        #expect(ProcessCollector.listPIDs(into: &empty) == 0)
    }

    @Test("Live macOS hardware collectors produce valid bounded telemetry")
    func testLiveHardwareSmoke() async throws {
        let cpu = CPUCollector()
        let mem = MemoryCollector()
        let gpu = GPUCollector()
        let net = NetworkCollector()
        let disk = DiskCollector()
        let power = PowerThermalCollector()
        let procs = ProcessCollector()

        _ = cpu.sample()
        _ = net.sample()
        _ = disk.sample()
        try await Task.sleep(for: .milliseconds(150))

        let cpuSnap = cpu.sample()
        let memSnap = mem.sample()
        let gpuSnap = gpu.sample()
        let netSnap = net.sample()
        let diskSnap = disk.sample()
        let powerSnap = power.sample()
        let procSnap = await procs.sample(limit: 5)

        #expect(cpuSnap.logicalCores > 0)
        #expect(cpuSnap.perCoreUsage.count == cpuSnap.logicalCores)
        #expect(cpuSnap.totalUsage >= 0 && cpuSnap.totalUsage <= 100)
        #expect(!cpuSnap.clusters.isEmpty)

        #expect(memSnap.totalBytes > 0)
        #expect(memSnap.usedBytes <= memSnap.totalBytes)
        #expect(memSnap.usagePercent > 0 && memSnap.usagePercent <= 100)

        if gpuSnap.isAvailable {
            #expect(gpuSnap.deviceUtilization >= 0 && gpuSnap.deviceUtilization <= 100)
        }

        #expect(netSnap.downloadBytesPerSec >= 0)
        #expect(netSnap.uploadBytesPerSec >= 0)

        #expect(diskSnap.totalBytes > 0)
        #expect(diskSnap.readBytesPerSec >= 0)
        #expect(diskSnap.writeBytesPerSec >= 0)

        #expect(powerSnap.uptimeSeconds > 0)
        #expect(!procSnap.topByCPU.isEmpty)
        #expect(!procSnap.topByMemory.isEmpty)
    }

    @Test("BearMoodState evaluates thresholds across all 4 states cleanly")
    func testBearMoodEvaluation() {
        let baseMem = MemoryMetrics(
            totalBytes: 32 * 1024 * 1024 * 1024,
            usedBytes: 12 * 1024 * 1024 * 1024,
            appBytes: 8 * 1024 * 1024 * 1024,
            wiredBytes: 2 * 1024 * 1024 * 1024,
            compressedBytes: 2 * 1024 * 1024 * 1024,
            cachedBytes: 4 * 1024 * 1024 * 1024,
            freeBytes: 20 * 1024 * 1024 * 1024,
            swapTotalBytes: 0,
            swapUsedBytes: 0,
            pressure: .nominal
        )
        func makeSnap(cpu: Double, thermal: ThermalLevel = .nominal) -> SystemSnapshot {
            SystemSnapshot(
                timestamp: Date(),
                cpu: CPUMetrics(totalUsage: cpu, userUsage: cpu * 0.7, systemUsage: cpu * 0.3, idleUsage: 100 - cpu, perCoreUsage: [cpu], clusters: [], loadAverage: .zero, modelName: "Apple M6", physicalCores: 12, logicalCores: 12),
                memory: baseMem,
                gpu: .unavailable,
                network: .empty,
                disk: .empty,
                power: PowerAndThermalMetrics(thermalLevel: thermal, uptimeSeconds: 3600, battery: nil)
            )
        }

        #expect(BearMoodState.evaluate(from: makeSnap(cpu: 10), alertThreshold: 88) == .chill)
        #expect(BearMoodState.evaluate(from: makeSnap(cpu: 35), alertThreshold: 88) == .working)
        #expect(BearMoodState.evaluate(from: makeSnap(cpu: 68), alertThreshold: 88) == .busy)
        #expect(BearMoodState.evaluate(from: makeSnap(cpu: 92), alertThreshold: 88) == .overheated)
        #expect(BearMoodState.evaluate(from: makeSnap(cpu: 12, thermal: .serious), alertThreshold: 88) == .overheated)
    }

    @Test("TelemetryEngine synchronous collection populates frame and rolling history")
    @MainActor
    func testTelemetryEngineSyncCollection() {
        let suite = UserDefaults(suiteName: "com.bio.test.\(UUID().uuidString)") ?? .standard
        let settings = AppSettings(defaults: suite)
        let engine = TelemetryEngine(settings: settings)
        let frame = engine.collectOnceSynchronously(includeProcesses: false)
        #expect(frame.sampleCount == 1)
        #expect(frame.cpuHistory.count == 1)
        #expect(frame.snapshot.memory.totalBytes > 0)
    }

    @Test("AppSettings persists onboarding completion state cleanly")
    @MainActor
    func testOnboardingPersistence() {
        let suiteName = "com.bio.onboarding.test.\(UUID().uuidString)"
        let suite = UserDefaults(suiteName: suiteName)!
        defer { suite.removePersistentDomain(forName: suiteName) }

        let firstLaunch = AppSettings(defaults: suite)
        #expect(firstLaunch.hasCompletedOnboarding == false)

        firstLaunch.hasCompletedOnboarding = true
        let secondLaunch = AppSettings(defaults: suite)
        #expect(secondLaunch.hasCompletedOnboarding == true)
    }

    @Test("InstallLocationPolicy detects mounted DMG and App Translocation accurately")
    func testInstallLocationPolicy() {
        let home = "/Users/tester"
        #expect(InstallLocationPolicy.shouldOfferMoveToApplications(bundlePath: "/Volumes/Bio/Bio.app", homeDirectory: home) == true)
        #expect(InstallLocationPolicy.shouldOfferMoveToApplications(bundlePath: "/Volumes/Bio 1/Bio.app", homeDirectory: home) == true)
        #expect(InstallLocationPolicy.shouldOfferMoveToApplications(bundlePath: "/private/var/folders/xx/yy/T/AppTranslocation/1234/d/Bio.app", homeDirectory: home) == true)

        #expect(InstallLocationPolicy.shouldOfferMoveToApplications(bundlePath: "/Applications/Bio.app", homeDirectory: home) == false)
        #expect(InstallLocationPolicy.shouldOfferMoveToApplications(bundlePath: "/Users/tester/Applications/Bio.app", homeDirectory: home) == false)
        #expect(InstallLocationPolicy.shouldOfferMoveToApplications(bundlePath: "/Users/tester/dev/PulseHUD/dist/Bio.app", homeDirectory: home) == false)
        #expect(InstallLocationPolicy.shouldOfferMoveToApplications(bundlePath: "/Volumes/Bio/README.txt", homeDirectory: home) == false)
    }
}

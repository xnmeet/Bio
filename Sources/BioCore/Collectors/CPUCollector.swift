import Darwin
import Foundation
import os

public struct CPUCoreTicks: Sendable, Equatable {
    public let user: UInt64
    public let system: UInt64
    public let idle: UInt64
    public let nice: UInt64

    public init(user: UInt64, system: UInt64, idle: UInt64, nice: UInt64) {
        self.user = user
        self.system = system
        self.idle = idle
        self.nice = nice
    }
}

public struct CPUDeltaResult: Sendable, Equatable {
    public let totalUsage: Double
    public let userUsage: Double
    public let systemUsage: Double
    public let idleUsage: Double
    public let perCoreUsage: [Double]
}

public final class CPUCollector: Sendable {
    private let state = OSAllocatedUnfairLock<[CPUCoreTicks]?>(initialState: nil)
    private let modelName: String
    private let physicalCores: Int
    private let logicalCores: Int
    private let clusters: [CoreClusterInfo]

    public init() {
        self.modelName = SysctlHelper.string(for: "machdep.cpu.brand_string") ?? "Apple Silicon"
        self.physicalCores = Int(SysctlHelper.int32(for: "hw.physicalcpu") ?? Int32(ProcessInfo.processInfo.processorCount))
        self.logicalCores = Int(SysctlHelper.int32(for: "hw.logicalcpu") ?? Int32(ProcessInfo.processInfo.processorCount))
        self.clusters = Self.detectTopology(logicalCores: self.logicalCores)
    }

    public func sample() -> CPUMetrics {
        let currentTicks = readProcessorTicks()
        let load = readLoadAverage()

        let previousTicks = state.withLock { prev -> [CPUCoreTicks]? in
            let old = prev
            prev = currentTicks
            return old
        }

        let delta: CPUDeltaResult
        if let previousTicks, previousTicks.count == currentTicks.count, !currentTicks.isEmpty {
            delta = Self.computeDelta(previous: previousTicks, current: currentTicks)
        } else {
            delta = CPUDeltaResult(
                totalUsage: 0,
                userUsage: 0,
                systemUsage: 0,
                idleUsage: 100,
                perCoreUsage: Array(repeating: 0, count: currentTicks.count)
            )
        }

        let resolvedClusters: [CoreClusterInfo]
        let clusterCoreTotal = clusters.reduce(0) { $0 + $1.coreCount }
        if clusterCoreTotal == delta.perCoreUsage.count && !clusters.isEmpty {
            resolvedClusters = clusters
        } else if !delta.perCoreUsage.isEmpty {
            resolvedClusters = [
                CoreClusterInfo(
                    id: 0,
                    name: "CPU Cores",
                    shortLabel: "C",
                    coreCount: delta.perCoreUsage.count,
                    startIndex: 0
                )
            ]
        } else {
            resolvedClusters = []
        }

        return CPUMetrics(
            totalUsage: delta.totalUsage,
            userUsage: delta.userUsage,
            systemUsage: delta.systemUsage,
            idleUsage: delta.idleUsage,
            perCoreUsage: delta.perCoreUsage,
            clusters: resolvedClusters,
            loadAverage: load,
            modelName: modelName,
            physicalCores: physicalCores,
            logicalCores: max(logicalCores, delta.perCoreUsage.count)
        )
    }

    /// Pure delta calculation between two snapshots of per-core CPU ticks.
    public static func computeDelta(previous: [CPUCoreTicks], current: [CPUCoreTicks]) -> CPUDeltaResult {
        let count = min(previous.count, current.count)
        guard count > 0 else {
            return CPUDeltaResult(totalUsage: 0, userUsage: 0, systemUsage: 0, idleUsage: 100, perCoreUsage: [])
        }

        var sumUser: UInt64 = 0
        var sumSystem: UInt64 = 0
        var sumIdle: UInt64 = 0
        var sumNice: UInt64 = 0
        var perCore: [Double] = []
        perCore.reserveCapacity(count)

        for i in 0 ..< count {
            let p = previous[i]
            let c = current[i]

            let dUser = c.user >= p.user ? c.user - p.user : 0
            let dSystem = c.system >= p.system ? c.system - p.system : 0
            let dIdle = c.idle >= p.idle ? c.idle - p.idle : 0
            let dNice = c.nice >= p.nice ? c.nice - p.nice : 0

            sumUser &+= dUser
            sumSystem &+= dSystem
            sumIdle &+= dIdle
            sumNice &+= dNice

            let coreTotal = dUser &+ dSystem &+ dIdle &+ dNice
            if coreTotal > 0 {
                let active = Double(dUser &+ dSystem &+ dNice)
                let pct = min(100.0, max(0.0, (active / Double(coreTotal)) * 100.0))
                perCore.append(pct)
            } else {
                perCore.append(0.0)
            }
        }

        let grandTotal = sumUser &+ sumSystem &+ sumIdle &+ sumNice
        guard grandTotal > 0 else {
            return CPUDeltaResult(
                totalUsage: 0,
                userUsage: 0,
                systemUsage: 0,
                idleUsage: 100,
                perCoreUsage: perCore
            )
        }

        let denom = Double(grandTotal)
        let userPct = min(100.0, max(0.0, (Double(sumUser &+ sumNice) / denom) * 100.0))
        let sysPct = min(100.0, max(0.0, (Double(sumSystem) / denom) * 100.0))
        let idlePct = min(100.0, max(0.0, (Double(sumIdle) / denom) * 100.0))
        let totalPct = min(100.0, max(0.0, userPct + sysPct))

        return CPUDeltaResult(
            totalUsage: totalPct,
            userUsage: userPct,
            systemUsage: sysPct,
            idleUsage: idlePct,
            perCoreUsage: perCore
        )
    }

    /// Dynamically discovers 1-, 2-, or 3-tier Apple Silicon / Intel core topology via sysctl.
    public static func detectTopology(logicalCores: Int) -> [CoreClusterInfo] {
        let perfLevels = Int(SysctlHelper.int32(for: "hw.nperflevels") ?? 0)
        guard perfLevels > 0 else {
            return [
                CoreClusterInfo(
                    id: 0,
                    name: "Cores",
                    shortLabel: "C",
                    coreCount: max(1, logicalCores),
                    startIndex: 0
                )
            ]
        }

        var result: [CoreClusterInfo] = []
        var offset = 0
        for level in 0 ..< perfLevels {
            let count = Int(SysctlHelper.int32(for: "hw.perflevel\(level).logicalcpu") ?? 0)
            guard count > 0 else { continue }
            let rawName = SysctlHelper.string(for: "hw.perflevel\(level).name") ?? "Tier \(level)"
            let short = shortLabel(for: rawName, level: level)
            result.append(
                CoreClusterInfo(
                    id: level,
                    name: rawName,
                    shortLabel: short,
                    coreCount: count,
                    startIndex: offset
                )
            )
            offset += count
        }

        return result
    }

    public static func shortLabel(for name: String, level: Int) -> String {
        let lower = name.lowercased()
        if lower.contains("super") { return "S" }
        if lower.contains("perf") { return "P" }
        if lower.contains("eff") { return "E" }
        if let first = name.first {
            return String(first).uppercased()
        }
        return "T\(level)"
    }

    private func readProcessorTicks() -> [CPUCoreTicks] {
        var numCPUs: natural_t = 0
        var cpuInfo: processor_info_array_t?
        var numCPUInfo: mach_msg_type_number_t = 0

        let host = mach_host_self()
        defer { mach_port_deallocate(task_self_trap(), host) }

        let status = host_processor_info(
            host,
            PROCESSOR_CPU_LOAD_INFO,
            &numCPUs,
            &cpuInfo,
            &numCPUInfo
        )
        guard status == KERN_SUCCESS, let info = cpuInfo else {
            return []
        }

        let byteCount = vm_size_t(numCPUInfo) * vm_size_t(MemoryLayout<integer_t>.stride)
        defer {
            vm_deallocate(task_self_trap(), vm_address_t(bitPattern: info), byteCount)
        }

        let stride = Int(CPU_STATE_MAX)
        var ticks: [CPUCoreTicks] = []
        ticks.reserveCapacity(Int(numCPUs))

        for cpu in 0 ..< Int(numCPUs) {
            let base = cpu * stride
            let user = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_USER)]))
            let system = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)]))
            let idle = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)]))
            let nice = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)]))
            ticks.append(CPUCoreTicks(user: user, system: system, idle: idle, nice: nice))
        }
        return ticks
    }

    private func readLoadAverage() -> LoadAverage {
        var loads = [Double](repeating: 0, count: 3)
        let count = getloadavg(&loads, 3)
        guard count == 3 else { return .zero }
        return LoadAverage(oneMinute: loads[0], fiveMinutes: loads[1], fifteenMinutes: loads[2])
    }
}

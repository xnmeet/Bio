import Darwin
import Foundation

public struct VMStatsSnapshot: Sendable, Equatable {
    public let internalPages: UInt64
    public let externalPages: UInt64
    public let purgeablePages: UInt64
    public let wiredPages: UInt64
    public let compressedPages: UInt64
    public let activePages: UInt64
    public let inactivePages: UInt64
    public let freePages: UInt64

    public init(
        internalPages: UInt64,
        externalPages: UInt64,
        purgeablePages: UInt64,
        wiredPages: UInt64,
        compressedPages: UInt64,
        activePages: UInt64,
        inactivePages: UInt64,
        freePages: UInt64
    ) {
        self.internalPages = internalPages
        self.externalPages = externalPages
        self.purgeablePages = purgeablePages
        self.wiredPages = wiredPages
        self.compressedPages = compressedPages
        self.activePages = activePages
        self.inactivePages = inactivePages
        self.freePages = freePages
    }
}

public final class MemoryCollector: Sendable {
    private let totalPhysicalBytes: UInt64

    public init() {
        self.totalPhysicalBytes = ProcessInfo.processInfo.physicalMemory
    }

    public func sample() -> MemoryMetrics {
        let host = mach_host_self()
        defer { mach_port_deallocate(task_self_trap(), host) }

        var pageSizeValue: vm_size_t = 4096
        _ = host_page_size(host, &pageSizeValue)
        let pageSize = UInt64(pageSizeValue)

        var vmStat = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride
        )

        let kr = withUnsafeMutablePointer(to: &vmStat) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(host, HOST_VM_INFO64, intPtr, &count)
            }
        }

        guard kr == KERN_SUCCESS else {
            return .empty
        }

        let snapshot = VMStatsSnapshot(
            internalPages: UInt64(vmStat.internal_page_count),
            externalPages: UInt64(vmStat.external_page_count),
            purgeablePages: UInt64(vmStat.purgeable_count),
            wiredPages: UInt64(vmStat.wire_count),
            compressedPages: UInt64(vmStat.compressor_page_count),
            activePages: UInt64(vmStat.active_count),
            inactivePages: UInt64(vmStat.inactive_count),
            freePages: UInt64(vmStat.free_count)
        )

        let swap = SysctlHelper.swapUsage()
        let pressureRaw = SysctlHelper.int32(for: "kern.memorystatus_vm_pressure_level") ?? 1

        return Self.calculate(
            totalBytes: totalPhysicalBytes,
            pageSize: pageSize,
            vmStats: snapshot,
            swapTotal: swap.total,
            swapUsed: swap.used,
            pressureLevel: pressureRaw
        )
    }

    /// Pure Activity Monitor-aligned memory calculation.
    public static func calculate(
        totalBytes: UInt64,
        pageSize: UInt64,
        vmStats: VMStatsSnapshot,
        swapTotal: UInt64,
        swapUsed: UInt64,
        pressureLevel: Int32
    ) -> MemoryMetrics {
        let appPages = vmStats.internalPages >= vmStats.purgeablePages
            ? (vmStats.internalPages - vmStats.purgeablePages)
            : 0
        let appBytes = appPages.multipliedReportingOverflow(by: pageSize).partialValue
        let wiredBytes = vmStats.wiredPages.multipliedReportingOverflow(by: pageSize).partialValue
        let compressedBytes = vmStats.compressedPages.multipliedReportingOverflow(by: pageSize).partialValue
        let cachedPages = vmStats.externalPages &+ vmStats.purgeablePages
        let cachedBytes = cachedPages.multipliedReportingOverflow(by: pageSize).partialValue

        let rawUsed = appBytes &+ wiredBytes &+ compressedBytes
        let usedBytes = min(totalBytes, rawUsed)
        let freeBytes = totalBytes > usedBytes ? (totalBytes - usedBytes) : 0

        return MemoryMetrics(
            totalBytes: totalBytes,
            usedBytes: usedBytes,
            appBytes: min(totalBytes, appBytes),
            wiredBytes: min(totalBytes, wiredBytes),
            compressedBytes: min(totalBytes, compressedBytes),
            cachedBytes: min(totalBytes, cachedBytes),
            freeBytes: freeBytes,
            swapTotalBytes: swapTotal,
            swapUsedBytes: swapUsed,
            pressure: MemoryPressureLevel.fromKernelLevel(pressureLevel)
        )
    }
}

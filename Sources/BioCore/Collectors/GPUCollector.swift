import Foundation
import IOKit

public final class GPUCollector: Sendable {
    public init() {}

    public func sample() -> GPUMetrics {
        guard let matching = IOServiceMatching("IOAccelerator") else {
            return .unavailable
        }

        var iterator: io_iterator_t = 0
        let kr = IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator)
        guard kr == KERN_SUCCESS else {
            return .unavailable
        }
        defer { IOObjectRelease(iterator) }

        var bestMetric: GPUMetrics?
        while true {
            let service = IOIteratorNext(iterator)
            if service == 0 { break }
            defer { IOObjectRelease(service) }

            var propertiesRef: Unmanaged<CFMutableDictionary>?
            let propKR = IORegistryEntryCreateCFProperties(
                service,
                &propertiesRef,
                kCFAllocatorDefault,
                0
            )
            guard propKR == KERN_SUCCESS,
                  let dict = propertiesRef?.takeRetainedValue() as? [String: Any],
                  let perfStats = dict["PerformanceStatistics"] as? [String: Any]
            else {
                continue
            }

            let model = (dict["model"] as? String)
                ?? (dict["IOClass"] as? String)
                ?? "Apple GPU"

            let deviceUtil = doubleValue(perfStats["Device Utilization %"])
                ?? doubleValue(perfStats["GPU Activity(%)"])
                ?? 0
            let rendererUtil = doubleValue(perfStats["Renderer Utilization %"]) ?? deviceUtil
            let tilerUtil = doubleValue(perfStats["Tiler Utilization %"]) ?? 0

            let inUseMem = uint64Value(perfStats["In use system memory"])
                ?? uint64Value(perfStats["vramUsedBytes"])
                ?? 0
            let allocMem = uint64Value(perfStats["Alloc system memory"])
                ?? uint64Value(perfStats["vramFreeBytes"])
                ?? 0

            let metric = GPUMetrics(
                isAvailable: true,
                modelName: model,
                deviceUtilization: min(100, max(0, deviceUtil)),
                rendererUtilization: min(100, max(0, rendererUtil)),
                tilerUtilization: min(100, max(0, tilerUtil)),
                inUseMemoryBytes: inUseMem,
                allocatedMemoryBytes: allocMem
            )

            if let existing = bestMetric {
                if metric.deviceUtilization >= existing.deviceUtilization {
                    bestMetric = metric
                }
            } else {
                bestMetric = metric
            }
        }

        return bestMetric ?? .unavailable
    }

    private func doubleValue(_ raw: Any?) -> Double? {
        if let num = raw as? NSNumber {
            return num.doubleValue
        }
        if let d = raw as? Double { return d }
        if let i = raw as? Int { return Double(i) }
        return nil
    }

    private func uint64Value(_ raw: Any?) -> UInt64? {
        if let num = raw as? NSNumber {
            let v = num.int64Value
            return v >= 0 ? UInt64(v) : 0
        }
        if let u = raw as? UInt64 { return u }
        if let i = raw as? Int, i >= 0 { return UInt64(i) }
        return nil
    }
}

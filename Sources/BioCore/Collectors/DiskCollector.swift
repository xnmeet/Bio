import Darwin
import Foundation
import IOKit
import os

public final class DiskCollector: Sendable {
    private struct IOState: Sendable {
        var lastTimestamp: ContinuousClock.Instant?
        var lastReadBytes: UInt64 = 0
        var lastWriteBytes: UInt64 = 0
    }

    private let state = OSAllocatedUnfairLock<IOState>(initialState: IOState())
    private let cachedVolumeName: String

    public init() {
        let rootURL = URL(fileURLWithPath: "/")
        let name = (try? rootURL.resourceValues(forKeys: [.volumeNameKey]).volumeName) ?? "Macintosh HD"
        self.cachedVolumeName = name
    }

    public func sample() -> DiskMetrics {
        let capacity = Self.readVolumeCapacity(at: "/") ?? (total: 0, used: 0, available: 0)
        let ioBytes = readTotalDiskIOBytes()
        let now = ContinuousClock.now

        let rates = state.withLock { st -> (read: Double, write: Double) in
            guard let lastTime = st.lastTimestamp else {
                st.lastTimestamp = now
                st.lastReadBytes = ioBytes.read
                st.lastWriteBytes = ioBytes.write
                return (0, 0)
            }

            let duration = lastTime.duration(to: now)
            let elapsed = Double(duration.components.seconds)
                + Double(duration.components.attoseconds) / 1e18

            let result = Self.computeIORate(
                previousRead: st.lastReadBytes,
                previousWrite: st.lastWriteBytes,
                currentRead: ioBytes.read,
                currentWrite: ioBytes.write,
                elapsedSeconds: elapsed
            )

            st.lastTimestamp = now
            st.lastReadBytes = ioBytes.read
            st.lastWriteBytes = ioBytes.write
            return result
        }

        return DiskMetrics(
            volumeName: cachedVolumeName,
            totalBytes: capacity.total,
            usedBytes: capacity.used,
            availableBytes: capacity.available,
            readBytesPerSec: rates.read,
            writeBytesPerSec: rates.write
        )
    }

    public static func computeIORate(
        previousRead: UInt64,
        previousWrite: UInt64,
        currentRead: UInt64,
        currentWrite: UInt64,
        elapsedSeconds: Double
    ) -> (read: Double, write: Double) {
        guard elapsedSeconds > 0.05 else {
            return (0, 0)
        }
        let dRead = currentRead >= previousRead ? Double(currentRead - previousRead) : 0
        let dWrite = currentWrite >= previousWrite ? Double(currentWrite - previousWrite) : 0
        return (dRead / elapsedSeconds, dWrite / elapsedSeconds)
    }

    /// Pure Darwin `statfs("/")` (~0.005 ms) — avoids URLResourceKey.volumeAvailableCapacityForImportantUsageKey
    /// which makes a 15–20ms synchronous XPC IPC call to APFS CacheDelete daemon on every sample!
    static func readVolumeCapacity(at path: String) -> (total: UInt64, used: UInt64, available: UInt64)? {
        var st = statfs()
        guard statfs(path, &st) == 0, st.f_blocks > 0 else { return nil }
        let blockSize = UInt64(st.f_bsize)
        let (total, overflow) = UInt64(st.f_blocks).multipliedReportingOverflow(by: blockSize)
        guard !overflow, total > 0 else { return nil }
        let available = min(UInt64(st.f_bavail), UInt64(st.f_blocks)) * blockSize
        return (total, total - available, available)
    }

    private func readTotalDiskIOBytes() -> (read: UInt64, write: UInt64) {
        guard let matching = IOServiceMatching("IOBlockStorageDriver") else {
            return (0, 0)
        }

        var iterator: io_iterator_t = 0
        let kr = IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator)
        guard kr == KERN_SUCCESS else {
            return (0, 0)
        }
        defer { IOObjectRelease(iterator) }

        var totalRead: UInt64 = 0
        var totalWrite: UInt64 = 0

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
                  let stats = dict["Statistics"] as? [String: Any]
            else {
                continue
            }

            if let r = (stats["Bytes (Read)"] as? NSNumber)?.uint64Value {
                totalRead &+= r
            }
            if let w = (stats["Bytes (Write)"] as? NSNumber)?.uint64Value {
                totalWrite &+= w
            }
        }

        return (totalRead, totalWrite)
    }
}

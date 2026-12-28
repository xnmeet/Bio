import Darwin
import Foundation
import os

public struct ProcessSnapshot: Sendable, Equatable {
    public let topByCPU: [ProcessInfoItem]
    public let topByMemory: [ProcessInfoItem]

    public init(topByCPU: [ProcessInfoItem], topByMemory: [ProcessInfoItem]) {
        self.topByCPU = topByCPU
        self.topByMemory = topByMemory
    }

    public static let empty = ProcessSnapshot(topByCPU: [], topByMemory: [])
}

/// Zero-subprocess native Darwin process sampler using `proc_listallpids` + `proc_pidinfo(PROC_PIDTASKINFO)`
/// with reusable buffers for process IDs and metadata.
public final class ProcessCollector: Sendable {
    private struct RawProc {
        let pid: Int32
        let ticks: UInt64
        let rss: UInt64
    }

    private struct SampleState: Sendable {
        var lastTimeNs: UInt64 = 0
        var prevTicks: [Int32: UInt64] = [:]
        var pidBuffer: [pid_t] = [pid_t](repeating: 0, count: 1024)
        var pathBuffer: [UInt8] = [UInt8](repeating: 0, count: 4096)
        var nameBuffer: [UInt8] = [UInt8](repeating: 0, count: 256)
        var metaCache: [Int32: (name: String, path: String)] = [:]
    }

    private let state = OSAllocatedUnfairLock<SampleState>(initialState: SampleState())
    private let tickToNanoseconds: Double

    public init() {
        var tb = mach_timebase_info_data_t()
        mach_timebase_info(&tb)
        self.tickToNanoseconds = tb.denom > 0 ? (Double(tb.numer) / Double(tb.denom)) : 1.0
    }

    /// Synchronous low-overhead sample designed to run directly on the engine's serial `.utility` GCD queue.
    public func sampleSync(limit: Int = 8, allowBootstrapSleep: Bool = true) -> ProcessSnapshot {
        let nowNs = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        let firstPass = collectNativeRaw()

        let baseline: (prevTimeNs: UInt64, prevTicks: [Int32: UInt64]) = state.withLock { st in
            let old = (st.lastTimeNs, st.prevTicks)
            st.lastTimeNs = nowNs
            st.prevTicks.removeAll(keepingCapacity: true)
            st.prevTicks.reserveCapacity(firstPass.count)
            for p in firstPass {
                st.prevTicks[p.pid] = p.ticks
            }
            return old
        }

        let rawPass: [RawProc]
        let elapsedNs: Double
        let prevTicks: [Int32: UInt64]

        if baseline.prevTimeNs > 0 && nowNs > baseline.prevTimeNs {
            rawPass = firstPass
            elapsedNs = max(50_000_000.0, Double(nowNs - baseline.prevTimeNs))
            prevTicks = baseline.prevTicks
        } else if allowBootstrapSleep {
            // Very first sample: wait 150ms once so CPU% deltas are real immediately.
            usleep(150_000)
            let t2Ns = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            let secondPass = collectNativeRaw()
            elapsedNs = max(50_000_000.0, Double(t2Ns &- nowNs))

            var baseMap: [Int32: UInt64] = [:]
            baseMap.reserveCapacity(firstPass.count)
            for p in firstPass { baseMap[p.pid] = p.ticks }
            prevTicks = baseMap
            rawPass = secondPass

            state.withLock { st in
                st.lastTimeNs = t2Ns
                st.prevTicks.removeAll(keepingCapacity: true)
                st.prevTicks.reserveCapacity(secondPass.count)
                for p in secondPass { st.prevTicks[p.pid] = p.ticks }
            }
        } else {
            rawPass = firstPass
            elapsedNs = 1_000_000_000.0
            prevTicks = baseline.prevTicks
        }

        var scored: [(pid: Int32, cpu: Double, rss: UInt64)] = []
        scored.reserveCapacity(rawPass.count)
        let scale = (tickToNanoseconds / elapsedNs) * 100.0
        for p in rawPass {
            let dtTicks: UInt64
            if let old = prevTicks[p.pid], p.ticks >= old {
                dtTicks = p.ticks - old
            } else {
                dtTicks = 0
            }
            scored.append((p.pid, max(0, Double(dtTicks) * scale), p.rss))
        }

        // Partial top-K selection (avoid full O(N log N) sort twice when we only need Top N)
        let topCPU = selectTop(scored, limit: limit) { lhs, rhs in
            lhs.cpu != rhs.cpu ? lhs.cpu > rhs.cpu : lhs.rss > rhs.rss
        }
        let topMem = selectTop(scored, limit: limit) { lhs, rhs in
            lhs.rss != rhs.rss ? lhs.rss > rhs.rss : lhs.cpu > rhs.cpu
        }

        let byCPU = topCPU.map { item -> ProcessInfoItem in
            let meta = resolveMetadata(for: item.pid)
            return ProcessInfoItem(pid: item.pid, name: meta.name, executablePath: meta.path, cpuPercent: item.cpu, memoryBytes: item.rss)
        }
        let byMem = topMem.map { item -> ProcessInfoItem in
            let meta = resolveMetadata(for: item.pid)
            return ProcessInfoItem(pid: item.pid, name: meta.name, executablePath: meta.path, cpuPercent: item.cpu, memoryBytes: item.rss)
        }

        return ProcessSnapshot(topByCPU: byCPU, topByMemory: byMem)
    }

    /// Async wrapper retained for unit tests & compatibility.
    public func sample(limit: Int = 12) async -> ProcessSnapshot {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let result = self.sampleSync(limit: limit, allowBootstrapSleep: true)
                continuation.resume(returning: result)
            }
        }
    }

    private func selectTop<T>(_ items: [T], limit: Int, by areInIncreasingOrder: (T, T) -> Bool) -> [T] {
        guard limit > 0, !items.isEmpty else { return [] }
        var top: [T] = []
        top.reserveCapacity(limit + 1)
        for item in items {
            if top.count < limit {
                top.append(item)
                var i = top.count - 1
                while i > 0 && areInIncreasingOrder(top[i], top[i - 1]) {
                    top.swapAt(i, i - 1)
                    i -= 1
                }
            } else if areInIncreasingOrder(item, top[limit - 1]) {
                top[limit - 1] = item
                var i = limit - 1
                while i > 0 && areInIncreasingOrder(top[i], top[i - 1]) {
                    top.swapAt(i, i - 1)
                    i -= 1
                }
            }
        }
        return top
    }

    /// libproc takes the capacity in bytes, but returns a count of PIDs.
    static func listPIDs(into buffer: inout [pid_t]) -> Int {
        guard !buffer.isEmpty else { return 0 }
        let listed = buffer.withUnsafeMutableBytes { bytes in
            proc_listallpids(bytes.baseAddress, Int32(clamping: bytes.count))
        }
        return min(buffer.count, max(0, Int(listed)))
    }

    private func collectNativeRaw() -> [RawProc] {
        state.withLock { st in
            let estimated = proc_listallpids(nil, 0)
            guard estimated > 0 else { return [] }

            let needed = Int(estimated) + 64
            if st.pidBuffer.count < needed {
                st.pidBuffer = [pid_t](repeating: 0, count: needed)
            }

            let count = Self.listPIDs(into: &st.pidBuffer)
            guard count > 0 else { return [] }

            var result: [RawProc] = []
            result.reserveCapacity(count)

            var info = proc_taskinfo()
            let infoSize = Int32(MemoryLayout<proc_taskinfo>.stride)
            for i in 0 ..< count {
                let pid = st.pidBuffer[i]
                if pid <= 0 { continue }
                if proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, infoSize) == infoSize {
                    result.append(RawProc(
                        pid: pid,
                        ticks: info.pti_total_user &+ info.pti_total_system,
                        rss: info.pti_resident_size
                    ))
                }
            }
            return result
        }
    }

    private func resolveMetadata(for pid: Int32) -> (name: String, path: String) {
        state.withLock { st in
            if let cached = st.metaCache[pid] {
                return cached
            }
            if st.metaCache.count > 256 {
                st.metaCache.removeAll(keepingCapacity: true)
            }

            let pathLen = proc_pidpath(pid, &st.pathBuffer, UInt32(st.pathBuffer.count))
            let path = pathLen > 0 ? Self.decodeCString(st.pathBuffer) : ""

            let nameLen = proc_name(pid, &st.nameBuffer, UInt32(st.nameBuffer.count))
            var name = nameLen > 0 ? Self.decodeCString(st.nameBuffer) : ""
            if name.isEmpty, let slash = path.lastIndex(of: "/") {
                let after = path.index(after: slash)
                if after < path.endIndex {
                    name = String(path[after...])
                }
            }
            if name.isEmpty { name = "PID \(pid)" }
            let resolved = (name, path)
            st.metaCache[pid] = resolved
            return resolved
        }
    }

    private static func decodeCString(_ buf: [UInt8]) -> String {
        if let nul = buf.firstIndex(of: 0) {
            return String(decoding: buf[..<nul], as: UTF8.self)
        }
        return String(decoding: buf, as: UTF8.self)
    }

    /// Pure parser for `ps -Aceo pid=,pcpu=,rss=,comm=` output (retained for diagnostics & unit tests).
    public static func parsePSOutput(_ output: String) -> [ProcessInfoItem] {
        var result: [ProcessInfoItem] = []

        for rawLine in output.split(whereSeparator: \.isNewline) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }

            var tokens: [Substring] = []
            var index = trimmed.startIndex

            while tokens.count < 3 && index < trimmed.endIndex {
                while index < trimmed.endIndex && trimmed[index].isWhitespace {
                    index = trimmed.index(after: index)
                }
                let start = index
                while index < trimmed.endIndex && !trimmed[index].isWhitespace {
                    index = trimmed.index(after: index)
                }
                if start < index {
                    tokens.append(trimmed[start ..< index])
                }
            }

            guard tokens.count == 3,
                  let pid = Int32(tokens[0]),
                  let cpu = Double(tokens[1]),
                  let rssKB = UInt64(tokens[2])
            else {
                continue
            }

            while index < trimmed.endIndex && trimmed[index].isWhitespace {
                index = trimmed.index(after: index)
            }
            let rawPath = trimmed[index...].trimmingCharacters(in: .whitespaces)
            guard !rawPath.isEmpty else { continue }

            let displayName: String
            if let slashIdx = rawPath.lastIndex(of: "/") {
                let after = rawPath.index(after: slashIdx)
                displayName = after < rawPath.endIndex ? String(rawPath[after...]) : rawPath
            } else {
                displayName = rawPath
            }
            let memoryBytes = rssKB.multipliedReportingOverflow(by: 1024).partialValue

            result.append(
                ProcessInfoItem(
                    pid: pid,
                    name: displayName.isEmpty ? rawPath : displayName,
                    executablePath: rawPath,
                    cpuPercent: max(0, cpu),
                    memoryBytes: memoryBytes
                )
            )
        }

        return result
    }
}

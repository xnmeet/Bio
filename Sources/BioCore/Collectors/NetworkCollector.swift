import Darwin
import Foundation
import os

public final class NetworkCollector: Sendable {
    private struct State: Sendable {
        var lastTimestamp: ContinuousClock.Instant?
        var lastRxBytes: UInt64 = 0
        var lastTxBytes: UInt64 = 0
        var baselineRxBytes: UInt64?
        var baselineTxBytes: UInt64?
    }

    private let state = OSAllocatedUnfairLock<State>(initialState: State())

    public init() {}

    public func sample() -> NetworkMetrics {
        var ifaddrPointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPointer) == 0, let firstAddr = ifaddrPointer else {
            return .empty
        }
        defer { freeifaddrs(ifaddrPointer) }

        var physicalRx: UInt64 = 0
        var physicalTx: UInt64 = 0
        var fallbackRx: UInt64 = 0
        var fallbackTx: UInt64 = 0
        var foundPhysical = false

        var ipv4ByInterface: [String: String] = [:]
        var activePhysicalInterfaces: [(name: String, totalBytes: UInt64)] = []

        var cursor: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let addr = cursor {
            defer { cursor = addr.pointee.ifa_next }

            let flags = Int32(addr.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isRunning = (flags & IFF_RUNNING) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0
            guard isUp, isRunning, !isLoopback, let sa = addr.pointee.ifa_addr else {
                continue
            }

            let name = String(cString: addr.pointee.ifa_name)
            let family = Int32(sa.pointee.sa_family)

            if family == AF_LINK, let dataPtr = addr.pointee.ifa_data {
                let ifData = dataPtr.assumingMemoryBound(to: if_data.self).pointee
                let rx = UInt64(ifData.ifi_ibytes)
                let tx = UInt64(ifData.ifi_obytes)

                if name.hasPrefix("en") || name.hasPrefix("pdp_ip") {
                    foundPhysical = true
                    physicalRx &+= rx
                    physicalTx &+= tx
                    activePhysicalInterfaces.append((name: name, totalBytes: rx &+ tx))
                } else if !name.hasPrefix("utun") && !name.hasPrefix("awdl") && !name.hasPrefix("llw") {
                    fallbackRx &+= rx
                    fallbackTx &+= tx
                }
            } else if family == AF_INET {
                var hostBuffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                let res = getnameinfo(
                    sa,
                    socklen_t(sa.pointee.sa_len),
                    &hostBuffer,
                    socklen_t(hostBuffer.count),
                    nil,
                    0,
                    NI_NUMERICHOST
                )
                if res == 0 {
                    let bytes = hostBuffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
                    let ip = String(decoding: bytes, as: UTF8.self)
                    if !ip.isEmpty && !ip.hasPrefix("169.254.") {
                        ipv4ByInterface[name] = ip
                    }
                }
            }
        }

        let currentRx = foundPhysical ? physicalRx : fallbackRx
        let currentTx = foundPhysical ? physicalTx : fallbackTx

        // Prefer the active physical interface that also has an IPv4 address.
        let primaryIface: String
        let primaryIP: String
        if let match = activePhysicalInterfaces
            .sorted(by: { $0.totalBytes > $1.totalBytes })
            .first(where: { ipv4ByInterface[$0.name] != nil })
        {
            primaryIface = match.name
            primaryIP = ipv4ByInterface[match.name] ?? "—"
        } else if let anyIP = ipv4ByInterface.sorted(by: { $0.key < $1.key }).first {
            primaryIface = anyIP.key
            primaryIP = anyIP.value
        } else if let top = activePhysicalInterfaces.max(by: { $0.totalBytes < $1.totalBytes }) {
            primaryIface = top.name
            primaryIP = "No IPv4"
        } else {
            primaryIface = "—"
            primaryIP = "Offline"
        }

        let now = ContinuousClock.now
        let computed = state.withLock { st -> (down: Double, up: Double, sessRx: UInt64, sessTx: UInt64) in
            if st.baselineRxBytes == nil {
                st.baselineRxBytes = currentRx
                st.baselineTxBytes = currentTx
            }

            let sessionRx = currentRx >= (st.baselineRxBytes ?? currentRx)
                ? (currentRx - (st.baselineRxBytes ?? currentRx))
                : 0
            let sessionTx = currentTx >= (st.baselineTxBytes ?? currentTx)
                ? (currentTx - (st.baselineTxBytes ?? currentTx))
                : 0

            guard let lastTime = st.lastTimestamp else {
                st.lastTimestamp = now
                st.lastRxBytes = currentRx
                st.lastTxBytes = currentTx
                return (0, 0, sessionRx, sessionTx)
            }

            let duration = lastTime.duration(to: now)
            let elapsed = Double(duration.components.seconds)
                + Double(duration.components.attoseconds) / 1e18

            let rates = Self.computeThroughput(
                previousRx: st.lastRxBytes,
                previousTx: st.lastTxBytes,
                currentRx: currentRx,
                currentTx: currentTx,
                elapsedSeconds: elapsed
            )

            st.lastTimestamp = now
            st.lastRxBytes = currentRx
            st.lastTxBytes = currentTx
            return (rates.download, rates.upload, sessionRx, sessionTx)
        }

        return NetworkMetrics(
            downloadBytesPerSec: computed.down,
            uploadBytesPerSec: computed.up,
            totalReceivedBytes: currentRx,
            totalSentBytes: currentTx,
            sessionReceivedBytes: computed.sessRx,
            sessionSentBytes: computed.sessTx,
            primaryInterface: primaryIface,
            ipAddress: primaryIP,
            isConnected: primaryIP != "Offline" && primaryIface != "—"
        )
    }

    public static func computeThroughput(
        previousRx: UInt64,
        previousTx: UInt64,
        currentRx: UInt64,
        currentTx: UInt64,
        elapsedSeconds: Double
    ) -> (download: Double, upload: Double) {
        guard elapsedSeconds > 0.05 else {
            return (0, 0)
        }
        let deltaRx = currentRx >= previousRx ? Double(currentRx - previousRx) : 0
        let deltaTx = currentTx >= previousTx ? Double(currentTx - previousTx) : 0
        return (deltaRx / elapsedSeconds, deltaTx / elapsedSeconds)
    }
}

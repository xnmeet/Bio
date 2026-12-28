import Foundation

/// Pure telemetry formatting helpers aligned with macOS Activity Monitor & Finder conventions.
public enum TelemetryFormatter {
    /// Formats RAM / VRAM sizes using binary (1024) units labeled GB / MB / KB to match macOS Activity Monitor.
    public static func formatMemoryBytes(_ bytes: UInt64, decimals: Int = 1) -> String {
        let kb = 1024.0
        let mb = kb * 1024.0
        let gb = mb * 1024.0
        let tb = gb * 1024.0
        let value = Double(bytes)

        if value >= tb {
            return String(format: "%.\(decimals)f TB", value / tb)
        } else if value >= gb {
            return String(format: "%.\(decimals)f GB", value / gb)
        } else if value >= mb {
            return String(format: "%.0f MB", value / mb)
        } else if value >= kb {
            return String(format: "%.0f KB", value / kb)
        } else {
            return "\(bytes) B"
        }
    }

    /// Formats disk volume sizes using decimal (1000) units to match macOS Finder & Disk Utility.
    public static func formatStorageBytes(_ bytes: UInt64, decimals: Int = 1) -> String {
        let kb = 1000.0
        let mb = kb * 1000.0
        let gb = mb * 1000.0
        let tb = gb * 1000.0
        let value = Double(bytes)

        if value >= tb {
            return String(format: "%.\(decimals)f TB", value / tb)
        } else if value >= gb {
            return String(format: "%.\(decimals)f GB", value / gb)
        } else if value >= mb {
            return String(format: "%.0f MB", value / mb)
        } else if value >= kb {
            return String(format: "%.0f KB", value / kb)
        } else {
            return "\(bytes) B"
        }
    }

    /// Avoid showing a 999.995 GB APFS container as “1000 GB”.
    public static func formatDriveCapacity(_ bytes: UInt64) -> String {
        guard bytes >= 999_500_000_000 else { return formatStorageBytes(bytes, decimals: 0) }
        let tera = Double(bytes) / 1e12
        return tera.formatted(.number.locale(Locale(identifier: "en_US")).precision(.fractionLength(0...2))) + " TB"
    }

    /// Formats throughput speed (network or disk I/O), e.g., "12.4 MB/s" or "420 KB/s".
    public static func formatSpeed(_ bytesPerSecond: Double) -> String {
        let clamped = max(0, bytesPerSecond)
        let kb = 1024.0
        let mb = kb * 1024.0
        let gb = mb * 1024.0

        if clamped >= gb {
            return String(format: "%.2f GB/s", clamped / gb)
        } else if clamped >= mb {
            return String(format: "%.1f MB/s", clamped / mb)
        } else if clamped >= kb {
            return String(format: "%.0f KB/s", clamped / kb)
        } else {
            return String(format: "%.0f B/s", clamped)
        }
    }

    /// Compact speed representation for tight status bar layouts, e.g. "12.4M", "420K", "0B".
    public static func formatCompactSpeed(_ bytesPerSecond: Double) -> String {
        let clamped = max(0, bytesPerSecond)
        let kb = 1024.0
        let mb = kb * 1024.0
        let gb = mb * 1024.0

        if clamped >= gb {
            return String(format: "%.1fG", clamped / gb)
        } else if clamped >= mb {
            return clamped >= 100 * mb
                ? String(format: "%.0fM", clamped / mb)
                : String(format: "%.1fM", clamped / mb)
        } else if clamped >= kb {
            return String(format: "%.0fK", clamped / kb)
        } else {
            return String(format: "%.0fB", clamped)
        }
    }

    /// Formats a percentage clamped to [0, 100].
    public static func formatPercent(_ value: Double, decimals: Int = 0) -> String {
        let clamped = min(100, max(0, value))
        return String(format: "%.\(decimals)f%%", clamped)
    }

    /// Formats system uptime, e.g., "4d 12h 35m" or "2h 18m".
    public static func formatUptime(_ seconds: TimeInterval) -> String {
        let totalMinutes = max(0, Int(seconds) / 60)
        let days = totalMinutes / (24 * 60)
        let hours = (totalMinutes % (24 * 60)) / 60
        let minutes = totalMinutes % 60

        if days > 0 {
            return "\(days)d \(hours)h \(minutes)m"
        } else if hours > 0 {
            return "\(hours)h \(minutes)m"
        } else {
            return "\(minutes)m"
        }
    }
}

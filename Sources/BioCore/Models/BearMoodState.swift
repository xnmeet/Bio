import Foundation

/// Active panel inspection section shared between the engine, status bar hit zones, and UI.
public enum InspectSection: String, CaseIterable, Identifiable, Sendable {
    case overview
    case device
    case processes
    case details

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .overview: return "Hardware"
        case .device: return "Device"
        case .processes: return "Processes"
        case .details: return "60s History"
        }
    }
}

/// Live system-driven mood state for the 3D Polar Bear mascot ("Kuma").
public enum BearMoodState: String, Sendable, Equatable, CaseIterable {
    case chill       // Low load: peaceful, happy closed eyes, headphones
    case working     // Moderate load: awake, focused, mini laptop
    case busy        // High load: energetic sprint with headband
    case overheated  // Very high load / thermal warning: blush + ice cube

    public static func evaluate(from snapshot: SystemSnapshot, alertThreshold: Double) -> BearMoodState {
        let cpu = snapshot.cpu.totalUsage
        let mem = snapshot.memory.usagePercent
        let thermal = snapshot.power.thermalLevel

        if cpu >= alertThreshold || thermal == .serious || thermal == .critical || snapshot.memory.pressure == .critical {
            return .overheated
        }
        if cpu >= 58 || mem >= 84 || snapshot.gpu.deviceUtilization >= 72 {
            return .busy
        }
        if cpu >= 24 || snapshot.gpu.deviceUtilization >= 35 {
            return .working
        }
        return .chill
    }

    public var badgeText: String {
        switch self {
        case .chill: return "Idle"
        case .working: return "Working"
        case .busy: return "Busy"
        case .overheated: return "Hot"
        }
    }

    public var hardwareCode: String {
        switch self {
        case .chill: return "IDLE"
        case .working: return "ACTIVE"
        case .busy: return "BOOST"
        case .overheated: return "THERMAL"
        }
    }

    /// Ultra-compact data-first status tag for the bottom Kuma capsule.
    public func compactTelemetryTag(snapshot: SystemSnapshot, topProcess: ProcessInfoItem?, index: Int) -> String {
        let freeG = TelemetryFormatter.formatMemoryBytes(snapshot.memory.freeBytes, decimals: 1)
            .replacingOccurrences(of: " GB", with: "G")
        let up = TelemetryFormatter.formatUptime(snapshot.power.uptimeSeconds)
        let gpu = TelemetryFormatter.formatPercent(snapshot.gpu.deviceUtilization)

        let variants: [String]
        switch self {
        case .chill:
            variants = [
                "Bio · \(freeG) free · \(up)",
                "GPU \(gpu) · ↓\(TelemetryFormatter.formatCompactSpeed(snapshot.network.downloadBytesPerSec))",
                "Idle · \(String(format: "%.0f%%", snapshot.cpu.totalUsage)) CPU"
            ]
        case .working:
            let top = topProcess.map { "\($0.name) \(String(format: "%.0f%%", $0.cpuPercent))" }
                ?? "GPU \(gpu) · \(freeG) free"
            variants = [
                "Bio · \(String(format: "%.0f%%", snapshot.cpu.totalUsage)) · \(freeG) free",
                top,
                "GPU \(gpu) · \(up)"
            ]
        case .busy:
            let top = topProcess.map { "⚡ \($0.name) \(String(format: "%.0f%%", $0.cpuPercent))" }
                ?? "⚡ \(String(format: "%.0f%%", snapshot.cpu.totalUsage)) · GPU \(gpu)"
            variants = [
                top,
                "RAM \(TelemetryFormatter.formatPercent(snapshot.memory.usagePercent)) · \(freeG) free",
                "Load \(String(format: "%.1f", snapshot.cpu.loadAverage.oneMinute)) · \(up)"
            ]
        case .overheated:
            let top = topProcess.map { "❄ \($0.name) \(String(format: "%.0f%%", $0.cpuPercent))" }
                ?? "❄ CPU \(String(format: "%.0f%%", snapshot.cpu.totalUsage))"
            variants = [
                top,
                "RAM \(TelemetryFormatter.formatPercent(snapshot.memory.usagePercent)) · GPU \(gpu)",
                "Load \(String(format: "%.1f", snapshot.cpu.loadAverage.oneMinute))"
            ]
        }
        return variants[abs(index) % variants.count]
    }
}

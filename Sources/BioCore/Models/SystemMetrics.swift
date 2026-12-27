import Foundation

public struct LoadAverage: Sendable, Equatable {
    public let oneMinute: Double
    public let fiveMinutes: Double
    public let fifteenMinutes: Double

    public init(oneMinute: Double, fiveMinutes: Double, fifteenMinutes: Double) {
        self.oneMinute = oneMinute
        self.fiveMinutes = fiveMinutes
        self.fifteenMinutes = fifteenMinutes
    }

    public static let zero = LoadAverage(oneMinute: 0, fiveMinutes: 0, fifteenMinutes: 0)
}

public struct CoreClusterInfo: Sendable, Equatable, Identifiable {
    public let id: Int
    public let name: String
    public let shortLabel: String
    public let coreCount: Int
    public let startIndex: Int

    public init(id: Int, name: String, shortLabel: String, coreCount: Int, startIndex: Int) {
        self.id = id
        self.name = name
        self.shortLabel = shortLabel
        self.coreCount = coreCount
        self.startIndex = startIndex
    }

    public var range: Range<Int> {
        startIndex ..< (startIndex + coreCount)
    }
}

public struct CPUMetrics: Sendable, Equatable {
    public let totalUsage: Double
    public let userUsage: Double
    public let systemUsage: Double
    public let idleUsage: Double
    public let perCoreUsage: [Double]
    public let clusters: [CoreClusterInfo]
    public let loadAverage: LoadAverage
    public let modelName: String
    public let physicalCores: Int
    public let logicalCores: Int

    public init(
        totalUsage: Double,
        userUsage: Double,
        systemUsage: Double,
        idleUsage: Double,
        perCoreUsage: [Double],
        clusters: [CoreClusterInfo],
        loadAverage: LoadAverage,
        modelName: String,
        physicalCores: Int,
        logicalCores: Int
    ) {
        self.totalUsage = totalUsage
        self.userUsage = userUsage
        self.systemUsage = systemUsage
        self.idleUsage = idleUsage
        self.perCoreUsage = perCoreUsage
        self.clusters = clusters
        self.loadAverage = loadAverage
        self.modelName = modelName
        self.physicalCores = physicalCores
        self.logicalCores = logicalCores
    }

    public var topologySummary: String {
        if clusters.count > 1 {
            return clusters.map { "\($0.coreCount)\($0.shortLabel)" }.joined(separator: " · ")
        }
        return "\(logicalCores) CORES"
    }

    public static let empty = CPUMetrics(
        totalUsage: 0,
        userUsage: 0,
        systemUsage: 0,
        idleUsage: 100,
        perCoreUsage: [],
        clusters: [],
        loadAverage: .zero,
        modelName: "Apple Silicon",
        physicalCores: 0,
        logicalCores: 0
    )
}

public enum MemoryPressureLevel: String, Sendable, Equatable, CaseIterable {
    case nominal = "NOMINAL"
    case warning = "ELEVATED"
    case critical = "CRITICAL"

    public static func fromKernelLevel(_ level: Int32) -> MemoryPressureLevel {
        switch level {
        case 4...:
            return .critical
        case 2...3:
            return .warning
        default:
            return .nominal
        }
    }
}

public struct MemoryMetrics: Sendable, Equatable {
    public let totalBytes: UInt64
    public let usedBytes: UInt64
    public let appBytes: UInt64
    public let wiredBytes: UInt64
    public let compressedBytes: UInt64
    public let cachedBytes: UInt64
    public let freeBytes: UInt64
    public let swapTotalBytes: UInt64
    public let swapUsedBytes: UInt64
    public let pressure: MemoryPressureLevel

    public init(
        totalBytes: UInt64,
        usedBytes: UInt64,
        appBytes: UInt64,
        wiredBytes: UInt64,
        compressedBytes: UInt64,
        cachedBytes: UInt64,
        freeBytes: UInt64,
        swapTotalBytes: UInt64,
        swapUsedBytes: UInt64,
        pressure: MemoryPressureLevel
    ) {
        self.totalBytes = totalBytes
        self.usedBytes = usedBytes
        self.appBytes = appBytes
        self.wiredBytes = wiredBytes
        self.compressedBytes = compressedBytes
        self.cachedBytes = cachedBytes
        self.freeBytes = freeBytes
        self.swapTotalBytes = swapTotalBytes
        self.swapUsedBytes = swapUsedBytes
        self.pressure = pressure
    }

    public var usagePercent: Double {
        guard totalBytes > 0 else { return 0 }
        return min(100, max(0, (Double(usedBytes) / Double(totalBytes)) * 100.0))
    }

    public var swapUsagePercent: Double {
        guard swapTotalBytes > 0 else { return 0 }
        return min(100, max(0, (Double(swapUsedBytes) / Double(swapTotalBytes)) * 100.0))
    }

    public static let empty = MemoryMetrics(
        totalBytes: 0,
        usedBytes: 0,
        appBytes: 0,
        wiredBytes: 0,
        compressedBytes: 0,
        cachedBytes: 0,
        freeBytes: 0,
        swapTotalBytes: 0,
        swapUsedBytes: 0,
        pressure: .nominal
    )
}

public struct GPUMetrics: Sendable, Equatable {
    public let isAvailable: Bool
    public let modelName: String
    public let deviceUtilization: Double
    public let rendererUtilization: Double
    public let tilerUtilization: Double
    public let inUseMemoryBytes: UInt64
    public let allocatedMemoryBytes: UInt64

    public init(
        isAvailable: Bool,
        modelName: String,
        deviceUtilization: Double,
        rendererUtilization: Double,
        tilerUtilization: Double,
        inUseMemoryBytes: UInt64,
        allocatedMemoryBytes: UInt64
    ) {
        self.isAvailable = isAvailable
        self.modelName = modelName
        self.deviceUtilization = deviceUtilization
        self.rendererUtilization = rendererUtilization
        self.tilerUtilization = tilerUtilization
        self.inUseMemoryBytes = inUseMemoryBytes
        self.allocatedMemoryBytes = allocatedMemoryBytes
    }

    public static let unavailable = GPUMetrics(
        isAvailable: false,
        modelName: "Integrated GPU",
        deviceUtilization: 0,
        rendererUtilization: 0,
        tilerUtilization: 0,
        inUseMemoryBytes: 0,
        allocatedMemoryBytes: 0
    )
}

public struct NetworkMetrics: Sendable, Equatable {
    public let downloadBytesPerSec: Double
    public let uploadBytesPerSec: Double
    public let totalReceivedBytes: UInt64
    public let totalSentBytes: UInt64
    public let sessionReceivedBytes: UInt64
    public let sessionSentBytes: UInt64
    public let primaryInterface: String
    public let ipAddress: String
    public let isConnected: Bool

    public init(
        downloadBytesPerSec: Double,
        uploadBytesPerSec: Double,
        totalReceivedBytes: UInt64,
        totalSentBytes: UInt64,
        sessionReceivedBytes: UInt64,
        sessionSentBytes: UInt64,
        primaryInterface: String,
        ipAddress: String,
        isConnected: Bool
    ) {
        self.downloadBytesPerSec = downloadBytesPerSec
        self.uploadBytesPerSec = uploadBytesPerSec
        self.totalReceivedBytes = totalReceivedBytes
        self.totalSentBytes = totalSentBytes
        self.sessionReceivedBytes = sessionReceivedBytes
        self.sessionSentBytes = sessionSentBytes
        self.primaryInterface = primaryInterface
        self.ipAddress = ipAddress
        self.isConnected = isConnected
    }

    public static let empty = NetworkMetrics(
        downloadBytesPerSec: 0,
        uploadBytesPerSec: 0,
        totalReceivedBytes: 0,
        totalSentBytes: 0,
        sessionReceivedBytes: 0,
        sessionSentBytes: 0,
        primaryInterface: "—",
        ipAddress: "Offline",
        isConnected: false
    )
}

public struct DiskMetrics: Sendable, Equatable {
    public let volumeName: String
    public let totalBytes: UInt64
    public let usedBytes: UInt64
    public let availableBytes: UInt64
    public let readBytesPerSec: Double
    public let writeBytesPerSec: Double

    public init(
        volumeName: String,
        totalBytes: UInt64,
        usedBytes: UInt64,
        availableBytes: UInt64,
        readBytesPerSec: Double,
        writeBytesPerSec: Double
    ) {
        self.volumeName = volumeName
        self.totalBytes = totalBytes
        self.usedBytes = usedBytes
        self.availableBytes = availableBytes
        self.readBytesPerSec = readBytesPerSec
        self.writeBytesPerSec = writeBytesPerSec
    }

    public var usagePercent: Double {
        guard totalBytes > 0 else { return 0 }
        return min(100, max(0, (Double(usedBytes) / Double(totalBytes)) * 100.0))
    }

    public static let empty = DiskMetrics(
        volumeName: "Macintosh HD",
        totalBytes: 0,
        usedBytes: 0,
        availableBytes: 0,
        readBytesPerSec: 0,
        writeBytesPerSec: 0
    )
}

public enum ThermalLevel: String, Sendable, Equatable, CaseIterable {
    case nominal = "NOMINAL"
    case fair = "WARM"
    case serious = "ELEVATED"
    case critical = "CRITICAL"

    public init(thermalState: ProcessInfo.ThermalState) {
        switch thermalState {
        case .nominal: self = .nominal
        case .fair: self = .fair
        case .serious: self = .serious
        case .critical: self = .critical
        @unknown default: self = .nominal
        }
    }
}

public struct BatteryMetrics: Sendable, Equatable {
    public let chargePercent: Double
    public let isCharging: Bool
    public let isPluggedIn: Bool
    public let timeRemainingMinutes: Int?
    public let cycleCount: Int?
    public let healthPercent: Double?
    public let temperatureC: Double?

    public init(
        chargePercent: Double,
        isCharging: Bool,
        isPluggedIn: Bool,
        timeRemainingMinutes: Int? = nil,
        cycleCount: Int? = nil,
        healthPercent: Double? = nil,
        temperatureC: Double? = nil
    ) {
        self.chargePercent = chargePercent
        self.isCharging = isCharging
        self.isPluggedIn = isPluggedIn
        self.timeRemainingMinutes = timeRemainingMinutes
        self.cycleCount = cycleCount
        self.healthPercent = healthPercent
        self.temperatureC = temperatureC
    }
}

public struct PowerAndThermalMetrics: Sendable, Equatable {
    public let thermalLevel: ThermalLevel
    public let uptimeSeconds: TimeInterval
    public let battery: BatteryMetrics?

    public init(
        thermalLevel: ThermalLevel,
        uptimeSeconds: TimeInterval,
        battery: BatteryMetrics?
    ) {
        self.thermalLevel = thermalLevel
        self.uptimeSeconds = uptimeSeconds
        self.battery = battery
    }

    public static let empty = PowerAndThermalMetrics(
        thermalLevel: .nominal,
        uptimeSeconds: 0,
        battery: nil
    )
}

public struct ProcessInfoItem: Sendable, Equatable, Identifiable {
    public var id: Int32 { pid }
    public let pid: Int32
    public let name: String
    public let executablePath: String
    public let cpuPercent: Double
    public let memoryBytes: UInt64

    public init(
        pid: Int32,
        name: String,
        executablePath: String,
        cpuPercent: Double,
        memoryBytes: UInt64
    ) {
        self.pid = pid
        self.name = name
        self.executablePath = executablePath
        self.cpuPercent = cpuPercent
        self.memoryBytes = memoryBytes
    }
}

public struct SystemSnapshot: Sendable, Equatable {
    public let timestamp: Date
    public let cpu: CPUMetrics
    public let memory: MemoryMetrics
    public let gpu: GPUMetrics
    public let network: NetworkMetrics
    public let disk: DiskMetrics
    public let power: PowerAndThermalMetrics

    public init(
        timestamp: Date,
        cpu: CPUMetrics,
        memory: MemoryMetrics,
        gpu: GPUMetrics,
        network: NetworkMetrics,
        disk: DiskMetrics,
        power: PowerAndThermalMetrics
    ) {
        self.timestamp = timestamp
        self.cpu = cpu
        self.memory = memory
        self.gpu = gpu
        self.network = network
        self.disk = disk
        self.power = power
    }

    public static let empty = SystemSnapshot(
        timestamp: Date(),
        cpu: .empty,
        memory: .empty,
        gpu: .unavailable,
        network: .empty,
        disk: .empty,
        power: .empty
    )
}

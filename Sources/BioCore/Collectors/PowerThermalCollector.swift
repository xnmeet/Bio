import Foundation
import IOKit
import IOKit.ps

public final class PowerThermalCollector: Sendable {
    private let bootDate: Date?

    public init() {
        self.bootDate = SysctlHelper.bootTime()
    }

    public func sample() -> PowerAndThermalMetrics {
        let thermal = ThermalLevel(thermalState: ProcessInfo.processInfo.thermalState)
        let uptime: TimeInterval
        if let bootDate {
            uptime = max(0, Date().timeIntervalSince(bootDate))
        } else {
            uptime = ProcessInfo.processInfo.systemUptime
        }
        let battery = readBatteryMetrics()

        return PowerAndThermalMetrics(
            thermalLevel: thermal,
            uptimeSeconds: uptime,
            battery: battery
        )
    }

    private func readBatteryMetrics() -> BatteryMetrics? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef],
              !sources.isEmpty
        else {
            return nil
        }

        for source in sources {
            guard let desc = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            let type = desc[kIOPSTypeKey as String] as? String
            guard type == (kIOPSInternalBatteryType as String) else {
                continue
            }

            let currentCap = (desc[kIOPSCurrentCapacityKey as String] as? NSNumber)?.doubleValue ?? 0
            let maxCap = (desc[kIOPSMaxCapacityKey as String] as? NSNumber)?.doubleValue ?? 100
            let pct = maxCap > 0 ? min(100, max(0, (currentCap / maxCap) * 100.0)) : 0
            let isCharging = (desc[kIOPSIsChargingKey as String] as? Bool) ?? false
            let powerState = desc[kIOPSPowerSourceStateKey as String] as? String
            let isPluggedIn = (powerState == (kIOPSACPowerValue as String))

            let timeKey = isCharging ? (kIOPSTimeToFullChargeKey as String) : (kIOPSTimeToEmptyKey as String)
            let rawTime = (desc[timeKey] as? NSNumber)?.intValue
            let timeRemaining = (rawTime != nil && rawTime! > 0) ? rawTime : nil

            let smartInfo = readSmartBatteryDetails()

            return BatteryMetrics(
                chargePercent: pct,
                isCharging: isCharging,
                isPluggedIn: isPluggedIn,
                timeRemainingMinutes: timeRemaining,
                cycleCount: smartInfo.cycleCount,
                healthPercent: smartInfo.healthPercent,
                temperatureC: smartInfo.temperatureC
            )
        }

        return nil
    }

    private func readSmartBatteryDetails() -> (cycleCount: Int?, healthPercent: Double?, temperatureC: Double?) {
        guard let matching = IOServiceMatching("AppleSmartBattery") else {
            return (nil, nil, nil)
        }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else {
            return (nil, nil, nil)
        }
        defer { IOObjectRelease(service) }

        var propertiesRef: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &propertiesRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dict = propertiesRef?.takeRetainedValue() as? [String: Any]
        else {
            return (nil, nil, nil)
        }

        let cycles = (dict["CycleCount"] as? NSNumber)?.intValue
        var health: Double?
        if let rawMax = (dict["AppleRawMaxCapacity"] as? NSNumber)?.doubleValue ?? (dict["MaxCapacity"] as? NSNumber)?.doubleValue,
           let design = (dict["DesignCapacity"] as? NSNumber)?.doubleValue,
           design > 0
        {
            health = min(100, max(0, (rawMax / design) * 100.0))
        }

        var tempC: Double?
        if let rawTemp = (dict["Temperature"] as? NSNumber)?.doubleValue, rawTemp > 0 {
            // AppleSmartBattery reports temperature in decikelvin or centi-Celsius depending on hardware.
            if rawTemp > 2000 && rawTemp < 4500 {
                // Usually centi-Celsius (e.g., 3120 -> 31.2 C) or decikelvin (~3040 -> 30.8 C).
                let asCentiC = rawTemp / 100.0
                tempC = asCentiC < 90 ? asCentiC : (rawTemp / 10.0 - 273.15)
            }
        }

        return (cycles, health, tempC)
    }
}

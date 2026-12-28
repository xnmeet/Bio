import CoreAudio
import Foundation

/// Read Core Audio metadata only. No recording, capture sessions or output changes.
public struct AudioRoute: Equatable, Sendable {
    public let name: String
    public let isInput: Bool
    public let isDefault: Bool
    public let transport: String
    public let sampleRate: Double

    static func readAll() -> [AudioRoute] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        let output = number(system, kAudioHardwarePropertyDefaultOutputDevice, UInt32(0))
        let input = number(system, kAudioHardwarePropertyDefaultInputDevice, UInt32(0))
        var routes = [AudioRoute]()
        for device in ids(system, kAudioHardwarePropertyDevices) {
            let type = number(device, kAudioDevicePropertyTransportType, UInt32(0))
            guard number(device, kAudioDevicePropertyDeviceIsAlive, UInt32(1)) != 0 else { continue }
            let software = type == kAudioDeviceTransportTypeVirtual || type == kAudioDeviceTransportTypeAggregate
            if software, device != input, device != output { continue }
            let rate = number(device, kAudioDevicePropertyNominalSampleRate, 0.0)
            for isInput in [false, true] {
                let isDefault = device == (isInput ? input : output)
                if software, !isDefault { continue }
                let scope = isInput ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput
                guard let stream = ids(device, kAudioDevicePropertyStreams, scope: scope).first else { continue }
                let name: String
                if type == kAudioDeviceTransportTypeBuiltIn {
                    let terminal = number(stream, kAudioStreamPropertyTerminalType, UInt32(0))
                    name = builtInName(terminal: terminal, isInput: isInput)
                } else {
                    name = deviceName(device) ?? (isInput ? "Audio Input" : "Audio Output")
                }
                routes.append(AudioRoute(name: name, isInput: isInput, isDefault: isDefault,
                                         transport: transportName(type), sampleRate: rate))
            }
        }
        return routes.sorted { $0.name < $1.name }
    }

    static func builtInName(terminal: UInt32, isInput: Bool) -> String {
        switch terminal {
        case kAudioStreamTerminalTypeHeadphones: return "Headphones"
        case kAudioStreamTerminalTypeHeadsetMicrophone: return "Headset Mic"
        case kAudioStreamTerminalTypeLine: return isInput ? "Line In" : "Line Out"
        default: return isInput ? "Built-in Mic" : "Built-in Speakers"
        }
    }

    private static func transportName(_ type: UInt32) -> String {
        switch type {
        case kAudioDeviceTransportTypeBuiltIn: "Built-in"
        case kAudioDeviceTransportTypeUSB: "USB"
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: "Bluetooth"
        case kAudioDeviceTransportTypeHDMI: "HDMI"
        case kAudioDeviceTransportTypeDisplayPort: "DisplayPort"
        case kAudioDeviceTransportTypeAirPlay: "AirPlay"
        case kAudioDeviceTransportTypeThunderbolt: "Thunderbolt"
        case kAudioDeviceTransportTypeVirtual: "Virtual"
        case kAudioDeviceTransportTypeAggregate: "Aggregate"
        default: "Audio"
        }
    }

    private static func address(_ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal)
        -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func number<T: Numeric>(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector,
                                           _ fallback: T) -> T {
        var key = address(selector)
        var value = fallback
        let status = withUnsafeMutableBytes(of: &value) { bytes in
            var size = UInt32(bytes.count)
            return AudioObjectGetPropertyData(id, &key, 0, nil, &size, bytes.baseAddress!)
        }
        return status == noErr ? value : fallback
    }

    private static func ids(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector,
                            scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [AudioObjectID] {
        var key = address(selector, scope)
        var size: UInt32 = 0
        let stride = UInt32(MemoryLayout<AudioObjectID>.stride)
        guard AudioObjectGetPropertyDataSize(id, &key, 0, nil, &size) == noErr,
              size > 0, size % stride == 0 else { return [] }
        var values = [AudioObjectID](repeating: 0, count: Int(size / stride))
        guard AudioObjectGetPropertyData(id, &key, 0, nil, &size, &values) == noErr else { return [] }
        return Array(values.prefix(Int(size / stride)))
    }

    private static func deviceName(_ id: AudioObjectID) -> String? {
        var key = address(kAudioObjectPropertyName)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout.size(ofValue: value))
        guard AudioObjectGetPropertyData(id, &key, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }
}

import AppKit
import CoreText
import BioCore

/// Authentic Nothing OS 3.0 × Liquid Glass monochrome palette with surgical signal accents.
public struct HUDPalette: Sendable {
    public let preset: HUDThemePreset
    public let signalLightHex: UInt32
    public let signalDarkHex: UInt32
    public let secondaryLightHex: UInt32
    public let secondaryDarkHex: UInt32
    public let alertHex: UInt32 = 0xD71921

    public func colors(isDark: Bool) -> HUDResolvedColors {
        let signal = NSColor(hex: isDark ? signalDarkHex : signalLightHex)
        let secondary = NSColor(hex: isDark ? secondaryDarkHex : secondaryLightHex)
        let alert = NSColor(hex: isDark ? 0xFF2E38 : 0xD71921)

        return HUDResolvedColors(
            styleSignature: "\(preset.rawValue)_\(isDark ? 1 : 0)",
            isDark: isDark,
            signal: signal,
            accent: signal,
            secondarySignal: secondary,
            alert: alert,
            primaryInk: isDark ? NSColor(hex: 0xF4F5F7, alpha: 0.96) : NSColor(hex: 0x111214, alpha: 0.95),
            secondaryInk: isDark ? NSColor(hex: 0xF4F5F7, alpha: 0.58) : NSColor(hex: 0x111214, alpha: 0.58),
            tertiaryInk: isDark ? NSColor(hex: 0xF4F5F7, alpha: 0.34) : NSColor(hex: 0x111214, alpha: 0.36),
            iconInk: isDark ? NSColor(hex: 0xF4F5F7, alpha: 0.92) : NSColor(hex: 0x111214, alpha: 0.90),
            softInk: isDark ? NSColor(hex: 0xF4F5F7) : NSColor(hex: 0x111214),
            softInkInverse: isDark ? NSColor(hex: 0x111214) : NSColor(hex: 0xF4F5F7),
            tileFill: isDark ? NSColor(white: 1.0, alpha: 0.058) : NSColor(white: 1.0, alpha: 0.72),
            tileBorder: isDark ? NSColor(white: 1.0, alpha: 0.085) : NSColor(hex: 0x111214, alpha: 0.075),
            controlFill: isDark ? NSColor(white: 1.0, alpha: 0.085) : NSColor(white: 1.0, alpha: 0.78),
            subtleFill: isDark ? NSColor(white: 1.0, alpha: 0.075) : NSColor(hex: 0x111214, alpha: 0.052),
            hoverFill: isDark ? NSColor(white: 1.0, alpha: 0.13) : NSColor(hex: 0x111214, alpha: 0.09),
            dotOff: isDark ? NSColor(white: 1.0, alpha: 0.115) : NSColor(hex: 0x111214, alpha: 0.11),
            dotMid: isDark ? NSColor(hex: 0xF4F5F7, alpha: 0.44) : NSColor(hex: 0x111214, alpha: 0.40),
            divider: isDark ? NSColor(white: 1.0, alpha: 0.10) : NSColor(hex: 0x111214, alpha: 0.09),
            whisperPillFill: isDark ? NSColor(hex: 0x1B1D22, alpha: 0.94) : NSColor(hex: 0x14161A, alpha: 0.95),
            whisperInk: NSColor(hex: 0xF4F5F7),
            controlIconInk: isDark ? NSColor(hex: 0xE6E8EE) : NSColor(hex: 0x1E2128)
        )
    }

    public static func palette(for preset: HUDThemePreset) -> HUDPalette {
        switch preset {
        case .pureGlass:
            // Signature Nothing OS 3.0: Stark Monochrome + Nothing Signal Red (#D71921 / #FF2E38)
            return HUDPalette(
                preset: .pureGlass,
                signalLightHex: 0xD71921,
                signalDarkHex: 0xFF2E38,
                secondaryLightHex: 0x525660,
                secondaryDarkHex: 0x9CA1AD
            )
        case .silverTitanium:
            // Nothing Monochrome + Glacier Cobalt Signal Point
            return HUDPalette(
                preset: .silverTitanium,
                signalLightHex: 0x3A74F2,
                signalDarkHex: 0x6E9BFF,
                secondaryLightHex: 0x5E6778,
                secondaryDarkHex: 0x99A3B8
            )
        case .obsidianSmoke:
            // Pure Architectural Monochrome (Zero Color Distraction)
            return HUDPalette(
                preset: .obsidianSmoke,
                signalLightHex: 0x111214,
                signalDarkHex: 0xF4F5F7,
                secondaryLightHex: 0x6B707A,
                secondaryDarkHex: 0x9EA4B0
            )
        }
    }
}

public struct HUDResolvedColors {
    public let styleSignature: String
    public let isDark: Bool
    public let signal: NSColor
    public let accent: NSColor
    public let secondarySignal: NSColor
    public let alert: NSColor

    public let primaryInk: NSColor
    public let secondaryInk: NSColor
    public let tertiaryInk: NSColor
    public let iconInk: NSColor
    public let softInk: NSColor
    public let softInkInverse: NSColor
    public let tileFill: NSColor
    public let tileBorder: NSColor
    public let controlFill: NSColor
    public let subtleFill: NSColor
    public let hoverFill: NSColor
    public let dotOff: NSColor
    public let dotMid: NSColor
    public let divider: NSColor
    public let whisperPillFill: NSColor
    public let whisperInk: NSColor
    public let controlIconInk: NSColor

    public func moodTint(for mood: BearMoodState) -> NSColor {
        switch mood {
        case .chill: return secondaryInk
        case .working: return primaryInk
        case .busy: return signal
        case .overheated: return alert
        }
    }
}

extension NSColor {
    public convenience init(hex: UInt32, alpha: CGFloat = 1.0) {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        self.init(srgbRed: r, green: g, blue: b, alpha: alpha)
    }
}

/// Cached SF Pro / SF Mono tabular font lookup (zero per-frame descriptor allocations).
@MainActor
enum HUDFontCache {
    private struct Key: Hashable {
        let sizeTenths: Int
        let weightRaw: Int
        let style: Int // 0 = rounded, 1 = mono, 2 = sans
        let tabular: Bool
    }

    private static var cache: [Key: NSFont] = [:]

    static func rounded(size: CGFloat, weight: NSFont.Weight = .regular, tabular: Bool = false) -> NSFont {
        fetch(size: size, weight: weight, style: 0, tabular: tabular)
    }

    static func mono(size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        fetch(size: size, weight: weight, style: 1, tabular: true)
    }

    private static func fetch(size: CGFloat, weight: NSFont.Weight, style: Int, tabular: Bool) -> NSFont {
        let key = Key(
            sizeTenths: Int((size * 10).rounded()),
            weightRaw: Int((weight.rawValue * 1000).rounded()),
            style: style,
            tabular: tabular
        )
        if let hit = cache[key] {
            return hit
        }
        let font: NSFont
        if style == 1 {
            font = NSFont.monospacedSystemFont(ofSize: size, weight: weight)
        } else {
            let base = NSFont.systemFont(ofSize: size, weight: weight)
            var desc = base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor
            if tabular {
                desc = desc.addingAttributes([
                    .featureSettings: [
                        [
                            NSFontDescriptor.FeatureKey.typeIdentifier: kNumberSpacingType,
                            NSFontDescriptor.FeatureKey.selectorIdentifier: kMonospacedNumbersSelector
                        ]
                    ]
                ])
            }
            font = NSFont(descriptor: desc, size: size) ?? base
        }
        cache[key] = font
        return font
    }
}

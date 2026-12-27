import Foundation
import ServiceManagement

public enum HUDThemePreset: String, CaseIterable, Sendable, Identifiable {
    case pureGlass
    case silverTitanium
    case obsidianSmoke

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .pureGlass: return "Signal Red"
        case .silverTitanium: return "Cobalt Blue"
        case .obsidianSmoke: return "Pure White"
        }
    }

    public var subtitle: String {
        switch self {
        case .pureGlass: return "Monochrome with red accents"
        case .silverTitanium: return "Monochrome with blue accents"
        case .obsidianSmoke: return "Grayscale only"
        }
    }
}

public enum StatusBarStyle: String, CaseIterable, Sendable, Identifiable {
    case monoWave
    case bearIcon
    case minimalText
    case compactStack

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .monoWave: return "Sparkline"
        case .bearIcon: return "Kuma"
        case .minimalText: return "Digits"
        case .compactStack: return "Two Lines"
        }
    }
}

public enum AppearanceMode: String, CaseIterable, Sendable, Identifiable {
    case system
    case light
    case dark

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}

public enum RefreshInterval: Double, CaseIterable, Sendable, Identifiable {
    case normal = 1.0
    case balanced = 2.0
    case eco = 5.0

    public var id: Double { rawValue }

    public var label: String {
        switch self {
        case .normal: return "1s"
        case .balanced: return "2s"
        case .eco: return "5s"
        }
    }
}

/// Lightweight, non-Observable UserDefaults-backed settings model (zero AttributeGraph overhead).
@MainActor
public final class AppSettings {
    private enum Keys {
        static let theme = "bio.v1.theme"
        static let appearance = "bio.v1.appearance"
        static let statusBarStyle = "bio.v1.statusBarStyle"
        static let refreshInterval = "bio.v1.refreshInterval"
        static let showCPU = "bio.v1.showCPU"
        static let showMemory = "bio.v1.showMemory"
        static let showGPU = "bio.v1.showGPU"
        static let showNetwork = "bio.v1.showNetwork"
        static let alertThreshold = "bio.v1.alertThreshold"
        static let isPinned = "bio.v1.isPinned"
        static let hasCompletedOnboarding = "bio.v1.hasCompletedOnboarding"
    }

    private let defaults: UserDefaults

    public var onSettingsChanged: (() -> Void)?
    public var onSamplingPolicyChanged: (() -> Void)?

    public var theme: HUDThemePreset {
        didSet {
            guard theme != oldValue else { return }
            defaults.set(theme.rawValue, forKey: Keys.theme)
            onSettingsChanged?()
        }
    }

    public var appearanceMode: AppearanceMode {
        didSet {
            guard appearanceMode != oldValue else { return }
            defaults.set(appearanceMode.rawValue, forKey: Keys.appearance)
            onSettingsChanged?()
        }
    }

    public var statusBarStyle: StatusBarStyle {
        didSet {
            guard statusBarStyle != oldValue else { return }
            defaults.set(statusBarStyle.rawValue, forKey: Keys.statusBarStyle)
            onSettingsChanged?()
        }
    }

    public var refreshInterval: RefreshInterval {
        didSet {
            guard refreshInterval != oldValue else { return }
            defaults.set(refreshInterval.rawValue, forKey: Keys.refreshInterval)
            onSamplingPolicyChanged?()
            onSettingsChanged?()
        }
    }

    public var showCPUInStatusBar: Bool {
        didSet {
            guard showCPUInStatusBar != oldValue else { return }
            defaults.set(showCPUInStatusBar, forKey: Keys.showCPU)
            onSettingsChanged?()
        }
    }

    public var showMemoryInStatusBar: Bool {
        didSet {
            guard showMemoryInStatusBar != oldValue else { return }
            defaults.set(showMemoryInStatusBar, forKey: Keys.showMemory)
            onSettingsChanged?()
        }
    }

    public var showGPUInStatusBar: Bool {
        didSet {
            guard showGPUInStatusBar != oldValue else { return }
            defaults.set(showGPUInStatusBar, forKey: Keys.showGPU)
            onSamplingPolicyChanged?()
            onSettingsChanged?()
        }
    }

    public var showNetworkInStatusBar: Bool {
        didSet {
            guard showNetworkInStatusBar != oldValue else { return }
            defaults.set(showNetworkInStatusBar, forKey: Keys.showNetwork)
            onSamplingPolicyChanged?()
            onSettingsChanged?()
        }
    }

    public var highLoadAlertThreshold: Double {
        didSet {
            guard highLoadAlertThreshold != oldValue else { return }
            defaults.set(highLoadAlertThreshold, forKey: Keys.alertThreshold)
            onSettingsChanged?()
        }
    }

    public var isPinnedFloatingHUD: Bool {
        didSet {
            guard isPinnedFloatingHUD != oldValue else { return }
            defaults.set(isPinnedFloatingHUD, forKey: Keys.isPinned)
        }
    }

    public var hasCompletedOnboarding: Bool {
        didSet {
            guard hasCompletedOnboarding != oldValue else { return }
            defaults.set(hasCompletedOnboarding, forKey: Keys.hasCompletedOnboarding)
        }
    }

    public var isPaused: Bool = false {
        didSet {
            guard isPaused != oldValue else { return }
            onSamplingPolicyChanged?()
            onSettingsChanged?()
        }
    }

    public var launchAtLogin: Bool {
        didSet {
            guard launchAtLogin != oldValue else { return }
            applyLaunchAtLogin(launchAtLogin)
            onSettingsChanged?()
        }
    }

    public var launchAtLoginStatusNote: String?

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        if let rawTheme = defaults.string(forKey: Keys.theme),
           let parsed = HUDThemePreset(rawValue: rawTheme)
        {
            self.theme = parsed
        } else {
            self.theme = .pureGlass
        }

        if let rawAppearance = defaults.string(forKey: Keys.appearance),
           let parsed = AppearanceMode(rawValue: rawAppearance)
        {
            self.appearanceMode = parsed
        } else {
            self.appearanceMode = .system
        }

        if let rawStyle = defaults.string(forKey: Keys.statusBarStyle),
           let parsed = StatusBarStyle(rawValue: rawStyle)
        {
            self.statusBarStyle = parsed
        } else {
            self.statusBarStyle = .bearIcon
        }

        let storedInterval = defaults.double(forKey: Keys.refreshInterval)
        if let parsed = RefreshInterval(rawValue: storedInterval) {
            self.refreshInterval = parsed
        } else {
            self.refreshInterval = .balanced
        }

        self.showCPUInStatusBar = defaults.object(forKey: Keys.showCPU) as? Bool ?? true
        self.showMemoryInStatusBar = defaults.object(forKey: Keys.showMemory) as? Bool ?? true
        self.showGPUInStatusBar = defaults.object(forKey: Keys.showGPU) as? Bool ?? false
        self.showNetworkInStatusBar = defaults.object(forKey: Keys.showNetwork) as? Bool ?? false

        let storedThreshold = defaults.double(forKey: Keys.alertThreshold)
        self.highLoadAlertThreshold = storedThreshold > 0 ? storedThreshold : 88.0
        self.isPinnedFloatingHUD = defaults.bool(forKey: Keys.isPinned)
        self.hasCompletedOnboarding = defaults.bool(forKey: Keys.hasCompletedOnboarding)
        self.launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    private func applyLaunchAtLogin(_ enabled: Bool) {
        guard Bundle.main.bundleURL.pathExtension == "app" else {
            launchAtLoginStatusNote = "Open Bio.app to enable launch at login."
            return
        }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLoginStatusNote = nil
        } catch {
            launchAtLoginStatusNote = "Check Login Items in System Settings (error \((error as NSError).code))."
        }
    }
}

/// Pure policy helper deciding whether the current app bundle should offer a one-click move to `/Applications`.
public enum InstallLocationPolicy: Sendable {
    public static func shouldOfferMoveToApplications(
        bundlePath: String,
        homeDirectory: String = NSHomeDirectory()
    ) -> Bool {
        let normalized = (bundlePath as NSString).standardizingPath
        guard normalized.hasSuffix(".app") else { return false }

        let userApps = (homeDirectory as NSString).appendingPathComponent("Applications")
        if normalized.hasPrefix("/Applications/") || normalized.hasPrefix(userApps + "/") {
            return false
        }
        return normalized.hasPrefix("/Volumes/") || normalized.contains("/AppTranslocation/")
    }
}

import AppKit
import Darwin
import BioCore

@MainActor
final class StatusBarController: NSObject {
    private let engine: TelemetryEngine
    private let settings: AppSettings
    private let renderer = StatusBarHUDRenderer()

    #if BIO_SPARKLE
    private var updater: BioUpdater?
    #endif
    private let statusItem: NSStatusItem?
    private var glassPanel: FloatingHUDPanel?
    private var rootContainer: HUDRootContainerView?
    private var globalClickMonitor: Any?
    private var localKeyMonitor: Any?
    private var themeChangeObserver: NSObjectProtocol?

    private var hitZones: [StatusBarHitZone] = []
    private var currentSection: InspectSection = .overview
    private var isPinned: Bool = false
    private var hasUserPositionedPinnedPanel = false
    private var lastAnchorX: CGFloat = 0.5

    init(engine: TelemetryEngine, installStatusItem: Bool = true) {
        self.engine = engine
        self.settings = engine.settings
        if installStatusItem {
            // Clear any stale hidden-item autosave flag before creating the status item
            UserDefaults.standard.removeObject(forKey: "NSStatusItem VisibleCC Item-0")
            UserDefaults.standard.removeObject(forKey: "NSStatusItem Visible Item-0")
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.isVisible = true
            self.statusItem = item
        } else {
            self.statusItem = nil
        }
        super.init()

        configureStatusItem()
        #if BIO_SPARKLE
        if let button = statusItem?.button, !InstallLocationGuard.shouldPromptForCurrentBundle() {
            updater = BioUpdater(button: button) { [weak self] in
                guard let self, !self.isPinned else { return }
                self.hidePanel(animated: false)
            }
        }
        #endif
        installReadOnlyThemeObserver()

        engine.onStatusBarFrame = { [weak self] frame in
            self?.refreshStatusBarImage(frame: frame)
        }
        engine.onDashboardFrame = { [weak self] frame in
            self?.rootContainer?.update(frameData: frame)
        }
        settings.onSettingsChanged = { [weak self] in
            self?.handleSettingsChanged()
        }

        refreshStatusBarImage(frame: engine.currentFrame)

        if installStatusItem && !settings.hasCompletedOnboarding {
            // Let NSStatusBar settle the status item button window frame before anchoring the first-launch spotlight panel.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) { [weak self] in
                guard let self, !self.settings.hasCompletedOnboarding else { return }
                self.pulseStatusItemSpotlight()
                self.showPanel(animated: true, showOnboarding: true)
            }
        } else if installStatusItem && settings.isPinnedFloatingHUD {
            isPinned = true
            showPanel(animated: false)
        }
    }

    /// Brief 3-beat menu bar highlight pulse on first launch so users immediately spot where Bio lives.
    private func pulseStatusItemSpotlight() {
        guard let button = statusItem?.button else { return }
        let schedule: [(TimeInterval, Bool)] = [
            (0.00, true), (0.16, false),
            (0.32, true), (0.48, false),
            (0.64, true), (0.82, false)
        ]
        for (delay, highlighted) in schedule {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak button] in
                button?.highlight(highlighted)
            }
        }
    }

    func teardown() {
        removeDismissMonitors()
        rootContainer?.setPanelVisible(false)
        if let obs = themeChangeObserver {
            DistributedNotificationCenter.default().removeObserver(obs)
            themeChangeObserver = nil
        }
        glassPanel?.orderOut(nil)
    }

    // Strictly READ-ONLY listener for menu bar icon refresh; never mutates `NSApp.appearance`!
    private func installReadOnlyThemeObserver() {
        themeChangeObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.rootContainer?.repaintAll()
                self.refreshStatusBarImage(frame: self.engine.currentFrame)
            }
        }
    }

    private func handleSettingsChanged() {
        glassPanel?.applyAppearanceMode(settings.appearanceMode)
        rootContainer?.repaintAll(immediate: true)
        if let rootContainer {
            glassPanel?.updateBackdropDarkMode(rootContainer.resolvedIsDark)
        }
        refreshStatusBarImage(frame: engine.currentFrame)
    }

    // MARK: - Status Item Setup

    private func configureStatusItem() {
        guard let button = statusItem?.button else { return }
        button.imagePosition = .imageOnly
        button.target = self
        button.action = #selector(handleStatusItemClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.toolTip = "Bio — Click to open, right-click for options"
    }

    func refreshStatusBarImage(frame: TelemetryFrame) {
        guard let statusItem, statusItem.isVisible, let button = statusItem.button else { return }
        let isDark = button.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let rendered = renderer.render(
            snapshot: frame.snapshot,
            cpuHistory: frame.cpuHistory,
            settings: settings,
            isDarkMenuBar: isDark,
            asTemplate: true
        )
        if button.image !== rendered.image {
            button.image = rendered.image
            if abs(statusItem.length - rendered.image.size.width) > 0.5 {
                statusItem.length = rendered.image.size.width
            }
        }
        hitZones = rendered.hitZones
    }

    // MARK: - Fixed-Size Liquid Glass Floating Panel Lifecycle

    private func ensurePanel() -> (FloatingHUDPanel, HUDRootContainerView) {
        if let existingPanel = glassPanel, let existingRoot = rootContainer {
            return (existingPanel, existingRoot)
        }

        let anchor = anchorLayout()
        lastAnchorX = anchor.anchorX

        let panel = FloatingHUDPanel(origin: anchor.origin)
        panel.setPinnedBehavior(isPinned)
        panel.applyAppearanceMode(settings.appearanceMode)

        let root = HUDRootContainerView(settings: settings)
        #if BIO_SPARKLE
        root.settingsView.updatesButton.isHidden = statusItem != nil && updater == nil
        root.settingsView.updatesButton.onClick = { [weak self, weak root] in
            guard let button = root?.settingsView.updatesButton else { return }
            self?.updater?.showMenu(from: button)
        }
        #endif
        root.setPinned(isPinned)
        root.setSection(currentSection, notify: false)

        root.onSectionSelected = { [weak self] section in
            guard let self else { return }
            self.currentSection = section
            self.engine.setActiveSection(section)
        }
        root.onTogglePin = { [weak self] in
            self?.togglePinnedMode()
        }
        root.onOnboardingCompleted = { [weak self] in
            guard let self else { return }
            self.engine.setDashboardVisible(true, section: self.currentSection)
            self.rootContainer?.update(frameData: self.engine.currentFrame)
            self.rootContainer?.repaintAll(immediate: true)
        }
        root.onResolvedDarkModeChanged = { [weak panel] isDark in
            panel?.updateBackdropDarkMode(isDark)
        }
        root.onOpenActivityMonitor = { [weak self] in
            self?.openActivityMonitor()
        }
        root.onQuit = { [weak self] in
            self?.quitApplication()
        }

        panel.setHostedContent(root)
        panel.updateBackdropDarkMode(root.resolvedIsDark)

        self.glassPanel = panel
        self.rootContainer = root
        return (panel, root)
    }

    private func showPanel(animated: Bool = true, showOnboarding: Bool = false) {
        let (panel, root) = ensurePanel()
        panel.setPinnedBehavior(isPinned)
        panel.applyAppearanceMode(settings.appearanceMode)

        root.setShowSettings(false, notify: false)
        root.setShowOnboarding(showOnboarding)
        root.setSection(currentSection, notify: false)
        root.setPinned(isPinned)
        root.update(frameData: engine.currentFrame)
        root.repaintAll(immediate: true)
        panel.updateBackdropDarkMode(root.resolvedIsDark)

        if !isPinned || !hasUserPositionedPinnedPanel {
            let anchor = anchorLayout()
            lastAnchorX = anchor.anchorX
            panel.setFrameOrigin(anchor.origin)
        }

        engine.setDashboardVisible(!showOnboarding, section: currentSection)
        root.setPanelVisible(true)
        panel.presentAnimated(fromAnchorX: lastAnchorX, animated: animated)

        if !isPinned {
            installDismissMonitors()
        }
    }

    private func hidePanel(animated: Bool = true) {
        removeDismissMonitors()
        if rootContainer?.isShowingOnboarding == true {
            settings.hasCompletedOnboarding = true
        }
        rootContainer?.setPanelVisible(false)
        engine.setDashboardVisible(false, section: currentSection)

        guard let panel = glassPanel, panel.isPresentingOrVisible || panel.isVisible else {
            return
        }

        panel.dismissAnimated(fromAnchorX: lastAnchorX, animated: animated) { [weak self] in
            self?.rootContainer?.setShowOnboarding(false)
            self?.rootContainer?.setShowSettings(false, notify: false)
        }
    }

    private func togglePinnedMode() {
        isPinned.toggle()
        settings.isPinnedFloatingHUD = isPinned
        hasUserPositionedPinnedPanel = isPinned

        glassPanel?.setPinnedBehavior(isPinned)
        rootContainer?.setPinned(isPinned)

        if isPinned {
            removeDismissMonitors()
        } else {
            installDismissMonitors()
        }
    }

    private func anchorLayout() -> (origin: NSPoint, anchorX: CGFloat) {
        let insets = FloatingHUDPanel.stageInsets
        let contentSize = FloatingHUDPanel.fixedContentSize
        let panelSize = FloatingHUDPanel.fixedPanelSize

        if let statusItem, statusItem.isVisible, let button = statusItem.button, let buttonWindow = button.window {
            let btnFrame = buttonWindow.frame
            let screenFrame = buttonWindow.screen?.visibleFrame
                ?? NSScreen.main?.visibleFrame
                ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

            if btnFrame.width > 1 && btnFrame.minY > screenFrame.minY + 100 {
                let idealGlassX = btnFrame.midX - contentSize.width / 2.0
                let clampedGlassX = min(
                    screenFrame.maxX - contentSize.width - 10,
                    max(screenFrame.minX + 10, idealGlassX)
                )
                let glassTopY = btnFrame.minY - 6
                let panelTopY = glassTopY + insets.top
                let panelOriginX = clampedGlassX - insets.left
                let panelOriginY = max(screenFrame.minY + 4, panelTopY - panelSize.height)

                let anchorX = (btnFrame.midX - clampedGlassX) / max(1, contentSize.width)
                return (NSPoint(x: panelOriginX, y: panelOriginY), min(0.88, max(0.12, anchorX)))
            }
        }

        if let screen = NSScreen.main?.visibleFrame {
            let panelOriginX = screen.maxX - contentSize.width - 16 - insets.left
            let panelTopY = screen.maxY - 6 + insets.top
            return (NSPoint(x: panelOriginX, y: panelTopY - panelSize.height), 0.5)
        }
        return (NSPoint(x: 200, y: 200), 0.5)
    }

    // MARK: - Status Item Click & Context Menu

    @objc private func handleStatusItemClick(_ sender: AnyObject?) {
        guard let event = NSApp.currentEvent else {
            togglePanel(clickedSection: nil)
            return
        }

        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            showContextMenu()
            return
        }

        let clicked = resolveClickedSection(from: event)
        togglePanel(clickedSection: clicked)
    }

    private func resolveClickedSection(from event: NSEvent) -> InspectSection? {
        guard let button = statusItem?.button else { return nil }
        let localX = button.convert(event.locationInWindow, from: nil).x
        return hitZones.first(where: { localX >= $0.minX && localX <= $0.maxX })?.section
    }

    private func togglePanel(clickedSection: InspectSection?) {
        let isShown = glassPanel?.isPresentingOrVisible ?? false
        if isShown {
            hidePanel(animated: true)
        } else {
            currentSection = clickedSection ?? .overview
            showPanel(animated: true)
        }
    }

    private func showContextMenu() {
        let menu = NSMenu()

        let appearanceSubmenu = NSMenu()
        for mode in AppearanceMode.allCases {
            let item = NSMenuItem(title: mode.displayName, action: #selector(selectAppearanceMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = settings.appearanceMode == mode ? .on : .off
            appearanceSubmenu.addItem(item)
        }
        let appearanceMenuItem = NSMenuItem(title: "Appearance", action: nil, keyEquivalent: "")
        appearanceMenuItem.submenu = appearanceSubmenu
        menu.addItem(appearanceMenuItem)

        let styleSubmenu = NSMenu()
        for style in StatusBarStyle.allCases {
            let item = NSMenuItem(title: style.displayName, action: #selector(selectStatusBarStyle(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = style.rawValue
            item.state = settings.statusBarStyle == style ? .on : .off
            styleSubmenu.addItem(item)
        }
        let styleMenuItem = NSMenuItem(title: "Menu Bar Style", action: nil, keyEquivalent: "")
        styleMenuItem.submenu = styleSubmenu
        menu.addItem(styleMenuItem)

        let themeSubmenu = NSMenu()
        for theme in HUDThemePreset.allCases {
            let item = NSMenuItem(title: "\(theme.displayName) · \(theme.subtitle)", action: #selector(selectTheme(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = theme.rawValue
            item.state = settings.theme == theme ? .on : .off
            themeSubmenu.addItem(item)
        }
        let themeMenuItem = NSMenuItem(title: "Accent Color", action: nil, keyEquivalent: "")
        themeMenuItem.submenu = themeSubmenu
        menu.addItem(themeMenuItem)

        menu.addItem(.separator())

        let pinItem = NSMenuItem(
            title: isPinned ? "Unpin from Desktop" : "Pin to Desktop",
            action: #selector(menuTogglePin),
            keyEquivalent: ""
        )
        pinItem.target = self
        menu.addItem(pinItem)

        let activityItem = NSMenuItem(
            title: "Open Activity Monitor",
            action: #selector(menuOpenActivityMonitor),
            keyEquivalent: ""
        )
        activityItem.target = self
        menu.addItem(activityItem)

        menu.addItem(.separator())

        #if BIO_SPARKLE
        if let updater {
            updater.addItems(to: menu)
            menu.addItem(.separator())
        }
        #endif

        let quitItem = NSMenuItem(title: "Quit Bio", action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        guard let statusItem else { return }
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func selectAppearanceMode(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let mode = AppearanceMode(rawValue: raw) {
            settings.appearanceMode = mode
        }
    }

    @objc private func selectStatusBarStyle(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let style = StatusBarStyle(rawValue: raw) {
            settings.statusBarStyle = style
        }
    }

    @objc private func selectTheme(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let theme = HUDThemePreset(rawValue: raw) {
            settings.theme = theme
        }
    }

    @objc private func menuTogglePin() {
        if glassPanel?.isPresentingOrVisible != true {
            showPanel(animated: true)
        }
        togglePinnedMode()
    }

    @objc private func menuOpenActivityMonitor() {
        openActivityMonitor()
    }

    @objc private func menuQuit() {
        quitApplication()
    }

    private func openActivityMonitor() {
        let url = URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    private func quitApplication() {
        engine.stop()
        NSApp.terminate(nil)
    }

    private func installDismissMonitors() {
        removeDismissMonitors()

        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.isPinned else { return }
                let mouseLoc = NSEvent.mouseLocation
                if let panelFrame = self.glassPanel?.frame {
                    let insets = FloatingHUDPanel.stageInsets
                    let visibleRect = NSRect(
                        x: panelFrame.minX + insets.left,
                        y: panelFrame.minY + insets.bottom,
                        width: panelFrame.width - insets.left - insets.right,
                        height: panelFrame.height - insets.top - insets.bottom
                    )
                    if visibleRect.contains(mouseLoc) {
                        return
                    }
                }
                if let statusItem = self.statusItem, statusItem.isVisible, let btnFrame = statusItem.button?.window?.frame, btnFrame.contains(mouseLoc) {
                    return
                }
                self.hidePanel(animated: true)
            }
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            if event.keyCode == 53 {
                Task { @MainActor in
                    guard let self, !self.isPinned else { return }
                    self.hidePanel(animated: true)
                }
                return nil
            }
            return event
        }
    }

    private func removeDismissMonitors() {
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalClickMonitor = nil
        }
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }
    }

    // MARK: - Ephemeral Offline Stress Test (`--stress-test`)

    func runStressTest() -> Bool {
        func cpuSeconds() -> Double {
            var ru = rusage()
            getrusage(RUSAGE_SELF, &ru)
            let u = Double(ru.ru_utime.tv_sec) + Double(ru.ru_utime.tv_usec) / 1_000_000.0
            let s = Double(ru.ru_stime.tv_sec) + Double(ru.ru_stime.tv_usec) / 1_000_000.0
            return u + s
        }

        func physicalFootprintMB() -> Double {
            var info = task_vm_info_data_t()
            var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.stride / MemoryLayout<natural_t>.stride)
            let kr = withUnsafeMutablePointer(to: &info) { ptr in
                ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                    task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), intPtr, &count)
                }
            }
            guard kr == KERN_SUCCESS else { return 0 }
            return Double(info.phys_footprint) / (1024.0 * 1024.0)
        }

        func pump(_ sec: TimeInterval) {
            RunLoop.main.run(until: Date().addingTimeInterval(sec))
        }

        print("=== Bio Pure-AppKit Stress Test ===")
        let coldMemMB = physicalFootprintMB()

        // 1. Open panel offscreen (exercise real NSGlassEffectView & AppKit hitTest without disturbing screen)
        let (panel, root) = ensurePanel()
        panel.setFrameOrigin(NSPoint(x: -2000, y: -2000))
        showPanel(animated: false)
        panel.setFrameOrigin(NSPoint(x: -2000, y: -2000))
        pump(0.45)

        let baselineFrame = panel.frame
        var maxDriftPt: CGFloat = 0

        // 2. Measure normal steady-state OPEN panel CPU & memory on Processes tab (5.0s)
        root.setShowSettings(false)
        root.setSection(.processes, notify: true)
        engine.setActiveSection(.processes)
        pump(0.6)

        let openCpuStart = cpuSeconds()
        let openWallStart = Date()
        pump(5.0)
        let openCpu = cpuSeconds() - openCpuStart
        let openWall = Date().timeIntervalSince(openWallStart)
        let openPct = (openCpu / max(0.01, openWall)) * 100.0
        let openMemMB = physicalFootprintMB()

        // Pointer motion should only drive the history scrubber, never Kuma.
        func tracksMouseMotion(_ view: NSView) -> Bool {
            view.updateTrackingAreas()
            return view.trackingAreas.contains { $0.options.contains(.mouseMoved) }
        }
        let dashboard = root.dashboardView
        let passive = !tracksMouseMotion(dashboard)
            && !tracksMouseMotion(dashboard.kumaMedallion)
            && !tracksMouseMotion(dashboard.detailDeck)
        root.setSection(.details, notify: true)
        let scrubEnabled = tracksMouseMotion(dashboard.detailDeck)
        root.setSection(.processes, notify: true)
        let trackingOK = passive && scrubEnabled && !tracksMouseMotion(dashboard.detailDeck)

        // 3. Verify hit-testing on EVERY interactive control across Onboarding, Home & Settings!
        var hitChecks = 0
        var hitPassed = 0

        func checkHit(_ control: NSView, name: String) {
            hitChecks += 1
            guard let contentView = panel.contentView else {
                print("  [FAIL] hitTest \(name): no contentView")
                return
            }
            let centerInContent = contentView.convert(NSPoint(x: control.bounds.midX, y: control.bounds.midY), from: control)
            let hit = contentView.hitTest(centerInContent)
            let ok = (hit === control) || (hit?.isDescendant(of: control) == true)
            let firstMouse = control.acceptsFirstMouse(for: nil)
            if ok && firstMouse {
                hitPassed += 1
            } else {
                print("  [FAIL] hitTest \(name): hit=\(String(describing: hit)) firstMouse=\(firstMouse)")
            }
        }

        root.setShowOnboarding(true)
        pump(0.05)
        checkHit(root.onboardingView.launchSwitch, name: "onboardingLaunchSwitch")
        for (s, b) in root.onboardingView.styleButtons { checkHit(b, name: "onboardingStyle_\(s.rawValue)") }
        checkHit(root.onboardingView.startButton, name: "onboardingStartButton")

        settings.hasCompletedOnboarding = true
        root.setShowOnboarding(false)
        root.setShowSettings(false)
        root.setSection(.overview, notify: true)
        pump(0.05)
        checkHit(root.dashboardView.cpuHeroCard, name: "cpuHeroCard")
        checkHit(root.dashboardView.kumaMedallion, name: "bearMascot")
        checkHit(root.dashboardView.memoryCard, name: "memoryBentoCard")
        checkHit(root.dashboardView.coresCard, name: "coresBentoCard")
        checkHit(root.dashboardView.detailDeck.tabBar, name: "tabBar")
        checkHit(root.dashboardView.detailDeck.ipCopyButton, name: "copyIPButton")
        checkHit(root.dashboardView.whisperButton, name: "whisperCapsule")
        checkHit(root.dashboardView.pinButton, name: "pinButton")
        checkHit(root.dashboardView.settingsButton, name: "settingsButton")
        // Exercise the same hit regions and callbacks that real tab clicks use.
        let tabs = dashboard.detailDeck.tabBar
        func clickTab(x: CGFloat, expecting section: InspectSection) {
            hitChecks += 1
            let position = tabs.convert(NSPoint(x: x, y: tabs.bounds.midY), to: nil)
            guard let event = NSEvent.mouseEvent(
                with: .leftMouseDown, location: position, modifierFlags: [], timestamp: 0,
                windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            ) else { return }
            tabs.mouseDown(with: event)
            if tabs.selectedSection == section && currentSection == section {
                hitPassed += 1
            } else { print("  [FAIL] tab selection: \(section.title)") }
        }
        clickTab(x: 95, expecting: .device)
        pump(0.15)
        checkHit(dashboard.detailDeck.tabBar, name: "deviceTabBar")
        let devicesStart = Date()
        let devicesCPU = cpuSeconds()
        pump(6.1) // Include two full device refreshes.
        let devicesPct = (cpuSeconds() - devicesCPU) / max(0.01, Date().timeIntervalSince(devicesStart)) * 100
        clickTab(x: 32, expecting: .overview)
        checkHit(dashboard.detailDeck.ipCopyButton, name: "backToHardware")
        let hardwareStart = Date()
        let hardwareCPU = cpuSeconds()
        pump(5.5)
        let hardwarePct = (cpuSeconds() - hardwareCPU) / max(0.01, Date().timeIntervalSince(hardwareStart)) * 100

        clickTab(x: 239, expecting: .details)
        clickTab(x: 159, expecting: .processes)
        pump(0.05)
        checkHit(root.dashboardView.detailDeck.cpuSortButton, name: "procSortCPU")
        checkHit(root.dashboardView.detailDeck.ramSortButton, name: "procSortRAM")

        root.setShowSettings(true)
        pump(0.05)
        checkHit(root.settingsView.closeButton, name: "settingsCloseButton")
        #if BIO_SPARKLE
        checkHit(root.settingsView.updatesButton, name: "updatesButton")
        #endif
        for (m, b) in root.settingsView.appearanceButtons { checkHit(b, name: "appearance_\(m.rawValue)") }
        for (t, b) in root.settingsView.themeButtons { checkHit(b, name: "theme_\(t.rawValue)") }
        for (s, b) in root.settingsView.styleButtons { checkHit(b, name: "sbStyle_\(s.rawValue)") }
        checkHit(root.settingsView.cpuChip, name: "chipCPU")
        checkHit(root.settingsView.memChip, name: "chipMEM")
        checkHit(root.settingsView.netChip, name: "chipNET")
        checkHit(root.settingsView.gpuChip, name: "chipGPU")
        for (c, b) in root.settingsView.cadenceButtons { checkHit(b, name: "cadence_\(c.label)") }
        checkHit(root.settingsView.launchSwitch, name: "launchAtLoginSwitch")
        checkHit(root.settingsView.activityMonitorButton, name: "activityMonitorButton")
        checkHit(root.settingsView.quitButton, name: "quitAppButton")

        // 4. 50 rapid transitions (tabs, settings, dark/light/system, theme presets) — assert 0.0pt frame drift!
        let sections = InspectSection.allCases
        let modes: [AppearanceMode] = [.dark, .light, .system]
        let themes: [HUDThemePreset] = [.pureGlass, .silverTitanium, .obsidianSmoke]

        let stressStart = Date()
        for step in 0 ..< 50 {
            if step % 5 == 0 {
                root.setShowSettings(!root.isShowingSettings)
            } else {
                root.setShowSettings(false)
                root.setSection(sections[step % sections.count], notify: true)
            }
            if step % 7 == 0 {
                settings.appearanceMode = modes[(step / 7) % modes.count]
            }
            if step % 11 == 0 {
                settings.theme = themes[(step / 11) % themes.count]
            }
            let f = panel.frame
            let drift = max(
                abs(f.width - baselineFrame.width),
                abs(f.height - baselineFrame.height),
                abs(f.maxY - baselineFrame.maxY)
            )
            maxDriftPt = max(maxDriftPt, drift)
            pump(0.015)
        }
        let stressElapsed = Date().timeIntervalSince(stressStart)

        settings.appearanceMode = .system
        settings.theme = .pureGlass
        root.setShowSettings(false)

        // 5. Close panel and measure 5.0s CLOSED idle CPU!
        hidePanel(animated: false)
        pump(0.35)
        let idleCpuStart = cpuSeconds()
        let idleWallStart = Date()
        pump(5.0)
        let idleCpu = cpuSeconds() - idleCpuStart
        let idleWall = Date().timeIntervalSince(idleWallStart)
        let idlePct = (idleCpu / max(0.01, idleWall)) * 100.0
        let postStressMemMB = physicalFootprintMB()

        print(String(format: "Cold Launch       : phys_footprint=%.1f MB", coldMemMB))
        print(String(format: "OPEN (Processes)  : wall=%.2fs cpu=%.4fs avgCPU=%.2f%% | phys_footprint=%.1f MB", openWall, openCpu, openPct, openMemMB))
        print(String(format: "OPEN (Hardware)   : avgCPU=%.2f%%", hardwarePct))
        print(String(format: "OPEN (Device)     : avgCPU=%.2f%%", devicesPct))
        print(String(format: "Hit-Test Coverage : %d/%d controls passed (acceptsFirstMouse=true)", hitPassed, hitChecks))
        print(String(format: "50-Switch Stress  : %.2fs elapsed | max frame/topY drift = %.2f pt", stressElapsed, maxDriftPt))
        print(String(format: "CLOSED (Idle)     : wall=%.2fs cpu=%.4fs avgCPU=%.2f%% | post-stress phys=%.1f MB", idleWall, idleCpu, idlePct, postStressMemMB))

        print("Pointer tracking  : \(trackingOK ? "PASS" : "FAIL")")
        let allPass = trackingOK && (hitPassed == hitChecks)
            && (maxDriftPt < 0.01)
            && (openPct < 1.0)
            && (devicesPct < 1.0)
            && (idlePct < 0.35)
        print("STRESS TEST RESULT: \(allPass ? "PASS" : "FAIL")")
        return allPass
    }
}

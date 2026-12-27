import AppKit
import BioCore
import QuartzCore

/// Top-level pure AppKit container hosted inside `FloatingHUDPanel`.
/// - Fixed unified size (`316 × 388 pt`) for BOTH Home and Settings (ZERO resize, ZERO height drift).
/// - Overrides `viewDidChangeEffectiveAppearance()` for 100% native Light/Dark/Auto tracking (ZERO KVO loops!).
/// - Handles optional window dragging ONLY when `isPinned == true` and ONLY on empty non-control background.
final class HUDRootContainerView: NSView {
    override var isFlipped: Bool { true }

    let dashboardView: DashboardCanvasView
    let settingsView: SettingsCanvasView
    let onboardingView: OnboardingCanvasView

    private let settings: AppSettings
    private var latestFrame: TelemetryFrame = .empty
    private var currentSection: InspectSection = .overview
    private var showingSettings: Bool = false
    private var showingOnboarding: Bool = false
    private var panelVisible: Bool = false
    private var pinned: Bool = false
    private var forcedDarkOverride: Bool? = nil

    var onSectionSelected: ((InspectSection) -> Void)?
    var onTogglePin: (() -> Void)?
    var onSettingsVisibilityChanged: ((Bool) -> Void)?
    var onOnboardingCompleted: (() -> Void)?
    var onResolvedDarkModeChanged: ((Bool) -> Void)?
    var onOpenActivityMonitor: (() -> Void)?
    var onQuit: (() -> Void)?

    init(settings: AppSettings) {
        self.settings = settings
        self.dashboardView = DashboardCanvasView(frame: CGRect(origin: .zero, size: DashboardCanvasView.canvasSize))
        self.settingsView = SettingsCanvasView(settings: settings)
        self.onboardingView = OnboardingCanvasView(settings: settings)
        super.init(frame: CGRect(origin: .zero, size: DashboardCanvasView.canvasSize))
        wantsLayer = true

        settingsView.isHidden = true
        onboardingView.isHidden = true
        addSubview(dashboardView)
        addSubview(settingsView)
        addSubview(onboardingView)

        dashboardView.onSectionSelected = { [weak self] sec in
            self?.currentSection = sec
            self?.onSectionSelected?(sec)
        }
        dashboardView.onTogglePin = { [weak self] in
            self?.onTogglePin?()
        }
        dashboardView.onOpenSettings = { [weak self] in
            self?.setShowSettings(true)
        }
        dashboardView.onOpenActivityMonitor = { [weak self] in
            self?.onOpenActivityMonitor?()
        }

        settingsView.onClose = { [weak self] in
            self?.setShowSettings(false)
        }
        settingsView.onOpenActivityMonitor = { [weak self] in
            self?.onOpenActivityMonitor?()
        }
        settingsView.onQuit = { [weak self] in
            self?.onQuit?()
        }

        onboardingView.onComplete = { [weak self] in
            guard let self else { return }
            self.settings.hasCompletedOnboarding = true
            self.setShowOnboarding(false)
            self.onOnboardingCompleted?()
        }

        repaintAll()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    var resolvedIsDark: Bool {
        if let forced = forcedDarkOverride {
            return forced
        }
        switch settings.appearanceMode {
        case .light: return false
        case .dark: return true
        case .system:
            if let style = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleInterfaceStyle"] as? String,
               style.caseInsensitiveCompare("Dark") == .orderedSame
            {
                return true
            }
            return effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        }
    }

    /// Used strictly by offline `--render-preview` to force Light/Dark palette cleanly.
    func setOfflineDarkOverride(_ isDark: Bool?) {
        forcedDarkOverride = isDark
        repaintAll(immediate: true)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        repaintAll(immediate: true)
    }

    private func syncModeVisibility() {
        onboardingView.isHidden = !showingOnboarding
        settingsView.isHidden = showingOnboarding || !showingSettings
        dashboardView.isHidden = showingOnboarding || showingSettings
        dashboardView.setInteractiveActive(panelVisible && !showingOnboarding && !showingSettings)
    }

    func setPanelVisible(_ visible: Bool) {
        panelVisible = visible
        syncModeVisibility()
    }

    func setShowOnboarding(_ show: Bool) {
        guard showingOnboarding != show else { return }
        showingOnboarding = show
        if show {
            showingSettings = false
        }
        syncModeVisibility()
        if !show {
            onboardingView.releaseBackingBitmapsRecursively()
        }
        repaintAll(immediate: true)
    }

    var isShowingOnboarding: Bool { showingOnboarding }

    func setShowSettings(_ show: Bool, notify: Bool = true) {
        guard showingSettings != show else { return }
        showingSettings = show
        if show {
            showingOnboarding = false
        }
        syncModeVisibility()
        if show {
            repaintAll(immediate: true)
        } else {
            settingsView.releaseBackingBitmapsRecursively()
            repaintAll(immediate: true)
        }
        if notify {
            onSettingsVisibilityChanged?(show)
        }
    }

    var isShowingSettings: Bool { showingSettings }

    func setPinned(_ isPinned: Bool) {
        pinned = isPinned
        repaintAll()
    }

    func setSection(_ section: InspectSection, notify: Bool = false) {
        currentSection = section
        dashboardView.selectSection(section, notify: notify)
        repaintAll()
    }

    func update(frameData: TelemetryFrame) {
        latestFrame = frameData
        let colors = HUDPalette.palette(for: settings.theme).colors(isDark: resolvedIsDark)
        if showingOnboarding {
            onboardingView.update(frameData: frameData, colors: colors)
        } else if !showingSettings {
            dashboardView.update(
                frameData: frameData,
                section: currentSection,
                isPinned: pinned,
                alertThreshold: settings.highLoadAlertThreshold,
                colors: colors
            )
        }
    }

    func repaintAll(immediate: Bool = false) {
        let isDark = resolvedIsDark
        onResolvedDarkModeChanged?(isDark)
        let colors = HUDPalette.palette(for: settings.theme).colors(isDark: isDark)
        if showingOnboarding {
            onboardingView.update(frameData: latestFrame, colors: colors)
            if immediate {
                onboardingView.renderTreeNow()
            }
        } else if !showingSettings {
            dashboardView.update(
                frameData: latestFrame,
                section: currentSection,
                isPinned: pinned,
                alertThreshold: settings.highLoadAlertThreshold,
                colors: colors
            )
            if immediate {
                dashboardView.renderTreeNow()
            }
        } else {
            settingsView.update(colors: colors)
            if immediate {
                settingsView.renderTreeNow()
            }
        }
    }

    // Allow dragging ONLY when pinned AND dragging on empty non-button background
    override func mouseDragged(with event: NSEvent) {
        if pinned {
            window?.performDrag(with: event)
        } else {
            super.mouseDragged(with: event)
        }
    }
}

/// Manual-layout stage view that keeps the rounded Liquid Glass backdrop and hosted AppKit root
/// mathematically locked to exact `316 × 388 pt` bounds and clips away `NSGlassEffectView`'s 1px gray outer rim.
private final class HUDStageRootView: NSView {
    let clipView = NSView()
    let smokedTintView = NSView()
    var glassView: NSView?
    var hostedView: NSView?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        layer?.masksToBounds = false

        clipView.wantsLayer = true
        clipView.layer?.backgroundColor = NSColor.clear.cgColor
        clipView.layer?.cornerRadius = 24
        clipView.layer?.cornerCurve = .continuous
        clipView.layer?.masksToBounds = true
        addSubview(clipView)

        smokedTintView.wantsLayer = true
        smokedTintView.translatesAutoresizingMaskIntoConstraints = true
        smokedTintView.autoresizingMask = []
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func setSmokedDarkMode(_ isDark: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Ensures authentic Nothing Dark Carbon Liquid Glass even over a bright white macOS Light Mode window,
        // and crisp Nothing Chalk Liquid Glass even over a dark terminal/IDE!
        let tint = isDark
            ? NSColor(hex: 0x0B0C0F, alpha: 0.82)
            : NSColor(hex: 0xF5F6F8, alpha: 0.56)
        smokedTintView.layer?.backgroundColor = tint.cgColor
        CATransaction.commit()
    }

    override func layout() {
        super.layout()
        applyExactFrames()
    }

    func applyExactFrames() {
        let insets = FloatingHUDPanel.stageInsets
        let visibleRect = NSRect(
            x: insets.left,
            y: insets.bottom,
            width: max(1, bounds.width - insets.left - insets.right),
            height: max(1, bounds.height - insets.top - insets.bottom)
        )

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if clipView.layer?.animationKeys()?.isEmpty ?? true {
            clipView.frame = visibleRect
        } else {
            clipView.bounds = NSRect(origin: .zero, size: visibleRect.size)
            clipView.layer?.position = CGPoint(x: visibleRect.midX, y: visibleRect.midY)
        }

        if let glassView {
            // Bleed 2pt past the continuous rounded clip mask so NSGlassEffectView's 1px gray rim is clipped cleanly away.
            glassView.frame = clipView.bounds.insetBy(dx: -2, dy: -2)
        }
        smokedTintView.frame = clipView.bounds
        if let hostedView {
            hostedView.frame = clipView.bounds
        }
        CATransaction.commit()
    }
}

/// Borderless, fixed-size macOS 26/27 Liquid Glass floating panel backed by a clipped `NSGlassEffectView`
/// (zero outer 1px gray rim, zero click-swallowing background drag, zero resize drift).
final class FloatingHUDPanel: NSPanel {
    /// Transparent margin around the unified glass sheet so spring overshoot never clips.
    static let stageInsets = NSEdgeInsets(top: 4, left: 12, bottom: 14, right: 12)
    static let fixedContentSize = DashboardCanvasView.canvasSize
    static let fixedPanelSize = NSSize(
        width: fixedContentSize.width + stageInsets.left + stageInsets.right,
        height: fixedContentSize.height + stageInsets.top + stageInsets.bottom
    )

    private var stageRootView: HUDStageRootView?
    private var animationGeneration: Int = 0
    private(set) var isPresentingOrVisible: Bool = false

    init(origin: NSPoint) {
        super.init(
            contentRect: NSRect(origin: origin, size: Self.fixedPanelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        self.isFloatingPanel = true
        self.level = .statusBar
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        // CRITICAL: Keep false so `.nonactivatingPanel` NEVER swallows button clicks as window drags!
        self.isMovableByWindowBackground = false
        self.hidesOnDeactivate = false
    }

    func applyAppearanceMode(_ mode: AppearanceMode) {
        let target: NSAppearance?
        switch mode {
        case .system: target = nil
        case .light: target = NSAppearance(named: .aqua)
        case .dark: target = NSAppearance(named: .darkAqua)
        }
        if self.appearance?.name != target?.name {
            self.appearance = target
        }
    }

    func updateBackdropDarkMode(_ isDark: Bool) {
        stageRootView?.setSmokedDarkMode(isDark)
    }

    func setHostedContent(_ view: NSView) {
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.clear.cgColor
        view.translatesAutoresizingMaskIntoConstraints = true
        view.autoresizingMask = []

        let root = HUDStageRootView(frame: NSRect(origin: .zero, size: frame.size))

        let glassLayerView: NSView
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView(frame: .zero)
            glass.style = .regular
            glass.cornerRadius = 0
            glass.tintColor = nil
            glass.wantsLayer = true
            glass.translatesAutoresizingMaskIntoConstraints = true
            glass.autoresizingMask = []
            glassLayerView = glass
        } else {
            let effect = NSVisualEffectView(frame: .zero)
            effect.material = .hudWindow
            effect.blendingMode = .behindWindow
            effect.state = .active
            effect.wantsLayer = true
            effect.translatesAutoresizingMaskIntoConstraints = true
            effect.autoresizingMask = []
            glassLayerView = effect
        }

        root.glassView = glassLayerView
        root.hostedView = view
        root.clipView.addSubview(glassLayerView)
        root.clipView.addSubview(root.smokedTintView)
        root.clipView.addSubview(view)

        self.contentView = root
        self.stageRootView = root
        root.applyExactFrames()
    }

    func setPinnedBehavior(_ pinned: Bool) {
        if pinned {
            self.level = .floating
            self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        } else {
            self.level = .statusBar
            self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        }
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    // MARK: - Top-Anchored GPU Spring Expand & Collapse

    func presentAnimated(fromAnchorX anchorX: CGFloat, animated: Bool) {
        animationGeneration += 1
        let expectedGen = animationGeneration
        isPresentingOrVisible = true

        stageRootView?.applyExactFrames()

        guard let clipView = stageRootView?.clipView, let layer = clipView.layer else {
            self.alphaValue = 1
            self.orderFrontRegardless()
            return
        }

        layer.removeAllAnimations()
        self.alphaValue = 1

        if !animated {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.transform = CATransform3DIdentity
            layer.opacity = 1
            CATransaction.commit()
            self.orderFrontRegardless()
            return
        }

        let size = clipView.bounds.size
        let clampedAnchor = min(0.88, max(0.12, anchorX))
        let startTransform = Self.topPivotTransform(
            scale: 0.84,
            translateY: 12,
            size: size,
            anchorX: clampedAnchor
        )

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.transform = startTransform
        layer.opacity = 0.0
        CATransaction.commit()

        self.orderFrontRegardless()

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self] in
            Task { @MainActor in
                guard let self, self.animationGeneration == expectedGen else { return }
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.removeAllAnimations()
                layer.transform = CATransform3DIdentity
                layer.opacity = 1.0
                CATransaction.commit()
                self.stageRootView?.applyExactFrames()
            }
        }

        let spring = CASpringAnimation(keyPath: "transform")
        spring.fromValue = NSValue(caTransform3D: startTransform)
        spring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        spring.mass = 0.78
        spring.stiffness = 380
        spring.damping = 27.0
        spring.initialVelocity = 2.4
        spring.duration = spring.settlingDuration

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.0
        fade.toValue = 1.0
        fade.duration = 0.14
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)

        layer.transform = CATransform3DIdentity
        layer.opacity = 1.0
        layer.add(spring, forKey: "hudUnfoldTransform")
        layer.add(fade, forKey: "hudUnfoldOpacity")
        CATransaction.commit()
    }

    func dismissAnimated(fromAnchorX anchorX: CGFloat, animated: Bool = true, completion: @escaping @MainActor () -> Void) {
        animationGeneration += 1
        let expectedGen = animationGeneration
        isPresentingOrVisible = false

        guard animated, let clipView = stageRootView?.clipView, let layer = clipView.layer else {
            stageRootView?.clipView.layer?.removeAllAnimations()
            stageRootView?.clipView.layer?.transform = CATransform3DIdentity
            stageRootView?.clipView.layer?.opacity = 1.0
            self.orderOut(nil)
            completion()
            return
        }

        layer.removeAllAnimations()
        let size = clipView.bounds.size
        let clampedAnchor = min(0.88, max(0.12, anchorX))
        let endTransform = Self.topPivotTransform(
            scale: 0.87,
            translateY: 10,
            size: size,
            anchorX: clampedAnchor
        )

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self] in
            Task { @MainActor in
                guard let self, self.animationGeneration == expectedGen else { return }
                self.orderOut(nil)
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.removeAllAnimations()
                layer.transform = CATransform3DIdentity
                layer.opacity = 1.0
                CATransaction.commit()
                completion()
            }
        }

        let curve = CAMediaTimingFunction(controlPoints: 0.32, 0.0, 0.67, 0.0)

        let tuck = CABasicAnimation(keyPath: "transform")
        tuck.fromValue = NSValue(caTransform3D: layer.presentation()?.transform ?? CATransform3DIdentity)
        tuck.toValue = NSValue(caTransform3D: endTransform)
        tuck.duration = 0.14
        tuck.timingFunction = curve

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = layer.presentation()?.opacity ?? 1.0
        fade.toValue = 0.0
        fade.duration = 0.12
        fade.timingFunction = curve

        layer.transform = endTransform
        layer.opacity = 0.0
        layer.add(tuck, forKey: "hudFoldTransform")
        layer.add(fade, forKey: "hudFoldOpacity")
        CATransaction.commit()
    }

    private static func topPivotTransform(
        scale: CGFloat,
        translateY: CGFloat,
        size: CGSize,
        anchorX: CGFloat
    ) -> CATransform3D {
        let dx = (anchorX - 0.5) * size.width
        let dy = 0.5 * size.height
        var t = CATransform3DIdentity
        t = CATransform3DTranslate(t, dx, dy + translateY, 0)
        t = CATransform3DScale(t, scale, scale, 1.0)
        t = CATransform3DTranslate(t, -dx, -dy, 0)
        return t
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

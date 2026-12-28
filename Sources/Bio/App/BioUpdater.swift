#if BIO_SPARKLE
import AppKit
import Sparkle

/// Only the installed, signed app starts Sparkle. All update preferences are
/// owned by Sparkle so the settings menu and status menu use the same state.
@MainActor
final class BioUpdater: NSObject, NSMenuItemValidation, @preconcurrency SPUStandardUserDriverDelegate {
    private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: false, updaterDelegate: nil, userDriverDelegate: self
    )
    private weak var statusButton: NSStatusBarButton?
    private let indicator = CALayer()
    private var availableVersion: String?
    private let beforeCheck: () -> Void

    init(button: NSStatusBarButton, beforeCheck: @escaping () -> Void) {
        statusButton = button
        self.beforeCheck = beforeCheck
        super.init()
        controller.startUpdater()
    }

    func addItems(to menu: NSMenu) {
        let check = NSMenuItem(
            title: availableVersion.map { "View Bio \($0) Update…" } ?? "Check for Updates…",
            action: #selector(checkForUpdates), keyEquivalent: ""
        )
        check.target = self
        menu.addItem(check)

        let automatic = NSMenuItem(title: "Check Daily for Updates",
                                   action: #selector(toggleChecks), keyEquivalent: "")
        automatic.target = self
        automatic.state = controller.updater.automaticallyChecksForUpdates ? .on : .off
        automatic.toolTip = "Ask before downloading and installing any update."
        menu.addItem(automatic)
    }

    func showMenu(from button: NSView) {
        let menu = NSMenu()
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        menu.addItem(withTitle: "Bio \(version)", action: nil, keyEquivalent: "")
        addItems(to: menu)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 3), in: button)
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        menuItem.action != #selector(checkForUpdates) || controller.updater.canCheckForUpdates
    }

    @objc private func checkForUpdates() {
        guard controller.updater.canCheckForUpdates else { return }
        beforeCheck()
        controller.checkForUpdates(nil)
    }

    @objc private func toggleChecks() {
        controller.updater.automaticallyChecksForUpdates.toggle()
    }

    // A scheduled alert can appear behind another app. Mark the menu bar
    // button until the user sees it, without requesting notification access.
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        guard !state.userInitiated, let statusButton else { return }
        availableVersion = update.displayVersionString
        statusButton.toolTip = "Bio \(update.displayVersionString) is available. Right-click to review."
        statusButton.wantsLayer = true
        indicator.frame = CGRect(x: 1, y: 2, width: 5, height: 5)
        indicator.cornerRadius = 2.5
        indicator.backgroundColor = NSColor.systemRed.cgColor
        statusButton.layer?.addSublayer(indicator)
    }

    func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        clearReminder()
    }

    func standardUserDriverWillFinishUpdateSession() {
        clearReminder()
    }

    private func clearReminder() {
        guard availableVersion != nil else { return }
        indicator.removeFromSuperlayer()
        availableVersion = nil
        statusButton?.toolTip = "Bio — Click to open, right-click for options"
    }
}
#endif

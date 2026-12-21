import AppKit

/// Thin AppKit entry point. All the real work lives in `AppCoordinator`.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let coordinator = AppCoordinator()

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard InstallCheck.passes() else {
            NSApp.terminate(nil)
            return
        }
        coordinator.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        coordinator.stop()
    }

    /// Opening the app again (for example from Finder or Spotlight) shows the settings,
    /// since Isla has no Dock icon or main window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        coordinator.showSettings()
        return false
    }
}

/// An app opened straight from its disk image works, but it's gone once the image is
/// ejected and Open at Login can't find it. So it asks to be moved to Applications first.
@MainActor
enum InstallCheck {
    /// False when the person chose to quit and move the app.
    static func passes() -> Bool {
        let path = Bundle.main.bundlePath
        guard path.hasPrefix("/Volumes/") || path.contains("/AppTranslocation/") else { return true }
        let alert = NSAlert()
        alert.messageText = "Move Isla to Applications first"
        alert.informativeText = "Drag Isla into your Applications folder, then open it from there."
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Continue Anyway")
        // A menu bar app can't come forward on its own, a normal one can.
        let policy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        defer { NSApp.setActivationPolicy(policy) }
        return alert.runModal() == .alertSecondButtonReturn
    }
}

import AppKit

/// Silo Node: a menu bar item for the Silo transcode node on this Mac, and
/// the window that sets one up. The node is its own process under launchd;
/// the app only watches it, so quitting the app leaves the node running.
@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    private let monitor = NodeMonitor()
    private var statusItem: StatusItemController?
    private lazy var setup = SetupWindowController(monitor: monitor)

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if let directory = PreviewRenderer.requestedDirectory {
            PreviewRenderer.render(to: directory)
            NSApplication.shared.terminate(nil)
            return
        }
        #endif
        let statusItem = StatusItemController(monitor: monitor, openSetup: { [weak self] in self?.setup.show() })
        self.statusItem = statusItem
        monitor.onChange = { [weak statusItem] snapshot in statusItem?.update(snapshot) }
        monitor.start()
        if !monitor.install.isInstalled {
            setup.show()
        }
    }

    /// Opening the app again (from Finder, say) shows what it would show at
    /// a click on its menu bar item, or setup when there is no node.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if monitor.install.isInstalled {
            statusItem?.showPanel()
        } else {
            setup.show()
        }
        return false
    }
}

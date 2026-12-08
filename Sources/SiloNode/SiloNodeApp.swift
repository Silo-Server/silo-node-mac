import AppKit
import SwiftUI

@main
struct SiloNodeApp: App {
    @State private var monitor = NodeMonitor()
    @State private var pairingText = ""

    var body: some Scene {
        MenuBarExtra {
            NodeMenu(monitor: monitor)
        } label: {
            Image(systemName: monitor.status.symbolName)
                .task { monitor.start() }
        }

        Window("Set Up Silo Node", id: SetupView.windowID) {
            SetupView(pairingText: $pairingText)
                .onOpenURL { url in openPairing(url) }
        }
        .windowResizability(.contentSize)
        .handlesExternalEvents(matching: ["pair"])
    }
}

extension SiloNodeApp {
    /// A `silonode://pair…` link opened from Admin on this Mac fills in the
    /// setup window.
    private func openPairing(_ url: URL) {
        guard PairingLink(url.absoluteString) != nil else { return }
        pairingText = url.absoluteString
        NSApplication.shared.activate()
    }
}

/// The menu bar menu: the node's state and what can be done with it.
struct NodeMenu: View {
    let monitor: NodeMonitor
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(monitor.status.title)
        if let build = monitor.build {
            Text("Build \(build)")
        }
        if let server = monitor.serverURL?.host() {
            Text("Server: \(server)")
        }
        Divider()
        if monitor.status == .notInstalled {
            Button("Set Up…") { openSetup() }
        } else {
            if let admin = monitor.serverURL?.appending(path: "admin/nodes") {
                Button("Open Nodes in Silo") { NSWorkspace.shared.open(admin) }
            }
            Button("Show Log") { NSWorkspace.shared.open(monitor.install.log) }
            Button("Restart Node") { Task { await NodeActions.restart(monitor) } }
        }
        Divider()
        Button("Quit Silo Node") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }

    private func openSetup() {
        openWindow(id: SetupView.windowID)
        NSApplication.shared.activate()
    }
}

/// Actions on the installed node.
@MainActor
enum NodeActions {
    /// Restarts the node, after asking when it is converting video: a restart
    /// ends those streams.
    static func restart(_ monitor: NodeMonitor) async {
        if case let .running(jobs) = monitor.status, jobs > 0 {
            let alert = NSAlert()
            alert.messageText = "Restart the node now?"
            alert.informativeText = "It is converting video. Restarting stops those streams."
            alert.addButton(withTitle: "Restart")
            alert.addButton(withTitle: "Cancel")
            NSApplication.shared.activate()
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        _ = await Launchd().restart(NodeInstall.launchdLabel)
        await monitor.refresh()
    }
}

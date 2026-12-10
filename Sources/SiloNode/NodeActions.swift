import AppKit
import ServiceManagement

/// What the panel's buttons do. A struct of closures, so previews can show
/// the panel without a node.
@MainActor
struct PanelActions {
    var openSetup: () -> Void = {}
    var openAdmin: () -> Void = {}
    var openPrivacySettings: () -> Void = {}
    var showLog: () -> Void = {}
    var restart: () -> Void = {}
    var start: () -> Void = {}
    var remove: () -> Void = {}
    var setOpenAtLogin: (Bool) -> Bool = { $0 }
    var quit: () -> Void = {}
}

/// The actions on the node on this Mac.
@MainActor
enum NodeActions {
    static func panelActions(monitor: NodeMonitor, openSetup: @escaping () -> Void, closePanel: @escaping () -> Void) -> PanelActions {
        PanelActions(
            openSetup: { closePanel(); openSetup() },
            openAdmin: {
                closePanel()
                if let admin = monitor.snapshot.server?.appending(path: "admin/nodes") { NSWorkspace.shared.open(admin) }
            },
            openPrivacySettings: {
                closePanel()
                if let settings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders") {
                    NSWorkspace.shared.open(settings)
                }
            },
            showLog: { closePanel(); NSWorkspace.shared.open(monitor.install.log) },
            restart: { closePanel(); Task { await restart(monitor) } },
            start: { Task { await start(monitor) } },
            remove: { closePanel(); Task { await remove(monitor) } },
            setOpenAtLogin: { LoginItem.set($0, closePanel: closePanel) },
            quit: { NSApplication.shared.terminate(nil) }
        )
    }

    /// Restarts the node, after asking when it is converting video: a restart
    /// ends those streams.
    static func restart(_ monitor: NodeMonitor) async {
        guard !monitor.isRemoving else { return }
        let jobs = monitor.snapshot.jobs.total
        if jobs > 0 {
            let alert = NSAlert()
            alert.messageText = "Restart the node now?"
            alert.informativeText = jobs == 1
                ? "It is converting a video for Silo. Restarting stops that stream."
                : "It is converting \(jobs) videos for Silo. Restarting stops those streams."
            alert.addButton(withTitle: "Restart")
            alert.addButton(withTitle: "Cancel")
            NSApplication.shared.activate()
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        let launchd = Launchd()
        if await !launchd.restart(NodeInstall.launchdLabel) {
            _ = await launchd.start(NodeInstall.launchdLabel, plist: monitor.install.plist)
        }
        await monitor.refresh()
    }

    static func start(_ monitor: NodeMonitor) async {
        guard !monitor.isRemoving else { return }
        _ = await Launchd().start(NodeInstall.launchdLabel, plist: monitor.install.plist)
        await monitor.refresh()
    }

    /// Removes the node from this Mac with `silo node uninstall`, after
    /// asking. The server keeps its row; Admin > Nodes deletes it.
    static func remove(_ monitor: NodeMonitor) async {
        guard !monitor.isRemoving else { return }
        let alert = NSAlert()
        alert.messageText = "Remove the Silo node from this Mac?"
        var text = "The node stops and its files are removed. Silo stops sending video to this Mac."
        if monitor.snapshot.jobs.total > 0 { text += " Streams it is converting now will stop." }
        alert.informativeText = text + " Delete it in Admin > Nodes as well."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Remove")
        alert.addButton(withTitle: "Cancel")
        NSApplication.shared.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        monitor.isRemoving = true
        defer { monitor.isRemoving = false }
        let output = await ProcessRunner.run(monitor.install.binary.path, ["node", "uninstall"])
        await monitor.refresh()
        if output?.status != 0 {
            let failure = NSAlert()
            failure.messageText = "The node could not be removed"
            let detail = output?.stderr.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            failure.informativeText = detail.isEmpty ? "Run \"silo node uninstall\" in Terminal to see why." : detail
            NSApplication.shared.activate()
            failure.runModal()
        }
    }
}

/// Opening Silo Node at login (`SMAppService`). The node itself runs at
/// login either way; this only brings back the menu bar item.
@MainActor
enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    /// Updates login item registration and returns the resulting enabled state
    /// so the UI toggle stays in sync on failure or pending approval. Alerts are
    /// shown after closing the popover so a modal never runs under a transient
    /// popover's binding setter.
    @discardableResult
    static func set(_ enabled: Bool, closePanel: @escaping () -> Void = {}) -> Bool {
        var alertTitle: String?
        var alertMessage: String?
        var offerOpenLoginItems = false

        do {
            if enabled {
                try SMAppService.mainApp.register()
                if SMAppService.mainApp.status == .requiresApproval {
                    alertTitle = "Allow Silo Node in Login Items"
                    alertMessage = "macOS needs your approval before Silo Node can open at login. Turn it on in System Settings › General › Login Items & Extensions."
                    offerOpenLoginItems = true
                }
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            // SMAppService.register() throws kSMErrorLaunchDeniedByUser or
            // kSMErrorAlreadyRegistered when approval is still required.
            if enabled, SMAppService.mainApp.status == .requiresApproval {
                alertTitle = "Allow Silo Node in Login Items"
                alertMessage = "macOS needs your approval before Silo Node can open at login. Turn it on in System Settings › General › Login Items & Extensions."
                offerOpenLoginItems = true
            } else {
                alertTitle = enabled ? "Silo Node could not be added to Login Items" : "Silo Node could not be removed from Login Items"
                alertMessage = error.localizedDescription
            }
        }

        if let alertTitle, let alertMessage {
            closePanel()
            Task { @MainActor in
                let alert = NSAlert()
                alert.messageText = alertTitle
                alert.informativeText = alertMessage
                if offerOpenLoginItems {
                    alert.addButton(withTitle: "Open Login Items")
                    alert.addButton(withTitle: "OK")
                }
                NSApplication.shared.activate()
                if alert.runModal() == .alertFirstButtonReturn, offerOpenLoginItems {
                    SMAppService.openSystemSettingsLoginItems()
                }
            }
        }

        return isEnabled
    }
}

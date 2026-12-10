import AppKit
import SwiftUI

/// The menu bar item: the Silo mark, a count while the node converts video,
/// and a dot when it needs attention. A click opens the panel, which exists
/// only while it is open, so the app holds no view state while nobody looks.
@MainActor
final class StatusItemController: NSObject, NSPopoverDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let monitor: NodeMonitor
    private let openSetup: () -> Void
    private var shown: MenuBarIcon?
    private var shownTitle: String?

    init(monitor: NodeMonitor, openSetup: @escaping () -> Void) {
        self.monitor = monitor
        self.openSetup = openSetup
        super.init()
        popover.behavior = .transient
        popover.delegate = self
        if let button = item.button {
            button.target = self
            button.action = #selector(toggle(_:))
            button.imagePosition = .imageLeading
            button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize(for: .small), weight: .medium)
        }
        update(monitor.snapshot)
    }

    func update(_ snapshot: NodeSnapshot) {
        guard let button = item.button else { return }
        // States can share an icon (ready and draining, say) but not a
        // description, so each is redrawn only when it changes.
        let icon = MenuBarIcon(snapshot)
        if icon != shown {
            shown = icon
            button.image = icon.image
            button.title = icon.count > 0 ? "\(icon.count)" : ""
        }
        if snapshot.title != shownTitle {
            shownTitle = snapshot.title
            button.toolTip = "Silo Node: \(snapshot.title)"
            button.setAccessibilityLabel("Silo Node, \(snapshot.title)")
        }
    }

    func showPanel() {
        guard !popover.isShown, let button = item.button else { return }
        toggle(button)
    }

    @objc private func toggle(_ sender: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(sender)
            return
        }
        let actions = NodeActions.panelActions(monitor: monitor, openSetup: openSetup,
                                               closePanel: { [weak self] in self?.popover.performClose(nil) })
        let controller = NSHostingController(rootView: LiveStatusPanel(monitor: monitor, actions: actions))
        controller.sizingOptions = .preferredContentSize
        popover.contentViewController = controller
        NSApplication.shared.activate()
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        monitor.panelVisible = true
    }

    func popoverDidClose(_ notification: Notification) {
        monitor.panelVisible = false
        popover.contentViewController = nil
    }
}

/// The panel bound to the live monitor.
private struct LiveStatusPanel: View {
    let monitor: NodeMonitor
    let actions: PanelActions

    var body: some View {
        StatusPanel(snapshot: monitor.snapshot, actions: actions, openAtLogin: LoginItem.isEnabled, isRemoving: monitor.isRemoving)
    }
}

/// What the menu bar item shows; equal values draw the same image.
struct MenuBarIcon: Equatable {
    enum Mark: Equatable {
        case dimmed, normal, attention
    }

    let mark: Mark
    let count: Int

    init(_ snapshot: NodeSnapshot) {
        switch snapshot.status {
        case .notInstalled: mark = .dimmed
        case let status where status.needsAttention || snapshot.foldersUnreadable: mark = .attention
        default: mark = .normal
        }
        count = snapshot.status == .running ? snapshot.jobs.total : 0
    }

    var image: NSImage {
        let mark = self.mark
        let glyph = NSImage(named: "MenuBarMark") ?? NSImage()
        let height: CGFloat = 17
        let glyphSize = NSSize(width: (glyph.size.width / max(glyph.size.height, 1)) * height, height: height)
        let dot: CGFloat = mark == .attention ? 6 : 0
        let size = NSSize(width: glyphSize.width + (dot > 0 ? dot + 1 : 0), height: height)
        let image = NSImage(size: size, flipped: false) { _ in
            glyph.draw(in: NSRect(origin: .zero, size: glyphSize), from: .zero, operation: .sourceOver,
                       fraction: mark == .dimmed ? 0.45 : 1)
            if dot > 0 {
                NSColor.black.setFill()
                NSBezierPath(ovalIn: NSRect(x: size.width - dot, y: 1, width: dot, height: dot)).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

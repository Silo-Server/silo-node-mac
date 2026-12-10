import SwiftUI

/// The panel the menu bar item opens: what the node is doing, the Mac it
/// runs on, and what can be done with it.
struct StatusPanel: View {
    let snapshot: NodeSnapshot
    let actions: PanelActions
    @State var openAtLogin: Bool
    var isRemoving = false
    var appVersion: String? = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PanelHeader(snapshot: snapshot)
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 14)
            if snapshot.status == .notInstalled {
                setupPrompt
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    if isRemoving {
                        CalloutView(callout: Callout(
                            tone: .blue,
                            symbol: "trash.circle.fill",
                            text: "Removing the Silo node… Waiting for any active streams to finish before stopping."
                        ))
                    } else if let callout = snapshot.callout(actions) {
                        CalloutView(callout: callout)
                    }
                    if snapshot.status == .running || snapshot.status == .draining {
                        activity
                    }
                    details
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 14)
            }
            Divider().padding(.horizontal, 12)
            footer
        }
        .frame(width: 320)
    }

    private var setupPrompt: some View {
        VStack(spacing: 12) {
            Text("Add this Mac to your Silo server, and it converts video for Silo with its built-in media engine.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Set Up…", action: actions.openSetup)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .padding(.bottom, 18)
    }

    private var activity: some View {
        PanelSection(title: "Activity") {
            let jobs = snapshot.jobs
            if jobs.total == 0 {
                InfoRow(symbol: "film", label: "Conversions", value: "None right now")
            }
            if jobs.video > 0 { InfoRow(symbol: "film", label: "Video", value: Self.converting(jobs.video)) }
            if jobs.audio > 0 { InfoRow(symbol: "waveform", label: "Audio", value: Self.converting(jobs.audio)) }
            if jobs.remux > 0 { InfoRow(symbol: "shippingbox", label: "Remux", value: "\(jobs.remux)") }
            if jobs.trickplay > 0 { InfoRow(symbol: "photo.on.rectangle", label: "Previews", value: "\(jobs.trickplay)") }
            if jobs.other > 0 { InfoRow(symbol: "ellipsis.circle", label: "Other jobs", value: "\(jobs.other)") }
            InfoRow(symbol: "gauge.with.dots.needle.33percent", label: "CPU", value: Self.cpu(snapshot.usage))
                .help("The node and the FFmpeg processes it runs, as a percentage of one core.")
            InfoRow(symbol: "memorychip", label: "Memory", value: snapshot.usage.map { Self.memory($0.memoryBytes) } ?? "–")
                .help("The node and the FFmpeg processes it runs.")
        }
    }

    private var details: some View {
        PanelSection(title: "This Mac") {
            if let server = snapshot.server?.host() {
                InfoRow(symbol: "server.rack", label: "Server", value: server)
            }
            if let chip = MacInfo.chip {
                InfoRow(symbol: "cpu", label: "Chip", value: chip)
            }
            if let ffmpeg = snapshot.ffmpeg {
                InfoRow(symbol: "film.stack", label: "FFmpeg", value: ffmpeg)
            }
            if let folders = snapshot.sharedFolders {
                InfoRow(symbol: "externaldrive.connected.to.line.below", label: "Shared folders", value: Self.folders(folders))
                    .help("Folders on shares this Mac mounts, which the node reads media from. Admin › Nodes lists them.")
            }
            if let free = snapshot.scratchFree {
                InfoRow(symbol: "internaldrive", label: "Free space", value: ByteCountFormatter.string(fromByteCount: free, countStyle: .file))
            }
            if let build = snapshot.build {
                InfoRow(symbol: "number", label: "Node build", value: build)
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 0) {
            if snapshot.status != .notInstalled {
                if snapshot.server != nil {
                    MenuRow(title: "Open Nodes in Silo", symbol: "arrow.up.forward.app", action: actions.openAdmin)
                }
                MenuRow(title: "Show Node Log", symbol: "doc.text.magnifyingglass", action: actions.showLog)
                MenuRow(title: "Restart Node", symbol: "arrow.clockwise", disabled: isRemoving, action: actions.restart)
                MenuRow(title: isRemoving ? "Removing Node…" : "Remove Node from This Mac…",
                        symbol: "trash", disabled: isRemoving, action: actions.remove)
                Divider().padding(.horizontal, 6).padding(.vertical, 4)
            }
            HStack(spacing: 8) {
                Image(systemName: "power.circle").frame(width: 18).foregroundStyle(.secondary)
                Text("Open at Login")
                Spacer(minLength: 0)
                Toggle("Open at Login", isOn: Binding(get: { openAtLogin }, set: { openAtLogin = actions.setOpenAtLogin($0) }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .help("The node runs at login either way. This brings back the menu bar item.")
            MenuRow(title: "Quit Silo Node", symbol: "xmark.circle", shortcut: "⌘Q", action: actions.quit)
                .keyboardShortcut("q")
                .help("The node keeps running after Silo Node quits.")
            if let appVersion, !appVersion.isEmpty {
                Text("Silo Node \(appVersion)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 10)
                    .padding(.top, 4)
                    .padding(.bottom, 2)
            }
        }
        .padding(6)
    }

    private static func converting(_ count: Int) -> String {
        count == 1 ? "1 converting" : "\(count) converting"
    }

    private static func folders(_ folders: SharedFolders) -> String {
        switch (folders.missing, folders.denied) {
        case (0, 0): folders.count == 1 ? "Connected" : "All \(folders.count) connected"
        case (_, 0): "\(folders.missing) of \(folders.count) missing"
        case (0, _): "\(folders.denied) of \(folders.count) not allowed"
        default: "\(folders.unreadable) of \(folders.count) unavailable"
        }
    }

    private static func cpu(_ usage: ResourceUsage?) -> String {
        guard let percent = usage?.cpuPercent else { return "–" }
        if percent > 0, percent < 1 { return "<1%" }
        return "\(Int(percent.rounded()))%"
    }

    static func memory(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .memory)
    }
}

/// The colored glyph and two lines at the top of the panel.
struct PanelHeader: View {
    let snapshot: NodeSnapshot

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(snapshot.tone.gradient)
                Image(systemName: snapshot.symbol)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(snapshot.title).font(.headline)
                Text(snapshot.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }
}

/// A titled group of rows on a faint card.
struct PanelSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 2)
            VStack(alignment: .leading, spacing: 7) {
                content
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.05)))
        }
    }
}

struct InfoRow: View {
    let symbol: String
    let label: String
    let value: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .frame(width: 16)
                .foregroundStyle(.secondary)
            Text(label)
            Spacer(minLength: 12)
            Text(value)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .font(.callout)
    }
}

/// A full-width row that highlights like a menu item.
struct MenuRow: View {
    let title: String
    let symbol: String
    var shortcut: String?
    var disabled = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .frame(width: 18)
                    .foregroundStyle(highlighted ? Color.white : Color.secondary)
                Text(title)
                Spacer(minLength: 0)
                if let shortcut {
                    Text(shortcut).foregroundStyle(highlighted ? Color.white.opacity(0.8) : Color.secondary)
                }
            }
            .foregroundStyle(highlighted ? Color.white : disabled ? Color.secondary : Color.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(highlighted ? Color.accentColor : .clear))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .onHover { hovering = $0 }
    }

    private var highlighted: Bool { hovering && !disabled }
}

/// A colored note with what went wrong or what the node waits for, and
/// what to do about it.
struct Callout {
    struct Action {
        let title: String
        let run: () -> Void
    }

    let tone: Color
    let symbol: String
    let text: String
    var actions: [Action] = []
}

struct CalloutView: View {
    let callout: Callout

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: callout.symbol).foregroundStyle(callout.tone)
                Text(callout.text)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !callout.actions.isEmpty {
                HStack(spacing: 8) {
                    ForEach(callout.actions.indices, id: \.self) { index in
                        Button(callout.actions[index].title, action: callout.actions[index].run)
                            .controlSize(.small)
                    }
                }
                .padding(.leading, 24)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(callout.tone.opacity(0.12)))
    }
}

/// How the panel and the menu bar item describe a snapshot.
extension NodeSnapshot {
    var title: String {
        switch status {
        case .notInstalled: "Not set up"
        case .stopped: "Node stopped"
        case .notConnected: "Node not responding"
        case .waiting(let wait): wait.isClosed ? "Pairing ended" : "Waiting for the server"
        case .keyRejected: "Removed from the server"
        case .draining: "Finishing streams"
        case .running:
            if jobs.total == 0 {
                "Ready"
            } else if jobs.trickplay + jobs.other == 0 {
                // Video, audio and remux jobs are each a stream someone plays.
                jobs.total == 1 ? "Converting 1 stream" : "Converting \(jobs.total) streams"
            } else {
                jobs.total == 1 ? "Working on 1 job" : "Working on \(jobs.total) jobs"
            }
        }
    }

    var subtitle: String {
        guard status != .notInstalled else { return "This Mac isn't a Silo node yet" }
        if let host = server?.host() { return "Transcode node for \(host)" }
        return "Silo transcode node"
    }

    var symbol: String {
        switch status {
        case .notInstalled: "plus"
        case .stopped: "pause.fill"
        case .notConnected: "exclamationmark"
        case .waiting: "hourglass"
        case .keyRejected: "xmark"
        case .draining: "arrow.down.to.line"
        case .running:
            if jobs.total > 0 { "play.fill" } else if foldersUnreadable { "exclamationmark" } else { "checkmark" }
        }
    }

    var tone: Color {
        switch status {
        case .notInstalled: .gray
        case .stopped, .notConnected, .waiting: .orange
        case .keyRejected: .red
        case .draining: .blue
        case .running:
            if jobs.total > 0 { .blue } else if foldersUnreadable { .orange } else { .green }
        }
    }

    @MainActor
    func callout(_ actions: PanelActions) -> Callout? {
        switch status {
        case .notInstalled:
            return nil
        case .running:
            guard foldersUnreadable, let folders = sharedFolders else { return nil }
            let showFolders: [Callout.Action] = server == nil ? [] : [.init(title: "Show Folders in Silo", run: actions.openAdmin)]
            if folders.denied > 0 {
                // Asked once; after "Don't Allow" macOS never asks again.
                let text = folders.denied == 1
                    ? "macOS doesn't let the node read a shared folder. Turn on Network Volumes for “silo” in Privacy & Security › Files & Folders."
                    : "macOS doesn't let the node read \(folders.denied) shared folders. Turn on Network Volumes for “silo” in Privacy & Security › Files & Folders."
                return Callout(tone: .orange, symbol: "lock.trianglebadge.exclamationmark", text: text,
                               actions: [.init(title: "Open Settings", run: actions.openPrivacySettings)] + showFolders)
            }
            let text = folders.missing == 1
                ? "A shared folder the node reads media from isn't connected. Titles in it play on another node until you connect the share again."
                : "\(folders.missing) shared folders the node reads media from aren't connected. Titles in them play on another node until you connect the shares again."
            return Callout(tone: .orange, symbol: "externaldrive.badge.exclamationmark", text: text, actions: showFolders)
        case .stopped:
            return Callout(tone: .orange, symbol: "pause.circle.fill",
                           text: "The node isn't running, so Silo can't send video to this Mac.",
                           actions: [.init(title: "Start Node", run: actions.start)])
        case .notConnected:
            return Callout(tone: .orange, symbol: "exclamationmark.triangle.fill",
                           text: "The node is running but doesn't answer yet. It may still be starting; the log shows what it's doing.",
                           actions: [.init(title: "Show Log", run: actions.showLog), .init(title: "Restart Node", run: actions.restart)])
        case .waiting(let wait):
            let text = wait.isClosed ? wait.explanation : wait.explanation + " Silo keeps checking for an hour after pairing."
            return Callout(tone: .orange, symbol: "hourglass", text: text,
                           actions: [.init(title: "Set Up Again…", run: actions.openSetup)])
        case .keyRejected:
            return Callout(tone: .red, symbol: "xmark.octagon.fill",
                           text: "The server no longer accepts this node. It was deleted in Admin › Nodes, or its key changed.",
                           actions: [.init(title: "Set Up Again…", run: actions.openSetup)])
        case .draining:
            return Callout(tone: .blue, symbol: "arrow.down.to.line.circle.fill",
                           text: "The node finishes its current streams. Silo sends it no new work until it's enabled again in Admin › Nodes.")
        }
    }
}

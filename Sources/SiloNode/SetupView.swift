import AppKit
import SwiftUI

/// Setup: the pairing text from Admin > Nodes > Add a Mac, pasted here, then
/// the pairing's steps as they run. The window names the server the text
/// points at, and nothing is downloaded until the person confirms it, since
/// pasted text can come from anywhere.
struct SetupView: View {
    let runner: PairingRunner
    let close: () -> Void
    let finished: () -> Void
    @State private var text: String
    @State private var confirming: PairingText?

    init(runner: PairingRunner, text: String = "", close: @escaping () -> Void, finished: @escaping () -> Void) {
        self.runner = runner
        self.close = close
        self.finished = finished
        _text = State(initialValue: text)
    }

    private var pairing: PairingText? { PairingText(text) }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            header
            if runner.phase == .idle {
                form
            } else {
                StepList(runner: runner)
                outcome
            }
            buttons
        }
        .padding(.horizontal, 28)
        .padding(.top, 34)
        .padding(.bottom, 22)
        .frame(width: 500)
        .confirmationDialog(confirmTitle, isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
                            titleVisibility: .visible) {
            Button("Install and Run") {
                guard let pairing = confirming else { return }
                confirming = nil
                Task {
                    await runner.pair(pairing)
                    finished()
                }
            }
            Button("Cancel", role: .cancel) { confirming = nil }
        } message: {
            Text("Silo Node will download software from this server and run it on this Mac. Continue only if you copied this text from your own Silo server's Admin page.")
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 16) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 4) {
                Text(headerTitle)
                    .font(.title2.weight(.semibold))
                Text(headerSubtitle)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var headerTitle: String {
        switch runner.phase {
        case .idle: "Add this Mac to Silo"
        case .running: "Adding this Mac to \(runner.server)"
        case .succeeded: "This Mac is a Silo node"
        case .waiting(let wait): wait.isClosed ? "The pairing ended" : "Almost there"
        case .failed: "This Mac wasn't added"
        }
    }

    private var headerSubtitle: String {
        switch runner.phase {
        case .idle: "This Mac converts video for your Silo server with its built-in media engine, whenever a device needs it."
        case .running: "This takes about a minute. You can close this window; setup keeps going."
        case .succeeded: "Silo can send video to this Mac now. The menu bar shows what it's doing."
        case .waiting: "The node is installed and running, but the server hasn't enabled it yet."
        case .failed: "Fix what the note below describes, then try again."
        }
    }

    // MARK: Form

    private var form: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                NumberedStep(number: 1, text: "In Silo, open **Admin › Nodes** and choose **Add a Mac**.")
                NumberedStep(number: 2, text: "Copy the pairing text it shows.")
                NumberedStep(number: 3, text: "Paste it below.")
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Pairing text").font(.callout.weight(.medium))
                    Spacer()
                    Button {
                        if let pasted = NSPasteboard.general.string(forType: .string) { text = pasted }
                    } label: {
                        Label("Paste", systemImage: "doc.on.clipboard")
                    }
                    .controlSize(.small)
                }
                if let pairing {
                    PairingCard(pairing: pairing) { text = "" }
                } else {
                    TextField("Pairing text", text: $text, prompt: Text(verbatim: "silo-pair:v1:…"), axis: .vertical)
                        .labelsHidden()
                        .textFieldStyle(.plain)
                        .font(.system(.callout, design: .monospaced))
                        .lineLimit(3, reservesSpace: true)
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color(nsColor: .textBackgroundColor)))
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color(nsColor: .separatorColor)))
                    if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Label("This isn't pairing text from Silo. Copy it again from Add a Mac.", systemImage: "xmark.octagon.fill")
                            .font(.callout)
                            .foregroundStyle(.red)
                            .padding(.top, 2)
                    }
                }
            }
        }
    }

    // MARK: Outcome

    @ViewBuilder
    private var outcome: some View {
        switch runner.phase {
        case .succeeded(let message):
            OutcomeNote(symbol: "checkmark.seal.fill", tone: .green, text: message)
        case .waiting(let wait):
            OutcomeNote(symbol: "hourglass", tone: .orange,
                        text: wait.isClosed ? wait.explanation
                            : wait.explanation + " Silo keeps checking for the next hour, and the menu bar shows when the node is ready.")
        case .failed(let message, _):
            OutcomeNote(symbol: "exclamationmark.triangle.fill", tone: .red, text: message)
        case .idle, .running:
            EmptyView()
        }
    }

    // MARK: Buttons

    private var buttons: some View {
        HStack {
            Spacer()
            switch runner.phase {
            case .idle:
                Button("Cancel", action: close)
                // No default action: Return must not start an install.
                Button(pairing.map { "Add This Mac to \($0.core.host() ?? "Silo")" } ?? "Add This Mac") { confirming = pairing }
                    .buttonStyle(.borderedProminent)
                    .disabled(pairing == nil)
            case .running:
                Button("Close", action: close)
            case .succeeded, .waiting:
                Button("Done", action: close).keyboardShortcut(.defaultAction)
            case .failed:
                Button("Close", action: close)
                Button("Try Again") { runner.reset() }.keyboardShortcut(.defaultAction)
            }
        }
        .controlSize(.large)
    }

    private var confirmTitle: String {
        "Install the Silo node from \(confirming?.core.host() ?? "this server")?"
    }
}

/// Pasted pairing text, read: the server it names and how the connection is
/// protected, in place of the long token itself.
private struct PairingCard: View {
    let pairing: PairingText
    let clear: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(.title3)
                .foregroundStyle(.green)
            VStack(alignment: .leading, spacing: 4) {
                Text("Pairing for \(pairing.core.host() ?? pairing.core.absoluteString)")
                    .font(.body.weight(.medium))
                connection
                    .font(.callout)
            }
            Spacer(minLength: 0)
            Button("Clear", action: clear)
                .controlSize(.small)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.05)))
    }

    @ViewBuilder
    private var connection: some View {
        if pairing.spki != nil {
            Label("Encrypted, and the server's key is checked", systemImage: "lock.shield.fill").foregroundStyle(.green)
        } else if pairing.isUnencrypted {
            Label("Not encrypted. Pair only on a network you trust.", systemImage: "lock.open.fill").foregroundStyle(.orange)
        } else {
            Label("Encrypted", systemImage: "lock.fill").foregroundStyle(.green)
        }
    }
}

/// The pairing's steps, each done, running, waiting, failed or still to come.
private struct StepList: View {
    let runner: PairingRunner

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            ForEach(PairingRunner.Step.allCases, id: \.self) { step in
                let state = state(of: step)
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    StepIcon(state: state)
                        .frame(width: 18)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(step.title)
                            .foregroundStyle(state == .pending ? .secondary : .primary)
                        if state == .running, let note = runner.note {
                            Text(note)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.04)))
    }

    private func state(of step: PairingRunner.Step) -> StepIcon.State {
        switch runner.phase {
        case .idle: .pending
        case .running(let current): step < current ? .done : step == current ? .running : .pending
        case .succeeded: .done
        case .waiting: step < .confirm ? .done : .waiting
        case .failed(_, let at): step < at ? .done : step == at ? .failed : .pending
        }
    }
}

private struct StepIcon: View {
    enum State {
        case pending, running, done, waiting, failed
    }

    let state: State

    var body: some View {
        switch state {
        case .pending: Image(systemName: "circle").foregroundStyle(.tertiary)
        case .running: ProgressView().controlSize(.small)
        case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .waiting: Image(systemName: "hourglass.circle.fill").foregroundStyle(.orange)
        case .failed: Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
        }
    }
}

private struct NumberedStep: View {
    let number: Int
    let text: LocalizedStringKey

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(number)")
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 18, height: 18)
                .background(Circle().fill(Color.accentColor))
            Text(text)
        }
    }
}

private struct OutcomeNote: View {
    let symbol: String
    let tone: Color
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(tone)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(tone.opacity(0.12)))
    }
}

/// The setup window, made when it opens and released when it closes. The
/// pairing it runs outlives the window, so closing it mid-setup loses
/// nothing.
@MainActor
final class SetupWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let runner = PairingRunner()
    private let monitor: NodeMonitor

    init(monitor: NodeMonitor) {
        self.monitor = monitor
    }

    func show() {
        if window == nil {
            runner.reset()
            let view = SetupView(runner: runner, close: { [weak self] in self?.window?.performClose(nil) },
                                 finished: { [weak monitor] in monitor?.refreshSoon() })
            let controller = NSHostingController(rootView: view)
            controller.sizingOptions = .preferredContentSize
            let window = NSWindow(contentViewController: controller)
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.title = "Set Up Silo Node"
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            self.window = window
        }
        NSApplication.shared.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
    }
}

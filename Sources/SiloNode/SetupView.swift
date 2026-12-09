import SwiftUI

/// Setup: the pairing text from Admin > Nodes > Add a Mac, pasted here. The
/// window names the server the text points at, and nothing is downloaded
/// until the person confirms it, since pasted text can come from anywhere.
struct SetupView: View {
    static let windowID = "setup"

    @Binding var pairingText: String
    let monitor: NodeMonitor
    @State private var runner = PairingRunner()
    @State private var confirming: PairingText?

    private var pairing: PairingText? { PairingText(pairingText) }

    var body: some View {
        Form {
            Section("Pairing") {
                TextField("Pairing text", text: $pairingText,
                          prompt: Text("Paste the pairing text from Admin > Nodes > Add a Mac"), axis: .vertical)
                    .labelsHidden()
                    .multilineTextAlignment(.leading)
                    .font(.body.monospaced())
                    .lineLimit(3...6)
                    .disabled(runner.isRunning)
                if let pairing {
                    LabeledContent("Server", value: pairing.core.host() ?? pairing.core.absoluteString)
                    if pairing.isUnencrypted {
                        Text("This connection isn't encrypted. Pair only on a network you trust.")
                            .foregroundStyle(.orange)
                    }
                } else if !pairingText.isEmpty {
                    Text("This isn't pairing text from Silo. Copy it again from Add a Mac.")
                        .foregroundStyle(.red)
                }
            }
            if runner.phase != .idle {
                Section {
                    switch runner.phase {
                    case .running(let message):
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(message)
                        }
                    case .succeeded(let message):
                        Label(message, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    case .waiting(let wait):
                        Label {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Silo Node is installed, but the server hasn't enabled it yet.")
                                Text(wait.explanation).foregroundStyle(.secondary)
                                if !wait.isClosed {
                                    Text("The server keeps checking for the next hour, and the menu bar shows when the node is ready.")
                                        .foregroundStyle(.secondary)
                                }
                            }
                        } icon: {
                            Image(systemName: "hourglass").foregroundStyle(.orange)
                        }
                    case .failed(let message):
                        Label(message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    case .idle:
                        EmptyView()
                    }
                }
            }
            Section {
                // No default action: Return must not start an install.
                Button(addLabel) { confirming = pairing }
                    .disabled(pairing == nil || runner.isRunning)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .confirmationDialog(confirmTitle, isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
                            titleVisibility: .visible) {
            Button("Install and Run") {
                guard let pairing = confirming else { return }
                confirming = nil
                Task {
                    await runner.pair(pairing)
                    await monitor.refresh()
                }
            }
            Button("Cancel", role: .cancel) { confirming = nil }
        } message: {
            Text("Silo Node will download software from this server and run it on this Mac. Continue only if you copied this text from your own Silo server's Admin page.")
        }
    }

    private var confirmTitle: String {
        "Install the Silo node from \(confirming?.core.host() ?? "this server")?"
    }

    private var addLabel: String {
        if let host = pairing?.core.host() { return "Add This Mac to \(host)" }
        return "Add This Mac"
    }
}

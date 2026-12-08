import SwiftUI

/// Setup: the pairing text from Admin > Nodes > Add a Mac, pasted here. The
/// window names the server the text points at, and nothing is downloaded
/// until the person confirms it, since pasted text can come from anywhere.
struct SetupView: View {
    static let windowID = "setup"

    @Binding var pairingText: String
    let monitor: NodeMonitor
    @State private var runner = PairingRunner()

    private var pairing: PairingText? { PairingText(pairingText) }

    var body: some View {
        Form {
            Section("Pairing") {
                TextField("Paste the pairing text from Admin > Nodes > Add a Mac", text: $pairingText, axis: .vertical)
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
                    case .failed(let message):
                        Label(message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    case .idle:
                        EmptyView()
                    }
                }
            }
            Section {
                Button(addLabel) {
                    guard let pairing else { return }
                    Task {
                        await runner.pair(pairing)
                        await monitor.refresh()
                    }
                }
                .disabled(pairing == nil || runner.isRunning)
                .keyboardShortcut(.defaultAction)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
    }

    private var addLabel: String {
        if let host = pairing?.core.host() { return "Add This Mac to \(host)" }
        return "Add This Mac"
    }
}

import SwiftUI

/// Setup: the pairing text from Admin > Nodes > Add a Mac, pasted here. The
/// window names the server the text points at before anything is downloaded,
/// since pasted text can come from anywhere. Installing from it waits on the
/// server's pairing routes; until then the window says how to add the node by
/// hand.
struct SetupView: View {
    static let windowID = "setup"

    @Binding var pairingText: String

    private var pairing: PairingText? { PairingText(pairingText) }

    var body: some View {
        Form {
            Section("Pairing") {
                TextField("Paste the pairing text from Admin > Nodes > Add a Mac", text: $pairingText, axis: .vertical)
                    .font(.body.monospaced())
                    .lineLimit(3...6)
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
            Section {
                Text("This version can't pair with a server yet. To add this Mac now, follow \"Run Silo Server on a Mac\" in the Silo manual.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
    }
}

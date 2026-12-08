import SwiftUI

/// Setup: the pairing from Admin > Nodes > Add a Mac, opened as a link on
/// this Mac or pasted as text. Installing from it waits on the server's
/// pairing routes; until then the window says how to add the node by hand.
struct SetupView: View {
    static let windowID = "setup"

    @Binding var pairingText: String

    private var pairing: PairingLink? { PairingLink(pairingText) }

    var body: some View {
        Form {
            Section("Pairing") {
                TextField("Paste the pairing text from Admin > Nodes > Add a Mac", text: $pairingText, axis: .vertical)
                    .font(.body.monospaced())
                    .lineLimit(3...6)
                if let pairing {
                    LabeledContent("Server", value: pairing.core.host() ?? pairing.core.absoluteString)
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

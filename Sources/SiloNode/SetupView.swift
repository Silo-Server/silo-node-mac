import SwiftUI

/// First-run setup: pick the server, then enter the pairing code that
/// Admin > Nodes > Add a Mac shows. Pairing itself waits on the server's
/// pairing routes (silo-server design "Mac transcode node", §1); until a
/// server offers them the window explains how to add the node by hand.
struct SetupView: View {
    static let windowID = "setup"

    let browser: ServerBrowser
    @State private var selectedServer: URL?
    @State private var typedAddress = ""
    @State private var pairingCode = ""

    var body: some View {
        Form {
            Section("Server") {
                if browser.servers.isEmpty {
                    Text("Looking for Silo servers on this network…")
                        .foregroundStyle(.secondary)
                } else {
                    Picker("Found on this network", selection: $selectedServer) {
                        ForEach(browser.servers) { server in
                            Text("\(server.name) (\(server.url.host() ?? ""))").tag(Optional(server.url))
                        }
                    }
                    .pickerStyle(.radioGroup)
                }
                TextField("Or enter the address Admin shows", text: $typedAddress, prompt: Text("http://192.168.1.10:8090"))
            }
            Section("Pairing code") {
                TextField("Code from Admin > Nodes > Add a Mac", text: $pairingCode)
                    .font(.body.monospaced())
            }
            Section {
                Text("This version can't pair with a server yet. To add this Mac now, follow \"Run Silo Server on a Mac\" in the Silo manual.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .onAppear { browser.start() }
        .onDisappear { browser.stop() }
    }
}

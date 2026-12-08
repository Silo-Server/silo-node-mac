import Foundation

/// A pairing from Admin > Nodes > Add a Mac: the server address the Mac uses,
/// the pairing's public ID, the one-time secret, and the SHA-256 of the node
/// binary the server will serve for it. Admin shows it as a link that opens
/// this app (`silonode://pair?core=…&id=…&sha256=…#<secret>`) and as the same
/// text to copy and paste on another computer.
///
/// The digest comes from the admin page, not from the download, so a binary
/// altered on the way over plain HTTP fails the check.
struct PairingLink: Equatable, Sendable {
    let core: URL
    let id: String
    let sha256: String
    let secret: String

    init?(_ text: String) {
        guard let components = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              components.scheme == "silonode", components.host == "pair",
              let items = components.queryItems,
              let coreText = items.first(where: { $0.name == "core" })?.value,
              let core = URL(string: coreText), let scheme = core.scheme?.lowercased(),
              scheme == "http" || scheme == "https", core.host() != nil,
              let id = items.first(where: { $0.name == "id" })?.value, !id.isEmpty,
              let sha256 = items.first(where: { $0.name == "sha256" })?.value?.lowercased(),
              sha256.count == 64, sha256.allSatisfy(\.isHexDigit),
              let secret = components.fragment, !secret.isEmpty else { return nil }
        self.core = core
        self.id = id
        self.sha256 = sha256
        self.secret = secret
    }

    /// Where the node binary for this pairing is downloaded from.
    var binaryURL: URL {
        core.appending(path: "api/v2/node-pairings/\(id)/binary")
    }

    /// The argument `silo node install --pair` takes: the pairing URL on the
    /// server, with the secret in the fragment.
    var installArgument: String {
        core.appending(path: "pair/\(id)").absoluteString + "#" + secret
    }
}

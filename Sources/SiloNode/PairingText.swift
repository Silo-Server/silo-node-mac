import Foundation

/// A pairing from Admin > Nodes > Add a Mac, copied as one line:
/// `silo-pair:v1:<base64url JSON>`. The same text is what the pasted Terminal
/// command hands `silo node install --pair`, so the app and the command share
/// one format (silo-server design "Mac transcode node", §1).
///
/// It carries the server address the Mac uses, the pairing's public ID, the
/// one-time secret, the SHA-256 of the node binary the server serves for it,
/// and, for a direct address, the pin of the key the server presents over
/// TLS. The digest and pin come from the admin page, not from the download,
/// so a binary or server swapped on the network fails the check.
struct PairingText: Equatable, Sendable {
    static let prefix = "silo-pair:v1:"

    let core: URL
    let id: String
    let sha256: String
    let spki: String?
    let secret: String
    /// The text as given, written unchanged to the stdin of
    /// `silo node install --pair -`. It holds the secret, so never put it in
    /// arguments or logs.
    let raw: String

    private struct Payload: Decodable {
        let core: String
        let id: String
        let sha256: String
        let spki: String?
        let secret: String
    }

    init?(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix(Self.prefix),
              let json = Self.base64URLDecode(String(trimmed.dropFirst(Self.prefix.count))),
              let payload = try? JSONDecoder().decode(Payload.self, from: json),
              let core = URL(string: payload.core), let scheme = core.scheme?.lowercased(),
              scheme == "http" || scheme == "https", core.host() != nil,
              !payload.id.isEmpty, !payload.secret.isEmpty else { return nil }
        let digest = payload.sha256.lowercased()
        guard digest.count == 64, digest.allSatisfy(\.isHexDigit) else { return nil }
        self.core = core
        id = payload.id
        sha256 = digest
        spki = payload.spki.flatMap { $0.isEmpty ? nil : $0 }
        secret = payload.secret
        raw = trimmed
    }

    /// Where the node binary for this pairing is downloaded from.
    var binaryURL: URL {
        var components = URLComponents(url: core.appending(path: "api/v2/node-pairings/\(id)/binary"),
                                       resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "sha256", value: sha256)]
        return components?.url ?? core
    }

    /// Plain HTTP with no pin: what the confirmation warns about.
    var isUnencrypted: Bool { core.scheme?.lowercased() == "http" && spki == nil }

    private static func base64URLDecode(_ text: String) -> Data? {
        var base64 = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        return Data(base64Encoded: base64)
    }
}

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
    /// The text for the stdin of `silo node install --pair -`, written from
    /// the fields read here. It holds the secret, so never put it in arguments
    /// or logs.
    ///
    /// The installer reads it with Go's JSON parser, which ignores case in
    /// field names and keeps the last of two fields with one name. Handing it
    /// the text as pasted would let `core` name one server in the confirmation
    /// and `Core` another to pair with.
    let installerText: String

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
              let fields = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              // Silo writes every name in lowercase ASCII.
              fields.keys.allSatisfy({ $0.allSatisfy { $0.isASCII && !$0.isUppercase } }),
              let read = try? JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys]),
              let payload = try? JSONDecoder().decode(Payload.self, from: read),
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
        installerText = Self.prefix + Self.base64URLEncode(read)
    }

    /// Where the node binary for this pairing is downloaded from. With a
    /// pinned server that is plain HTTP on the same port: the digest from
    /// Admin, not the connection, is what proves the file.
    var binaryURL: URL {
        var components = URLComponents(url: core.appending(path: "api/v2/node-pairings/\(id)/binary"),
                                       resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "sha256", value: sha256)]
        if spki != nil, core.scheme?.lowercased() == "https" {
            components?.scheme = "http"
            components?.port = core.port ?? 443
        }
        return components?.url ?? core
    }

    /// Plain HTTP with no pin: what the confirmation warns about.
    var isUnencrypted: Bool { core.scheme?.lowercased() == "http" && spki == nil }

    private static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func base64URLDecode(_ text: String) -> Data? {
        var base64 = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        return Data(base64Encoded: base64)
    }
}

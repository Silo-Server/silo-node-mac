import Foundation
import Testing
@testable import Silo_Node

/// The pairing text carries the digest the downloaded binary is checked
/// against, so text missing or mangling any part must not parse.
struct PairingTextTests {
    let digest = String(repeating: "ab", count: 32)

    func encode(_ object: [String: String]) -> String {
        encode(json: String(decoding: try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]), as: UTF8.self))
    }

    func encode(json: String) -> String {
        let base64 = Data(json.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return PairingText.prefix + base64
    }

    @Test func parsesTextFromAdmin() throws {
        let text = encode(["core": "https://192.0.2.10:8090/silo", "id": "p123", "sha256": digest.uppercased(),
                           "spki": "n4bQ", "secret": "s3cret"])
        let pairing = try #require(PairingText("  \(text)\n"))
        #expect(pairing.sha256 == digest)
        #expect(pairing.spki == "n4bQ")
        #expect(!pairing.isUnencrypted)
        #expect(pairing.installerText == text)
        #expect(pairing.binaryURL.absoluteString
            == "http://192.0.2.10:8090/silo/api/v2/node-pairings/p123/binary?sha256=\(digest)")
    }

    /// The installer keeps a pinned server's port, 443 when the address names
    /// none, so the download must not fall back to HTTP's own port 80.
    @Test func downloadsFromThePortTheInstallerUses() throws {
        let base = ["core": "https://192.0.2.10", "id": "p1", "sha256": digest, "secret": "s"]
        let pinned = try #require(PairingText(encode(base.merging(["spki": "n4bQ"]) { $1 })))
        #expect(pinned.binaryURL.absoluteString == "http://192.0.2.10:443/api/v2/node-pairings/p1/binary?sha256=\(digest)")
        let unpinned = try #require(PairingText(encode(base)))
        #expect(unpinned.binaryURL.absoluteString == "https://192.0.2.10/api/v2/node-pairings/p1/binary?sha256=\(digest)")
    }

    @Test func refusesIncompleteText() {
        let base = ["core": "http://host:8090", "id": "p1", "sha256": digest, "secret": "s"]
        #expect(PairingText(encode(base)) != nil)
        #expect(PairingText(encode(base))?.isUnencrypted == true)
        for key in ["core", "id", "sha256", "secret"] {
            var broken = base
            broken.removeValue(forKey: key)
            #expect(PairingText(encode(broken)) == nil, "missing \(key)")
        }
        #expect(PairingText(encode(base.merging(["sha256": "abc"]) { $1 })) == nil)
        #expect(PairingText(encode(base.merging(["core": "file:///etc"]) { $1 })) == nil)
        #expect(PairingText("silo-pair:v2:" + encode(base).dropFirst(PairingText.prefix.count)) == nil)
    }

    /// The installer reads the pairing with Go's JSON parser, which ignores
    /// case in field names and keeps the last of two fields with one name.
    /// Text the two could read differently would have the person confirm one
    /// server and the installer pair with another.
    @Test func installerReadsTheServerTheAppShows() throws {
        let fields = #""core":"http://192.0.2.10","id":"p1","sha256":"\#(digest)","secret":"s""#
        #expect(PairingText(encode(json: "{\(fields)}")) != nil)
        for name in ["Core", "CORE", "SPKI", "\u{17F}ecret"] {
            #expect(PairingText(encode(json: #"{\#(fields),"\#(name)":"http://192.0.2.66"}"#)) == nil, "\(name)")
        }

        let twice = try #require(PairingText(encode(json: #"{\#(fields),"core":"http://192.0.2.66"}"#)))
        let sent = try #require(PairingText.base64URLDecode(String(twice.installerText.dropFirst(PairingText.prefix.count))))
        #expect(String(decoding: sent, as: UTF8.self).components(separatedBy: #""core""#).count == 2)
        #expect(PairingText(twice.installerText)?.core == twice.core)
    }
}

import Foundation
import Testing
@testable import Silo_Node

/// The pairing text carries the digest the downloaded binary is checked
/// against, so text missing or mangling any part must not parse.
struct PairingTextTests {
    let digest = String(repeating: "ab", count: 32)

    func encode(_ object: [String: String]) -> String {
        let data = try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        let base64 = data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return PairingText.prefix + base64
    }

    @Test func parsesTextFromAdmin() throws {
        let text = encode(["core": "https://192.168.1.10:8090/silo", "id": "p123", "sha256": digest.uppercased(),
                           "spki": "n4bQ", "secret": "s3cret"])
        let pairing = try #require(PairingText("  \(text)\n"))
        #expect(pairing.sha256 == digest)
        #expect(pairing.spki == "n4bQ")
        #expect(!pairing.isUnencrypted)
        #expect(pairing.raw == text)
        #expect(pairing.binaryURL.absoluteString
            == "https://192.168.1.10:8090/silo/api/v2/node-pairings/p123/binary?sha256=\(digest)")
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
}

import Foundation
import Testing
@testable import Silo_Node

/// The pairing link carries the digest the downloaded binary is checked
/// against, so a link missing or mangling any part must not parse.
struct PairingLinkTests {
    let digest = String(repeating: "ab", count: 32)

    @Test func parsesALinkFromAdmin() throws {
        let text = "silonode://pair?core=http%3A%2F%2F192.168.1.10%3A8090%2Fsilo&id=p123&sha256=\(digest.uppercased())#s3cret"
        let link = try #require(PairingLink(text))
        #expect(link.core == URL(string: "http://192.168.1.10:8090/silo"))
        #expect(link.sha256 == digest)
        #expect(link.binaryURL.absoluteString == "http://192.168.1.10:8090/silo/api/v2/node-pairings/p123/binary")
        #expect(link.installArgument == "http://192.168.1.10:8090/silo/pair/p123#s3cret")
    }

    @Test(arguments: [
        "silonode://pair?core=http%3A%2F%2Fhost%3A8090&id=p1&sha256=DIGEST",          // no secret
        "silonode://pair?core=http%3A%2F%2Fhost%3A8090&id=p1&sha256=abc#s",           // short digest
        "silonode://pair?core=file%3A%2F%2F%2Fetc&id=p1&sha256=DIGEST#s",             // not http
        "https://example.com/pair?core=http%3A%2F%2Fhost&id=p1&sha256=DIGEST#s",       // wrong scheme
        "silonode://pair?core=http%3A%2F%2Fhost%3A8090&sha256=DIGEST#s",              // no id
    ])
    func refusesIncompleteLinks(_ template: String) {
        #expect(PairingLink(template.replacingOccurrences(of: "DIGEST", with: digest)) == nil)
    }
}

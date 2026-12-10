import Foundation
import Security
import Testing
@testable import Silo_Node

/// The app must refuse to execute a downloaded node binary unless it carries a
/// valid Apple Developer ID signature from Silo Media L.L.C. with the node's
/// identifier and hardened runtime enabled.
struct CodeSignatureVerifierTests {
    @Test func siloRequirementParsesCleanly() {
        var requirement: SecRequirement?
        let status = SecRequirementCreateWithString(CodeSignatureVerifier.siloNodeRequirement as CFString, [], &requirement)
        #expect(status == errSecSuccess)
        #expect(requirement != nil)
    }

    @Test func rejectsAppleSystemBinaryAgainstSiloRequirement() {
        let verifier = CodeSignatureVerifier()
        let error = #expect(throws: CodeSignatureVerifier.Failure.self) {
            try verifier.verify(binary: URL(fileURLWithPath: "/bin/ls"))
        }
        if case .untrusted = error {
            // Expected: /bin/ls is signed by Apple, not Silo's Developer ID.
        } else {
            Issue.record("expected .untrusted, got \(String(describing: error))")
        }
    }

    @Test func rejectsAdHocSignedBinary() throws {
        let tempDir = FileManager.default.temporaryDirectory.appending(path: "silo-sig-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let copy = tempDir.appending(path: "silo")
        try FileManager.default.copyItem(at: URL(fileURLWithPath: "/bin/ls"), to: copy)

        let sign = Process()
        sign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        sign.arguments = ["--force", "--sign", "-", "--identifier", CodeSignatureVerifier.siloNodeIdentifier, "--options", "runtime", copy.path]
        try sign.run()
        sign.waitUntilExit()
        #expect(sign.terminationStatus == 0)

        let verifier = CodeSignatureVerifier()
        let error = #expect(throws: CodeSignatureVerifier.Failure.self) {
            try verifier.verify(binary: copy)
        }
        if case .untrusted = error {
            // Expected: ad hoc signature does not chain to Silo's Developer ID.
        } else {
            Issue.record("expected .untrusted, got \(String(describing: error))")
        }
    }

    @Test func acceptsBinaryMatchingRequirement() throws {
        // Positive-path verification that works on CI runners without Silo's
        // Developer ID certificate: Apple's own /bin/ls satisfies `anchor apple`.
        let verifier = CodeSignatureVerifier(
            requirement: #"anchor apple and identifier "com.apple.ls""#,
            requireHardenedRuntime: false
        )
        try verifier.verify(binary: URL(fileURLWithPath: "/bin/ls"))
    }

    @Test func rejectsTamperedBinaryEvenForMatchingRequirement() throws {
        let tempDir = FileManager.default.temporaryDirectory.appending(path: "silo-tamper-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let copy = tempDir.appending(path: "ls")
        try FileManager.default.copyItem(at: URL(fileURLWithPath: "/bin/ls"), to: copy)
        let handle = try FileHandle(forUpdating: copy)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data([0x00, 0xFF, 0x42]))
        try handle.close()

        let verifier = CodeSignatureVerifier(
            requirement: #"anchor apple and identifier "com.apple.ls""#,
            requireHardenedRuntime: false
        )
        let error = #expect(throws: CodeSignatureVerifier.Failure.self) {
            try verifier.verify(binary: copy)
        }
        if case .untrusted = error {
            // Expected: modified bytes invalidate the code signature.
        } else {
            Issue.record("expected .untrusted, got \(String(describing: error))")
        }
    }

    @Test func rejectsIdentifierMismatchOnValidSignature() {
        let verifier = CodeSignatureVerifier(
            requirement: #"anchor apple and identifier "com.apple.wrong""#,
            requireHardenedRuntime: false
        )
        let error = #expect(throws: CodeSignatureVerifier.Failure.self) {
            try verifier.verify(binary: URL(fileURLWithPath: "/bin/ls"))
        }
        if case .untrusted = error {
            // Expected: valid Apple signature with the wrong identifier fails.
        } else {
            Issue.record("expected .untrusted, got \(String(describing: error))")
        }
    }

    @Test func rejectsBinaryWithoutHardenedRuntime() throws {
        let tempDir = FileManager.default.temporaryDirectory.appending(path: "silo-runtime-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let copy = tempDir.appending(path: "silo")
        try FileManager.default.copyItem(at: URL(fileURLWithPath: "/bin/ls"), to: copy)

        let sign = Process()
        sign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        sign.arguments = ["--force", "--sign", "-", "--identifier", CodeSignatureVerifier.siloNodeIdentifier, copy.path]
        try sign.run()
        sign.waitUntilExit()
        #expect(sign.terminationStatus == 0)

        let verifier = CodeSignatureVerifier(
            requirement: #"identifier "\#(CodeSignatureVerifier.siloNodeIdentifier)""#,
            requireHardenedRuntime: true
        )
        #expect(throws: CodeSignatureVerifier.Failure.missingHardenedRuntime) {
            try verifier.verify(binary: copy)
        }
    }
}

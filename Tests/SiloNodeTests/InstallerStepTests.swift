import Foundation
import Testing
@testable import Silo_Node

/// The app shows the installer's progress from its --json lines; a line it
/// can't read must be skipped, not shown or crash the setup.
struct InstallerStepTests {
    @Test func readsProgressLines() {
        #expect(InstallerStep(#"{"step":"confirm","message":"Waiting for the server to reach this Mac…"}"#)
            == InstallerStep(step: "confirm", message: "Waiting for the server to reach this Mac…"))
        #expect(InstallerStep("Installed the Silo transcode node") == nil)
        #expect(InstallerStep(#"{"step":"log"}"#) == nil)
    }

    /// The installer's last line when the server has not enabled the node
    /// yet; the app words the wait from its state and reason.
    @Test func readsUnconfirmedLine() {
        let step = InstallerStep(#"{"message":"The node is installed, but the server has not enabled it yet.","reason":"unreachable","state":"failed","step":"unconfirmed"}"#)
        #expect(step?.step == "unconfirmed")
        #expect(step?.state == "failed")
        #expect(step?.reason == "unreachable")
    }

    /// An installer that writes more to stderr than a pipe holds must still
    /// finish, and the failure message keeps only its last lines.
    @Test func drainsLongErrorOutput() async throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "head -c 300000 /dev/zero | tr '\\0' x >&2; printf '\\nsilo node: last line\\n' >&2"]
        let stderr = Pipe()
        process.standardError = stderr
        try process.run()
        let tail = await PairingRunner.readTail(of: stderr.fileHandleForReading, keeping: 8 << 10)
        process.waitUntilExit()
        #expect(tail == "silo node: last line")
    }

    /// The pairing text holds a one-time secret, so it reaches the installer
    /// on stdin, never in its arguments, and stdin closes so it reads EOF.
    @Test(.timeLimit(.minutes(1))) func sendsPairingTextOnStdin() async throws {
        let text = "silo-pair:v1:c2VjcmV0"
        #expect(PairingRunner.installerArguments == ["node", "install", "--pair", "-", "--json"])
        // cat echoes stdin until EOF, so it finishes only once stdin closes.
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/cat")
        let stdin = Pipe()
        let stdout = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        try process.run()
        PairingRunner.send(text, to: stdin.fileHandleForWriting)
        let echoed = await PairingRunner.readTail(of: stdout.fileHandleForReading, keeping: 8 << 10)
        process.waitUntilExit()
        #expect(echoed == text)
    }
}

extension InstallerStep {
    init(step: String, message: String) {
        self.init(#"{"step":"\#(step)","message":"\#(message)"}"#)!
    }
}

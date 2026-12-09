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
}

extension InstallerStep {
    init(step: String, message: String) {
        self.init(#"{"step":"\#(step)","message":"\#(message)"}"#)!
    }
}

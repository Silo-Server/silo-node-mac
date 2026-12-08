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
}

extension InstallerStep {
    init(step: String, message: String) {
        self.init(#"{"step":"\#(step)","message":"\#(message)"}"#)!
    }
}

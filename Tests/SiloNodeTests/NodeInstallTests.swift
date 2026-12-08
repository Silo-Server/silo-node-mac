import Testing
@testable import Silo_Node

/// node.env is written by the Go installer; misreading its quoting would point
/// the app at the wrong server or port.
struct NodeInstallTests {
    @Test func parsesTheInstallersQuoting() {
        let text = """
        MODE="transcode"
        SILO_CORE_URL="http://192.168.1.10:8090/silo\\$path"
        PORT="8101"
        NOTE='has "quotes"'
        # comment

        """
        let env = NodeInstall.parseEnv(text)
        #expect(env["SILO_CORE_URL"] == "http://192.168.1.10:8090/silo$path")
        #expect(env["NOTE"] == "has \"quotes\"")
        #expect(NodeInstall().port(in: env) == 8101)
        #expect(NodeInstall().port(in: [:]) == NodeInstall.defaultPort)
    }
}

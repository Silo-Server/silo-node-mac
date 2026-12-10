import Foundation
import Testing
@testable import Silo_Node

/// node.env is written by the Go installer; misreading its quoting would point
/// the app at the wrong server or port.
struct NodeInstallTests {
    @Test func parsesTheInstallersQuoting() {
        let text = """
        MODE="transcode"
        SILO_CORE_URL="http://192.0.2.10:8090/silo\\$path"
        PORT="8101"
        NOTE='has "quotes"'
        # comment

        """
        let env = NodeInstall.parseEnv(text)
        #expect(env["SILO_CORE_URL"] == "http://192.0.2.10:8090/silo$path")
        #expect(env["NOTE"] == "has \"quotes\"")
        #expect(NodeInstall().port(in: env) == 8101)
        #expect(NodeInstall().port(in: [:]) == NodeInstall.defaultPort)
    }

    @Test func picksNewestBundledFFmpegNumerically() throws {
        let home = FileManager.default.temporaryDirectory.appending(path: "silo-ffmpeg-sort-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        let install = NodeInstall(home: home)
        for version in ["8.1.3-silo9", "8.1.3-silo10"] {
            let binDir = install.directory.appending(path: "ffmpeg-\(version)/bin", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: binDir, withIntermediateDirectories: true)
            let ffmpeg = binDir.appending(path: "ffmpeg")
            try Data("#!/bin/sh\n".utf8).write(to: ffmpeg)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: ffmpeg.path)
        }
        #expect(install.ffmpegName() == "Silo FFmpeg 8.1.3-silo10")
    }
}

import Foundation

/// The launchctl calls the app makes for the node's per-user LaunchAgent.
/// The Go installer creates and replaces the agent; the app only asks about
/// it and restarts it.
struct Launchd: Sendable {
    private var domain: String { "gui/\(getuid())" }

    /// Whether launchd has a running process for the job `label`.
    func isRunning(_ label: String) async -> Bool {
        guard let output = await ProcessRunner.run("/bin/launchctl", ["print", "\(domain)/\(label)"]),
              output.status == 0 else { return false }
        return output.stdout.contains("state = running")
    }

    /// Stops the job and starts it again at once (`kickstart -k`). The node's
    /// streams end, so callers ask first when it has jobs.
    func restart(_ label: String) async -> Bool {
        await ProcessRunner.run("/bin/launchctl", ["kickstart", "-k", "\(domain)/\(label)"])?.status == 0
    }

    /// Starts the job, loading its agent from `plist` first when launchd
    /// does not have it (after a `launchctl bootout`, say).
    func start(_ label: String, plist: URL) async -> Bool {
        if await ProcessRunner.run("/bin/launchctl", ["kickstart", "\(domain)/\(label)"])?.status == 0 { return true }
        _ = await ProcessRunner.run("/bin/launchctl", ["bootstrap", domain, plist.path])
        return await ProcessRunner.run("/bin/launchctl", ["kickstart", "\(domain)/\(label)"])?.status == 0
    }
}

/// Runs a command and collects its output.
enum ProcessRunner {
    struct Output: Sendable {
        let status: Int32
        let stdout: String
        let stderr: String
    }

    static func run(_ executable: String, _ arguments: [String]) async -> Output? {
        await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = URL(filePath: executable)
            process.arguments = arguments
            let stdout = Pipe()
            let stderr = Pipe()
            process.standardOutput = stdout
            process.standardError = stderr
            process.standardInput = FileHandle.nullDevice
            process.terminationHandler = { process in
                let out = String(decoding: stdout.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                let err = String(decoding: stderr.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                continuation.resume(returning: Output(status: process.terminationStatus, stdout: out, stderr: err))
            }
            do {
                try process.run()
            } catch {
                continuation.resume(returning: nil)
            }
        }
    }
}

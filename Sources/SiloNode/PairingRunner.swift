import CryptoKit
import Foundation
import Observation

/// Pairs this Mac from Admin's pairing text: downloads the node binary the
/// server serves for the pairing, checks it against the digest in the text and
/// Silo's Developer ID code signature, and runs its installer
/// (`silo node install --pair - --json`, the pairing text on stdin), which does
/// everything else. The installer's JSON progress lines move `phase` through
/// the steps.
@MainActor
@Observable
final class PairingRunner {
    /// The steps the setup window lists, in order.
    enum Step: Int, CaseIterable, Comparable, Sendable {
        case download, server, pair, install, confirm

        var title: String {
            switch self {
            case .download: "Download the Silo node"
            case .server: "Check the server"
            case .pair: "Pair with the server"
            case .install: "Install and start the node"
            case .confirm: "Wait for the server to reach this Mac"
            }
        }

        /// The step an installer progress line starts.
        init?(installerStep: String) {
            switch installerStep {
            case "server": self = .server
            case "redeem": self = .pair
            case "install": self = .install
            case "confirm": self = .confirm
            default: return nil
            }
        }

        static func < (lhs: Step, rhs: Step) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    enum Phase: Equatable {
        case idle
        case running(Step)
        case succeeded(String)
        /// Installed, but the server has not enabled the node yet. It keeps
        /// checking, and the menu bar shows when it is ready.
        case waiting(PairingWait)
        case failed(String, at: Step)
    }

    private(set) var phase: Phase = .idle
    /// The installer's latest note for the running step, such as which
    /// FFmpeg it set up.
    private(set) var note: String?
    /// The server being paired with, as the pairing text names it.
    private(set) var server = ""

    var isRunning: Bool {
        if case .running = phase { return true }
        return false
    }

    private let verifier: CodeSignatureVerifier
    private let session: URLSession

    init(verifier: CodeSignatureVerifier = CodeSignatureVerifier()) {
        self.verifier = verifier
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.waitsForConnectivity = false
        session = URLSession(configuration: configuration)
    }

    #if DEBUG
    /// A runner that shows `phase`, for previews.
    static func preview(_ phase: Phase, server: String, note: String? = nil) -> PairingRunner {
        let runner = PairingRunner()
        runner.phase = phase
        runner.server = server
        runner.note = note
        return runner
    }
    #endif

    /// Back to the empty form, unless a pairing is running.
    func reset() {
        guard !isRunning else { return }
        phase = .idle
        note = nil
    }

    func pair(_ pairing: PairingText) async {
        server = pairing.core.host() ?? pairing.core.absoluteString
        note = nil
        var step = Step.download
        phase = .running(step)
        do {
            // A folder of this setup's own, so no other setup can replace the
            // binary between its checks and its run. The installer copies the
            // binary into the node's own directory; a retry downloads it again.
            let folder = FileManager.default.temporaryDirectory
                .appending(path: "silo-node-\(UUID().uuidString)", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
            defer { try? FileManager.default.removeItem(at: folder) }
            let binary = try await download(pairing, into: folder)
            try await install(binary: binary, pairing: pairing) { step = $0 }
        } catch {
            phase = .failed(error.localizedDescription, at: step)
        }
    }

    /// The binary, downloaded, checked and moved into `folder`. With a pinned
    /// server the download uses plain HTTP on the same port: the digest from
    /// Admin, not the connection, is what proves the file.
    private func download(_ pairing: PairingText, into folder: URL) async throws -> URL {
        var url = pairing.binaryURL
        if pairing.spki != nil, var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           components.scheme == "https" {
            components.scheme = "http"
            url = components.url ?? url
        }
        let (temporary, response) = try await session.download(from: url)
        defer { try? FileManager.default.removeItem(at: temporary) }
        guard let http = response as? HTTPURLResponse else { throw PairingError.download("The server didn't answer.") }
        switch http.statusCode {
        case 200: break
        case 409: throw PairingError.download("The server is on another build now. Copy the pairing text again from Admin.")
        case 404: throw PairingError.download("This pairing has expired or was already used. Start Add a Mac again in Admin.")
        default: throw PairingError.download("The server answered \(http.statusCode).")
        }
        note = "Checking the download…"
        let digest = try await Task.detached(priority: .userInitiated) { try Self.sha256(of: temporary) }.value
        guard digest == pairing.sha256 else {
            throw PairingError.download("The downloaded node doesn't match the one Admin named. Nothing was installed.")
        }
        note = "Checking Silo's signature…"
        let verifier = self.verifier
        try await Task.detached(priority: .userInitiated) { try verifier.verify(binary: temporary) }.value
        let binary = folder.appending(path: "silo")
        try FileManager.default.moveItem(at: temporary, to: binary)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binary.path)
        return binary
    }

    /// SHA-256 of a file in 1 MB reads, so the check holds 1 MB, not the
    /// whole binary, in memory.
    nonisolated private static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// The installer's arguments. The pairing text holds a one-time secret,
    /// so it goes on stdin: any account on the Mac can read a process's
    /// arguments and could redeem the pairing first.
    nonisolated static let installerArguments = ["node", "install", "--pair", "-", "--json"]

    private func install(binary: URL, pairing: PairingText, reached: (Step) -> Void) async throws {
        let process = Process()
        process.executableURL = binary
        process.arguments = Self.installerArguments
        let stdin = Pipe()
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = stderr

        note = nil
        try process.run()
        Self.send(pairing.installerText, to: stdin.fileHandleForWriting)
        // Read stderr while the installer runs: an installer that writes more
        // than the pipe holds would otherwise block, and the window with it.
        let errorOutput = stderr.fileHandleForReading
        let errorTail = Task.detached { await Self.readTail(of: errorOutput, keeping: 8 << 10) }
        var wait: PairingWait?
        var finished: String?
        for try await line in stdout.fileHandleForReading.bytes.lines {
            guard let step = InstallerStep(line) else { continue }
            switch step.step {
            case "unconfirmed":
                wait = PairingWait(state: step.state ?? "", reason: step.reason)
            case "done":
                finished = step.message
            case "log":
                note = step.message
            default:
                if let next = Step(installerStep: step.step) {
                    reached(next)
                    note = nil
                    phase = .running(next)
                }
            }
        }
        let terminationStatus = await Task.detached(priority: .utility) {
            process.waitUntilExit()
            return process.terminationStatus
        }.value
        // The installer exits with an error for a person at a terminal; the
        // install itself worked, so this is a wait, not a failure.
        if let wait {
            phase = .waiting(wait)
            return
        }
        if terminationStatus != 0 {
            let errorText = await errorTail.value
            throw PairingError.install(errorText.isEmpty ? "The installer stopped with status \(terminationStatus)." : errorText)
        }
        note = nil
        phase = .succeeded(finished ?? "This Mac is now a Silo transcode node.")
    }

    /// Writes `text` and a newline to a child's stdin on a background thread,
    /// then closes it so the child reads EOF. A child that has already exited
    /// fails the write with EPIPE instead of killing the app with SIGPIPE;
    /// its exit status and stderr then say what went wrong.
    nonisolated static func send(_ text: String, to input: FileHandle) {
        let data = Data((text + "\n").utf8)
        DispatchQueue.global(qos: .userInitiated).async {
            _ = fcntl(input.fileDescriptor, F_SETNOSIGPIPE, 1)
            try? input.write(contentsOf: data)
            try? input.close()
        }
    }

    /// Everything a pipe carries until its writer closes it, read on a
    /// background thread so the writer never waits on a full pipe. Only the
    /// last `limit` bytes are kept; when it cuts, the text starts at a line.
    nonisolated static func readTail(of handle: FileHandle, keeping limit: Int) async -> String {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                var tail = Data()
                var cut = false
                while let chunk = try? handle.read(upToCount: 16 << 10), !chunk.isEmpty {
                    tail.append(chunk)
                    if tail.count > limit {
                        tail.removeFirst(tail.count - limit)
                        cut = true
                    }
                }
                if cut, let newline = tail.firstIndex(of: UInt8(ascii: "\n")) {
                    tail.removeSubrange(...newline)
                }
                continuation.resume(returning: String(decoding: tail, as: UTF8.self)
                    .trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }
    }
}

/// One JSON progress line from `silo node install --json`.
struct InstallerStep: Decodable, Equatable {
    let step: String
    let message: String
    /// The pairing state and failure code on the `unconfirmed` step.
    var state: String?
    var reason: String?

    init?(_ line: String) {
        guard let data = line.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(InstallerStep.self, from: data) else { return nil }
        self = decoded
    }
}

enum PairingError: LocalizedError {
    case download(String)
    case install(String)

    var errorDescription: String? {
        switch self {
        case .download(let message), .install(let message):
            // The installer's errors are Go errors: lowercase, for a terminal.
            let text = message.replacingOccurrences(of: "silo node: ", with: "")
            return text.prefix(1).uppercased() + text.dropFirst()
        }
    }
}

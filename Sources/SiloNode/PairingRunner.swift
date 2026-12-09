import CryptoKit
import Foundation
import Observation

/// Pairs this Mac from Admin's pairing text: downloads the node binary the
/// server serves for the pairing, checks it against the digest in the text,
/// and runs its installer (`silo node install --pair … --json`), which does
/// everything else. The installer's JSON progress lines become `progress`.
@MainActor
@Observable
final class PairingRunner {
    enum Phase: Equatable {
        case idle
        case running(String)
        case succeeded(String)
        /// Installed, but the server has not enabled the node yet. It keeps
        /// checking, and the menu shows when it is ready.
        case waiting(PairingWait)
        case failed(String)
    }

    private(set) var phase: Phase = .idle

    var isRunning: Bool {
        if case .running = phase { return true }
        return false
    }

    private let workDirectory: URL

    init(workDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Library/Application Support/Silo Node", directoryHint: .isDirectory)) {
        self.workDirectory = workDirectory
    }

    func pair(_ pairing: PairingText) async {
        phase = .running("Downloading the Silo node from \(pairing.core.host() ?? "the server")…")
        do {
            let binary = try await download(pairing)
            // The installer copies the binary into the node's own directory;
            // a retry downloads it again.
            defer { try? FileManager.default.removeItem(at: binary) }
            try await install(binary: binary, pairing: pairing)
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    /// The binary, downloaded and checked. With a pinned server the download
    /// uses plain HTTP on the same port: the digest from Admin, not the
    /// connection, is what proves the file.
    private func download(_ pairing: PairingText) async throws -> URL {
        var url = pairing.binaryURL
        if pairing.spki != nil, var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           components.scheme == "https" {
            components.scheme = "http"
            url = components.url ?? url
        }
        let (temporary, response) = try await URLSession.shared.download(from: url)
        guard let http = response as? HTTPURLResponse else { throw PairingError.download("no answer") }
        switch http.statusCode {
        case 200: break
        case 409: throw PairingError.download("The server is on another build now. Copy the pairing text again from Admin.")
        case 404: throw PairingError.download("This pairing has expired or was already used. Start Add a Mac again in Admin.")
        default: throw PairingError.download("The server answered \(http.statusCode).")
        }
        let data = try Data(contentsOf: temporary, options: .mappedIfSafe)
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard digest == pairing.sha256 else {
            throw PairingError.download("The downloaded node does not match the one Admin named. Nothing was installed.")
        }
        try FileManager.default.createDirectory(at: workDirectory, withIntermediateDirectories: true)
        let binary = workDirectory.appending(path: "silo")
        try? FileManager.default.removeItem(at: binary)
        try FileManager.default.moveItem(at: temporary, to: binary)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binary.path)
        return binary
    }

    private func install(binary: URL, pairing: PairingText) async throws {
        phase = .running("Installing…")
        let process = Process()
        process.executableURL = binary
        process.arguments = ["node", "install", "--pair", pairing.raw, "--json"]
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        process.standardInput = FileHandle.nullDevice

        try process.run()
        var last = ""
        var wait: PairingWait?
        for try await line in stdout.fileHandleForReading.bytes.lines {
            guard let step = InstallerStep(line) else { continue }
            if step.step == "unconfirmed" {
                wait = PairingWait(state: step.state ?? "", reason: step.reason)
                continue
            }
            last = step.message
            phase = step.step == "done" ? .succeeded(step.message) : .running(step.message)
        }
        process.waitUntilExit()
        // The installer exits with an error for a person at a terminal; the
        // install itself worked, so this is a wait, not a failure.
        if let wait {
            phase = .waiting(wait)
            return
        }
        let errorText = String(decoding: stderr.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if process.terminationStatus != 0 {
            throw PairingError.install(errorText.isEmpty ? last : errorText)
        }
        if case .running = phase { phase = .succeeded(last) }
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

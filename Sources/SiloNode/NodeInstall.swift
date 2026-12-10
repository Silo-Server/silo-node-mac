import Foundation

/// Where `silo node install` keeps a node on this Mac. These paths mirror
/// `nodeInstallPathsIn` in silo-server's `internal/nodeinstall/node_command.go`;
/// the Go installer owns the files and the app only reads them.
struct NodeInstall: Sendable {
    static let launchdLabel = "org.siloserver.node"
    static let defaultPort = 8100

    let directory: URL
    let binary: URL
    let env: URL
    let log: URL
    let plist: URL

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        directory = home.appending(path: "Library/Application Support/Silo/node", directoryHint: .isDirectory)
        binary = directory.appending(path: "silo")
        env = directory.appending(path: "node.env")
        log = home.appending(path: "Library/Logs/Silo/node.log")
        plist = home.appending(path: "Library/LaunchAgents/\(Self.launchdLabel).plist")
    }

    var isInstalled: Bool { FileManager.default.isExecutableFile(atPath: binary.path) }

    /// The values `node.env` sets, or empty when it is missing or unreadable.
    func environment() -> [String: String] {
        guard let text = try? String(contentsOf: env, encoding: .utf8) else { return [:] }
        return Self.parseEnv(text)
    }

    /// The port the node listens on: `PORT` from `node.env`, else the default.
    func port(in environment: [String: String]) -> Int {
        environment["PORT"].flatMap(Int.init) ?? Self.defaultPort
    }

    /// The server URL the node reaches: `SILO_CORE_URL` from `node.env`.
    func serverURL(in environment: [String: String]) -> URL? {
        environment["SILO_CORE_URL"].flatMap(URL.init(string:))
    }

    /// The FFmpeg the node runs, for display: the first the node finds, in
    /// its order on a Mac (silo-server `playback.ffmpegBinary`, then
    /// `MacOSFFmpegPaths`): Silo FFmpeg beside the binary, Silo FFmpeg in
    /// /opt, then Homebrew's ffmpeg-full.
    func ffmpegName() -> String? {
        let files = FileManager.default
        let entries = (try? files.contentsOfDirectory(atPath: directory.path)) ?? []
        let sorted = entries.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        if let bundled = sorted.last(where: { $0.hasPrefix("ffmpeg-") }),
           files.isExecutableFile(atPath: directory.appending(path: "\(bundled)/bin/ffmpeg").path) {
            return "Silo FFmpeg \(bundled.dropFirst("ffmpeg-".count))"
        }
        if files.isExecutableFile(atPath: "/opt/silo-ffmpeg/bin/ffmpeg") { return "Silo FFmpeg" }
        for path in ["/opt/homebrew/opt/ffmpeg-full/bin/ffmpeg", "/usr/local/opt/ffmpeg-full/bin/ffmpeg"]
        where files.isExecutableFile(atPath: path) {
            return "Homebrew ffmpeg-full"
        }
        return nil
    }

    /// Parses the `KEY=value` lines the Go installer writes (`renderNodeEnv`
    /// and `quoteNodeEnv` in silo-server): a value in double quotes with `\`
    /// escapes, or in single quotes, which escape nothing. Blank lines and `#`
    /// comments are skipped.
    static func parseEnv(_ text: String) -> [String: String] {
        var values: [String: String] = [:]
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#"), let equals = line.firstIndex(of: "=") else { continue }
            let key = String(line[..<equals]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: equals)...]).trimmingCharacters(in: .whitespaces)
            values[key] = unquote(value)
        }
        return values
    }

    private static func unquote(_ value: String) -> String {
        guard value.count >= 2, let first = value.first, first == value.last, first == "\"" || first == "'" else {
            return value
        }
        let inner = value.dropFirst().dropLast()
        guard first == "\"" else { return String(inner) }
        var result = ""
        var escaped = false
        for character in inner {
            if escaped {
                result.append(character)
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else {
                result.append(character)
            }
        }
        return result
    }
}

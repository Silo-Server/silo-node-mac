import Foundation
import Observation

/// What the node on this Mac is doing.
enum NodeStatus: Equatable, Sendable {
    /// No node is installed on this Mac.
    case notInstalled
    /// Installed, but launchd is not running it.
    case stopped
    /// Running, but its health route does not answer (yet).
    case notConnected
    /// Paired, but the server has not enabled the node yet, or the pairing
    /// ended before it did.
    case waiting(PairingWait)
    /// The server refuses the node's key: the node was deleted in Admin, or
    /// its key changed.
    case keyRejected
    /// Finishing its streams; the server sends it no new work.
    case draining
    case running

    var needsAttention: Bool {
        switch self {
        case .stopped, .notConnected, .waiting, .keyRejected: true
        case .notInstalled, .draining, .running: false
        }
    }
}

/// The jobs the node is running, from health's `active_jobs_by_kind`.
struct NodeJobs: Equatable, Sendable {
    var video = 0
    var audio = 0
    var remux = 0
    var trickplay = 0
    var other = 0

    var total: Int { video + audio + remux + trickplay + other }
}

/// The shared folders the server maps to this Mac (Admin › Nodes › Path
/// mappings), from health's `path_mappings`. Health counts them and says
/// which the node can't read without naming them; Admin names them. Titles in
/// a folder the node can't read play on another node meanwhile.
struct SharedFolders: Equatable, Sendable {
    var count: Int
    /// Folders the node can't see, usually a share that isn't mounted, or
    /// one macOS holds while it asks whether the node may read it.
    var missing = 0
    /// Folders the node sees but may not read: macOS was told not to let it
    /// read network volumes (Privacy & Security › Files & Folders).
    var denied = 0

    var unreadable: Int { missing + denied }
}

/// One reading of the node, which the status item and the panel show.
struct NodeSnapshot: Equatable, Sendable {
    var status: NodeStatus = .notInstalled
    var server: URL?
    var build: String?
    var jobs = NodeJobs()
    /// Free space on the volume the node writes video to.
    var scratchFree: Int64?
    var ffmpeg: String?
    /// Absent unless the node reads media from shared folders on this Mac.
    var sharedFolders: SharedFolders?
    /// CPU and memory of the node and its FFmpeg processes; measured only
    /// while the panel is open.
    var usage: ResourceUsage?

    /// A mapped shared folder can't be read while the node is in service.
    var foldersUnreadable: Bool {
        status == .running && (sharedFolders?.unreadable ?? 0) > 0
    }
}

/// The part of the node's `GET /api/v1/health` answer the app reads.
struct NodeHealth: Decodable, Sendable {
    struct Build: Decodable, Sendable {
        let display: String?
    }

    struct Artifacts: Decodable, Sendable {
        let fsUsedBytes: Int64?
        let fsTotalBytes: Int64?

        enum CodingKeys: String, CodingKey {
            case fsUsedBytes = "fs_used_bytes"
            case fsTotalBytes = "fs_total_bytes"
        }
    }

    struct PathMappings: Decodable, Sendable {
        let count: Int
        /// Positions of the folders the node can't see.
        let missing: [Int]?
        /// Positions of the folders the node may not read.
        let denied: [Int]?
    }

    let status: String
    let activeJobs: Int
    let activeJobsByKind: [String: Int]?
    let build: Build?
    let artifacts: Artifacts?
    let keyRejected: Bool?
    /// Present while the server has not enabled a paired node.
    let pairing: PairingWait?
    /// Present while the node reads media from mapped shared folders.
    let pathMappings: PathMappings?

    enum CodingKeys: String, CodingKey {
        case status
        case activeJobs = "active_jobs"
        case activeJobsByKind = "active_jobs_by_kind"
        case build
        case artifacts
        case keyRejected = "key_rejected"
        case pairing
        case pathMappings = "path_mappings"
    }

    var sharedFolders: SharedFolders? {
        guard let pathMappings, pathMappings.count > 0 else { return nil }
        return SharedFolders(count: pathMappings.count, missing: pathMappings.missing?.count ?? 0,
                             denied: pathMappings.denied?.count ?? 0)
    }

    var nodeStatus: NodeStatus {
        if keyRejected == true { return .keyRejected }
        if let pairing { return .waiting(pairing) }
        if status == "draining" || status == "drained" { return .draining }
        return .running
    }

    var jobs: NodeJobs {
        let kinds = activeJobsByKind ?? [:]
        var jobs = NodeJobs(video: kinds["video_transcode"] ?? 0, audio: kinds["audio_transcode"] ?? 0,
                            remux: kinds["remux"] ?? 0, trickplay: kinds["trickplay"] ?? 0)
        jobs.other = max(0, activeJobs - jobs.total)
        return jobs
    }

    var scratchFree: Int64? {
        guard let used = artifacts?.fsUsedBytes, let total = artifacts?.fsTotalBytes, total > 0 else { return nil }
        return max(0, total - used)
    }
}

/// Watches the node on this Mac by asking its local health route.
///
/// It is built to cost next to nothing while nobody looks: one request to
/// 127.0.0.1 a minute when idle, every 10 seconds while the node converts
/// video (for the count in the menu bar), and every 2 seconds only while the
/// panel is open, which is also the only time it measures CPU and memory.
/// launchctl runs only when health does not answer, to tell a stopped node
/// from one that is starting.
@MainActor
@Observable
final class NodeMonitor {
    private(set) var snapshot = NodeSnapshot()
    /// True while `silo node uninstall` is draining and removing the node.
    var isRemoving = false
    /// Called after a refresh that changed the snapshot.
    @ObservationIgnored var onChange: (@MainActor (NodeSnapshot) -> Void)?
    /// The panel is open: poll often and measure CPU and memory.
    @ObservationIgnored var panelVisible = false {
        didSet {
            guard panelVisible != oldValue else { return }
            if !panelVisible { sampler.reset() }
            refreshSoon()
        }
    }

    let install: NodeInstall
    @ObservationIgnored private let launchd: Launchd
    @ObservationIgnored private let session: URLSession
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var sleeper: Task<Void, Never>?
    @ObservationIgnored private var sampler = ResourceSampler()
    @ObservationIgnored private var environmentCache: (modified: Date, values: [String: String])?
    @ObservationIgnored private var ffmpegCache: (modified: Date, name: String?)?

    init(install: NodeInstall = NodeInstall(), launchd: Launchd = Launchd()) {
        self.install = install
        self.launchd = launchd
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 2
        configuration.httpMaximumConnectionsPerHost = 1
        configuration.waitsForConnectivity = false
        session = URLSession(configuration: configuration)
    }

    #if DEBUG
    /// A monitor that shows `snapshot` and never polls, for previews.
    convenience init(preview snapshot: NodeSnapshot) {
        self.init()
        self.snapshot = snapshot
    }
    #endif

    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refresh()
                let (interval, tolerance) = self.nextInterval()
                let sleeper = Task { _ = try? await Task.sleep(for: interval, tolerance: tolerance) }
                self.sleeper = sleeper
                await sleeper.value
            }
        }
    }

    /// Ends the current wait, so the next refresh runs now.
    func refreshSoon() {
        sleeper?.cancel()
    }

    func refresh() async {
        guard install.isInstalled else {
            sampler.reset()
            publish(NodeSnapshot())
            return
        }
        var next = NodeSnapshot()
        let environment = environment()
        next.server = install.serverURL(in: environment)
        next.ffmpeg = ffmpegName()
        if let health = await fetchHealth(port: install.port(in: environment)) {
            next.status = health.nodeStatus
            next.build = health.build?.display
            next.jobs = health.jobs
            next.scratchFree = health.scratchFree
            next.sharedFolders = health.sharedFolders
        } else {
            next.status = await launchd.isRunning(NodeInstall.launchdLabel) ? .notConnected : .stopped
        }
        if panelVisible {
            next.usage = sampler.sample(binary: install.binary.path)
        }
        publish(next)
    }

    private func publish(_ next: NodeSnapshot) {
        guard next != snapshot else { return }
        snapshot = next
        onChange?(next)
    }

    private func nextInterval() -> (Duration, Duration) {
        if panelVisible {
            // A first CPU reading needs two samples; take the second soon.
            if snapshot.usage != nil, snapshot.usage?.cpuPercent == nil {
                return (.milliseconds(600), .milliseconds(100))
            }
            return (.seconds(2), .milliseconds(250))
        }
        if snapshot.jobs.total > 0 { return (.seconds(10), .seconds(2)) }
        if snapshot.status.needsAttention || snapshot.foldersUnreadable { return (.seconds(15), .seconds(3)) }
        return (.seconds(60), .seconds(15))
    }

    private func fetchHealth(port: Int) async -> NodeHealth? {
        guard let url = URL(string: "http://127.0.0.1:\(port)/api/v1/health") else { return nil }
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(NodeHealth.self, from: data)
    }

    /// `node.env`, read again only when the file changes.
    private func environment() -> [String: String] {
        let modified = Self.modified(install.env)
        if let cache = environmentCache, cache.modified == modified { return cache.values }
        let values = install.environment()
        environmentCache = (modified, values)
        return values
    }

    /// The FFmpeg the node runs, looked up again only when its directory changes.
    private func ffmpegName() -> String? {
        let modified = Self.modified(install.directory)
        if let cache = ffmpegCache, cache.modified == modified { return cache.name }
        let name = install.ffmpegName()
        ffmpegCache = (modified, name)
        return name
    }

    private static func modified(_ url: URL) -> Date {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return attributes?[.modificationDate] as? Date ?? .distantPast
    }
}

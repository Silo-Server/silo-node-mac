import Foundation
import Observation

/// What the menu shows about the node on this Mac.
enum NodeStatus: Equatable, Sendable {
    /// No node is installed on this Mac.
    case notInstalled
    /// Installed, but launchd is not running it.
    case stopped
    /// Running, but its health route does not answer yet. The node opens its
    /// port only once the server accepted its key.
    case notConnected
    /// Paired, but the server has not enabled the node yet (or the pairing
    /// ended before it did).
    case waiting(PairingWait)
    /// Answering health; `activeJobs` streams and other jobs in progress.
    case running(activeJobs: Int)

    var symbolName: String {
        switch self {
        case .notInstalled: "display.trianglebadge.exclamationmark"
        case .stopped: "pause.circle"
        case .notConnected: "exclamationmark.circle"
        case .waiting: "hourglass"
        case .running(let jobs): jobs > 0 ? "film.stack.fill" : "checkmark.circle"
        }
    }

    var title: String {
        switch self {
        case .notInstalled: "Not set up"
        case .stopped: "Stopped"
        case .notConnected: "Not connected to the server"
        case .waiting(let wait): wait.isClosed ? "Pairing ended" : "Waiting for the server to enable this Mac"
        case .running(0): "Ready"
        case .running(1): "Converting 1 video"
        case .running(let jobs): "Converting \(jobs) videos"
        }
    }
}

/// The part of the node's `GET /api/v1/health` answer the app reads.
struct NodeHealth: Decodable, Sendable {
    struct Build: Decodable, Sendable {
        let display: String?
    }

    let status: String
    let activeJobs: Int
    let build: Build?
    /// Present while the server has not enabled a paired node.
    let pairing: PairingWait?

    enum CodingKeys: String, CodingKey {
        case status
        case activeJobs = "active_jobs"
        case build
        case pairing
    }
}

/// Watches the node on this Mac: whether launchd runs it, and its local
/// health answer.
@MainActor
@Observable
final class NodeMonitor {
    private(set) var status: NodeStatus = .notInstalled
    private(set) var build: String?
    private(set) var serverURL: URL?

    let install: NodeInstall
    private let launchd: Launchd
    private var task: Task<Void, Never>?

    init(install: NodeInstall = NodeInstall(), launchd: Launchd = Launchd()) {
        self.install = install
        self.launchd = launchd
    }

    func start() {
        guard task == nil else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    func refresh() async {
        guard install.isInstalled else {
            status = .notInstalled
            build = nil
            serverURL = nil
            return
        }
        let environment = install.environment()
        serverURL = install.serverURL(in: environment)
        guard await launchd.isRunning(NodeInstall.launchdLabel) else {
            status = .stopped
            return
        }
        guard let health = await Self.fetchHealth(port: install.port(in: environment)) else {
            status = .notConnected
            return
        }
        build = health.build?.display
        if let pairing = health.pairing {
            status = .waiting(pairing)
        } else {
            status = .running(activeJobs: health.activeJobs)
        }
    }

    private static func fetchHealth(port: Int) async -> NodeHealth? {
        guard let url = URL(string: "http://127.0.0.1:\(port)/api/v1/health") else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 2)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(NodeHealth.self, from: data)
    }
}

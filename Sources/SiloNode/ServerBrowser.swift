import Foundation
import Network
import Observation

/// A Silo server found on the local network and confirmed by its identity
/// answer.
struct FoundServer: Identifiable, Hashable, Sendable {
    let serverID: String
    let name: String
    let url: URL

    var id: URL { url }
}

/// Lists Silo servers on the local network: every API server advertises
/// DNS-SD `_silo._tcp` with its deployment ID in the TXT `id` (silo-server
/// `docs/architecture/server-discovery.md`). An advertisement is a hint; a
/// server is listed only when `GET /api/v2/system/identity` at the resolved
/// address reports the advertised ID. A server in Docker on a bridge network
/// does not reach the LAN with its advertisement, so the setup window always
/// offers a typed address too.
@MainActor
@Observable
final class ServerBrowser {
    private(set) var servers: [FoundServer] = []

    private var browser: NWBrowser?

    func start() {
        guard browser == nil else { return }
        let parameters = NWParameters()
        parameters.includePeerToPeer = false
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: "_silo._tcp", domain: nil), using: parameters)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let candidates = results.compactMap(Candidate.init)
            Task { @MainActor [weak self] in await self?.confirm(candidates) }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    func stop() {
        browser?.cancel()
        browser = nil
    }

    private func confirm(_ candidates: [Candidate]) async {
        var confirmed: [FoundServer] = []
        for candidate in candidates {
            guard let url = await candidate.resolveURL(),
                  let identity = await ServerIdentity.fetch(at: url),
                  identity.serverID == candidate.serverID else { continue }
            confirmed.append(FoundServer(serverID: identity.serverID, name: candidate.name, url: url))
        }
        servers = confirmed.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// One advertisement: its service name, the server ID it claims, and the
    /// endpoint to resolve.
    private struct Candidate: Sendable {
        let name: String
        let serverID: String
        let endpoint: NWEndpoint

        init?(_ result: NWBrowser.Result) {
            guard case let .service(name, _, _, _) = result.endpoint,
                  case let .bonjour(txt) = result.metadata,
                  let id = txt["id"], !id.isEmpty else { return nil }
            self.name = name
            serverID = id
            endpoint = result.endpoint
        }

        /// Resolves the service to `http://<ipv4>:<port>` by opening a TCP
        /// connection and reading the address it reached.
        func resolveURL() async -> URL? {
            let parameters = NWParameters.tcp
            if let ip = parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options {
                ip.version = .v4
            }
            let connection = NWConnection(to: endpoint, using: parameters)
            return await withCheckedContinuation { continuation in
                let once = ResumeOnce(continuation)
                connection.stateUpdateHandler = { state in
                    switch state {
                    case .ready:
                        var url: URL?
                        if case let .hostPort(host, port) = connection.currentPath?.remoteEndpoint,
                           case let .ipv4(address) = host {
                            url = URL(string: "http://\(address):\(port.rawValue)")
                        }
                        connection.cancel()
                        once.resume(url)
                    case .failed, .cancelled:
                        once.resume(nil)
                    default:
                        break
                    }
                }
                connection.start(queue: .global())
                DispatchQueue.global().asyncAfter(deadline: .now() + 4) {
                    connection.cancel()
                    once.resume(nil)
                }
            }
        }
    }
}

/// Resumes a continuation the first time only.
private final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<URL?, Never>?

    init(_ continuation: CheckedContinuation<URL?, Never>) {
        self.continuation = continuation
    }

    func resume(_ value: URL?) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(returning: value)
    }
}

/// `GET /api/v2/system/identity`: the deployment's stable server ID.
struct ServerIdentity: Decodable, Sendable {
    let serverID: String

    enum CodingKeys: String, CodingKey {
        case serverID = "server_id"
    }

    static func fetch(at base: URL) async -> ServerIdentity? {
        let url = base.appending(path: "api/v2/system/identity")
        var request = URLRequest(url: url, timeoutInterval: 4)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(ServerIdentity.self, from: data)
    }
}

/// A paired node the server has not put in service yet: its pairing state and
/// the failure code of the server's last check of this Mac's address
/// (silo-server `nodepairing`). The installer reports it when it stops
/// waiting, and the node's health answer carries it until the server enables
/// the node.
struct PairingWait: Equatable, Sendable, Decodable {
    let state: String
    let reason: String?

    /// The pairing ended without the server enabling the node; only a new
    /// pairing from Admin adds this Mac now.
    var isClosed: Bool { state == "expired" || state == "revoked" }

    var explanation: String {
        switch state {
        case "expired": return "The pairing expired before the server reached this Mac. Start Add a Mac again in Admin."
        case "revoked": return "The pairing was cancelled in Admin. Start Add a Mac again to add this Mac."
        default: break
        }
        switch reason {
        case "unreachable":
            return "The server can't reach this Mac. If the Mac's firewall is on, allow incoming connections for the Silo node, or choose custom addresses in Add a Mac."
        case "not_this_node":
            return "Something else answers at this Mac's address. Check the port, or choose custom addresses in Add a Mac."
        case "address_taken":
            return "Another node already uses this Mac's address."
        case "address_not_allowed":
            return "This Mac's address is outside the local network and Tailscale. Choose custom addresses in Add a Mac."
        case "no_videotoolbox":
            return "This Mac's FFmpeg did not pass the VideoToolbox check. The node log has the details."
        case "capabilities_unreadable":
            return "The server reached this Mac but couldn't read what it can do yet."
        default:
            return "The server hasn't reached this Mac yet."
        }
    }
}

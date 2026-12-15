import Foundation

public struct TailscalePeer: Codable, Hashable, Identifiable, Sendable {
    public init(id: String, hostName: String, dnsName: String, ips: [String], online: Bool, os: String, isExitNode: Bool, exitNodeOption: Bool) { self.id = id; self.hostName = hostName; self.dnsName = dnsName; self.ips = ips; self.online = online; self.os = os; self.isExitNode = isExitNode; self.exitNodeOption = exitNodeOption }
    public var id: String
    public var hostName: String
    public var dnsName: String
    public var ips: [String]
    public var online: Bool
    public var os: String
    public var isExitNode: Bool
    public var exitNodeOption: Bool

    /// Short MagicDNS name ("uk-node") — accepted by `tailscale set --exit-node=`.
    public var displayName: String {
        let first = dnsName.split(separator: ".").first.map(String.init) ?? ""
        return first.isEmpty ? hostName : first
    }
}

public struct TailscaleStatus: Sendable {
    public init(backendState: String, selfName: String, peers: [TailscalePeer]) { self.backendState = backendState; self.selfName = selfName; self.peers = peers }
    public var backendState: String
    public var selfName: String
    public var peers: [TailscalePeer]
    public var currentExitNode: TailscalePeer? { peers.first { $0.isExitNode } }
    public var exitNodeOptions: [TailscalePeer] { peers.filter(\.exitNodeOption).sorted { $0.displayName < $1.displayName } }

    public static func parse(_ data: Data) throws -> TailscaleStatus {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CommandError.refused("Unexpected tailscale status output")
        }
        func peer(_ id: String, _ d: [String: Any]) -> TailscalePeer {
            TailscalePeer(id: id,
                          hostName: d["HostName"] as? String ?? "",
                          dnsName: d["DNSName"] as? String ?? "",
                          ips: d["TailscaleIPs"] as? [String] ?? [],
                          online: d["Online"] as? Bool ?? false,
                          os: d["OS"] as? String ?? "",
                          isExitNode: d["ExitNode"] as? Bool ?? false,
                          exitNodeOption: d["ExitNodeOption"] as? Bool ?? false)
        }
        let peers = (root["Peer"] as? [String: [String: Any]] ?? [:]).map { peer($0.key, $0.value) }.sorted { $0.displayName < $1.displayName }
        let me = (root["Self"] as? [String: Any]).map { peer("self", $0) }
        return TailscaleStatus(backendState: root["BackendState"] as? String ?? "Unknown", selfName: me?.displayName ?? "", peers: peers)
    }

    /// Where the CLI usually lives on a Mac.
    public static let candidatePaths = [
        "/Applications/Tailscale.app/Contents/MacOS/Tailscale",
        "/opt/homebrew/bin/tailscale",
        "/usr/local/bin/tailscale",
    ]

    public static func findCLI(configured: String?, fileExists: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }) -> String? {
        if let c = configured, !c.isEmpty, fileExists(c) { return c }
        return candidatePaths.first(where: fileExists)
    }
}

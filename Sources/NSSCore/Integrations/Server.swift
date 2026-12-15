import Foundation

public struct ServerConfig: Codable, Hashable, Sendable {
    public var host: String
    public var user: String
    public var port: Int
    public var identityFile: String
    public var refreshSeconds: Int
    public init(host: String = "", user: String = "", port: Int = 22, identityFile: String = "", refreshSeconds: Int = 15) {
        self.host = host; self.user = user; self.port = port; self.identityFile = identityFile; self.refreshSeconds = refreshSeconds
    }
    public var isConfigured: Bool { !host.isEmpty && !user.isEmpty }
    public var target: String { "\(user)@\(host)" }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        host = try c.decodeIfPresent(String.self, forKey: .host) ?? ""
        user = try c.decodeIfPresent(String.self, forKey: .user) ?? ""
        port = try c.decodeIfPresent(Int.self, forKey: .port) ?? 22
        identityFile = try c.decodeIfPresent(String.self, forKey: .identityFile) ?? ""
        refreshSeconds = try c.decodeIfPresent(Int.self, forKey: .refreshSeconds) ?? 15
    }
}

public struct ServerHealth: Hashable, Sendable {
    public init(load1: Double, load5: Double, load15: Double, cpus: Int, memTotal: Int64, memAvailable: Int64, diskTotal: Int64, diskUsed: Int64, uptimeSeconds: Int) { self.load1 = load1; self.load5 = load5; self.load15 = load15; self.cpus = cpus; self.memTotal = memTotal; self.memAvailable = memAvailable; self.diskTotal = diskTotal; self.diskUsed = diskUsed; self.uptimeSeconds = uptimeSeconds }
    public var load1: Double, load5: Double, load15: Double
    public var cpus: Int
    public var memTotal: Int64, memAvailable: Int64
    public var diskTotal: Int64, diskUsed: Int64
    public var uptimeSeconds: Int
    public var memUsedFraction: Double { memTotal > 0 ? Double(memTotal - memAvailable) / Double(memTotal) : 0 }
    public var diskUsedFraction: Double { diskTotal > 0 ? Double(diskUsed) / Double(diskTotal) : 0 }
}

public struct TmuxSession: Hashable, Identifiable, Sendable {
    public init(name: String, windows: Int, created: Date? = nil, attached: Bool) { self.name = name; self.windows = windows; self.created = created; self.attached = attached }
    public var name: String
    public var windows: Int
    public var created: Date?
    public var attached: Bool
    public var id: String { name }
}

public enum SSHCommands {
    public static let healthScript = "echo __LOAD; cat /proc/loadavg; echo __CPU; nproc; echo __MEM; cat /proc/meminfo | head -5; echo __DISK; df -B1 / | tail -1; echo __UP; cat /proc/uptime"
    public static let tmuxList = "tmux list-sessions -F '#{session_name}|#{session_windows}|#{session_created}|#{session_attached}' 2>/dev/null || true"

    public static func baseArgs(_ c: ServerConfig) -> [String] {
        var a = ["-o", "BatchMode=yes", "-o", "ConnectTimeout=6", "-o", "ServerAliveInterval=5", "-p", String(c.port)]
        if !c.identityFile.isEmpty { a += ["-i", (c.identityFile as NSString).expandingTildeInPath] }
        return a
    }

    public static func ssh(_ c: ServerConfig, _ remote: String, mutating: Bool = false, label: String? = nil) -> ShellCommand {
        ShellCommand("/usr/bin/ssh", baseArgs(c) + [c.target, remote], mutating: mutating, label: label)
    }

    /// tmux session names we accept (prevents injection into the remote shell).
    public static func isSafeSessionName(_ s: String) -> Bool {
        !s.isEmpty && s.allSatisfy { $0.isLetter || $0.isNumber || "-_.:@+".contains($0) }
    }

    public static func capture(_ c: ServerConfig, session: String, lines: Int = 100) throws -> ShellCommand {
        guard isSafeSessionName(session) else { throw CommandError.refused("Unsafe tmux session name") }
        return ssh(c, "tmux capture-pane -p -J -t \(ShellQuote.quote(session)) -S -\(lines)")
    }

    public static func kill(_ c: ServerConfig, session: String) throws -> ShellCommand {
        guard isSafeSessionName(session) else { throw CommandError.refused("Unsafe tmux session name") }
        return ssh(c, "tmux kill-session -t \(ShellQuote.quote(session))", mutating: true, label: "Kill tmux session \(session)")
    }

    /// Terminal command line for "Open in Terminal".
    public static func attachCommandLine(_ c: ServerConfig, session: String) throws -> String {
        guard isSafeSessionName(session) else { throw CommandError.refused("Unsafe tmux session name") }
        var args = ["ssh", "-t", "-p", String(c.port)]
        if !c.identityFile.isEmpty { args += ["-i", (c.identityFile as NSString).expandingTildeInPath] }
        args += [c.target, "tmux attach -t \(session)"]
        return args.map(ShellQuote.quote).joined(separator: " ")
    }
}

public enum ServerParsers {
    public static func parseHealth(_ text: String) -> ServerHealth? {
        var sections: [String: [String]] = [:]
        var cur = ""
        for line in text.components(separatedBy: "\n") {
            if line.hasPrefix("__") { cur = String(line.dropFirst(2)); continue }
            if !cur.isEmpty, !line.isEmpty { sections[cur, default: []].append(line) }
        }
        guard let load = sections["LOAD"]?.first?.split(separator: " "), load.count >= 3,
              let l1 = Double(load[0]), let l5 = Double(load[1]), let l15 = Double(load[2]) else { return nil }
        let cpus = Int(sections["CPU"]?.first?.trimmingCharacters(in: .whitespaces) ?? "") ?? 1
        var memTotal: Int64 = 0, memAvail: Int64 = 0
        for l in sections["MEM"] ?? [] {
            let p = l.split(whereSeparator: { $0 == " " || $0 == ":" })
            guard p.count >= 2, let kb = Int64(p[1]) else { continue }
            if p[0] == "MemTotal" { memTotal = kb * 1024 }
            if p[0] == "MemAvailable" { memAvail = kb * 1024 }
        }
        var dTotal: Int64 = 0, dUsed: Int64 = 0
        if let d = sections["DISK"]?.first?.split(separator: " "), d.count >= 3 {
            dTotal = Int64(d[1]) ?? 0; dUsed = Int64(d[2]) ?? 0
        }
        let up = Int(Double(sections["UP"]?.first?.split(separator: " ").first ?? "0") ?? 0)
        return ServerHealth(load1: l1, load5: l5, load15: l15, cpus: cpus, memTotal: memTotal, memAvailable: memAvail,
                            diskTotal: dTotal, diskUsed: dUsed, uptimeSeconds: up)
    }

    public static func parseTmux(_ text: String) -> [TmuxSession] {
        text.components(separatedBy: "\n").compactMap { line in
            let p = line.split(separator: "|", omittingEmptySubsequences: false)
            guard p.count >= 4, !p[0].isEmpty else { return nil }
            return TmuxSession(name: String(p[0]), windows: Int(p[1]) ?? 1,
                               created: Double(p[2]).map { Date(timeIntervalSince1970: $0) }, attached: (Int(p[3]) ?? 0) > 0)
        }
    }
}

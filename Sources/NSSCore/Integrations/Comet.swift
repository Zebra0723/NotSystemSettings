import Foundation

public struct CometConfig: Codable, Hashable, Sendable {
    public var user: String
    /// Substring (or /regex/) matched against the full command line of processes owned by `user`.
    public var processMatch: String
    public var logPath: String
    public var restartCommand: String
    /// Run the restart command as the Comet user (via admin + sudo -u). Off = run as you.
    public var restartAsCometUser: Bool

    public init(user: String = "cometai-by-dailyos", processMatch: String = "bun", logPath: String = "", restartCommand: String = "", restartAsCometUser: Bool = true) {
        self.user = user; self.processMatch = processMatch; self.logPath = logPath
        self.restartCommand = restartCommand; self.restartAsCometUser = restartAsCometUser
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        user = try c.decodeIfPresent(String.self, forKey: .user) ?? "cometai-by-dailyos"
        processMatch = try c.decodeIfPresent(String.self, forKey: .processMatch) ?? "bun"
        logPath = try c.decodeIfPresent(String.self, forKey: .logPath) ?? ""
        restartCommand = try c.decodeIfPresent(String.self, forKey: .restartCommand) ?? ""
        restartAsCometUser = try c.decodeIfPresent(Bool.self, forKey: .restartAsCometUser) ?? true
    }

    public var isConfigured: Bool { !logPath.isEmpty && !restartCommand.isEmpty }
}

public struct CometProcess: Hashable, Sendable {
    public init(pid: Int, elapsedSeconds: Int, command: String) { self.pid = pid; self.elapsedSeconds = elapsedSeconds; self.command = command }
    public var pid: Int
    public var elapsedSeconds: Int
    public var command: String
}

public enum CometMonitor {
    public static let psCommand = ShellCommand("/bin/ps", ["-axww", "-o", "pid=,user=,etime=,command="], mutating: false)

    public static func matches(_ command: String, pattern: String) -> Bool {
        if pattern.count > 2, pattern.hasPrefix("/"), pattern.hasSuffix("/") {
            let re = String(pattern.dropFirst().dropLast())
            return command.range(of: re, options: .regularExpression) != nil
        }
        return command.contains(pattern)
    }

    public static func find(in psOutput: String, config: CometConfig) -> [CometProcess] {
        psOutput.components(separatedBy: "\n").compactMap { line in
            let p = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard p.count == 4, let pid = Int(p[0]), p[1] == config.user,
                  let secs = MemoryParser.parseElapsed(String(p[2])) else { return nil }
            let cmd = String(p[3])
            return matches(cmd, pattern: config.processMatch) ? CometProcess(pid: pid, elapsedSeconds: secs, command: cmd) : nil
        }.sorted { $0.elapsedSeconds > $1.elapsedSeconds }
    }

    public static func restartCommand(_ c: CometConfig) -> ShellCommand {
        if c.restartAsCometUser {
            return ShellCommand("/usr/bin/sudo", ["-u", c.user, "-i", "/bin/sh", "-c", c.restartCommand], admin: true, label: "Restart Comet")
        }
        return ShellCommand("/bin/sh", ["-c", c.restartCommand], label: "Restart Comet")
    }

    /// Best-effort timestamp from a log line: ISO-8601 or "YYYY-MM-DD HH:MM:SS".
    public static func timestamp(in line: String) -> Date? {
        let pattern = "\\d{4}-\\d{2}-\\d{2}[T ]\\d{2}:\\d{2}:\\d{2}(\\.\\d+)?(Z|[+-]\\d{2}:?\\d{2})?"
        guard let r = line.range(of: pattern, options: .regularExpression) else { return nil }
        var s = String(line[r]).replacingOccurrences(of: " ", with: "T")
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: s) { return d }
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: s) { return d }
        if let dot = s.firstIndex(of: ".") { s = String(s[..<dot]) }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return f.date(from: String(s.prefix(19)))
    }

    public static func lastActivity(lines: [String]) -> Date? {
        for l in lines.reversed() { if let d = timestamp(in: l) { return d } }
        return nil
    }
}

import Foundation

public struct ProcessMemory: Codable, Hashable, Identifiable, Sendable {
    public init(pid: Int, uid: Int, user: String, command: String, footprint: Int64) { self.pid = pid; self.uid = uid; self.user = user; self.command = command; self.footprint = footprint }
    public var pid: Int
    public var uid: Int
    public var user: String
    public var command: String
    /// Physical footprint in bytes (= Activity Monitor "Memory" column).
    public var footprint: Int64
    public var id: Int { pid }
}

public struct UserMemory: Codable, Hashable, Identifiable, Sendable {
    public init(uid: Int, user: String, total: Int64, processCount: Int, top: [ProcessMemory]) { self.uid = uid; self.user = user; self.total = total; self.processCount = processCount; self.top = top }
    public var uid: Int
    public var user: String
    public var total: Int64
    public var processCount: Int
    public var top: [ProcessMemory]
    public var id: Int { uid }
}

/// Parses memory figures. We use `top`'s MEM column which, on modern macOS, is the process
/// *physical footprint* — the same number Activity Monitor shows in its Memory column.
/// Summing RSS instead would count shared pages (frameworks, WindowServer surfaces) once per
/// process and wildly overstate per-user usage.
public enum MemoryParser {
    /// "123M", "1.5G", "512K", "45M+", "3M-", "900B", "12" → bytes.
    public static func parseSize(_ raw: String) -> Int64? {
        var s = raw.trimmingCharacters(in: .whitespaces)
        while let last = s.last, last == "+" || last == "-" { s.removeLast() }
        guard !s.isEmpty else { return nil }
        let unitChar = s.last!
        let mult: Double
        var number = s
        switch unitChar.uppercased() {
        case "B": mult = 1; number.removeLast()
        case "K": mult = 1024; number.removeLast()
        case "M": mult = 1024 * 1024; number.removeLast()
        case "G": mult = 1024 * 1024 * 1024; number.removeLast()
        case "T": mult = 1024 * 1024 * 1024 * 1024; number.removeLast()
        default: mult = 1
        }
        guard let v = Double(number) else { return nil }
        return Int64((v * mult).rounded())
    }

    /// Parses `top -l 1 -o mem -stats pid,uid,mem,command` output.
    public static func parseTop(_ text: String) -> [(pid: Int, uid: Int, footprint: Int64, command: String)] {
        var rows: [(Int, Int, Int64, String)] = []
        var inTable = false
        for line in text.components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("PID") { inTable = true; continue }
            guard inTable, !t.isEmpty else { continue }
            let parts = t.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard parts.count >= 3, let pid = Int(parts[0]), let uid = Int(parts[1]), let mem = parseSize(String(parts[2])) else { continue }
            rows.append((pid, uid, mem, parts.count > 3 ? parts[3].trimmingCharacters(in: .whitespaces) : ""))
        }
        return rows
    }

    /// `ps -axo pid=,uid=,user=,comm=`
    public static func parsePS(_ text: String) -> [Int: (uid: Int, user: String, command: String)] {
        var out: [Int: (Int, String, String)] = [:]
        for line in text.components(separatedBy: "\n") {
            let parts = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard parts.count >= 3, let pid = Int(parts[0]), let uid = Int(parts[1]) else { continue }
            out[pid] = (uid, String(parts[2]), parts.count > 3 ? String(parts[3]) : "")
        }
        return out
    }

    public static func aggregate(top: String, ps: String, users: [Int: String], topN: Int = 12) -> [UserMemory] {
        let psMap = parsePS(ps)
        var byUID: [Int: [ProcessMemory]] = [:]
        for row in parseTop(top) {
            let info = psMap[row.pid]
            let user = users[row.uid] ?? info?.user ?? String(row.uid)
            let cmd = info.map { ($0.command as NSString).lastPathComponent } ?? row.command
            byUID[row.uid, default: []].append(ProcessMemory(pid: row.pid, uid: row.uid, user: user, command: cmd.isEmpty ? row.command : cmd, footprint: row.footprint))
        }
        return byUID.map { uid, procs in
            let sorted = procs.sorted { $0.footprint > $1.footprint }
            return UserMemory(uid: uid, user: users[uid] ?? sorted.first?.user ?? String(uid),
                              total: procs.reduce(0) { $0 + $1.footprint }, processCount: procs.count, top: Array(sorted.prefix(topN)))
        }.sorted { $0.total > $1.total }
    }

    /// ps etime "[[dd-]hh:]mm:ss" → seconds.
    public static func parseElapsed(_ s: String) -> Int? {
        let t = s.trimmingCharacters(in: .whitespaces)
        var days = 0
        var rest = Substring(t)
        if let dash = t.firstIndex(of: "-") {
            guard let d = Int(t[..<dash]) else { return nil }
            days = d; rest = t[t.index(after: dash)...]
        }
        let parts = rest.split(separator: ":").map { Int($0) }
        guard !parts.isEmpty, parts.allSatisfy({ $0 != nil }) else { return nil }
        let p = parts.map { $0! }
        var secs = 0
        switch p.count {
        case 1: secs = p[0]
        case 2: secs = p[0] * 60 + p[1]
        case 3: secs = p[0] * 3600 + p[1] * 60 + p[2]
        default: return nil
        }
        return days * 86400 + secs
    }

    public static func format(_ bytes: Int64) -> String {
        let b = Double(bytes)
        if b >= 1024 * 1024 * 1024 { return String(format: "%.2f GB", b / 1024 / 1024 / 1024) }
        if b >= 1024 * 1024 { return String(format: "%.1f MB", b / 1024 / 1024) }
        if b >= 1024 { return String(format: "%.0f KB", b / 1024) }
        return "\(bytes) B"
    }

    public static func formatDuration(_ secs: Int) -> String {
        let d = secs / 86400, h = (secs % 86400) / 3600, m = (secs % 3600) / 60
        if d > 0 { return "\(d)d \(h)h" }
        if h > 0 { return "\(h)h \(m)m" }
        return "\(m)m \(secs % 60)s"
    }

    public static let topCommand = ShellCommand("/usr/bin/top", ["-l", "1", "-o", "mem", "-n", "100000", "-stats", "pid,uid,mem,command"], mutating: false)
    public static let psCommand = ShellCommand("/bin/ps", ["-axo", "pid=,uid=,user=,comm="], mutating: false)
}

public struct MacUser: Codable, Hashable, Identifiable, Sendable {
    public init(name: String, realName: String, uid: Int, loggedIn: Bool) { self.name = name; self.realName = realName; self.uid = uid; self.loggedIn = loggedIn }
    public var name: String
    public var realName: String
    public var uid: Int
    public var loggedIn: Bool
    public var id: Int { uid }
}

public enum UserListParser {
    /// `dscl . -list /Users UniqueID` → real (uid ≥ 500, not `_`) accounts.
    public static func parseDSCL(_ text: String) -> [(name: String, uid: Int)] {
        text.components(separatedBy: "\n").compactMap { line in
            let p = line.split(separator: " ", omittingEmptySubsequences: true)
            guard p.count == 2, let uid = Int(p[1]) else { return nil }
            let name = String(p[0])
            guard uid >= 500, uid < 60000, !name.hasPrefix("_") else { return nil }
            return (name, uid)
        }.sorted { $0.uid < $1.uid }
    }

    /// `dscl . -read /Users/x RealName` → "Arjun Jain"
    public static func parseRealName(_ text: String) -> String? {
        let lines = text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let i = lines.firstIndex(where: { $0.hasPrefix("RealName:") }) else { return nil }
        let inline = lines[i].dropFirst("RealName:".count).trimmingCharacters(in: .whitespaces)
        if !inline.isEmpty { return inline }
        return i + 1 < lines.count ? lines[i + 1] : nil
    }

    /// A user is logged in (incl. fast user switching) if they own a loginwindow process.
    public static func loggedInUIDs(psOutput: String) -> Set<Int> {
        Set(MemoryParser.parsePS(psOutput).compactMap { pid, info in
            (info.command as NSString).lastPathComponent == "loginwindow" ? info.uid : nil
        })
    }
}

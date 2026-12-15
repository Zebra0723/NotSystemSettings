import Foundation

public struct LaunchService: Codable, Hashable, Identifiable, Sendable {
    public init(label: String, pid: Int? = nil, lastExit: String, domain: String, disabled: Bool, plistPath: String? = nil, footprint: Int64? = nil) { self.label = label; self.pid = pid; self.lastExit = lastExit; self.domain = domain; self.disabled = disabled; self.plistPath = plistPath; self.footprint = footprint }
    public var label: String
    public var pid: Int?
    public var lastExit: String
    public var domain: String
    public var disabled: Bool
    public var plistPath: String?
    public var footprint: Int64?
    public var id: String { domain + "/" + label }
    public var isApple: Bool { label.hasPrefix("com.apple.") || (plistPath?.hasPrefix("/System/") ?? false) }
    public var running: Bool { pid != nil }
}

public enum LaunchctlParser {
    /// Parses the `services = { … }` block of `launchctl print gui/<uid>` (or system).
    /// Lines look like: "        1234      0 \tcom.apple.foo" or "           0     -9 \tcom.apple.bar"
    public static func parseServices(_ text: String) -> [(label: String, pid: Int?, lastExit: String)] {
        var out: [(String, Int?, String)] = []
        var inBlock = false
        for line in text.components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if !inBlock {
                if t == "services = {" { inBlock = true }
                continue
            }
            if t == "}" { break }
            let parts = t.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count >= 3 else { continue }
            let pid = Int(parts[0]).flatMap { $0 > 0 ? $0 : nil }
            out.append((String(parts[2]), pid, String(parts[1])))
        }
        return out
    }

    /// Parses `launchctl print-disabled gui/<uid>`:
    ///     "com.apple.Siri.agent" => disabled     (older)
    ///     "com.apple.Siri.agent" => true         (newer)
    public static func parseDisabled(_ text: String) -> [String: Bool] {
        var out: [String: Bool] = [:]
        for line in text.components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard t.hasPrefix("\""), let close = t.dropFirst().firstIndex(of: "\""), let arrow = t.range(of: "=>") else { continue }
            let label = String(t[t.index(after: t.startIndex)..<close])
            let v = t[arrow.upperBound...].trimmingCharacters(in: .whitespaces).lowercased()
            out[label] = (v == "disabled" || v == "true")
        }
        return out
    }
}

public enum LaunchctlCommands {
    public static let tool = "/bin/launchctl"

    /// Preferred: run inside the target user's own session (avoids "125: Domain does not support
    /// specified action" when the domain is driven from another user).
    public static func toggle(_ t: ServiceToggle, currentUID: Int) throws -> ShellCommand {
        guard KeepList.canDisable(t.label) || !t.afterDisabled else {
            throw CommandError.refused("\(t.label) is on the keep-list and can never be disabled.")
        }
        let verb = t.afterDisabled ? "disable" : "enable"
        let target = "\(t.domain)/\(t.label)"
        if t.domain.hasPrefix("gui/") && t.uid == currentUID {
            return ShellCommand(tool, [verb, target], label: "\(verb.capitalized) \(t.label)")
        }
        if t.domain.hasPrefix("gui/") || t.domain.hasPrefix("user/") {
            return ShellCommand(tool, ["asuser", String(t.uid), "/usr/bin/sudo", "-u", t.user, tool, verb, target],
                                admin: true, label: "\(verb.capitalized) \(t.label) for \(t.user)")
        }
        return ShellCommand(tool, [verb, target], admin: true, label: "\(verb.capitalized) \(t.label) (\(t.domain))")
    }

    /// Fallback: drive the domain directly as root.
    public static func fallbackToggle(_ t: ServiceToggle) throws -> ShellCommand {
        guard KeepList.canDisable(t.label) || !t.afterDisabled else {
            throw CommandError.refused("\(t.label) is on the keep-list and can never be disabled.")
        }
        return ShellCommand(tool, [t.afterDisabled ? "disable" : "enable", "\(t.domain)/\(t.label)"], admin: true,
                            label: "\(t.afterDisabled ? "Disable" : "Enable") \(t.label) (root fallback)")
    }

    public static func printDomain(_ domain: String, admin: Bool) -> ShellCommand {
        ShellCommand(tool, ["print", domain], admin: admin, mutating: false)
    }

    public static func printDisabled(_ domain: String, admin: Bool) -> ShellCommand {
        ShellCommand(tool, ["print-disabled", domain], admin: admin, mutating: false)
    }

    /// The commands the user can paste into Terminal while logged in as that user, if automation fails.
    public static func manualScript(_ toggles: [ServiceToggle]) -> String {
        toggles.map { "launchctl \($0.afterDisabled ? "disable" : "enable") gui/$(id -u)/\($0.label)" }.joined(separator: "\n")
    }
}

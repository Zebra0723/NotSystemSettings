import Foundation

public enum DefaultsValue: Codable, Hashable, Sendable, CustomStringConvertible {
    case bool(Bool)
    case int(Int)
    case float(Double)
    case string(String)

    public var description: String {
        switch self {
        case .bool(let b): return b ? "On" : "Off"
        case .int(let i): return String(i)
        case .float(let d): return DefaultsValue.format(d)
        case .string(let s): return s
        }
    }

    public var boolValue: Bool? {
        switch self {
        case .bool(let b): return b
        case .int(let i): return i != 0
        case .float(let d): return d != 0
        case .string(let s): return ["1", "true", "yes"].contains(s.lowercased())
        }
    }

    public var doubleValue: Double? {
        switch self {
        case .bool(let b): return b ? 1 : 0
        case .int(let i): return Double(i)
        case .float(let d): return d
        case .string(let s): return Double(s)
        }
    }

    public var stringValue: String {
        switch self {
        case .string(let s): return s
        default: return description
        }
    }

    /// Arguments for `defaults write`.
    public var writeArguments: [String] {
        switch self {
        case .bool(let b): return ["-bool", b ? "true" : "false"]
        case .int(let i): return ["-int", String(i)]
        case .float(let d): return ["-float", DefaultsValue.format(d)]
        case .string(let s): return ["-string", s]
        }
    }

    public static func format(_ d: Double) -> String {
        if d == d.rounded() && abs(d) < 1e12 { return String(Int(d)) }
        var s = String(format: "%.4f", d)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s
    }

    /// Parses `defaults read` output into the expected type.
    public static func parse(_ raw: String, as type: ValueType) -> DefaultsValue? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        switch type {
        case .bool:
            switch t.lowercased() {
            case "1", "true", "yes": return .bool(true)
            case "0", "false", "no": return .bool(false)
            default: return nil
            }
        case .int:
            if let i = Int(t) { return .int(i) }
            if let d = Double(t) { return .int(Int(d)) }
            return nil
        case .float:
            return Double(t).map { .float($0) }
        case .string:
            return .string(t)
        }
    }

    public enum ValueType: String, Codable, Sendable { case bool, int, float, string }

    public var type: ValueType {
        switch self {
        case .bool: return .bool
        case .int: return .int
        case .float: return .float
        case .string: return .string
        }
    }

    /// Loose equality used for "is this the default" checks (1 == 1.0, true == 1).
    public func looselyEquals(_ other: DefaultsValue) -> Bool {
        if self == other { return true }
        if case .string = self { return false }
        if case .string = other { return false }
        guard let a = doubleValue, let b = other.doubleValue else { return false }
        return abs(a - b) < 0.0001
    }
}

public struct DefaultsKey: Codable, Hashable, Sendable, CustomStringConvertible {
    public var domain: String
    public var key: String
    public var currentHost: Bool

    public init(_ domain: String, _ key: String, currentHost: Bool = false) {
        self.domain = domain; self.key = key; self.currentHost = currentHost
    }

    public var description: String { "\(currentHost ? "-currentHost " : "")\(domain) \(key)" }
    public var stateKey: String { "defaults:\(currentHost ? "ch:" : "")\(domain):\(key)" }
}

public enum DefaultsCommands {
    public static let tool = "/usr/bin/defaults"

    private static func base(_ k: DefaultsKey) -> [String] { k.currentHost ? ["-currentHost"] : [] }

    public static func read(_ k: DefaultsKey) -> ShellCommand {
        ShellCommand(tool, base(k) + ["read", k.domain, k.key], mutating: false)
    }

    public static func readType(_ k: DefaultsKey) -> ShellCommand {
        ShellCommand(tool, base(k) + ["read-type", k.domain, k.key], mutating: false)
    }

    public static func write(_ k: DefaultsKey, _ v: DefaultsValue, label: String? = nil) -> ShellCommand {
        ShellCommand(tool, base(k) + ["write", k.domain, k.key] + v.writeArguments, label: label ?? "Set \(k.key) = \(v)")
    }

    public static func delete(_ k: DefaultsKey, label: String? = nil) -> ShellCommand {
        ShellCommand(tool, base(k) + ["delete", k.domain, k.key], label: label ?? "Reset \(k.key) to default")
    }

    /// Write, or delete when `value` is nil (= restore "not set").
    public static func set(_ k: DefaultsKey, _ v: DefaultsValue?, label: String? = nil) -> ShellCommand {
        if let v { return write(k, v, label: label) }
        return delete(k, label: label)
    }

    public static func export(domain: String, to path: String, currentHost: Bool = false) -> ShellCommand {
        ShellCommand(tool, (currentHost ? ["-currentHost"] : []) + ["export", domain, path], mutating: false, label: "Snapshot \(domain)")
    }

    public static func `import`(domain: String, from path: String, currentHost: Bool = false) -> ShellCommand {
        ShellCommand(tool, (currentHost ? ["-currentHost"] : []) + ["import", domain, path], label: "Restore \(domain) snapshot")
    }

    /// `defaults read` exits 1 with "does not exist" for unset keys.
    public static func isMissing(_ r: CommandResult) -> Bool {
        !r.succeeded && (r.stderr.contains("does not exist") || r.stdout.contains("does not exist"))
    }
}

public enum RelaunchTarget: String, Codable, Hashable, Sendable, CaseIterable {
    case dock = "Dock", finder = "Finder", systemUIServer = "SystemUIServer", controlCenter = "ControlCenter", logout = "Log out"

    public var command: ShellCommand? {
        switch self {
        case .logout: return nil
        default: return ShellCommand("/usr/bin/killall", [rawValue], label: "Relaunch \(rawValue)")
        }
    }
}

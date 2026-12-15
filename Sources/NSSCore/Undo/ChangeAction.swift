import Foundation

public struct DefaultsChange: Codable, Hashable, Sendable {
    public var key: DefaultsKey
    /// nil = key was not set.
    public var before: DefaultsValue?
    public var after: DefaultsValue?
    public init(key: DefaultsKey, before: DefaultsValue?, after: DefaultsValue?) {
        self.key = key; self.before = before; self.after = after
    }
    public var inverse: DefaultsChange { DefaultsChange(key: key, before: after, after: before) }
}

public enum AppRunState: String, Codable, Hashable, Sendable { case running, hidden, notRunning }

public struct Rect: Codable, Hashable, Sendable {
    public var x: Double, y: Double, width: Double, height: Double
    public init(x: Double, y: Double, width: Double, height: Double) { self.x = x; self.y = y; self.width = width; self.height = height }
}

public struct MovePair: Codable, Hashable, Sendable {
    public var from: String
    public var to: String
    public init(from: String, to: String) { self.from = from; self.to = to }
}

public struct ServiceToggle: Codable, Hashable, Sendable {
    /// e.g. "gui/502"
    public var domain: String
    public var label: String
    public var uid: Int
    public var user: String
    public var beforeDisabled: Bool
    public var afterDisabled: Bool
    public init(domain: String, label: String, uid: Int, user: String, beforeDisabled: Bool, afterDisabled: Bool) {
        self.domain = domain; self.label = label; self.uid = uid; self.user = user
        self.beforeDisabled = beforeDisabled; self.afterDisabled = afterDisabled
    }
    public var inverse: ServiceToggle {
        ServiceToggle(domain: domain, label: label, uid: uid, user: user, beforeDisabled: afterDisabled, afterDisabled: beforeDisabled)
    }
}

public struct ExtraClock: Codable, Hashable, Sendable {
    public var timeZone: String
    public var label: String
    public init(timeZone: String, label: String) { self.timeZone = timeZone; self.label = label }
}

/// Every change the app can make, with enough recorded state to undo it exactly.
public enum ChangeAction: Codable, Hashable, Sendable {
    case defaults([DefaultsChange])
    case domainSnapshot(domain: String, beforeFile: String, afterFile: String)
    case launchctl([ServiceToggle])
    case darkMode(before: Bool, after: Bool)
    case timeZone(before: String, after: String)
    case wallpaper(before: String, after: String)
    case exitNode(before: String?, after: String?)
    case app(name: String, before: AppRunState, after: AppRunState)
    case windowFrame(app: String, before: Rect, after: Rect)
    case extraClock(before: ExtraClock?, after: ExtraClock?)
    case focus(before: Bool, after: Bool, onShortcut: String, offShortcut: String)
    case shortcut(name: String, inverseName: String?)
    case moveItems([MovePair])
    case noop(String)

    public var inverse: ChangeAction {
        switch self {
        case .defaults(let c): return .defaults(c.reversed().map(\.inverse))
        case let .domainSnapshot(d, b, a): return .domainSnapshot(domain: d, beforeFile: a, afterFile: b)
        case .launchctl(let t): return .launchctl(t.reversed().map(\.inverse))
        case let .darkMode(b, a): return .darkMode(before: a, after: b)
        case let .timeZone(b, a): return .timeZone(before: a, after: b)
        case let .wallpaper(b, a): return .wallpaper(before: a, after: b)
        case let .exitNode(b, a): return .exitNode(before: a, after: b)
        case let .app(n, b, a): return .app(name: n, before: a, after: b)
        case let .windowFrame(n, b, a): return .windowFrame(app: n, before: a, after: b)
        case let .extraClock(b, a): return .extraClock(before: a, after: b)
        case let .focus(b, a, on, off): return .focus(before: a, after: b, onShortcut: on, offShortcut: off)
        case let .shortcut(n, inv):
            if let inv { return .shortcut(name: inv, inverseName: n) }
            return .noop("Shortcut “\(n)” has no undo shortcut")
        case .moveItems(let pairs): return .moveItems(pairs.reversed().map { MovePair(from: $0.to, to: $0.from) })
        case .noop(let s): return .noop(s)
        }
    }

    /// Identifies the piece of system state this action owns (used by the mode engine to
    /// hand state between overlapping modes).
    public var stateKeys: [String] {
        switch self {
        case .defaults(let c): return c.map(\.key.stateKey)
        case .domainSnapshot(let d, _, _): return ["domain:\(d)"]
        case .launchctl(let t): return t.map { "launchctl:\($0.domain)/\($0.label)" }
        case .darkMode: return ["darkMode"]
        case .timeZone: return ["timeZone"]
        case .wallpaper: return ["wallpaper"]
        case .exitNode: return ["exitNode"]
        case .app(let n, _, _): return ["app:\(n)"]
        case .windowFrame(let n, _, _): return ["window:\(n)"]
        case .extraClock: return ["extraClock"]
        case .focus: return ["focus"]
        case .shortcut(let n, _): return ["shortcut:\(n)"]
        case .moveItems(let p): return p.map { "file:\($0.from)" }
        case .noop: return []
        }
    }

    /// Returns a copy where the "before" for `stateKey` is taken from `source`'s before.
    /// Used when an earlier mode turns off while a later one still owns the same state.
    public func rebasingBefore(stateKey: String, from source: ChangeAction) -> ChangeAction {
        switch (self, source) {
        case let (.defaults(mine), .defaults(theirs)):
            guard let src = theirs.first(where: { $0.key.stateKey == stateKey }) else { return self }
            return .defaults(mine.map { $0.key.stateKey == stateKey ? DefaultsChange(key: $0.key, before: src.before, after: $0.after) : $0 })
        case let (.darkMode(_, a), .darkMode(b, _)): return .darkMode(before: b, after: a)
        case let (.timeZone(_, a), .timeZone(b, _)): return .timeZone(before: b, after: a)
        case let (.wallpaper(_, a), .wallpaper(b, _)): return .wallpaper(before: b, after: a)
        case let (.exitNode(_, a), .exitNode(b, _)): return .exitNode(before: b, after: a)
        case let (.app(n, _, a), .app(_, b, _)): return .app(name: n, before: b, after: a)
        case let (.windowFrame(n, _, a), .windowFrame(_, b, _)): return .windowFrame(app: n, before: b, after: a)
        case let (.extraClock(_, a), .extraClock(b, _)): return .extraClock(before: b, after: a)
        case let (.focus(_, a, on, off), .focus(b, _, _, _)): return .focus(before: b, after: a, onShortcut: on, offShortcut: off)
        case let (.launchctl(mine), .launchctl(theirs)):
            return .launchctl(mine.map { t in
                guard "launchctl:\(t.domain)/\(t.label)" == stateKey,
                      let s = theirs.first(where: { $0.domain == t.domain && $0.label == t.label }) else { return t }
                var n = t; n.beforeDisabled = s.beforeDisabled; return n
            })
        default: return self
        }
    }

    /// Splits off only the parts that touch the given state keys (for partial restore).
    public func restricted(to keys: Set<String>) -> ChangeAction? {
        switch self {
        case .defaults(let c):
            let k = c.filter { keys.contains($0.key.stateKey) }
            return k.isEmpty ? nil : .defaults(k)
        case .launchctl(let t):
            let k = t.filter { keys.contains("launchctl:\($0.domain)/\($0.label)") }
            return k.isEmpty ? nil : .launchctl(k)
        case .moveItems(let p):
            let k = p.filter { keys.contains("file:\($0.from)") }
            return k.isEmpty ? nil : .moveItems(k)
        default:
            return stateKeys.contains(where: keys.contains) ? self : nil
        }
    }

    public var summary: String {
        switch self {
        case .defaults(let c):
            return c.map { "\($0.key.key): \($0.before?.description ?? "unset") → \($0.after?.description ?? "unset")" }.joined(separator: ", ")
        case .domainSnapshot(let d, _, _): return "Changed \(d)"
        case .launchctl(let t):
            let dis = t.filter(\.afterDisabled).count
            return t.count == 1 ? "\(t[0].afterDisabled ? "Disable" : "Enable") \(t[0].label) (\(t[0].domain))"
                                : "\(dis) disabled, \(t.count - dis) enabled in \(t.first?.domain ?? "")"
        case let .darkMode(b, a): return "Dark mode \(b ? "on" : "off") → \(a ? "on" : "off")"
        case let .timeZone(b, a): return "Time zone \(b) → \(a)"
        case let .wallpaper(_, a): return "Wallpaper → \((a as NSString).lastPathComponent)"
        case let .exitNode(b, a): return "Exit node \(b ?? "none") → \(a ?? "none")"
        case let .app(n, b, a): return "\(n): \(b.rawValue) → \(a.rawValue)"
        case let .windowFrame(n, _, a): return "Arrange \(n) → \(Int(a.x)),\(Int(a.y)) \(Int(a.width))×\(Int(a.height))"
        case let .extraClock(b, a): return "Extra clock \(b?.label ?? "off") → \(a?.label ?? "off")"
        case let .focus(b, a, _, _): return "Focus \(b ? "on" : "off") → \(a ? "on" : "off")"
        case let .shortcut(n, _): return "Run shortcut “\(n)”"
        case .moveItems(let p): return p.count == 1 ? "Move \((p[0].from as NSString).lastPathComponent)" : "Move \(p.count) items"
        case .noop(let s): return s
        }
    }

    /// True if applying this would change nothing.
    public var isNoChange: Bool {
        switch self {
        case .defaults(let c): return c.allSatisfy { $0.before == $0.after }
        case let .darkMode(b, a): return b == a
        case let .timeZone(b, a): return b == a
        case let .wallpaper(b, a): return b == a
        case let .exitNode(b, a): return b == a
        case let .app(_, b, a): return b == a
        case let .extraClock(b, a): return b == a
        case let .focus(b, a, _, _): return b == a
        case .launchctl(let t): return t.allSatisfy { $0.beforeDisabled == $0.afterDisabled }
        case .noop: return true
        default: return false
        }
    }
}

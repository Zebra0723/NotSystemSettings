import Foundation

/// Reads and applies system state. The live implementation shells out; tests use an in-memory world.
public protocol SystemDriver: AnyObject {
    func readDefaults(_ key: DefaultsKey, type: DefaultsValue.ValueType) async throws -> DefaultsValue?
    func darkMode() async throws -> Bool
    func timeZone() async throws -> String
    func wallpaper() async throws -> String
    func exitNode() async throws -> String?
    func appState(_ name: String) async throws -> AppRunState
    func windowFrame(_ app: String) async throws -> Rect?
    func extraClock() -> ExtraClock?
    func focusOn() -> Bool
    func screenVisibleFrame() -> Rect
    func apply(_ action: ChangeAction) async throws
}

public struct FocusShortcuts: Codable, Hashable, Sendable {
    public var on: String
    public var off: String
    public init(on: String = "NSS Focus On", off: String = "NSS Focus Off") { self.on = on; self.off = off }
}

/// Turns a ChangeAction (its "after" side) into concrete commands.
public struct ActionCommandBuilder {
    public var tailscalePath: String?
    public var currentUID: Int

    public init(tailscalePath: String?, currentUID: Int) {
        self.tailscalePath = tailscalePath
        self.currentUID = currentUID
    }

    static func osa(_ script: String, label: String, mutating: Bool = true) -> ShellCommand {
        ShellCommand("/usr/bin/osascript", ["-e", script], mutating: mutating, label: label)
    }

    public func commands(for action: ChangeAction) throws -> [ShellCommand] {
        switch action {
        case .defaults(let changes):
            return changes.map { DefaultsCommands.set($0.key, $0.after, label: "\($0.key.key) → \($0.after?.description ?? "default")") }
        case let .domainSnapshot(domain, _, after):
            return [DefaultsCommands.import(domain: domain, from: after)]
        case .launchctl(let toggles):
            return try toggles.map { try LaunchctlCommands.toggle($0, currentUID: currentUID) }
        case let .darkMode(_, on):
            return [Self.osa("tell application \"System Events\" to tell appearance preferences to set dark mode to \(on)", label: on ? "Dark mode on" : "Dark mode off")]
        case let .timeZone(_, tz):
            guard TimeZoneValidator.isValid(tz) else { throw CommandError.refused("Unknown time zone \(tz)") }
            return [ShellCommand("/usr/sbin/systemsetup", ["-settimezone", tz], admin: true, label: "Time zone → \(tz)")]
        case let .wallpaper(_, path):
            return [Self.osa("tell application \"System Events\" to tell every desktop to set picture to POSIX file \(ShellQuote.appleScriptString(path))", label: "Set wallpaper")]
        case let .exitNode(_, node):
            guard let ts = tailscalePath else { throw CommandError.notFound("Tailscale CLI") }
            return [ShellCommand(ts, ["set", "--exit-node=\(node ?? "")"], label: node.map { "Exit node → \($0)" } ?? "Exit node off")]
        case let .app(name, _, state):
            let n = ShellQuote.appleScriptString(name)
            switch state {
            case .running:
                return [ShellCommand("/usr/bin/open", ["-a", name], label: "Open \(name)"),
                        Self.osa("tell application \"System Events\" to if exists application process \(n) then set visible of application process \(n) to true", label: "Show \(name)")]
            case .hidden:
                return [ShellCommand("/usr/bin/open", ["-g", "-j", "-a", name], label: "Open \(name) hidden"),
                        Self.osa("tell application \"System Events\" to if exists application process \(n) then set visible of application process \(n) to false", label: "Hide \(name)")]
            case .notRunning:
                return [Self.osa("if application \(n) is running then tell application \(n) to quit", label: "Quit \(name)")]
            }
        case let .windowFrame(app, _, f):
            let n = ShellQuote.appleScriptString(app)
            let s = "tell application \"System Events\" to tell application process \(n) to if (count of windows) > 0 then " +
                "set position of window 1 to {\(Int(f.x)), \(Int(f.y))}\n" +
                "tell application \"System Events\" to tell application process \(n) to if (count of windows) > 0 then " +
                "set size of window 1 to {\(Int(f.width)), \(Int(f.height))}"
            return [Self.osa(s, label: "Arrange \(app)")]
        case let .focus(_, on, onSC, offSC):
            return [ShellCommand("/usr/bin/shortcuts", ["run", on ? onSC : offSC], label: on ? "Focus on" : "Focus off")]
        case .shortcut(let name, _):
            return [ShellCommand("/usr/bin/shortcuts", ["run", name], label: "Run shortcut \(name)")]
        case .extraClock, .moveItems, .noop:
            return [] // handled in-process
        }
    }
}

public enum TimeZoneValidator {
    public static func isValid(_ id: String) -> Bool { TimeZone(identifier: id) != nil }

    /// `readlink /etc/localtime` → "/var/db/timezone/zoneinfo/Europe/London"
    public static func parseLocaltimeLink(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let r = t.range(of: "zoneinfo/") else { return nil }
        let id = String(t[r.upperBound...])
        return id.isEmpty ? nil : id
    }
}

/// Live driver: talks to the real system through the Executor.
public final class LiveSystemDriver: SystemDriver {
    public let executor: Executor
    public var builder: ActionCommandBuilder
    public var extraClockGet: () -> ExtraClock? = { nil }
    public var extraClockSet: (ExtraClock?) -> Void = { _ in }
    public var focusGet: () -> Bool = { false }
    public var focusSet: (Bool) -> Void = { _ in }
    public var screenFrame: () -> Rect = { Rect(x: 0, y: 25, width: 1440, height: 875) }
    public var fileMover: (MovePair) throws -> Void = { p in
        let fm = FileManager.default
        try fm.createDirectory(atPath: (p.to as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try fm.moveItem(atPath: p.from, toPath: p.to)
    }

    public init(executor: Executor, builder: ActionCommandBuilder) {
        self.executor = executor
        self.builder = builder
    }

    private func osaRead(_ script: String) async -> CommandResult {
        await executor.read("/usr/bin/osascript", ["-e", script])
    }

    public func readDefaults(_ key: DefaultsKey, type: DefaultsValue.ValueType) async throws -> DefaultsValue? {
        let r = await executor.runner.execute(DefaultsCommands.read(key))
        if r.succeeded { return DefaultsValue.parse(r.stdout, as: type) }
        if DefaultsCommands.isMissing(r) { return nil }
        throw CommandError.failed(command: DefaultsCommands.read(key).shellString, code: r.exitCode, stderr: r.stderr)
    }

    public func darkMode() async throws -> Bool {
        let r = await osaRead("tell application \"System Events\" to tell appearance preferences to get dark mode")
        guard r.succeeded else { throw CommandError.failed(command: "read dark mode", code: r.exitCode, stderr: r.stderr) }
        return r.trimmedOut == "true"
    }

    public func timeZone() async throws -> String {
        let r = await executor.read("/usr/bin/readlink", ["/etc/localtime"])
        return TimeZoneValidator.parseLocaltimeLink(r.stdout) ?? TimeZone.current.identifier
    }

    public func wallpaper() async throws -> String {
        let r = await osaRead("tell application \"System Events\" to get POSIX path of (picture of desktop 1 as text)")
        if r.succeeded, !r.trimmedOut.isEmpty { return r.trimmedOut }
        let r2 = await osaRead("tell application \"System Events\" to get picture of desktop 1")
        guard r2.succeeded else { throw CommandError.failed(command: "read wallpaper", code: r2.exitCode, stderr: r2.stderr) }
        return r2.trimmedOut
    }

    public func exitNode() async throws -> String? {
        guard let ts = builder.tailscalePath else { throw CommandError.notFound("Tailscale CLI") }
        let r = await executor.read(ts, ["status", "--json"])
        guard r.succeeded else { throw CommandError.failed(command: "tailscale status", code: r.exitCode, stderr: r.stderr) }
        return try TailscaleStatus.parse(Data(r.stdout.utf8)).currentExitNode?.displayName
    }

    public func appState(_ name: String) async throws -> AppRunState {
        let n = ShellQuote.appleScriptString(name)
        let r = await osaRead("""
        tell application "System Events"
            if not (exists application process \(n)) then return "notRunning"
            if visible of application process \(n) then return "running"
            return "hidden"
        end tell
        """)
        return AppRunState(rawValue: r.trimmedOut) ?? .notRunning
    }

    public func windowFrame(_ app: String) async throws -> Rect? {
        let n = ShellQuote.appleScriptString(app)
        let r = await osaRead("tell application \"System Events\" to tell application process \(n) to get {position, size} of window 1")
        return WindowFrameParser.parse(r.trimmedOut)
    }

    public func extraClock() -> ExtraClock? { extraClockGet() }
    public func focusOn() -> Bool { focusGet() }
    public func screenVisibleFrame() -> Rect { screenFrame() }

    public func apply(_ action: ChangeAction) async throws {
        switch action {
        case .extraClock(_, let after):
            if !executor.dryRun { extraClockSet(after) }
            return
        case .moveItems(let pairs):
            if executor.dryRun {
                executor.logger?(ActivityEntry(kind: .dryRun, title: "Move \(pairs.count) item(s)", detail: pairs.map { "\($0.from) → \($0.to)" }.joined(separator: "\n")))
                return
            }
            for p in pairs { try PathSafety.assertSafeToMove(p.from); try fileMover(p) }
            return
        case .noop:
            return
        default: break
        }
        let cmds = try builder.commands(for: action)
        let results = try await executor.runBatch(cmds, title: action.summary)
        if let bad = results.firstIndex(where: { !$0.succeeded && !$0.skipped }) {
            throw CommandError.failed(command: cmds[bad].shellString, code: results[bad].exitCode, stderr: results[bad].stderr.isEmpty ? results[bad].stdout : results[bad].stderr)
        }
        if case let .focus(_, on, _, _) = action, !executor.dryRun { focusSet(on) }
    }
}

public enum WindowFrameParser {
    /// osascript returns "x, y, w, h" for {position, size}.
    public static func parse(_ s: String) -> Rect? {
        let nums = s.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard nums.count == 4 else { return nil }
        return Rect(x: nums[0], y: nums[1], width: nums[2], height: nums[3])
    }
}

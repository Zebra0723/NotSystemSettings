import Foundation
@testable import NSSCore

/// In-memory "Mac" used by the mode-engine and undo tests.
struct World: Equatable {
    var defaults: [DefaultsKey: DefaultsValue] = [:]
    var dark = false
    var tz = "Europe/London"
    var wallpaper = "/Users/me/Pictures/mountains.heic"
    var exitNode: String? = nil
    var apps: [String: AppRunState] = [:]
    var frames: [String: Rect] = [:]
    var clock: ExtraClock? = nil
    var focus = false
    var files: Set<String> = []
}

final class MockDriver: SystemDriver {
    var world = World()
    var shortcutsRun: [String] = []
    var failOn: Set<String> = []

    func readDefaults(_ key: DefaultsKey, type: DefaultsValue.ValueType) async throws -> DefaultsValue? { world.defaults[key] }
    func darkMode() async throws -> Bool { world.dark }
    func timeZone() async throws -> String { world.tz }
    func wallpaper() async throws -> String { world.wallpaper }
    func exitNode() async throws -> String? { world.exitNode }
    func appState(_ name: String) async throws -> AppRunState { world.apps[name] ?? .notRunning }
    func windowFrame(_ app: String) async throws -> Rect? { world.apps[app] == .notRunning || world.apps[app] == nil ? nil : (world.frames[app] ?? Rect(x: 10, y: 10, width: 800, height: 600)) }
    func extraClock() -> ExtraClock? { world.clock }
    func focusOn() -> Bool { world.focus }
    func screenVisibleFrame() -> Rect { Rect(x: 0, y: 25, width: 1500, height: 900) }

    func apply(_ action: ChangeAction) async throws {
        if action.stateKeys.contains(where: failOn.contains) { throw CommandError.refused("simulated failure") }
        switch action {
        case .defaults(let c): for ch in c { world.defaults[ch.key] = ch.after }
        case .darkMode(_, let a): world.dark = a
        case .timeZone(_, let a): world.tz = a
        case .wallpaper(_, let a): world.wallpaper = a
        case .exitNode(_, let a): world.exitNode = a
        case let .app(n, _, a): world.apps[n] = a == .notRunning ? nil : a
        case let .windowFrame(n, _, a): world.frames[n] = a
        case .extraClock(_, let a): world.clock = a
        case let .focus(_, on, onS, offS): world.focus = on; shortcutsRun.append(on ? onS : offS)
        case .shortcut(let n, _): shortcutsRun.append(n)
        case .moveItems(let p): for m in p { world.files.remove(m.from); world.files.insert(m.to) }
        case .launchctl, .domainSnapshot, .noop: break
        }
    }
}

/// Records commands instead of running them; returns canned output.
final class RecordingRunner: CommandRunning {
    var executed: [ShellCommand] = []
    var responder: (ShellCommand) -> CommandResult = { _ in CommandResult(exitCode: 0) }
    func execute(_ command: ShellCommand) async -> CommandResult {
        executed.append(command)
        return responder(command)
    }
}

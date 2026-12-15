import Foundation

public struct ModeReport: Sendable {
    public init() {}
    public var applied: [ChangeAction] = []
    public var failures: [(step: String, error: String)] = []
    public var relaunch: Set<RelaunchTarget> = []
    public var handedOff: [String] = []
}

/// Activates / deactivates modes. Turning a mode OFF restores exactly what it changed.
/// If a later-activated mode still owns some of the same state, that state is left alone and the
/// later mode inherits the original "before" value, so the last mode to turn off restores the
/// true original.
public final class ModeEngine {
    public private(set) var active: [ActiveModeRecord]
    public let driver: SystemDriver
    public var catalog: [String: SettingDefinition]
    public var focusShortcuts: FocusShortcuts
    public var onChange: (([ActiveModeRecord]) -> Void)?

    public init(driver: SystemDriver, active: [ActiveModeRecord] = [], catalog: [String: SettingDefinition] = SettingsCatalog.byID,
                focusShortcuts: FocusShortcuts = FocusShortcuts()) {
        self.driver = driver
        self.active = active
        self.catalog = catalog
        self.focusShortcuts = focusShortcuts
    }

    public func isActive(_ id: UUID) -> Bool { active.contains { $0.modeID == id } }

    /// Reads current state and builds the action (before = now, after = what the step wants).
    public func capture(_ step: ModeStep) async throws -> ChangeAction {
        switch step {
        case let .setting(id, value):
            guard let def = catalog[id] else { throw CommandError.notFound("Setting \(id)") }
            var changes: [DefaultsChange] = []
            for (k, v) in def.targetValues(for: value) {
                changes.append(DefaultsChange(key: k, before: try await driver.readDefaults(k, type: v.type), after: v))
            }
            return .defaults(changes)
        case .desktopIcons(let on):
            return try await capture(.setting(id: "finder.desktopIcons", value: .bool(on)))
        case .focus(let on):
            return .focus(before: driver.focusOn(), after: on, onShortcut: focusShortcuts.on, offShortcut: focusShortcuts.off)
        case .notifications(let on):
            return try await capture(.focus(on: !on))
        case let .runShortcut(name, undo):
            return .shortcut(name: name, inverseName: undo)
        case .openApp(let a):
            return .app(name: a, before: try await driver.appState(a), after: .running)
        case .quitApp(let a):
            return .app(name: a, before: try await driver.appState(a), after: .notRunning)
        case .hideApp(let a):
            return .app(name: a, before: try await driver.appState(a), after: .hidden)
        case let .arrangeWindow(app, preset):
            let target = preset.frame(in: driver.screenVisibleFrame())
            guard let before = try await driver.windowFrame(app) else {
                throw CommandError.refused("\(app) has no window to arrange (is it open? Accessibility permission granted?)")
            }
            return .windowFrame(app: app, before: before, after: target)
        case .wallpaper(let path):
            return .wallpaper(before: try await driver.wallpaper(), after: path)
        case .darkMode(let on):
            return .darkMode(before: try await driver.darkMode(), after: on)
        case .timeZone(let tz):
            return .timeZone(before: try await driver.timeZone(), after: tz)
        case .exitNode(let node):
            return .exitNode(before: try await driver.exitNode(), after: node)
        case .extraClock(let c):
            return .extraClock(before: driver.extraClock(), after: c)
        }
    }

    public func relaunchTargets(for step: ModeStep) -> Set<RelaunchTarget> {
        switch step {
        case .setting(let id, _): return catalog[id]?.relaunch.map { [$0] } ?? []
        case .desktopIcons: return [.finder]
        default: return []
        }
    }

    @discardableResult
    public func activate(_ mode: Mode) async -> ModeReport {
        var report = ModeReport()
        guard !isActive(mode.id) else { return report }
        var recorded: [RecordedAction] = []
        for item in mode.steps where item.enabled {
            do {
                // Window arrangement needs the app to be up first; give freshly opened apps a moment.
                if case .arrangeWindow = item.step, recorded.contains(where: { if case .app(_, .notRunning, .running) = $0.action { return true }; return false }) {
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                }
                let action = try await capture(item.step)
                if !action.isNoChange { try await driver.apply(action) }
                recorded.append(RecordedAction(action: action, restore: item.restoreOnDeactivate))
                report.applied.append(action)
                report.relaunch.formUnion(relaunchTargets(for: item.step))
            } catch {
                report.failures.append((item.step.title, error.localizedDescription))
            }
        }
        active.append(ActiveModeRecord(modeID: mode.id, modeName: mode.name, activatedAt: Date(), actions: recorded))
        onChange?(active)
        return report
    }

    @discardableResult
    public func deactivate(_ modeID: UUID) async -> ModeReport {
        var report = ModeReport()
        guard let idx = active.firstIndex(where: { $0.modeID == modeID }) else { return report }
        let record = active[idx]
        for rec in record.actions.reversed() {
            var keep = Set<String>()
            for key in rec.action.stateKeys {
                // Hand ownership to the next mode (activated later) that also touched this state.
                if let laterIdx = active.indices.first(where: { $0 > idx && active[$0].actions.contains { $0.action.stateKeys.contains(key) } }),
                   let aIdx = active[laterIdx].actions.firstIndex(where: { $0.action.stateKeys.contains(key) }) {
                    active[laterIdx].actions[aIdx].action = active[laterIdx].actions[aIdx].action.rebasingBefore(stateKey: key, from: rec.action)
                    report.handedOff.append(key)
                } else {
                    keep.insert(key)
                }
            }
            guard rec.restore, let part = rec.action.restricted(to: keep) else { continue }
            let undo = part.inverse
            if undo.isNoChange { continue }
            do {
                try await driver.apply(undo)
                report.applied.append(undo)
                if case .defaults(let c) = undo {
                    for ch in c { if let def = catalog.values.first(where: { $0.key == ch.key }), let r = def.relaunch { report.relaunch.insert(r) } }
                }
            } catch {
                report.failures.append((undo.summary, error.localizedDescription))
            }
        }
        active.remove(at: idx)
        onChange?(active)
        return report
    }
}

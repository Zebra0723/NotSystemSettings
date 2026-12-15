import SwiftUI
import AppKit
import UniformTypeIdentifiers
import NSSCore

/// Runs `body` on the main thread, synchronously, from any thread.
func onMain<T>(_ body: () -> T) -> T {
    if Thread.isMainThread { return body() }
    return DispatchQueue.main.sync(execute: body)
}

struct PreviewRequest: Identifiable {
    let id = UUID()
    let commands: [ShellCommand]
    let resume: (Bool) -> Void
}

struct RelaunchRequest: Identifiable {
    let id = UUID()
    let targets: [RelaunchTarget]
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    // MARK: Stores
    let store: ConfigStore
    let executor: Executor
    let historyStore: HistoryStore
    let activityStore: ActivityLogStore
    let driver: LiveSystemDriver
    let engine: ModeEngine

    // MARK: Published state
    @Published var config: AppConfig { didSet { configChanged(oldValue) } }
    @Published var selection: Pane? = .settings(.dock)
    @Published private(set) var back: [Pane] = []
    @Published private(set) var forward: [Pane] = []
    @Published var sidebarSearch = ""

    @Published var values: [String: DefaultsValue] = [:]
    @Published var loaded: Set<String> = []
    @Published var verifying = false
    @Published var verifyProgress = 0.0

    @Published var history: [HistoryEntry] = []
    @Published var activity: [ActivityEntry] = []
    @Published var activeModeIDs: Set<UUID> = []
    @Published var busyModes: Set<UUID> = []

    @Published var showPalette = false
    @Published var showSetup = false
    @Published var preview: PreviewRequest?
    @Published var relaunch: RelaunchRequest?
    @Published var toast: String?
    @Published var errorAlert: String?
    @Published var clockText = ""

    let currentUID = Int(getuid())
    let osBuild = ProcessInfo.processInfo.operatingSystemVersionString

    var tailscalePath: String? { TailscaleStatus.findCLI(configured: config.tailscale.cliPath) }

    private var clockTimer: Timer?

    private init() {
        store = ConfigStore(directory: ConfigStore.defaultDirectory())
        let cfg = store.load()
        config = cfg
        executor = Executor(runner: ProcessRunner(), dryRun: cfg.dryRun, preview: cfg.powerUserPreview)
        historyStore = HistoryStore(url: store.historyURL)
        activityStore = ActivityLogStore(url: store.activityURL)
        driver = LiveSystemDriver(executor: executor,
                                  builder: ActionCommandBuilder(tailscalePath: TailscaleStatus.findCLI(configured: cfg.tailscale.cliPath), currentUID: Int(getuid())))
        engine = ModeEngine(driver: driver, active: store.loadActiveModes(), focusShortcuts: cfg.focus)
        history = historyStore.entries
        activity = activityStore.entries
        activeModeIDs = Set(engine.active.map(\.modeID))
        wire()
        showSetup = !cfg.setupCompleted
        startClock()
    }

    private func wire() {
        executor.logger = { [weak self] e in
            Task { @MainActor in self?.log(e) }
        }
        executor.confirm = { [weak self] cmds in
            await withCheckedContinuation { cont in
                Task { @MainActor in
                    guard let self else { cont.resume(returning: false); return }
                    self.preview = PreviewRequest(commands: cmds) { ok in cont.resume(returning: ok) }
                }
            }
        }
        driver.extraClockGet = { [weak self] in onMain { MainActor.assumeIsolated { self?.config.extraClock } } }
        driver.extraClockSet = { [weak self] c in onMain { MainActor.assumeIsolated { self?.config.extraClock = c } } }
        driver.focusGet = { [weak self] in onMain { MainActor.assumeIsolated { self?.config.focusIsOn ?? false } } }
        driver.focusSet = { [weak self] on in onMain { MainActor.assumeIsolated { self?.config.focusIsOn = on } } }
        driver.screenFrame = { onMain { MainActor.assumeIsolated { ScreenGeometry.visibleFrameTopLeft() } } }
        engine.onChange = { [weak self] records in
            Task { @MainActor in
                self?.store.saveActiveModes(records)
                self?.activeModeIDs = Set(records.map(\.modeID))
            }
        }
    }

    private func configChanged(_ old: AppConfig) {
        executor.dryRun = config.dryRun
        executor.preview = config.powerUserPreview
        driver.builder.tailscalePath = tailscalePath
        engine.focusShortcuts = config.focus
        do { try store.save(config) } catch { log(ActivityEntry(kind: .error, title: "Could not save config", detail: error.localizedDescription, success: false)) }
        if old.modes != config.modes || old.paletteHotkey != config.paletteHotkey { HotkeyCenter.shared.reload(self) }
        if old.extraClock != config.extraClock { updateClock() }
        if old.screenshotTidy != config.screenshotTidy { ScreenshotWatcher.shared.configure(self) }
    }

    // MARK: Navigation

    func go(_ pane: Pane) {
        guard pane != selection else { return }
        if let s = selection { back.append(s) }
        forward.removeAll()
        selection = pane
    }

    func noteSelectionChange(from old: Pane?) {
        // Called when the sidebar List changes selection directly.
        if let old, old != selection, back.last != old { back.append(old); forward.removeAll() }
    }

    func goBack() {
        guard let p = back.popLast() else { return }
        if let s = selection { forward.append(s) }
        selection = p
    }

    func goForward() {
        guard let p = forward.popLast() else { return }
        if let s = selection { back.append(s) }
        selection = p
    }

    // MARK: Logging / feedback

    func log(_ e: ActivityEntry) {
        activityStore.append(e)
        activity = activityStore.entries
    }

    func info(_ title: String, _ detail: String = "") {
        log(ActivityEntry(kind: .info, title: title, detail: detail))
    }

    func flash(_ message: String) {
        toast = message
        let m = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { [weak self] in
            if self?.toast == m { self?.toast = nil }
        }
    }

    func fail(_ title: String, _ error: Error) {
        if case CommandError.cancelledByUser = error { flash("Cancelled"); return }
        log(ActivityEntry(kind: .error, title: title, detail: error.localizedDescription, success: false))
        errorAlert = "\(title)\n\n\(error.localizedDescription)"
    }

    // MARK: Change pipeline (everything that changes the system goes through here)

    /// Applies an action, records it in Undo History and the Activity log.
    @discardableResult
    func perform(_ action: ChangeAction, title: String, source: String) async -> Bool {
        let commands = ((try? driver.builder.commands(for: action)) ?? []).map(\.shellString)
        do {
            if case .launchctl(let toggles) = action {
                let ok = try await applyServiceToggles(toggles)
                if ok.isEmpty { return false }
                record(.launchctl(ok), title: title, source: source, commands: commands)
                return true
            }
            try await driver.apply(action)
            record(action, title: title, source: source, commands: commands)
            return true
        } catch {
            fail(title, error)
            return false
        }
    }

    func record(_ action: ChangeAction, title: String, source: String, commands: [String]) {
        if config.dryRun {
            log(ActivityEntry(kind: .dryRun, title: "[Dry run] \(title)", detail: action.summary))
            return
        }
        historyStore.record(HistoryEntry(title: title, source: source, action: action, commands: commands))
        history = historyStore.entries
        log(ActivityEntry(kind: .change, title: title, detail: action.summary))
    }

    func undo(_ entry: HistoryEntry) async {
        let inverse = entry.action.inverse
        if case .noop(let why) = inverse { errorAlert = "Can't undo: \(why)"; return }
        let ok = await perform(inverse, title: "Undo: \(entry.title)", source: "Undo")
        guard ok, !config.dryRun else { return }
        historyStore.markUndone(entry.id)
        history = historyStore.entries
        if case .defaults(let changes) = inverse {
            await refreshValues()
            let targets = Set(changes.compactMap { ch in SettingsCatalog.all.first { $0.allKeys.contains(ch.key) }?.relaunch })
            askRelaunch(targets)
        }
        flash("Undone: \(entry.title)")
    }

    /// Disables/enables services. Tries inside the user's own session first, then the root
    /// fallback. Returns the toggles that verifiably succeeded.
    func applyServiceToggles(_ toggles: [ServiceToggle]) async throws -> [ServiceToggle] {
        let builder = driver.builder
        let primary = try toggles.map { try LaunchctlCommands.toggle($0, currentUID: builder.currentUID) }
        let r1 = try await executor.runBatch(primary, title: "Change background services")
        if config.dryRun { return toggles }
        var ok: [ServiceToggle] = []
        var retry: [ServiceToggle] = []
        for (t, r) in zip(toggles, r1) { if r.succeeded { ok.append(t) } else { retry.append(t) } }
        if !retry.isEmpty {
            let fb = try retry.map { try LaunchctlCommands.fallbackToggle($0) }
            let r2 = try await executor.runBatch(fb, title: "Retry service changes as root")
            var stillFailing: [(ServiceToggle, CommandResult)] = []
            for (t, r) in zip(retry, r2) { if r.succeeded { ok.append(t) } else { stillFailing.append((t, r)) } }
            if !stillFailing.isEmpty {
                let first = stillFailing[0].1
                let hint = (first.stdout + first.stderr).contains("125")
                    ? "launchctl said “125: Domain does not support specified action”. That usually means \(stillFailing[0].0.user)'s login session is stuck or not running."
                    : "launchctl failed: \((first.stderr.isEmpty ? first.stdout : first.stderr).prefix(200))"
                errorAlert = """
                \(stillFailing.count) service change(s) could not be applied.

                \(hint)

                Fix: log in as \(stillFailing[0].0.user) (fast user switching is fine), open Terminal and run:

                \(LaunchctlCommands.manualScript(stillFailing.map(\.0)))

                Then log out and back in.
                """
            }
        }
        return ok
    }

    // MARK: Settings

    func refreshValues(_ defs: [SettingDefinition] = SettingsCatalog.all) async {
        for d in defs {
            if let v = try? await driver.readDefaults(d.key, type: d.control.valueType) { values[d.id] = v } else { values[d.id] = nil }
            loaded.insert(d.id)
        }
    }

    func value(_ d: SettingDefinition) -> DefaultsValue? { values[d.id] }
    func effective(_ d: SettingDefinition) -> DefaultsValue? { values[d.id] ?? d.defaultValue }
    func isDefault(_ d: SettingDefinition) -> Bool { values[d.id] == nil }

    func isVisible(_ d: SettingDefinition) -> Bool {
        if config.hiddenSettings.contains(d.id) { return false }
        if config.showUnverified { return true }
        return config.verification.osBuild == osBuild && config.verification.results[d.id]?.verified == true
    }

    func set(_ d: SettingDefinition, to value: DefaultsValue?) async {
        var changes: [DefaultsChange] = []
        let targets: [(DefaultsKey, DefaultsValue?)] = value.map { v in d.targetValues(for: v).map { ($0.0, Optional($0.1)) } } ?? d.allKeys.map { ($0, nil) }
        for (k, v) in targets {
            let before = try? await driver.readDefaults(k, type: v?.type ?? d.control.valueType)
            changes.append(DefaultsChange(key: k, before: before ?? nil, after: v))
        }
        let action = ChangeAction.defaults(changes)
        if action.isNoChange { return }
        let ok = await perform(action, title: value == nil ? "\(d.title): reset to default" : "\(d.title): \(d.display(value))", source: d.category.title)
        guard ok else { return }
        await refreshValues([d])
        if let r = d.relaunch { askRelaunch([r]) }
    }

    func askRelaunch(_ targets: Set<RelaunchTarget>) {
        let t = targets.filter { $0 != .logout }
        if targets.contains(.logout) { flash("Takes full effect after you log out and back in.") }
        guard !t.isEmpty else { return }
        if config.autoRelaunch { Task { await doRelaunch(Array(t)) } } else { relaunch = RelaunchRequest(targets: t.sorted { $0.rawValue < $1.rawValue }) }
    }

    func doRelaunch(_ targets: [RelaunchTarget]) async {
        let cmds = targets.compactMap(\.command)
        do { _ = try await executor.runBatch(cmds, title: "Relaunch") } catch { fail("Relaunch", error) }
    }

    func addDockSpacer(small: Bool) async {
        let dir = store.snapshotsDir
        let stamp = Int(Date().timeIntervalSince1970)
        let before = dir.appendingPathComponent("dock-\(stamp)-before.plist").path
        let after = dir.appendingPathComponent("dock-\(stamp)-after.plist").path
        do {
            _ = try await executor.run(DefaultsCommands.export(domain: "com.apple.dock", to: before))
            try await executor.runChecked(SettingsCatalog.addSpacerCommand(small: small))
            _ = try await executor.run(DefaultsCommands.export(domain: "com.apple.dock", to: after))
            record(.domainSnapshot(domain: "com.apple.dock", beforeFile: before, afterFile: after),
                   title: small ? "Add small Dock spacer" : "Add Dock spacer", source: "Dock",
                   commands: [SettingsCatalog.addSpacerCommand(small: small).shellString])
            askRelaunch([.dock])
        } catch { fail("Add Dock spacer", error) }
    }

    // MARK: Verification

    func verifyIfNeeded() async {
        if config.verification.osBuild != osBuild || config.verification.results.count < SettingsCatalog.all.count {
            await verifyAll()
        }
    }

    func verifyAll() async {
        guard !verifying else { return }
        verifying = true; verifyProgress = 0
        let v = SettingVerifier(executor: executor)
        var results: [String: VerificationResult] = [:]
        let all = SettingsCatalog.all
        for (i, s) in all.enumerated() {
            results[s.id] = await v.verify(s)
            verifyProgress = Double(i + 1) / Double(all.count)
        }
        config.verification = VerificationCache(osBuild: osBuild, results: results)
        let bad = results.values.filter { !$0.verified }.count
        info("Verified \(all.count - bad) of \(all.count) settings on \(osBuild)", results.values.filter { !$0.verified }.map { "\($0.settingID): \($0.note)" }.joined(separator: "\n"))
        verifying = false
        await refreshValues()
    }

    // MARK: Modes

    func isActive(_ m: Mode) -> Bool { activeModeIDs.contains(m.id) }

    func toggle(_ mode: Mode) async {
        guard !busyModes.contains(mode.id) else { return }
        busyModes.insert(mode.id)
        defer { busyModes.remove(mode.id) }
        let turningOn = !engine.isActive(mode.id)
        let report = turningOn ? await engine.activate(mode) : await engine.deactivate(mode.id)
        let src = "Mode: \(mode.name)"
        for a in report.applied {
            record(a, title: "\(mode.name) \(turningOn ? "on" : "off"): \(a.summary)", source: src,
                   commands: ((try? driver.builder.commands(for: a)) ?? []).map(\.shellString))
        }
        log(ActivityEntry(kind: .mode, title: "\(mode.name) \(turningOn ? "on" : "off")",
                          detail: "\(report.applied.count) change(s)" + (report.handedOff.isEmpty ? "" : ", kept \(report.handedOff.count) owned by another active mode"),
                          success: report.failures.isEmpty))
        if !report.failures.isEmpty {
            errorAlert = "\(mode.name): \(report.failures.count) step(s) failed\n\n" + report.failures.map { "• \($0.step): \($0.error)" }.joined(separator: "\n")
        } else {
            flash("\(mode.name) \(turningOn ? "on" : "off")")
        }
        askRelaunch(report.relaunch)
        await refreshValues()
    }

    // MARK: Extra clock

    private func startClock() {
        updateClock()
        clockTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.updateClock() }
        }
    }

    func updateClock() {
        guard let c = config.extraClock, let tz = TimeZone(identifier: c.timeZone) else { clockText = ""; return }
        let f = DateFormatter()
        f.timeZone = tz
        f.dateFormat = "HH:mm"
        clockText = "\(c.label) \(f.string(from: Date()))"
    }

    // MARK: Config import / export

    func exportConfig() {
        let p = NSSavePanel()
        p.nameFieldStringValue = "NotSystemSettings-config.json"
        p.allowedContentTypes = [.json]
        guard p.runModal() == .OK, let url = p.url else { return }
        do { try ConfigStore.encode(config).write(to: url); flash("Exported configuration") } catch { fail("Export", error) }
    }

    func importConfig() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.json]
        guard p.runModal() == .OK, let url = p.url else { return }
        do {
            let new = try ConfigStore.decode(Data(contentsOf: url))
            let backup = store.directory.appendingPathComponent("config-before-import-\(Int(Date().timeIntervalSince1970)).json")
            try? ConfigStore.encode(config).write(to: backup)
            config = new
            flash("Imported configuration (previous one backed up)")
        } catch { fail("Import", error) }
    }

    // MARK: Palette

    var paletteItems: [PaletteItem] {
        var items = Pane.all.map { PaletteItem(id: "pane:\($0.key)", kind: .section, title: $0.title, subtitle: "Section", symbol: $0.symbol, keywords: $0.blurb) }
        items += SettingsCatalog.all.filter(isVisible).map {
            PaletteItem(id: "setting:\($0.id)", kind: .setting, title: $0.title, subtitle: $0.category.title, symbol: $0.category.symbol, keywords: $0.searchText)
        }
        items += config.modes.map {
            PaletteItem(id: "mode:\($0.id.uuidString)", kind: .mode, title: "\(isActive($0) ? "Turn off" : "Turn on") \($0.name)", subtitle: "Mode", symbol: $0.symbol, keywords: "mode \($0.name)")
        }
        items += [
            PaletteItem(id: "action:dryrun", kind: .action, title: config.dryRun ? "Turn off dry-run" : "Turn on dry-run", subtitle: "Action", symbol: "testtube.2"),
            PaletteItem(id: "action:verify", kind: .action, title: "Re-verify settings", subtitle: "Action", symbol: "checkmark.seal"),
            PaletteItem(id: "action:spacer", kind: .action, title: "Add Dock spacer", subtitle: "Action", symbol: "dock.rectangle"),
            PaletteItem(id: "action:relaunchDock", kind: .action, title: "Relaunch Dock", subtitle: "Action", symbol: "arrow.clockwise"),
            PaletteItem(id: "action:relaunchFinder", kind: .action, title: "Relaunch Finder", subtitle: "Action", symbol: "arrow.clockwise"),
            PaletteItem(id: "action:undoLast", kind: .action, title: "Undo last change", subtitle: "Action", symbol: "arrow.uturn.backward"),
            PaletteItem(id: "action:setup", kind: .action, title: "Open setup assistant", subtitle: "Action", symbol: "wand.and.stars"),
            PaletteItem(id: "action:export", kind: .action, title: "Export configuration…", subtitle: "Action", symbol: "square.and.arrow.up"),
            PaletteItem(id: "action:import", kind: .action, title: "Import configuration…", subtitle: "Action", symbol: "square.and.arrow.down"),
        ]
        return items
    }

    func runPalette(_ item: PaletteItem) {
        showPalette = false
        let parts = item.id.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return }
        switch parts[0] {
        case "pane":
            if let p = Pane.all.first(where: { $0.key == parts[1] }) { go(p) }
        case "setting":
            if let d = SettingsCatalog.byID[parts[1]] { go(.settings(d.category)); highlightedSetting = d.id }
        case "mode":
            if let m = config.modes.first(where: { $0.id.uuidString == parts[1] }) { Task { await toggle(m) } }
        case "action":
            switch parts[1] {
            case "dryrun": config.dryRun.toggle()
            case "verify": Task { await verifyAll() }
            case "spacer": Task { await addDockSpacer(small: false) }
            case "relaunchDock": Task { await doRelaunch([.dock]) }
            case "relaunchFinder": Task { await doRelaunch([.finder]) }
            case "undoLast": if let e = history.first(where: { !$0.undone && $0.source != "Undo" }) { Task { await undo(e) } }
            case "setup": showSetup = true
            case "export": exportConfig()
            case "import": importConfig()
            default: break
            }
        default: break
        }
    }

    @Published var highlightedSetting: String?
}

enum ScreenGeometry {
    /// Main screen's visible frame, converted to top-left-origin global coordinates (System Events).
    @MainActor static func visibleFrameTopLeft() -> Rect {
        guard let screen = NSScreen.main ?? NSScreen.screens.first, let primary = NSScreen.screens.first else {
            return Rect(x: 0, y: 25, width: 1440, height: 875)
        }
        let vf = screen.visibleFrame
        let top = primary.frame.height - (vf.origin.y + vf.height)
        return Rect(x: vf.origin.x, y: top, width: vf.width, height: vf.height)
    }
}

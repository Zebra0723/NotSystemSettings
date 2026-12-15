import SwiftUI
import AppKit
import NSSCore

// MARK: - Users & memory

@MainActor
final class UsersModel: ObservableObject {
    static let shared = UsersModel()
    @Published var users: [MacUser] = []
    @Published var memory: [Int: UserMemory] = [:]
    @Published var loading = false
    @Published var lastRefresh: Date?
    @Published var loginTimes: [Int: Date] = [:]
    var app: AppModel { AppModel.shared }

    func refresh() async {
        guard !loading else { return }
        loading = true
        defer { loading = false; lastRefresh = Date() }
        let ex = app.executor
        let dscl = await ex.read("/usr/bin/dscl", [".", "-list", "/Users", "UniqueID"])
        let ps = await ex.runner.execute(MemoryParser.psCommand)
        let top = await ex.runner.execute(MemoryParser.topCommand)
        let loggedIn = UserListParser.loggedInUIDs(psOutput: ps.stdout)
        var list: [MacUser] = []
        for (name, uid) in UserListParser.parseDSCL(dscl.stdout) {
            let rn = await ex.read("/usr/bin/dscl", [".", "-read", "/Users/\(name)", "RealName"])
            list.append(MacUser(name: name, realName: UserListParser.parseRealName(rn.stdout) ?? name, uid: uid, loggedIn: loggedIn.contains(uid)))
        }
        users = list
        let names = Dictionary(uniqueKeysWithValues: list.map { ($0.uid, $0.name) })
        let agg = MemoryParser.aggregate(top: top.stdout, ps: ps.stdout, users: names)
        memory = Dictionary(uniqueKeysWithValues: agg.map { ($0.uid, $0) })
        // Session start = loginwindow start time (for the "reads high for ~10 min" note).
        let lw = await ex.read("/bin/ps", ["-axo", "uid=,etime=,comm="])
        for line in lw.stdout.components(separatedBy: "\n") where line.hasSuffix("loginwindow") {
            let p = line.split(separator: " ", omittingEmptySubsequences: true)
            if p.count >= 2, let uid = Int(p[0]), let secs = MemoryParser.parseElapsed(String(p[1])) {
                loginTimes[uid] = Date().addingTimeInterval(-Double(secs))
            }
        }
    }

    func recentlyLoggedIn(_ uid: Int) -> Bool {
        guard let t = loginTimes[uid] else { return false }
        return Date().timeIntervalSince(t) < 600
    }
}

// MARK: - Background services

@MainActor
final class ServicesModel: ObservableObject {
    static let shared = ServicesModel()
    @Published var domain = "gui/\(getuid())"
    @Published var services: [LaunchService] = []
    @Published var loading = false
    @Published var error: String?
    var app: AppModel { AppModel.shared }

    func domainUID(_ domain: String) -> Int? {
        domain.hasPrefix("gui/") ? Int(domain.dropFirst(4)) : nil
    }

    func needsAdmin(_ domain: String) -> Bool {
        if let uid = domainUID(domain) { return uid != app.currentUID }
        return false
    }

    /// Loads a domain's services + disabled map + memory. Returns nil on failure.
    func load(domain: String) async -> [LaunchService]? {
        let ex = app.executor
        let admin = needsAdmin(domain)
        do {
            let rs = try await ex.runBatch([LaunchctlCommands.printDomain(domain, admin: admin), LaunchctlCommands.printDisabled(domain, admin: admin)],
                                           title: "Read services for \(domain)")
            guard rs[0].succeeded else {
                error = "launchctl print \(domain) failed: \(rs[0].stderr.isEmpty ? rs[0].stdout : rs[0].stderr)"
                return nil
            }
            let disabled = LaunchctlParser.parseDisabled(rs[1].stdout)
            let top = await ex.runner.execute(MemoryParser.topCommand)
            let mem = Dictionary(MemoryParser.parseTop(top.stdout).map { ($0.pid, $0.footprint) }, uniquingKeysWith: { a, _ in a })
            var list = LaunchctlParser.parseServices(rs[0].stdout).map {
                LaunchService(label: $0.label, pid: $0.pid, lastExit: $0.lastExit, domain: domain,
                              disabled: disabled[$0.label] ?? false, plistPath: nil, footprint: $0.pid.flatMap { mem[$0] })
            }
            for (label, isDisabled) in disabled where isDisabled && !list.contains(where: { $0.label == label }) {
                list.append(LaunchService(label: label, pid: nil, lastExit: "-", domain: domain, disabled: true, plistPath: nil, footprint: nil))
            }
            error = nil
            return list.sorted { ($0.footprint ?? -1, $1.label) > ($1.footprint ?? -1, $0.label) }
        } catch {
            if case CommandError.cancelledByUser = error { self.error = "Administrator access is needed to read another user's services." }
            else { self.error = error.localizedDescription }
            return nil
        }
    }

    func refresh() async {
        loading = true
        defer { loading = false }
        services = await load(domain: domain) ?? []
    }

    func setDisabled(_ s: LaunchService, _ disabled: Bool) async {
        guard !disabled || KeepList.canDisable(s.label) else { app.errorAlert = "\(s.label) is on the keep-list and is locked."; return }
        let uid = domainUID(s.domain) ?? 0
        let user = UsersModel.shared.users.first { $0.uid == uid }?.name ?? NSUserName()
        let t = ServiceToggle(domain: s.domain, label: s.label, uid: uid, user: user, beforeDisabled: s.disabled, afterDisabled: disabled)
        if await app.perform(.launchctl([t]), title: "\(disabled ? "Disable" : "Enable") \(s.label)", source: "Background Services") {
            await refresh()
            app.flash("\(disabled ? "Disabled" : "Enabled") — takes effect at next login (or reboot for system daemons).")
        }
    }
}

// MARK: - Diet

@MainActor
final class DietModel: ObservableObject {
    @Published var plan: DietPlan?
    @Published var loading = false
    @Published var applying = false
    @Published var applied: DietRecord?
    @Published var verified: [String: Bool] = [:]
    @Published var error: String?
    let user: MacUser
    var app: AppModel { AppModel.shared }

    init(user: MacUser) { self.user = user }

    var domain: String { "gui/\(user.uid)" }

    func buildPlan() async {
        loading = true
        defer { loading = false }
        guard user.loggedIn || user.uid == app.currentUID else {
            error = "\(user.name) isn't logged in, so their per-user services aren't loaded. Log in as \(user.name) once (fast user switching is fine) and try again."
            return
        }
        guard let services = await ServicesModel.shared.load(domain: domain) else {
            error = ServicesModel.shared.error ?? "Couldn't read \(user.name)'s services."
            return
        }
        let disabled = Dictionary(uniqueKeysWithValues: services.map { ($0.label, $0.disabled) })
        plan = DietPlanner.plan(uid: user.uid, user: user.name, services: services, disabled: disabled)
    }

    func apply() async {
        guard let plan else { return }
        let toggles = DietPlanner.toggles(for: plan)
        guard !toggles.isEmpty else { error = "Nothing selected."; return }
        applying = true
        defer { applying = false }
        let memBefore = UsersModel.shared.memory[user.uid]?.total ?? 0
        do {
            let ok = try await app.applyServiceToggles(toggles)
            guard !ok.isEmpty else { return }
            app.record(.launchctl(ok), title: "Diet for \(user.name): disabled \(ok.count) services", source: "Diet: \(user.name)",
                       commands: ok.compactMap { try? LaunchctlCommands.toggle($0, currentUID: app.currentUID).shellString })
            let rec = DietRecord(uid: user.uid, user: user.name, toggles: ok, memoryBefore: memBefore)
            if !app.config.dryRun { app.config.diets.insert(rec, at: 0) }
            applied = rec
            await verify(ok.map(\.label))
        } catch { app.fail("Diet", error) }
    }

    /// Confirms with `launchctl print-disabled gui/<uid>`.
    func verify(_ labels: [String]) async {
        let admin = user.uid != app.currentUID
        guard let r = try? await app.executor.run(LaunchctlCommands.printDisabled(domain, admin: admin)) else { return }
        let map = LaunchctlParser.parseDisabled(r.stdout)
        verified = Dictionary(uniqueKeysWithValues: labels.map { ($0, map[$0] == true) })
    }

    static func undo(_ rec: DietRecord) async {
        let app = AppModel.shared
        do {
            let ok = try await app.applyServiceToggles(rec.toggles.map(\.inverse))
            app.record(.launchctl(ok), title: "Undo diet for \(rec.user): re-enabled \(ok.count) services", source: "Diet: \(rec.user)", commands: [])
            if !app.config.dryRun, let i = app.config.diets.firstIndex(where: { $0.id == rec.id }) { app.config.diets[i].undone = true }
            app.flash("Diet undone. \(rec.user) needs to log out and back in.")
        } catch { app.fail("Undo diet", error) }
    }

    static func measureAfter(_ rec: DietRecord) async {
        await UsersModel.shared.refresh()
        let app = AppModel.shared
        if let i = app.config.diets.firstIndex(where: { $0.id == rec.id }) {
            app.config.diets[i].memoryAfter = UsersModel.shared.memory[rec.uid]?.total
        }
    }

    /// Guided log out. Current user: polite System Events log out (apps can save).
    /// Other user: `launchctl bootout user/<uid>` — unsaved work is lost, so the UI requires typed confirmation.
    static func logOut(_ user: MacUser) async {
        let app = AppModel.shared
        if user.uid == app.currentUID {
            _ = try? await app.executor.run(ShellCommand("/usr/bin/osascript", ["-e", "tell application \"System Events\" to log out"], label: "Log out"))
        } else {
            do {
                try await app.executor.runChecked(ShellCommand("/bin/launchctl", ["bootout", "user/\(user.uid)"], admin: true, label: "Log out \(user.name)"))
                app.flash("\(user.name) was logged out. Log back in as \(user.name) to start the slimmed-down session.")
            } catch { app.fail("Log out \(user.name)", error) }
        }
    }
}

// MARK: - Comet

@MainActor
final class CometModel: ObservableObject {
    static let shared = CometModel()
    @Published var processes: [CometProcess] = []
    @Published var footprint: Int64?
    @Published var logLines: [String] = []
    @Published var logReadable = true
    @Published var lastActivity: Date?
    @Published var logModified: Date?
    @Published var checked = false
    @Published var restarting = false
    private var timer: Timer?
    var app: AppModel { AppModel.shared }
    var config: CometConfig { app.config.comet }
    var running: Bool { !processes.isEmpty }

    func start() {
        guard timer == nil else { return }
        Task { await refresh() }
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
    }

    func stop() { timer?.invalidate(); timer = nil }

    func refresh() async {
        let ps = await app.executor.runner.execute(CometMonitor.psCommand)
        processes = CometMonitor.find(in: ps.stdout, config: config)
        if let pid = processes.first?.pid {
            let top = await app.executor.read("/usr/bin/top", ["-l", "1", "-pid", String(pid), "-stats", "pid,uid,mem,command"])
            footprint = processes.reduce(Int64(0)) { sum, p in
                sum + (MemoryParser.parseTop(top.stdout).first { $0.pid == p.pid }?.footprint ?? 0)
            }
            if processes.count > 1 {
                let all = await app.executor.runner.execute(MemoryParser.topCommand)
                let rows = MemoryParser.parseTop(all.stdout)
                footprint = processes.reduce(Int64(0)) { s, p in s + (rows.first { $0.pid == p.pid }?.footprint ?? 0) }
            }
        } else { footprint = nil }
        readLog()
        checked = true
    }

    func readLog() {
        let path = (config.logPath as NSString).expandingTildeInPath
        guard !path.isEmpty else { return }
        guard FileManager.default.isReadableFile(atPath: path), let h = FileHandle(forReadingAtPath: path) else {
            logReadable = false
            return
        }
        logReadable = true
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        let chunk: UInt64 = 128 * 1024
        try? h.seek(toOffset: size > chunk ? size - chunk : 0)
        let data = (try? h.readToEnd()) ?? Data()
        let lines = String(decoding: data, as: UTF8.self).components(separatedBy: "\n").filter { !$0.isEmpty }
        logLines = Array(lines.suffix(300))
        logModified = (try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate]) as? Date
        lastActivity = CometMonitor.lastActivity(lines: logLines) ?? logModified
    }

    func readLogAsAdmin() async {
        let path = (config.logPath as NSString).expandingTildeInPath
        guard let r = try? await app.executor.run(ShellCommand("/usr/bin/tail", ["-n", "300", path], admin: true, mutating: false)) else { return }
        logLines = r.stdout.components(separatedBy: "\n").filter { !$0.isEmpty }
        lastActivity = CometMonitor.lastActivity(lines: logLines)
    }

    func restart() async {
        restarting = true
        defer { restarting = false }
        do {
            let r = try await app.executor.run(CometMonitor.restartCommand(config))
            if r.succeeded || r.skipped { app.flash("Comet restart sent") }
            else { app.errorAlert = "Restart failed (exit \(r.exitCode))\n\n\(r.stderr.isEmpty ? r.stdout : r.stderr)" }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            await refresh()
        } catch { app.fail("Restart Comet", error) }
    }
}

// MARK: - Server

@MainActor
final class ServerModel: ObservableObject {
    static let shared = ServerModel()
    @Published var health: ServerHealth?
    @Published var sessions: [TmuxSession] = []
    @Published var reachable: Bool?
    @Published var error: String?
    @Published var lastRefresh: Date?
    @Published var loading = false
    private var timer: Timer?
    var app: AppModel { AppModel.shared }
    var config: ServerConfig { app.config.server }

    func start() {
        guard timer == nil, config.isConfigured else { return }
        Task { await refresh() }
        timer = Timer.scheduledTimer(withTimeInterval: TimeInterval(max(5, config.refreshSeconds)), repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
    }

    func stop() { timer?.invalidate(); timer = nil }
    func restart() { stop(); start() }

    func refresh() async {
        guard config.isConfigured, !loading else { return }
        loading = true
        defer { loading = false; lastRefresh = Date() }
        let r = await app.executor.runner.execute(SSHCommands.ssh(config, SSHCommands.healthScript + "; echo __TMUX; " + SSHCommands.tmuxList))
        guard r.succeeded else {
            reachable = false
            error = r.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return
        }
        reachable = true
        error = nil
        let parts = r.stdout.components(separatedBy: "__TMUX\n")
        health = ServerParsers.parseHealth(parts[0])
        sessions = parts.count > 1 ? ServerParsers.parseTmux(parts[1]) : []
    }

    func peek(_ s: TmuxSession) async -> String {
        guard let cmd = try? SSHCommands.capture(config, session: s.name) else { return "Unsafe session name" }
        let r = await app.executor.runner.execute(cmd)
        return r.succeeded ? r.stdout : "Error: \(r.stderr)"
    }

    func openInTerminal(_ s: TmuxSession) {
        guard let line = try? SSHCommands.attachCommandLine(config, session: s.name) else { return }
        let script = "tell application \"Terminal\"\nactivate\ndo script \(ShellQuote.appleScriptString(line))\nend tell"
        Task { _ = try? await app.executor.run(ShellCommand("/usr/bin/osascript", ["-e", script], mutating: false, label: "Open \(s.name) in Terminal")) }
    }

    func kill(_ s: TmuxSession) async {
        do {
            let r = try await app.executor.run(try SSHCommands.kill(config, session: s.name))
            if !r.succeeded && !r.skipped { app.errorAlert = "kill-session failed: \(r.stderr)" }
            else { app.flash("Killed \(s.name)") }
            await refresh()
        } catch { app.fail("Kill tmux session", error) }
    }
}

// MARK: - Tailscale

@MainActor
final class TailscaleModel: ObservableObject {
    static let shared = TailscaleModel()
    @Published var status: TailscaleStatus?
    @Published var error: String?
    @Published var loading = false
    var app: AppModel { AppModel.shared }

    func refresh() async {
        guard let ts = app.tailscalePath else { error = "Tailscale CLI not found. Install Tailscale or set its path in General → Tailscale."; return }
        loading = true
        defer { loading = false }
        let r = await app.executor.read(ts, ["status", "--json"])
        do {
            status = try TailscaleStatus.parse(Data(r.stdout.utf8))
            error = r.succeeded ? nil : r.stderr
        } catch {
            self.error = r.stderr.isEmpty ? error.localizedDescription : r.stderr
        }
    }

    func setExitNode(_ node: String?) async {
        let before = status?.currentExitNode?.displayName
        guard before != node else { return }
        if await app.perform(.exitNode(before: before, after: node), title: node.map { "Exit node → \($0)" } ?? "Exit node off", source: "Tailscale") {
            await refresh()
        }
    }
}

// MARK: - Maintenance

@MainActor
final class MaintenanceModel: ObservableObject {
    static let shared = MaintenanceModel()
    @Published var downloads: [ScannedItem] = []
    @Published var caches: [ScannedItem] = []
    @Published var selected: Set<String> = []
    @Published var scanning = false
    @Published var btm: [BTMItem] = []
    @Published var loginItemNames: [String] = []
    @Published var agentPlists: [(path: String, label: String)] = []
    var app: AppModel { AppModel.shared }

    func scanDownloads() async {
        scanning = true
        defer { scanning = false }
        let days = app.config.downloadsAgeDays
        let folder = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads")
        downloads = await Task.detached { FileScanner.scan(folder: folder, olderThanDays: days) }.value
        selected = []
    }

    func scanCaches() async {
        scanning = true
        defer { scanning = false }
        caches = await Task.detached { FileScanner.cacheFolders() }.value
        selected = []
    }

    /// Moves to the Trash (never deletes) and records an undoable history entry.
    func trash(_ paths: [String], source: String) async {
        var pairs: [MovePair] = []
        var failures: [String] = []
        for p in paths {
            do {
                try PathSafety.assertSafeToMove(p)
                if app.config.dryRun { continue }
                var result: NSURL?
                try FileManager.default.trashItem(at: URL(fileURLWithPath: p), resultingItemURL: &result)
                if let r = result as URL? { pairs.append(MovePair(from: p, to: r.path)) }
            } catch { failures.append("\((p as NSString).lastPathComponent): \(error.localizedDescription)") }
        }
        if app.config.dryRun {
            app.log(ActivityEntry(kind: .dryRun, title: "[Dry run] Move \(paths.count) item(s) to Trash", detail: paths.joined(separator: "\n")))
        } else if !pairs.isEmpty {
            app.record(.moveItems(pairs), title: "Moved \(pairs.count) item(s) to Trash", source: source, commands: pairs.map { "mv \(ShellQuote.quote($0.from)) \(ShellQuote.quote($0.to))" })
            app.flash("Moved \(pairs.count) item(s) to the Trash — undo from History")
        }
        if !failures.isEmpty { app.errorAlert = "Some items were not moved:\n\n" + failures.joined(separator: "\n") }
        selected = []
    }

    func loadLoginItems() async {
        let r = await app.executor.read("/usr/bin/osascript", ["-e", "tell application \"System Events\" to get the name of every login item"])
        loginItemNames = r.trimmedOut.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var plists: [(path: String, label: String)] = []
        let dirs = ["~/Library/LaunchAgents", "/Library/LaunchAgents", "/Library/LaunchDaemons"].map { ($0 as NSString).expandingTildeInPath }
        for d in dirs {
            for f in (try? FileManager.default.contentsOfDirectory(atPath: d)) ?? [] where f.hasSuffix(".plist") {
                let path = (d as NSString).appendingPathComponent(f)
                let label = (NSDictionary(contentsOfFile: path)?["Label"] as? String) ?? (f as NSString).deletingPathExtension
                plists.append((path: path, label: label))
            }
        }
        agentPlists = plists.sorted { $0.label < $1.label }
    }

    func loadBTM() async {
        do {
            let r = try await app.executor.run(ShellCommand("/usr/bin/sfltool", ["dumpbtm"], admin: true, mutating: false))
            btm = BTMParser.parse(r.stdout)
        } catch { app.fail("Read background items", error) }
    }

    static let loginItemsPane = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")!
}

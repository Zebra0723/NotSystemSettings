import XCTest
@testable import NSSCore

final class CommandBuilderTests: XCTestCase {
    func testShellQuote() {
        XCTAssertEqual(ShellQuote.quote("abc/def.txt"), "abc/def.txt")
        XCTAssertEqual(ShellQuote.quote("has space"), "'has space'")
        XCTAssertEqual(ShellQuote.quote("it's"), "'it'\\''s'")
        XCTAssertEqual(ShellQuote.quote(""), "''")
        XCTAssertEqual(ShellQuote.quote("$(rm -rf ~)"), "'$(rm -rf ~)'")
    }

    func testAppleScriptEscaping() {
        XCTAssertEqual(ShellQuote.appleScriptString("a\"b\\c"), "\"a\\\"b\\\\c\"")
    }

    func testDefaultsCommands() {
        let k = DefaultsKey("com.apple.dock", "tilesize")
        XCTAssertEqual(DefaultsCommands.write(k, .int(48)).shellString, "/usr/bin/defaults write com.apple.dock tilesize -int 48")
        XCTAssertEqual(DefaultsCommands.write(k, .bool(true)).arguments.suffix(2), ["-bool", "true"])
        XCTAssertEqual(DefaultsCommands.write(k, .float(0.25)).arguments.suffix(2), ["-float", "0.25"])
        XCTAssertEqual(DefaultsCommands.delete(k).arguments, ["delete", "com.apple.dock", "tilesize"])
        XCTAssertFalse(DefaultsCommands.read(k).mutating)
        let ch = DefaultsKey("NSGlobalDomain", "NSStatusItemSpacing", currentHost: true)
        XCTAssertEqual(DefaultsCommands.write(ch, .int(6)).arguments, ["-currentHost", "write", "NSGlobalDomain", "NSStatusItemSpacing", "-int", "6"])
        XCTAssertEqual(DefaultsCommands.set(k, nil).arguments.first, "delete")
    }

    func testDefaultsParse() {
        XCTAssertEqual(DefaultsValue.parse("1\n", as: .bool), .bool(true))
        XCTAssertEqual(DefaultsValue.parse("0", as: .bool), .bool(false))
        XCTAssertEqual(DefaultsValue.parse("48", as: .int), .int(48))
        XCTAssertEqual(DefaultsValue.parse("0.5", as: .float), .float(0.5))
        XCTAssertEqual(DefaultsValue.parse("genie\n", as: .string), .string("genie"))
        XCTAssertNil(DefaultsValue.parse("banana", as: .int))
        XCTAssertTrue(DefaultsValue.int(1).looselyEquals(.float(1.0)))
    }

    func testSettingWritesCompanions() {
        let s = SettingsCatalog.byID["hotcorner.tl"]!
        let cmds = s.writeCommands(.int(13))
        XCTAssertEqual(cmds.count, 2)
        XCTAssertEqual(cmds[0].arguments, ["write", "com.apple.dock", "wvous-tl-corner", "-int", "13"])
        XCTAssertEqual(cmds[1].arguments, ["write", "com.apple.dock", "wvous-tl-modifier", "-int", "0"])
        let save = SettingsCatalog.byID["misc.expandedSave"]!
        XCTAssertEqual(save.writeCommands(.bool(true)).map { $0.arguments[2] }, ["NSNavPanelExpandedStateForSaveMode", "NSNavPanelExpandedStateForSaveMode2"])
        XCTAssertEqual(save.resetCommands().count, 2)
    }

    func testCatalogIntegrity() {
        XCTAssertEqual(Set(SettingsCatalog.all.map(\.id)).count, SettingsCatalog.all.count, "duplicate setting ids")
        for c in SettingCategory.allCases { XCTAssertFalse(SettingsCatalog.settings(in: c).isEmpty, "\(c) empty") }
        for s in SettingsCatalog.all {
            if let d = s.defaultValue { XCTAssertEqual(d.type, s.control.valueType, s.id) }
        }
    }

    func testAdminBatchScriptAndParse() {
        let cmds = [ShellCommand("/usr/sbin/systemsetup", ["-settimezone", "Asia/Kolkata"], admin: true),
                    ShellCommand("/bin/echo", ["it's \"quoted\""], admin: true)]
        let osa = AdminBatch.osascriptCommand(for: cmds)
        XCTAssertEqual(osa.executable, "/usr/bin/osascript")
        XCTAssertTrue(osa.arguments[1].hasSuffix("with administrator privileges"))
        XCTAssertTrue(osa.arguments[1].contains("\\\"quoted\\\""))
        let out = "__NSS_RC_BEGIN_0\rSet TimeZone: Asia/Kolkata\r__NSS_RC_0=0\r__NSS_RC_BEGIN_1\roops\r__NSS_RC_1=125"
        let r = AdminBatch.parse(output: out, count: 2)
        XCTAssertEqual(r[0].exitCode, 0)
        XCTAssertEqual(r[0].stdout, "Set TimeZone: Asia/Kolkata")
        XCTAssertEqual(r[1].exitCode, 125)
        XCTAssertEqual(r[1].stderr, "oops")
        XCTAssertEqual(AdminBatch.parse(output: "", count: 1)[0].exitCode, 255)
    }

    func testActionCommandsEveryType() throws {
        let b = ActionCommandBuilder(tailscalePath: "/usr/local/bin/tailscale", currentUID: 501)
        XCTAssertEqual(try b.commands(for: .defaults([DefaultsChange(key: DefaultsKey("d", "k"), before: nil, after: .bool(true))]))[0].arguments, ["write", "d", "k", "-bool", "true"])
        XCTAssertEqual(try b.commands(for: .defaults([DefaultsChange(key: DefaultsKey("d", "k"), before: .bool(true), after: nil)]))[0].arguments, ["delete", "d", "k"])
        XCTAssertTrue(try b.commands(for: .darkMode(before: false, after: true))[0].arguments[1].contains("set dark mode to true"))
        let tz = try b.commands(for: .timeZone(before: "Europe/London", after: "Asia/Kolkata"))[0]
        XCTAssertTrue(tz.requiresAdmin)
        XCTAssertEqual(tz.arguments, ["-settimezone", "Asia/Kolkata"])
        XCTAssertThrowsError(try b.commands(for: .timeZone(before: "x", after: "Not/AZone")))
        XCTAssertTrue(try b.commands(for: .wallpaper(before: "a", after: "/p/b.png"))[0].arguments[1].contains("POSIX file \"/p/b.png\""))
        XCTAssertEqual(try b.commands(for: .exitNode(before: nil, after: "uk-node"))[0].arguments, ["set", "--exit-node=uk-node"])
        XCTAssertEqual(try b.commands(for: .exitNode(before: "uk-node", after: nil))[0].arguments, ["set", "--exit-node="])
        XCTAssertThrowsError(try ActionCommandBuilder(tailscalePath: nil, currentUID: 501).commands(for: .exitNode(before: nil, after: "x")))
        XCTAssertEqual(try b.commands(for: .app(name: "Xcode", before: .notRunning, after: .running))[0].arguments, ["-a", "Xcode"])
        XCTAssertTrue(try b.commands(for: .app(name: "Slack", before: .running, after: .notRunning))[0].arguments[1].contains("to quit"))
        XCTAssertTrue(try b.commands(for: .app(name: "Slack", before: .running, after: .hidden))[1].arguments[1].contains("visible of application process \"Slack\" to false"))
        XCTAssertTrue(try b.commands(for: .windowFrame(app: "Xcode", before: Rect(x: 0, y: 0, width: 1, height: 1), after: Rect(x: 0, y: 25, width: 750, height: 900)))[0].arguments[1].contains("{750, 900}"))
        XCTAssertEqual(try b.commands(for: .focus(before: false, after: true, onShortcut: "On", offShortcut: "Off"))[0].arguments, ["run", "On"])
        XCTAssertEqual(try b.commands(for: .focus(before: true, after: false, onShortcut: "On", offShortcut: "Off"))[0].arguments, ["run", "Off"])
        XCTAssertEqual(try b.commands(for: .shortcut(name: "X", inverseName: nil))[0].arguments, ["run", "X"])
        XCTAssertEqual(try b.commands(for: .domainSnapshot(domain: "com.apple.dock", beforeFile: "/a", afterFile: "/b"))[0].arguments, ["import", "com.apple.dock", "/b"])
        XCTAssertTrue(try b.commands(for: .extraClock(before: nil, after: ExtraClock(timeZone: "Europe/London", label: "UK"))).isEmpty)
        XCTAssertTrue(try b.commands(for: .moveItems([MovePair(from: "/a", to: "/b")])).isEmpty)
    }

    func testLaunchctlCommands() throws {
        let own = ServiceToggle(domain: "gui/501", label: "com.apple.tipsd", uid: 501, user: "me", beforeDisabled: false, afterDisabled: true)
        let c1 = try LaunchctlCommands.toggle(own, currentUID: 501)
        XCTAssertFalse(c1.requiresAdmin)
        XCTAssertEqual(c1.arguments, ["disable", "gui/501/com.apple.tipsd"])

        let other = ServiceToggle(domain: "gui/502", label: "com.apple.tipsd", uid: 502, user: "cometai-by-dailyos", beforeDisabled: false, afterDisabled: true)
        let c2 = try LaunchctlCommands.toggle(other, currentUID: 501)
        XCTAssertTrue(c2.requiresAdmin)
        XCTAssertEqual(c2.arguments, ["asuser", "502", "/usr/bin/sudo", "-u", "cometai-by-dailyos", "/bin/launchctl", "disable", "gui/502/com.apple.tipsd"])
        XCTAssertEqual(try LaunchctlCommands.fallbackToggle(other).arguments, ["disable", "gui/502/com.apple.tipsd"])
        XCTAssertEqual(try LaunchctlCommands.toggle(other.inverse, currentUID: 501).arguments[6], "enable")
        XCTAssertTrue(LaunchctlCommands.manualScript([other]).contains("launchctl disable gui/$(id -u)/com.apple.tipsd"))
    }

    func testSSHCommands() throws {
        let c = ServerConfig(host: "box.tail1234.ts.net", user: "arjun")
        let cap = try SSHCommands.capture(c, session: "build-1")
        XCTAssertEqual(cap.executable, "/usr/bin/ssh")
        XCTAssertTrue(cap.arguments.contains("BatchMode=yes"))
        XCTAssertEqual(cap.arguments.last, "tmux capture-pane -p -J -t build-1 -S -100")
        XCTAssertThrowsError(try SSHCommands.capture(c, session: "x; rm -rf /"))
        XCTAssertThrowsError(try SSHCommands.kill(c, session: "$(reboot)"))
        XCTAssertTrue(try SSHCommands.kill(c, session: "build-1").mutating)
        XCTAssertEqual(try SSHCommands.attachCommandLine(c, session: "build-1"), "ssh -t -p 22 arjun@box.tail1234.ts.net 'tmux attach -t build-1'")
    }

    func testCometRestart() {
        let cfg = CometConfig(user: "cometai-by-dailyos", processMatch: "bun", logPath: "/x.log", restartCommand: "launchctl kickstart -k gui/502/com.comet")
        let r = CometMonitor.restartCommand(cfg)
        XCTAssertTrue(r.requiresAdmin)
        XCTAssertEqual(r.arguments, ["-u", "cometai-by-dailyos", "-i", "/bin/sh", "-c", "launchctl kickstart -k gui/502/com.comet"])
    }

    func testSpacer() {
        XCTAssertTrue(SettingsCatalog.addSpacerCommand(small: false).arguments.contains("{\"tile-type\"=\"spacer-tile\";}"))
    }

    // MARK: Executor gating

    func testDryRunRunsNothingMutating() async throws {
        let runner = RecordingRunner()
        let ex = Executor(runner: runner, dryRun: true)
        var logged: [ActivityEntry] = []
        ex.logger = { logged.append($0) }
        let rs = try await ex.runBatch([DefaultsCommands.write(DefaultsKey("d", "k"), .int(1)), DefaultsCommands.read(DefaultsKey("d", "k"))])
        XCTAssertTrue(rs[0].skipped)
        XCTAssertEqual(runner.executed.count, 1)
        XCTAssertFalse(runner.executed[0].mutating)
        XCTAssertEqual(logged.first?.kind, .dryRun)
    }

    func testPreviewCancel() async {
        let runner = RecordingRunner()
        let ex = Executor(runner: runner, preview: true)
        var shown: [ShellCommand] = []
        ex.confirm = { shown = $0; return false }
        do {
            _ = try await ex.run(DefaultsCommands.write(DefaultsKey("d", "k"), .int(1)))
            XCTFail("expected cancel")
        } catch { XCTAssertEqual(error as? CommandError, .cancelledByUser) }
        XCTAssertEqual(shown.count, 1)
        XCTAssertTrue(runner.executed.isEmpty)
    }

    func testAdminCommandsBatchedIntoOnePrompt() async throws {
        let runner = RecordingRunner()
        runner.responder = { _ in CommandResult(exitCode: 0, stdout: "__NSS_RC_BEGIN_0\r__NSS_RC_0=0\r__NSS_RC_BEGIN_1\r__NSS_RC_1=0\r__NSS_RC_BEGIN_2\r__NSS_RC_2=1") }
        let ex = Executor(runner: runner)
        let cmds = (0..<3).map { ShellCommand("/bin/launchctl", ["disable", "gui/502/x\($0)"], admin: true) }
        let rs = try await ex.runBatch(cmds)
        XCTAssertEqual(runner.executed.count, 1, "one osascript = one password prompt")
        XCTAssertEqual(rs.map(\.exitCode), [0, 0, 1])
    }

    func testAdminCancelThrows() async {
        let runner = RecordingRunner()
        runner.responder = { _ in CommandResult(exitCode: 1, stderr: "execution error: User canceled. (-128)") }
        let ex = Executor(runner: runner)
        do { _ = try await ex.run(ShellCommand("/x", admin: true)); XCTFail() } catch {
            XCTAssertEqual(error as? CommandError, .cancelledByUser)
        }
    }
}

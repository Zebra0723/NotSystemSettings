import XCTest
@testable import NSSCore

final class KeepListTests: XCTestCase {
    /// Realistic labels for every keep-list item in the spec.
    static let mustKeep = [
        "com.apple.imagent", "com.apple.identityservicesd", "com.apple.imdpersistence.IMDPersistenceAgent", "com.apple.imtransferservices.IMTransferAgent",
        "com.apple.transparencyd", "com.apple.akd", "com.apple.secd", "com.apple.trustd.agent", "com.apple.cloudd", "com.apple.cfprefsd.xpc.agent",
        "com.apple.distnoted.xpc.agent", "com.apple.contactsd", "com.apple.AddressBook.SourceSync", "com.apple.apsd", "com.apple.security.keychain-circle-notification",
        "com.apple.security.cloudkeychainproxy3", "com.apple.accountsd", "com.apple.pboard", "com.apple.Dock.agent", "com.apple.SystemUIServer.agent",
        "com.apple.loginwindow", "com.apple.lsd", "com.apple.WindowServer", "com.apple.BiomeAgent", "com.apple.ScreenTimeAgent",
        "com.apple.familycontrols.useragent", "com.apple.UsageTrackingAgent", "com.apple.speech.speechsynthesisd.x86_64",
        "com.apple.SpeechRecognitionCore.speechrecognitiond", "com.apple.voicebankingd.tts", "com.apple.tts", "com.apple.SiriTTSService",
    ]

    func testKeepListItemsAreProtected() {
        for l in Self.mustKeep { XCTAssertTrue(KeepList.isProtected(l), l) }
    }

    func testKeepListCanNeverBeDisabled() throws {
        for l in Self.mustKeep {
            let t = ServiceToggle(domain: "gui/502", label: l, uid: 502, user: "c", beforeDisabled: false, afterDisabled: true)
            XCTAssertThrowsError(try LaunchctlCommands.toggle(t, currentUID: 501), l)
            XCTAssertThrowsError(try LaunchctlCommands.fallbackToggle(t), l)
            XCTAssertThrowsError(try ActionCommandBuilder(tailscalePath: nil, currentUID: 501).commands(for: .launchctl([t])), l)
            // Enabling a protected service is always allowed (that's what undo does).
            XCTAssertNoThrow(try LaunchctlCommands.toggle(t.inverse, currentUID: 501))
        }
    }

    func testPlannerNeverSelectsProtected() {
        let labels = Self.mustKeep + ["com.apple.tipsd", "com.apple.siriknowledged", "com.apple.photoanalysisd", "com.apple.gamed",
                                       "com.apple.newsd", "com.apple.shazamd", "com.apple.translationd", "com.apple.findmy.findmylocateagent",
                                       "com.apple.Safari.History", "com.apple.appstoreagent", "com.apple.biomesyncd", "com.apple.familycircled",
                                       "com.thirdparty.helper", "com.apple.SiriTTSService"]
        let services = labels.map { LaunchService(label: $0, pid: 100, lastExit: "0", domain: "gui/502", disabled: false, plistPath: nil, footprint: 1_000_000) }
        let plan = DietPlanner.plan(uid: 502, user: "c", services: services, disabled: ["com.apple.weather.menu": true, "com.apple.akd": false])
        let selected = Set(DietPlanner.toggles(for: plan).map(\.label))
        for l in Self.mustKeep { XCTAssertFalse(selected.contains(l), l) }
        for l in ["com.apple.tipsd", "com.apple.siriknowledged", "com.apple.photoanalysisd", "com.apple.gamed", "com.apple.shazamd", "com.apple.biomesyncd", "com.apple.familycircled"] {
            XCTAssertTrue(selected.contains(l), l)
        }
        XCTAssertFalse(selected.contains("com.thirdparty.helper"))
        XCTAssertFalse(selected.contains("com.apple.weather.menu"), "already disabled — not re-toggled, so undo won't enable it")
        XCTAssertTrue(plan.candidates.contains { $0.label == "com.apple.weather.menu" && $0.alreadyDisabled })
        XCTAssertFalse(plan.protectedMatches.isEmpty)
    }

    func testEvenMaliciousPlanCannotDisableProtected() {
        var plan = DietPlan(uid: 502, user: "c", candidates: [], protectedMatches: [])
        plan.candidates = [DietCandidate(label: "com.apple.imagent", category: "x", running: true, alreadyDisabled: false, footprint: nil, selected: true)]
        XCTAssertTrue(DietPlanner.toggles(for: plan).isEmpty)
    }
}

final class MemoryParsingTests: XCTestCase {
    func testSizes() {
        XCTAssertEqual(MemoryParser.parseSize("512K"), 524_288)
        XCTAssertEqual(MemoryParser.parseSize("45M+"), 47_185_920)
        XCTAssertEqual(MemoryParser.parseSize("1.5G"), 1_610_612_736)
        XCTAssertEqual(MemoryParser.parseSize("3M-"), 3_145_728)
        XCTAssertEqual(MemoryParser.parseSize("900B"), 900)
        XCTAssertEqual(MemoryParser.parseSize("12"), 12)
        XCTAssertNil(MemoryParser.parseSize("N/A"))
    }

    static let top = """
    Processes: 612 total, 3 running, 609 sleeping, 3121 threads
    2026/12/15 10:00:00
    Load Avg: 2.1, 2.0, 1.9
    PhysMem: 15G used (2G wired, 1G compressor), 200M unused.

    PID    UID  MEM    COMMAND
    401    501  1204M+ Safari
    388    88   812M   WindowServer
    1200   502  640M   bun
    1201   502  12M    imagent
    77     501  98M-   Dock
    999    502  5120K  cfprefsd
    """

    static let ps = """
      401   501 arjun            /Applications/Safari.app/Contents/MacOS/Safari
      388    88 _windowserver    /System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer
     1200   502 cometai-by-dailyos /Users/cometai-by-dailyos/.bun/bin/bun
     1201   502 cometai-by-dailyos /System/Library/PrivateFrameworks/IMCore.framework/imagent.app/Contents/MacOS/imagent
       77   501 arjun            /System/Library/CoreServices/Dock.app/Contents/MacOS/Dock
      999   502 cometai-by-dailyos /usr/sbin/cfprefsd
      150   501 arjun            /System/Library/CoreServices/loginwindow.app/Contents/MacOS/loginwindow
    """

    func testTopParse() {
        let rows = MemoryParser.parseTop(Self.top)
        XCTAssertEqual(rows.count, 6)
        XCTAssertEqual(rows[0].pid, 401)
        XCTAssertEqual(rows[0].footprint, 1204 * 1024 * 1024)
        XCTAssertEqual(rows[2].command, "bun")
    }

    func testAggregatePerUserUsesFootprintNotRSS() {
        let users = MemoryParser.aggregate(top: Self.top, ps: Self.ps, users: [501: "arjun", 502: "cometai-by-dailyos"])
        let comet = users.first { $0.uid == 502 }!
        XCTAssertEqual(comet.total, (640 + 12) * 1024 * 1024 + 5120 * 1024)
        XCTAssertEqual(comet.processCount, 3)
        XCTAssertEqual(comet.top.first?.command, "bun")
        XCTAssertEqual(users.first?.user, "arjun", "sorted by total")
        XCTAssertEqual(users.first { $0.uid == 88 }?.user, "_windowserver")
    }

    func testElapsed() {
        XCTAssertEqual(MemoryParser.parseElapsed("05:03"), 303)
        XCTAssertEqual(MemoryParser.parseElapsed("02:05:03"), 7503)
        XCTAssertEqual(MemoryParser.parseElapsed("3-02:05:03"), 3 * 86400 + 7503)
        XCTAssertNil(MemoryParser.parseElapsed("abc"))
        XCTAssertEqual(MemoryParser.formatDuration(3 * 86400 + 7503), "3d 2h")
    }

    func testUsers() {
        let dscl = "_mbsetupuser 248\narjun 501\ncometai-by-dailyos 502\nnobody -2\ndaemon 1\n"
        XCTAssertEqual(UserListParser.parseDSCL(dscl).map(\.name), ["arjun", "cometai-by-dailyos"])
        XCTAssertEqual(UserListParser.parseRealName("RealName:\n Arjun Jain\n"), "Arjun Jain")
        XCTAssertEqual(UserListParser.parseRealName("RealName: Comet"), "Comet")
        XCTAssertEqual(UserListParser.loggedInUIDs(psOutput: Self.ps), [501])
    }

    func testLaunchctlParsers() {
        let print = """
        gui/502 = {
        \ttype = login
        \tservices = {
        \t\t    1200      - \tcom.comet.bun
        \t\t       0     -9 \tcom.apple.tipsd
        \t\t     345      0 \tcom.apple.siriknowledged
        \t}
        \tunmanaged processes = {
        \t}
        }
        """
        let s = LaunchctlParser.parseServices(print)
        XCTAssertEqual(s.map(\.label), ["com.comet.bun", "com.apple.tipsd", "com.apple.siriknowledged"])
        XCTAssertEqual(s[0].pid, 1200)
        XCTAssertNil(s[1].pid)
        XCTAssertEqual(s[1].lastExit, "-9")

        let dis = """
        disabled services = {
        \t"com.apple.Siri.agent" => disabled
        \t"com.apple.tipsd" => true
        \t"com.apple.gamed" => enabled
        \t"com.apple.newsd" => false
        }
        """
        let d = LaunchctlParser.parseDisabled(dis)
        XCTAssertEqual(d["com.apple.Siri.agent"], true)
        XCTAssertEqual(d["com.apple.tipsd"], true)
        XCTAssertEqual(d["com.apple.gamed"], false)
        XCTAssertEqual(d["com.apple.newsd"], false)
    }
}

final class IntegrationParserTests: XCTestCase {
    func testTailscale() throws {
        let json = """
        {"BackendState":"Running","Self":{"HostName":"Arjuns-MacBook-Air","DNSName":"arjuns-macbook-air.tail1.ts.net.","Online":true},
         "Peer":{"k1":{"HostName":"uk-pi","DNSName":"uk-pi.tail1.ts.net.","TailscaleIPs":["100.64.0.2"],"Online":true,"OS":"linux","ExitNode":true,"ExitNodeOption":true},
                 "k2":{"HostName":"server","DNSName":"server.tail1.ts.net.","TailscaleIPs":["100.64.0.3"],"Online":false,"OS":"linux","ExitNode":false,"ExitNodeOption":false}}}
        """
        let s = try TailscaleStatus.parse(Data(json.utf8))
        XCTAssertEqual(s.backendState, "Running")
        XCTAssertEqual(s.currentExitNode?.displayName, "uk-pi")
        XCTAssertEqual(s.exitNodeOptions.map(\.displayName), ["uk-pi"])
        XCTAssertEqual(s.peers.filter(\.online).count, 1)
        XCTAssertEqual(TailscaleStatus.findCLI(configured: nil, fileExists: { $0 == "/opt/homebrew/bin/tailscale" }), "/opt/homebrew/bin/tailscale")
        XCTAssertEqual(TailscaleStatus.findCLI(configured: "/x/ts", fileExists: { _ in true }), "/x/ts")
    }

    func testServerHealth() {
        let out = """
        __LOAD
        0.52 0.61 0.70 1/432 12345
        __CPU
        8
        __MEM
        MemTotal:       32000000 kB
        MemFree:         1000000 kB
        MemAvailable:   16000000 kB
        Buffers:          100000 kB
        Cached:          5000000 kB
        __DISK
        /dev/nvme0n1p2 1000000000000 250000000000 700000000000  27% /
        __UP
        86400.55 600000.00
        """
        let h = ServerParsers.parseHealth(out)!
        XCTAssertEqual(h.load1, 0.52)
        XCTAssertEqual(h.cpus, 8)
        XCTAssertEqual(h.memUsedFraction, 0.5, accuracy: 0.001)
        XCTAssertEqual(h.diskUsedFraction, 0.25, accuracy: 0.001)
        XCTAssertEqual(h.uptimeSeconds, 86400)
        XCTAssertNil(ServerParsers.parseHealth("garbage"))
    }

    func testTmux() {
        let s = ServerParsers.parseTmux("build-app|3|1765790000|1\novernight|1|1765700000|0\n")
        XCTAssertEqual(s.map(\.name), ["build-app", "overnight"])
        XCTAssertTrue(s[0].attached)
        XCTAssertEqual(s[0].windows, 3)
    }

    func testComet() {
        let ps = """
          1200 cometai-by-dailyos  1-02:03:04 /Users/cometai-by-dailyos/.bun/bin/bun run src/index.ts
          1300 cometai-by-dailyos       00:10 /usr/bin/tail -f x
          1400 arjun                    05:00 bun run dev
        """
        let cfg = CometConfig(user: "cometai-by-dailyos", processMatch: "bun")
        let found = CometMonitor.find(in: ps, config: cfg)
        XCTAssertEqual(found.map(\.pid), [1200])
        XCTAssertEqual(found[0].elapsedSeconds, 86400 + 7384)
        XCTAssertTrue(CometMonitor.matches("bun run src/index.ts", pattern: "/bun run .*index/"))
        XCTAssertNotNil(CometMonitor.timestamp(in: "[2026-12-15T09:30:12.123Z] sent reply"))
        XCTAssertNotNil(CometMonitor.timestamp(in: "2026-12-15 09:30:12 INFO hi"))
        XCTAssertNil(CometMonitor.timestamp(in: "no time here"))
        XCTAssertNotNil(CometMonitor.lastActivity(lines: ["2026-12-15 09:30:12 a", "b"]))
    }

    func testTimeZoneLink() {
        XCTAssertEqual(TimeZoneValidator.parseLocaltimeLink("/var/db/timezone/zoneinfo/Asia/Kolkata\n"), "Asia/Kolkata")
        XCTAssertTrue(TimeZoneValidator.isValid("Asia/Kolkata"))
        XCTAssertFalse(TimeZoneValidator.isValid("Mars/Base"))
    }
}

final class MaintenanceTests: XCTestCase {
    let home = "/Users/arjun"

    func testPathSafety() {
        XCTAssertTrue(PathSafety.isSafeToMove("/Users/arjun/Downloads/old.zip", home: home))
        XCTAssertTrue(PathSafety.isSafeToMove("/Users/arjun/Library/Caches/com.spotify.client", home: home))
        XCTAssertFalse(PathSafety.isSafeToMove("/Users/arjun/Library/Caches", home: home))
        XCTAssertFalse(PathSafety.isSafeToMove("/Users/arjun/Downloads", home: home))
        XCTAssertFalse(PathSafety.isSafeToMove("/Users/arjun", home: home))
        XCTAssertFalse(PathSafety.isSafeToMove("/System/Library/Caches/x", home: home))
        XCTAssertFalse(PathSafety.isSafeToMove("/usr/bin/ls", home: home))
        XCTAssertFalse(PathSafety.isSafeToMove("/Users/arjun/Downloads/../../../System/x", home: home))
        XCTAssertFalse(PathSafety.isSafeToMove("/Users/arjun/Library/Keychains/login.keychain-db", home: home))
        XCTAssertFalse(PathSafety.isSafeToMove("/Users/other/Downloads/x", home: home))
    }

    func testFileKinds() {
        XCTAssertEqual(FileKind.classify("a.DMG", isDirectory: false), .diskImages)
        XCTAssertEqual(FileKind.classify("Photo.HEIC", isDirectory: false), .images)
        XCTAssertEqual(FileKind.classify("Thing.app", isDirectory: true), .apps)
        XCTAssertEqual(FileKind.classify("folder", isDirectory: true), .folders)
        XCTAssertEqual(FileKind.classify("x.weird", isDirectory: false), .other)
    }

    func testScreenshotTidy() {
        XCTAssertTrue(ScreenshotTidy.isScreenshot("Screenshot 2026-12-15 at 10.00.00.png", prefix: "Screenshot"))
        XCTAssertTrue(ScreenshotTidy.isScreenshot("Shot 1.jpg", prefix: "Shot"))
        XCTAssertFalse(ScreenshotTidy.isScreenshot(".Screenshot 2026.png", prefix: "Screenshot"))
        XCTAssertFalse(ScreenshotTidy.isScreenshot("notes.txt", prefix: "Screenshot"))
        var c = DateComponents(); c.year = 2026; c.month = 12; c.day = 15; c.hour = 12
        let d = Calendar(identifier: .gregorian).date(from: c)!
        XCTAssertEqual(ScreenshotTidy.destination(for: "/Users/a/Desktop/S.png", root: "/Users/a/Desktop/Screenshots", date: d), "/Users/a/Desktop/Screenshots/2026-12-15/S.png")
    }

    func testBTMParse() {
        let text = """
        ========================
         Records for UID 501 : 1234
        ========================
         #1:
                         UUID: 1
                         Name: Tailscale
               Developer Name: Tailscale Inc.
                         Type: app (0x2)
                  Disposition: [enabled, allowed, visible, notified] (0xb)
                   Identifier: 2.io.tailscale.ipn.macsys
                          URL: file:///Applications/Tailscale.app/
         #2:
                         Name: Helper
                         Type: legacy agent (0x10008)
                  Disposition: [disabled, allowed, visible, notified] (0xa)
                   Identifier: 8.com.foo.helper
                          URL: file:///Library/LaunchAgents/com.foo.helper.plist
        """
        let items = BTMParser.parse(text)
        XCTAssertEqual(items.map(\.name), ["Tailscale", "Helper"])
        XCTAssertTrue(items[0].enabled)
        XCTAssertFalse(items[1].enabled)
        XCTAssertEqual(items[0].developer, "Tailscale Inc.")
    }

    func testPaletteSearch() {
        let items = [
            PaletteItem(id: "1", kind: .setting, title: "Show hidden files", subtitle: "Finder", symbol: ""),
            PaletteItem(id: "2", kind: .mode, title: "Deep Work", subtitle: "Mode", symbol: ""),
            PaletteItem(id: "3", kind: .section, title: "Dock", subtitle: "", symbol: "", keywords: "autohide"),
        ]
        XCTAssertEqual(PaletteSearch.search(items, query: "deep").first?.id, "2")
        XCTAssertEqual(PaletteSearch.search(items, query: "hidden").first?.id, "1")
        XCTAssertEqual(PaletteSearch.search(items, query: "autohide").first?.id, "3")
        XCTAssertEqual(PaletteSearch.search(items, query: "shf").first?.id, "1")
        XCTAssertTrue(PaletteSearch.search(items, query: "zzzz").isEmpty)
    }

    func testConfigDecodesWithMissingKeysAndRoundTrips() throws {
        let partial = #"{"dryRun": true, "comet": {"logPath": "/x.log"}}"#
        let c = try ConfigStore.decode(Data(partial.utf8))
        XCTAssertTrue(c.dryRun)
        XCTAssertEqual(c.comet.user, "cometai-by-dailyos")
        XCTAssertEqual(c.comet.logPath, "/x.log")
        XCTAssertEqual(c.modes.count, 4)
        let again = try ConfigStore.decode(try ConfigStore.encode(c))
        XCTAssertEqual(again, c)
        XCTAssertTrue(c.missingValues.contains("Server host and SSH user"))
    }

    func testActivityAndHistoryPersistence() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = ConfigStore(directory: dir)
        let h = HistoryStore(url: store.historyURL)
        h.record(HistoryEntry(title: "t", source: "s", action: .darkMode(before: false, after: true)))
        XCTAssertEqual(HistoryStore(url: store.historyURL).entries.count, 1)
        let a = ActivityLogStore(url: store.activityURL)
        a.append(ActivityEntry(kind: .info, title: "x"))
        a.append(ActivityEntry(kind: .info, title: "y"))
        XCTAssertEqual(ActivityLogStore(url: store.activityURL).entries.map(\.title), ["x", "y"])
        try? FileManager.default.removeItem(at: dir)
    }
}

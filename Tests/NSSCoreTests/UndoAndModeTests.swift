import XCTest
@testable import NSSCore

final class UndoTests: XCTestCase {
    static let samples: [ChangeAction] = [
        .defaults([DefaultsChange(key: DefaultsKey("com.apple.dock", "autohide"), before: nil, after: .bool(true)),
                   DefaultsChange(key: DefaultsKey("com.apple.dock", "tilesize"), before: .int(48), after: .int(36))]),
        .domainSnapshot(domain: "com.apple.dock", beforeFile: "/s/before.plist", afterFile: "/s/after.plist"),
        .launchctl([ServiceToggle(domain: "gui/502", label: "com.apple.tipsd", uid: 502, user: "c", beforeDisabled: false, afterDisabled: true)]),
        .darkMode(before: false, after: true),
        .timeZone(before: "Europe/London", after: "Asia/Kolkata"),
        .wallpaper(before: "/a.heic", after: "/b.png"),
        .exitNode(before: nil, after: "uk-node"),
        .app(name: "Slack", before: .running, after: .notRunning),
        .windowFrame(app: "Xcode", before: Rect(x: 1, y: 2, width: 3, height: 4), after: Rect(x: 5, y: 6, width: 7, height: 8)),
        .extraClock(before: nil, after: ExtraClock(timeZone: "Europe/London", label: "UK")),
        .focus(before: false, after: true, onShortcut: "On", offShortcut: "Off"),
        .shortcut(name: "Start", inverseName: "Stop"),
        .moveItems([MovePair(from: "/u/Downloads/a.zip", to: "/u/.Trash/a.zip")]),
        .noop("nothing"),
    ]

    func testEveryActionTypeHasExactInverse() {
        for a in Self.samples {
            XCTAssertEqual(a.inverse.inverse, a, "double inverse must be identity: \(a)")
            XCTAssertFalse(a.summary.isEmpty)
        }
    }

    func testInverseSwapsBeforeAndAfter() {
        XCTAssertEqual(ChangeAction.darkMode(before: false, after: true).inverse, .darkMode(before: true, after: false))
        XCTAssertEqual(ChangeAction.exitNode(before: nil, after: "uk").inverse, .exitNode(before: "uk", after: nil))
        if case .defaults(let c) = Self.samples[0].inverse {
            XCTAssertEqual(c.map(\.key.key), ["tilesize", "autohide"], "reverse order")
            XCTAssertEqual(c[1].after, nil, "unset key is restored to unset (deleted)")
        } else { XCTFail() }
        if case .launchctl(let t) = Self.samples[2].inverse { XCTAssertFalse(t[0].afterDisabled) } else { XCTFail() }
        XCTAssertEqual(ChangeAction.moveItems([MovePair(from: "/a", to: "/b")]).inverse, .moveItems([MovePair(from: "/b", to: "/a")]))
    }

    func testShortcutWithoutUndoIsNoop() {
        if case .noop = ChangeAction.shortcut(name: "X", inverseName: nil).inverse {} else { XCTFail() }
    }

    func testUndoInverseRestoresWorld() async throws {
        for a in Self.samples {
            let d = MockDriver()
            d.world.files = ["/u/Downloads/a.zip"]
            try await d.apply(a.inverse)          // put the world in the action's "before" state
            let before = d.world
            try await d.apply(a)
            if !a.isNoChange, case .shortcut = a {} else if !a.isNoChange, case .launchctl = a {} else if !a.isNoChange, case .domainSnapshot = a {} else if !a.isNoChange {
                XCTAssertNotEqual(d.world, before, "\(a) changed nothing")
            }
            try await d.apply(a.inverse)
            XCTAssertEqual(d.world.defaults, before.defaults)
            var w = d.world, b = before
            w.focus = b.focus // focus is tracked via shortcuts; checked below
            XCTAssertEqual(w, b, "undo of \(a.summary) did not restore")
            XCTAssertEqual(d.world.focus, before.focus)
        }
    }

    func testHistorySearch() {
        let e = HistoryEntry(title: "Dock icon size", source: "Dock", action: Self.samples[0], commands: ["/usr/bin/defaults write com.apple.dock tilesize -int 36"])
        XCTAssertTrue(e.matches("tilesize 36"))
        XCTAssertTrue(e.matches("dock"))
        XCTAssertFalse(e.matches("finder"))
        XCTAssertTrue(e.beforeText.contains("(not set)"))
    }
}

final class ModeEngineTests: XCTestCase {
    func makeWorld() -> MockDriver {
        let d = MockDriver()
        d.world.defaults[DefaultsKey("com.apple.dock", "autohide")] = .bool(false)
        d.world.apps = ["Slack": .running, "Messages": .running]
        return d
    }

    let deepWork = Mode(name: "Deep Work", symbol: "", steps: [
        ModeStepItem(.focus(on: true)),
        ModeStepItem(.quitApp("Slack")),
        ModeStepItem(.quitApp("Messages")),
        ModeStepItem(.openApp("Xcode")),
        ModeStepItem(.arrangeWindow(app: "Xcode", preset: .leftTwoThirds)),
        ModeStepItem(.setting(id: "dock.autohide", value: .bool(true))),
        ModeStepItem(.setting(id: "hotcorner.tl", value: .int(13))),
    ])

    let night = Mode(name: "Night", symbol: "", steps: [ModeStepItem(.darkMode(true)), ModeStepItem(.focus(on: true))])

    let india = Mode(name: "India", symbol: "", steps: [
        ModeStepItem(.timeZone("Asia/Kolkata")),
        ModeStepItem(.extraClock(ExtraClock(timeZone: "Europe/London", label: "UK"))),
        ModeStepItem(.exitNode("uk-node")),
    ])

    let presentation = Mode(name: "Presentation", symbol: "", steps: [
        ModeStepItem(.desktopIcons(false)), ModeStepItem(.focus(on: true)), ModeStepItem(.wallpaper(path: "/black.png")),
    ])

    func testOnThenOffRestoresExactState() async {
        for mode in [deepWork, night, india, presentation] {
            let d = makeWorld()
            let before = d.world
            let engine = ModeEngine(driver: d)
            let r = await engine.activate(mode)
            XCTAssertTrue(r.failures.isEmpty, "\(r.failures)")
            XCTAssertNotEqual(d.world, before, "\(mode.name) changed nothing")
            XCTAssertTrue(engine.isActive(mode.id))
            await engine.deactivate(mode.id)
            var after = d.world
            after.frames = before.frames // Xcode quit again, frame bookkeeping irrelevant
            XCTAssertEqual(after, before, "\(mode.name) did not restore")
            XCTAssertFalse(engine.isActive(mode.id))
        }
    }

    func testDeepWorkEffects() async {
        let d = makeWorld()
        let engine = ModeEngine(driver: d)
        let r = await engine.activate(deepWork)
        XCTAssertTrue(d.world.focus)
        XCTAssertNil(d.world.apps["Slack"])
        XCTAssertEqual(d.world.apps["Xcode"], .running)
        XCTAssertEqual(d.world.frames["Xcode"], Rect(x: 0, y: 25, width: 1000, height: 900))
        XCTAssertEqual(d.world.defaults[DefaultsKey("com.apple.dock", "wvous-tl-modifier")], .int(0))
        XCTAssertTrue(r.relaunch.contains(.dock))
    }

    func testOverlappingModesEitherOrderRestoreOriginal() async {
        for order in [[0, 1], [1, 0]] {
            let d = makeWorld()
            let original = d.world
            let engine = ModeEngine(driver: d)
            await engine.activate(deepWork)   // focus on
            await engine.activate(night)      // focus on (again), dark on
            let ids = [deepWork.id, night.id]
            await engine.deactivate(ids[order[0]])
            XCTAssertTrue(d.world.focus, "focus must stay on while the other mode is still active")
            await engine.deactivate(ids[order[1]])
            var w = d.world; w.frames = original.frames
            XCTAssertEqual(w, original, "order \(order)")
        }
    }

    func testFocusOffShortcutRunsOnlyOnce() async {
        let d = makeWorld()
        let engine = ModeEngine(driver: d)
        await engine.activate(night)
        await engine.activate(presentation)
        await engine.deactivate(night.id)
        XCTAssertFalse(d.shortcutsRun.contains("NSS Focus Off"))
        await engine.deactivate(presentation.id)
        XCTAssertEqual(d.shortcutsRun.filter { $0 == "NSS Focus Off" }.count, 1)
        XCTAssertFalse(d.world.focus)
    }

    func testRestoreOnDeactivateFalseKeepsChange() async {
        let d = makeWorld()
        let engine = ModeEngine(driver: d)
        let m = Mode(name: "X", symbol: "", steps: [ModeStepItem(.darkMode(true), restoreOnDeactivate: false)])
        await engine.activate(m)
        await engine.deactivate(m.id)
        XCTAssertTrue(d.world.dark)
    }

    func testFailuresAreReportedAndOthersContinue() async {
        let d = makeWorld()
        d.failOn = ["timeZone"]
        let engine = ModeEngine(driver: d)
        let r = await engine.activate(india)
        XCTAssertEqual(r.failures.count, 1)
        XCTAssertEqual(d.world.exitNode, "uk-node")
        await engine.deactivate(india.id)
        XCTAssertNil(d.world.exitNode)
        XCTAssertEqual(d.world.tz, "Europe/London")
    }

    func testDisabledStepsSkipped() async {
        let d = makeWorld()
        let engine = ModeEngine(driver: d)
        await engine.activate(Mode(name: "X", symbol: "", steps: [ModeStepItem(.darkMode(true), enabled: false)]))
        XCTAssertFalse(d.world.dark)
    }

    func testActivatingTwiceIsIgnored() async {
        let d = makeWorld()
        let engine = ModeEngine(driver: d)
        await engine.activate(night)
        await engine.activate(night)
        XCTAssertEqual(engine.active.count, 1)
    }

    func testPersistedRecordsRestoreAfterRelaunch() async throws {
        let d = makeWorld()
        let original = d.world
        let e1 = ModeEngine(driver: d)
        await e1.activate(india)
        let data = try JSONEncoder().encode(e1.active)
        let e2 = ModeEngine(driver: d, active: try JSONDecoder().decode([ActiveModeRecord].self, from: data))
        await e2.deactivate(india.id)
        XCTAssertEqual(d.world, original)
    }

    func testDefaultModesShape() {
        let m = DefaultModes.make(devApps: ["Xcode", "Terminal"], distractionApps: ["Slack"], ukExitNode: "uk")
        XCTAssertEqual(m.map(\.name), ["Deep Work", "Presentation", "India Mode", "Night"])
        XCTAssertTrue(m[2].steps.contains { $0.step == .timeZone("Asia/Kolkata") })
        XCTAssertTrue(m[2].steps.contains { $0.step == .exitNode("uk") })
        XCTAssertTrue(m[0].steps.contains { $0.step == .arrangeWindow(app: "Terminal", preset: .rightHalf) })
        XCTAssertEqual(Set(m.compactMap { $0.hotkey?.display }).count, 4)
    }

    func testWindowPresets() {
        let s = Rect(x: 0, y: 25, width: 1200, height: 800)
        XCTAssertEqual(WindowPreset.rightThird.frame(in: s), Rect(x: 800, y: 25, width: 400, height: 800))
        XCTAssertEqual(WindowPreset.maximize.frame(in: s), s)
        XCTAssertEqual(WindowFrameParser.parse("10, 40, 800, 600"), Rect(x: 10, y: 40, width: 800, height: 600))
        XCTAssertNil(WindowFrameParser.parse("missing value"))
    }
}

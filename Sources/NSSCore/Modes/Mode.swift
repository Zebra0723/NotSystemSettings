import Foundation

public enum WindowPreset: String, Codable, CaseIterable, Hashable, Sendable {
    case leftHalf, rightHalf, leftThird, middleThird, rightThird, leftTwoThirds, rightTwoThirds, topHalf, bottomHalf, maximize, center

    public var title: String {
        switch self {
        case .leftHalf: return "Left half"
        case .rightHalf: return "Right half"
        case .leftThird: return "Left third"
        case .middleThird: return "Middle third"
        case .rightThird: return "Right third"
        case .leftTwoThirds: return "Left two-thirds"
        case .rightTwoThirds: return "Right two-thirds"
        case .topHalf: return "Top half"
        case .bottomHalf: return "Bottom half"
        case .maximize: return "Fill screen"
        case .center: return "Centre"
        }
    }

    /// `screen` is the visible frame in top-left-origin global coordinates (what System Events uses).
    public func frame(in s: Rect) -> Rect {
        let w = s.width, h = s.height
        switch self {
        case .leftHalf: return Rect(x: s.x, y: s.y, width: w / 2, height: h)
        case .rightHalf: return Rect(x: s.x + w / 2, y: s.y, width: w / 2, height: h)
        case .leftThird: return Rect(x: s.x, y: s.y, width: w / 3, height: h)
        case .middleThird: return Rect(x: s.x + w / 3, y: s.y, width: w / 3, height: h)
        case .rightThird: return Rect(x: s.x + 2 * w / 3, y: s.y, width: w / 3, height: h)
        case .leftTwoThirds: return Rect(x: s.x, y: s.y, width: 2 * w / 3, height: h)
        case .rightTwoThirds: return Rect(x: s.x + w / 3, y: s.y, width: 2 * w / 3, height: h)
        case .topHalf: return Rect(x: s.x, y: s.y, width: w, height: h / 2)
        case .bottomHalf: return Rect(x: s.x, y: s.y + h / 2, width: w, height: h / 2)
        case .maximize: return s
        case .center: return Rect(x: s.x + w * 0.15, y: s.y + h * 0.1, width: w * 0.7, height: h * 0.8)
        }
    }
}

/// What a user puts in a mode.
public enum ModeStep: Codable, Hashable, Sendable {
    case setting(id: String, value: DefaultsValue)
    case focus(on: Bool)
    case notifications(on: Bool)
    case runShortcut(name: String, undoName: String?)
    case openApp(String)
    case quitApp(String)
    case hideApp(String)
    case arrangeWindow(app: String, preset: WindowPreset)
    case wallpaper(path: String)
    case darkMode(Bool)
    case timeZone(String)
    case exitNode(String?)
    case extraClock(ExtraClock?)
    case desktopIcons(Bool)

    public var title: String {
        switch self {
        case let .setting(id, v):
            let s = SettingsCatalog.byID[id]
            return "\(s?.title ?? id): \(s?.display(v) ?? v.description)"
        case .focus(let on): return on ? "Turn Focus on" : "Turn Focus off"
        case .notifications(let on): return on ? "Allow notifications (Focus off)" : "Silence notifications (Focus on)"
        case let .runShortcut(n, u): return "Run shortcut “\(n)”" + (u.map { " (undo: “\($0)”)" } ?? "")
        case .openApp(let a): return "Open \(a)"
        case .quitApp(let a): return "Quit \(a)"
        case .hideApp(let a): return "Hide \(a)"
        case let .arrangeWindow(a, p): return "Arrange \(a): \(p.title)"
        case .wallpaper(let p): return "Wallpaper: \((p as NSString).lastPathComponent)"
        case .darkMode(let on): return on ? "Dark mode on" : "Light mode"
        case .timeZone(let tz): return "Time zone: \(tz)"
        case .exitNode(let n): return n.map { "Tailscale exit node: \($0)" } ?? "Tailscale exit node: off"
        case .extraClock(let c): return c.map { "Menu bar clock: \($0.label) (\($0.timeZone))" } ?? "Hide extra clock"
        case .desktopIcons(let on): return on ? "Show desktop icons" : "Hide desktop icons"
        }
    }

    public var symbol: String {
        switch self {
        case .setting: return "slider.horizontal.3"
        case .focus, .notifications: return "moon.fill"
        case .runShortcut: return "square.stack.3d.up"
        case .openApp: return "arrow.up.forward.app"
        case .quitApp: return "xmark.app"
        case .hideApp: return "eye.slash"
        case .arrangeWindow: return "rectangle.split.2x1"
        case .wallpaper: return "photo"
        case .darkMode: return "circle.lefthalf.filled"
        case .timeZone: return "globe"
        case .exitNode: return "network"
        case .extraClock: return "clock"
        case .desktopIcons: return "menubar.dock.rectangle"
        }
    }
}

public struct ModeStepItem: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var step: ModeStep
    public var enabled: Bool
    /// When the mode turns off, restore what this step changed (default true).
    public var restoreOnDeactivate: Bool
    public init(id: UUID = UUID(), _ step: ModeStep, enabled: Bool = true, restoreOnDeactivate: Bool = true) {
        self.id = id; self.step = step; self.enabled = enabled; self.restoreOnDeactivate = restoreOnDeactivate
    }
}

public struct Hotkey: Codable, Hashable, Sendable {
    /// Carbon virtual key code.
    public var keyCode: UInt32
    /// Carbon modifier flags (cmdKey=256, shiftKey=512, optionKey=2048, controlKey=4096).
    public var modifiers: UInt32
    public var display: String
    public init(keyCode: UInt32, modifiers: UInt32, display: String) {
        self.keyCode = keyCode; self.modifiers = modifiers; self.display = display
    }
}

public struct Mode: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var symbol: String
    public var steps: [ModeStepItem]
    public var hotkey: Hotkey?
    public init(id: UUID = UUID(), name: String, symbol: String, steps: [ModeStepItem], hotkey: Hotkey? = nil) {
        self.id = id; self.name = name; self.symbol = symbol; self.steps = steps; self.hotkey = hotkey
    }
}

public struct ActiveModeRecord: Codable, Hashable, Sendable {
    public init(modeID: UUID, modeName: String, activatedAt: Date, actions: [RecordedAction]) { self.modeID = modeID; self.modeName = modeName; self.activatedAt = activatedAt; self.actions = actions }
    public var modeID: UUID
    public var modeName: String
    public var activatedAt: Date
    public var actions: [RecordedAction]
}

public struct RecordedAction: Codable, Hashable, Sendable {
    public init(action: ChangeAction, restore: Bool) { self.action = action; self.restore = restore }
    public var action: ChangeAction
    public var restore: Bool
}

public enum DefaultModes {
    /// Carbon key codes: D=2, P=35, I=34, N=45. Modifiers ctrl+opt+cmd = 4096|2048|256.
    static let hyper: UInt32 = 4096 | 2048 | 256

    public static func make(devApps: [String] = [], distractionApps: [String] = [], ukExitNode: String? = nil,
                            plainWallpaper: String = "/System/Library/Desktop Pictures/Solid Colors/Black.png") -> [Mode] {
        var deep: [ModeStepItem] = [ModeStepItem(.focus(on: true))]
        deep += distractionApps.map { ModeStepItem(.quitApp($0)) }
        deep += devApps.map { ModeStepItem(.openApp($0)) }
        let presets: [WindowPreset] = devApps.count == 2 ? [.leftHalf, .rightHalf] : devApps.count == 3 ? [.leftThird, .middleThird, .rightThird] : [.leftTwoThirds, .rightThird]
        for (i, app) in devApps.prefix(3).enumerated() {
            deep.append(ModeStepItem(.arrangeWindow(app: app, preset: i < presets.count ? presets[i] : .maximize)))
        }
        return [
            Mode(name: "Deep Work", symbol: "brain.head.profile", steps: deep, hotkey: Hotkey(keyCode: 2, modifiers: hyper, display: "⌃⌥⌘D")),
            Mode(name: "Presentation", symbol: "play.rectangle.fill", steps: [
                ModeStepItem(.desktopIcons(false)),
                ModeStepItem(.focus(on: true)),
                ModeStepItem(.wallpaper(path: plainWallpaper)),
            ], hotkey: Hotkey(keyCode: 35, modifiers: hyper, display: "⌃⌥⌘P")),
            Mode(name: "India Mode", symbol: "globe.asia.australia.fill", steps: [
                ModeStepItem(.timeZone("Asia/Kolkata")),
                ModeStepItem(.extraClock(ExtraClock(timeZone: "Europe/London", label: "UK"))),
                ModeStepItem(.exitNode(ukExitNode)),
            ], hotkey: Hotkey(keyCode: 34, modifiers: hyper, display: "⌃⌥⌘I")),
            Mode(name: "Night", symbol: "moon.stars.fill", steps: [
                ModeStepItem(.darkMode(true)),
                ModeStepItem(.focus(on: true)),
            ], hotkey: Hotkey(keyCode: 45, modifiers: hyper, display: "⌃⌥⌘N")),
        ]
    }
}

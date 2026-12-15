import Foundation

public enum SettingCategory: String, Codable, CaseIterable, Hashable, Sendable {
    case dock, finder, screenshots, keyboard, animations, hotCorners, menuBar, misc

    public var title: String {
        switch self {
        case .dock: return "Dock"
        case .finder: return "Finder"
        case .screenshots: return "Screenshots"
        case .keyboard: return "Keyboard"
        case .animations: return "Animations"
        case .hotCorners: return "Hot Corners"
        case .menuBar: return "Menu Bar"
        case .misc: return "Miscellaneous"
        }
    }

    public var symbol: String {
        switch self {
        case .dock: return "dock.rectangle"
        case .finder: return "folder"
        case .screenshots: return "camera.viewfinder"
        case .keyboard: return "keyboard"
        case .animations: return "wand.and.stars"
        case .hotCorners: return "rectangle.inset.topleft.filled"
        case .menuBar: return "menubar.rectangle"
        case .misc: return "slider.horizontal.3"
        }
    }

    public var blurb: String {
        switch self {
        case .dock: return "Hidden Dock options: auto-hide timing, icon size, effects and spacer tiles."
        case .finder: return "Show hidden files, path and status bars, extensions and .DS_Store behaviour."
        case .screenshots: return "Where screenshots go, their format, shadow, name and the floating thumbnail."
        case .keyboard: return "Key repeat speed, delay until repeat, and press-and-hold accents."
        case .animations: return "Speed up or switch off window, Quick Look and Mission Control animations."
        case .hotCorners: return "Choose what happens when the pointer hits each screen corner."
        case .menuBar: return "Clock format and the spacing between menu bar items."
        case .misc: return "Expanded save dialogs, TextEdit plain text and other small things."
        }
    }
}

public struct PickerOption: Codable, Hashable, Sendable, Identifiable {
    public var label: String
    public var value: DefaultsValue
    public var id: String { label }
    public init(_ label: String, _ value: DefaultsValue) { self.label = label; self.value = value }
}

public enum SettingControl: Codable, Hashable, Sendable {
    case toggle(on: DefaultsValue, off: DefaultsValue)
    case slider(min: Double, max: Double, step: Double, unit: String, type: DefaultsValue.ValueType)
    case picker([PickerOption])
    case text(placeholder: String)
    case folder

    public var valueType: DefaultsValue.ValueType {
        switch self {
        case .toggle(let on, _): return on.type
        case .slider(_, _, _, _, let t): return t
        case .picker(let opts): return opts.first?.value.type ?? .string
        case .text, .folder: return .string
        }
    }
}

/// Extra key written together with the main key (e.g. hot-corner modifier, the "2" variant of save panels).
public struct Companion: Codable, Hashable, Sendable {
    public var key: DefaultsKey
    /// nil = same value as the primary key.
    public var fixedValue: DefaultsValue?
    public init(_ key: DefaultsKey, fixed: DefaultsValue? = nil) { self.key = key; self.fixedValue = fixed }
}

public struct SettingDefinition: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var category: SettingCategory
    public var title: String
    public var subtitle: String
    public var key: DefaultsKey
    public var control: SettingControl
    /// The value macOS behaves as when the key is not set. nil = "system default" (unknown / varies).
    public var defaultValue: DefaultsValue?
    public var companions: [Companion]
    public var relaunch: RelaunchTarget?
    public var keywords: [String]

    public init(_ id: String, _ category: SettingCategory, _ title: String, _ subtitle: String = "",
                key: DefaultsKey, control: SettingControl, default defaultValue: DefaultsValue?,
                companions: [Companion] = [], relaunch: RelaunchTarget? = nil, keywords: [String] = []) {
        self.id = id; self.category = category; self.title = title; self.subtitle = subtitle
        self.key = key; self.control = control; self.defaultValue = defaultValue
        self.companions = companions; self.relaunch = relaunch; self.keywords = keywords
    }

    public var allKeys: [DefaultsKey] { [key] + companions.map(\.key) }

    /// The defaults changes needed to set `value` (before-values filled in by the caller).
    public func targetValues(for value: DefaultsValue) -> [(DefaultsKey, DefaultsValue)] {
        [(key, value)] + companions.map { ($0.key, $0.fixedValue ?? value) }
    }

    /// Commands to write a value (primary + companions) in one go.
    public func writeCommands(_ value: DefaultsValue) -> [ShellCommand] {
        targetValues(for: value).map { DefaultsCommands.write($0.0, $0.1, label: "\(title) → \(display(value))") }
    }

    /// Commands to reset to default: delete the primary key and companions.
    public func resetCommands() -> [ShellCommand] {
        allKeys.map { DefaultsCommands.delete($0, label: "\(title) → default") }
    }

    public func display(_ value: DefaultsValue?) -> String {
        guard let value else { return defaultValue.map { display($0) } ?? "System default" }
        switch control {
        case .toggle(let on, _):
            return value.looselyEquals(on) ? "On" : "Off"
        case .picker(let opts):
            return opts.first { $0.value.looselyEquals(value) }?.label ?? value.description
        case .slider(_, _, _, let unit, _):
            return value.description + (unit.isEmpty ? "" : " \(unit)")
        case .text, .folder:
            return value.stringValue
        }
    }

    public var searchText: String {
        ([title, subtitle, category.title, key.key, key.domain] + keywords).joined(separator: " ")
    }
}

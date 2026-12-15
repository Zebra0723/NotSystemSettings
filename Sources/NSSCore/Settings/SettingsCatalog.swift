import Foundation

/// Every hidden setting the app knows about. The app only SHOWS the ones that pass the
/// read/write round-trip verification on this macOS build (see SettingVerifier).
public enum SettingsCatalog {
    static let dock = "com.apple.dock"
    static let finder = "com.apple.finder"
    static let global = "NSGlobalDomain"
    static let shot = "com.apple.screencapture"
    static let clock = "com.apple.menuextra.clock"

    static func toggle(_ inverted: Bool = false) -> SettingControl {
        inverted ? .toggle(on: .bool(false), off: .bool(true)) : .toggle(on: .bool(true), off: .bool(false))
    }

    public static let hotCornerActions: [PickerOption] = [
        PickerOption("—", .int(1)),
        PickerOption("Mission Control", .int(2)),
        PickerOption("Application Windows", .int(3)),
        PickerOption("Desktop", .int(4)),
        PickerOption("Start Screen Saver", .int(5)),
        PickerOption("Disable Screen Saver", .int(6)),
        PickerOption("Put Display to Sleep", .int(10)),
        PickerOption("Launchpad / Apps", .int(11)),
        PickerOption("Notification Centre", .int(12)),
        PickerOption("Lock Screen", .int(13)),
        PickerOption("Quick Note", .int(14)),
    ]

    static func corner(_ code: String, _ name: String, default d: Int) -> SettingDefinition {
        SettingDefinition("hotcorner.\(code)", .hotCorners, name, "Action when the pointer reaches the \(name.lowercased()) corner",
                          key: DefaultsKey(dock, "wvous-\(code)-corner"),
                          control: .picker(hotCornerActions), default: .int(d),
                          companions: [Companion(DefaultsKey(dock, "wvous-\(code)-modifier"), fixed: .int(0))],
                          relaunch: .dock, keywords: ["hot corner", "corner"])
    }

    public static let all: [SettingDefinition] = [
        // MARK: Dock
        SettingDefinition("dock.autohide", .dock, "Automatically hide and show the Dock",
                          key: DefaultsKey(dock, "autohide"), control: toggle(), default: .bool(false), relaunch: .dock),
        SettingDefinition("dock.autohideDelay", .dock, "Auto-hide delay", "How long the pointer must rest before the Dock appears",
                          key: DefaultsKey(dock, "autohide-delay"), control: .slider(min: 0, max: 2, step: 0.05, unit: "s", type: .float),
                          default: .float(0.5), relaunch: .dock, keywords: ["delay", "autohide"]),
        SettingDefinition("dock.autohideTime", .dock, "Auto-hide animation duration", "0 makes the Dock appear instantly",
                          key: DefaultsKey(dock, "autohide-time-modifier"), control: .slider(min: 0, max: 2, step: 0.05, unit: "s", type: .float),
                          default: .float(0.5), relaunch: .dock, keywords: ["speed", "animation"]),
        SettingDefinition("dock.tilesize", .dock, "Icon size",
                          key: DefaultsKey(dock, "tilesize"), control: .slider(min: 16, max: 128, step: 1, unit: "pt", type: .int),
                          default: .int(48), relaunch: .dock, keywords: ["size", "icons"]),
        SettingDefinition("dock.showRecents", .dock, "Show suggested and recent apps in Dock",
                          key: DefaultsKey(dock, "show-recents"), control: toggle(), default: .bool(true), relaunch: .dock, keywords: ["recents"]),
        SettingDefinition("dock.mineffect", .dock, "Minimise windows using",
                          key: DefaultsKey(dock, "mineffect"),
                          control: .picker([PickerOption("Genie Effect", .string("genie")), PickerOption("Scale Effect", .string("scale")), PickerOption("Suck Effect", .string("suck"))]),
                          default: .string("genie"), relaunch: .dock, keywords: ["minimize", "minimise", "effect"]),
        SettingDefinition("dock.launchanim", .dock, "Animate opening applications",
                          key: DefaultsKey(dock, "launchanim"), control: toggle(), default: .bool(true), relaunch: .dock, keywords: ["bounce", "launch"]),
        SettingDefinition("dock.minimizeToApp", .dock, "Minimise windows into application icon",
                          key: DefaultsKey(dock, "minimize-to-application"), control: toggle(), default: .bool(false), relaunch: .dock),
        SettingDefinition("dock.staticOnly", .dock, "Show only open applications",
                          key: DefaultsKey(dock, "static-only"), control: toggle(), default: .bool(false), relaunch: .dock),

        // MARK: Finder
        SettingDefinition("finder.hidden", .finder, "Show hidden files",
                          key: DefaultsKey(finder, "AppleShowAllFiles"), control: toggle(), default: .bool(false), relaunch: .finder, keywords: ["dotfiles", "hidden"]),
        SettingDefinition("finder.pathbar", .finder, "Show path bar",
                          key: DefaultsKey(finder, "ShowPathbar"), control: toggle(), default: .bool(false), relaunch: .finder),
        SettingDefinition("finder.statusbar", .finder, "Show status bar",
                          key: DefaultsKey(finder, "ShowStatusBar"), control: toggle(), default: .bool(false), relaunch: .finder),
        SettingDefinition("finder.posixTitle", .finder, "Show full POSIX path in window title",
                          key: DefaultsKey(finder, "_FXShowPosixPathInTitle"), control: toggle(), default: .bool(false), relaunch: .finder, keywords: ["path", "title"]),
        SettingDefinition("finder.searchScope", .finder, "When performing a search",
                          key: DefaultsKey(finder, "FXDefaultSearchScope"),
                          control: .picker([PickerOption("Search This Mac", .string("SCev")), PickerOption("Search the Current Folder", .string("SCcf")), PickerOption("Use the Previous Search Scope", .string("SCsp"))]),
                          default: .string("SCev"), relaunch: .finder, keywords: ["search scope"]),
        SettingDefinition("finder.extensions", .finder, "Show all filename extensions",
                          key: DefaultsKey(global, "AppleShowAllExtensions"), control: toggle(), default: .bool(false), relaunch: .finder),
        SettingDefinition("finder.extWarning", .finder, "Show warning before changing an extension",
                          key: DefaultsKey(finder, "FXEnableExtensionChangeWarning"), control: toggle(), default: .bool(true), relaunch: .finder),
        SettingDefinition("finder.desktopIcons", .finder, "Show icons on the desktop",
                          key: DefaultsKey(finder, "CreateDesktop"), control: toggle(), default: .bool(true), relaunch: .finder, keywords: ["desktop icons", "presentation"]),
        SettingDefinition("finder.dsNetwork", .finder, "Don't create .DS_Store files on network drives",
                          key: DefaultsKey("com.apple.desktopservices", "DSDontWriteNetworkStores"), control: toggle(), default: .bool(false), keywords: ["ds_store"]),
        SettingDefinition("finder.dsUSB", .finder, "Don't create .DS_Store files on USB drives",
                          key: DefaultsKey("com.apple.desktopservices", "DSDontWriteUSBStores"), control: toggle(), default: .bool(false), keywords: ["ds_store", "usb"]),

        // MARK: Screenshots
        SettingDefinition("shot.location", .screenshots, "Save to",
                          key: DefaultsKey(shot, "location"), control: .folder, default: .string("~/Desktop"), relaunch: .systemUIServer, keywords: ["screenshot folder"]),
        SettingDefinition("shot.type", .screenshots, "Format",
                          key: DefaultsKey(shot, "type"),
                          control: .picker(["png", "jpg", "heic", "pdf", "tiff"].map { PickerOption($0.uppercased(), .string($0)) }),
                          default: .string("png"), relaunch: .systemUIServer),
        SettingDefinition("shot.shadow", .screenshots, "Window shadow", "Include the drop shadow when capturing a window",
                          key: DefaultsKey(shot, "disable-shadow"), control: toggle(true), default: .bool(false), relaunch: .systemUIServer),
        SettingDefinition("shot.name", .screenshots, "Filename prefix",
                          key: DefaultsKey(shot, "name"), control: .text(placeholder: "Screenshot"), default: .string("Screenshot"), relaunch: .systemUIServer),
        SettingDefinition("shot.thumbnail", .screenshots, "Show floating thumbnail",
                          key: DefaultsKey(shot, "show-thumbnail"), control: toggle(), default: .bool(true), relaunch: .systemUIServer),

        // MARK: Keyboard
        SettingDefinition("kb.repeat", .keyboard, "Key repeat rate", "Lower is faster (×15 ms). Takes effect in newly opened apps / after log out",
                          key: DefaultsKey(global, "KeyRepeat"), control: .slider(min: 1, max: 120, step: 1, unit: "", type: .int),
                          default: .int(6), relaunch: .logout, keywords: ["repeat"]),
        SettingDefinition("kb.initialRepeat", .keyboard, "Delay until repeat", "Lower is shorter (×15 ms). Takes effect after log out",
                          key: DefaultsKey(global, "InitialKeyRepeat"), control: .slider(min: 10, max: 120, step: 1, unit: "", type: .int),
                          default: .int(25), relaunch: .logout, keywords: ["delay"]),
        SettingDefinition("kb.pressHold", .keyboard, "Press and hold for accents", "Off = holding a key repeats it instead",
                          key: DefaultsKey(global, "ApplePressAndHoldEnabled"), control: toggle(), default: .bool(true), relaunch: .logout, keywords: ["accent", "press and hold"]),

        // MARK: Animations
        SettingDefinition("anim.windows", .animations, "Window open and close animations",
                          key: DefaultsKey(global, "NSAutomaticWindowAnimationsEnabled"), control: toggle(), default: .bool(true)),
        SettingDefinition("anim.resize", .animations, "Window resize speed", "Duration of sheet / resize animations (Cocoa apps)",
                          key: DefaultsKey(global, "NSWindowResizeTime"), control: .slider(min: 0.001, max: 1, step: 0.01, unit: "s", type: .float),
                          default: .float(0.2)),
        SettingDefinition("anim.quicklook", .animations, "Quick Look animation duration",
                          key: DefaultsKey(global, "QLPanelAnimationDuration"), control: .slider(min: 0, max: 1, step: 0.05, unit: "s", type: .float),
                          default: .float(0.2), keywords: ["quick look"]),
        SettingDefinition("anim.missionControl", .animations, "Mission Control animation duration",
                          key: DefaultsKey(dock, "expose-animation-duration"), control: .slider(min: 0, max: 1, step: 0.05, unit: "s", type: .float),
                          default: .float(0.2), relaunch: .dock, keywords: ["expose", "mission control"]),

        // MARK: Hot corners
        corner("tl", "Top-left", default: 1),
        corner("tr", "Top-right", default: 1),
        corner("bl", "Bottom-left", default: 1),
        corner("br", "Bottom-right", default: 14),

        // MARK: Menu bar
        SettingDefinition("clock.24h", .menuBar, "Use 24-hour clock",
                          key: DefaultsKey(global, "AppleICUForce24HourTime"), control: toggle(), default: .bool(false), relaunch: .controlCenter, keywords: ["clock", "24"]),
        SettingDefinition("clock.seconds", .menuBar, "Show seconds in the clock",
                          key: DefaultsKey(clock, "ShowSeconds"), control: toggle(), default: .bool(false), relaunch: .controlCenter, keywords: ["clock"]),
        SettingDefinition("clock.ampm", .menuBar, "Show AM/PM",
                          key: DefaultsKey(clock, "ShowAMPM"), control: toggle(), default: .bool(true), relaunch: .controlCenter, keywords: ["clock"]),
        SettingDefinition("clock.dayOfWeek", .menuBar, "Show day of the week",
                          key: DefaultsKey(clock, "ShowDayOfWeek"), control: toggle(), default: .bool(true), relaunch: .controlCenter, keywords: ["clock"]),
        SettingDefinition("clock.date", .menuBar, "Show date",
                          key: DefaultsKey(clock, "ShowDate"),
                          control: .picker([PickerOption("When Space Allows", .int(0)), PickerOption("Always", .int(1)), PickerOption("Never", .int(2))]),
                          default: .int(0), relaunch: .controlCenter, keywords: ["clock"]),
        SettingDefinition("clock.analog", .menuBar, "Analogue clock",
                          key: DefaultsKey(clock, "IsAnalog"), control: toggle(), default: .bool(false), relaunch: .controlCenter, keywords: ["clock"]),
        SettingDefinition("menubar.spacing", .menuBar, "Item spacing", "Gap between menu bar icons. Applies to apps launched after the change; log out for all",
                          key: DefaultsKey(global, "NSStatusItemSpacing", currentHost: true), control: .slider(min: 0, max: 24, step: 1, unit: "pt", type: .int),
                          default: nil, relaunch: .logout, keywords: ["padding", "notch"]),
        SettingDefinition("menubar.padding", .menuBar, "Item selection padding", "Highlight padding around each menu bar item",
                          key: DefaultsKey(global, "NSStatusItemSelectionPadding", currentHost: true), control: .slider(min: 0, max: 24, step: 1, unit: "pt", type: .int),
                          default: nil, relaunch: .logout, keywords: ["padding", "notch"]),

        // MARK: Misc
        SettingDefinition("misc.expandedSave", .misc, "Expanded save dialogs by default",
                          key: DefaultsKey(global, "NSNavPanelExpandedStateForSaveMode"), control: toggle(), default: .bool(false),
                          companions: [Companion(DefaultsKey(global, "NSNavPanelExpandedStateForSaveMode2"))], keywords: ["save panel"]),
        SettingDefinition("misc.expandedPrint", .misc, "Expanded print dialogs by default",
                          key: DefaultsKey(global, "PMPrintingExpandedStateForPrint"), control: toggle(), default: .bool(false),
                          companions: [Companion(DefaultsKey(global, "PMPrintingExpandedStateForPrint2"))], keywords: ["print"]),
        SettingDefinition("misc.textEditPlain", .misc, "TextEdit: plain text for new documents",
                          key: DefaultsKey("com.apple.TextEdit", "RichText"), control: .toggle(on: .int(0), off: .int(1)), default: .int(1), keywords: ["textedit"]),
        SettingDefinition("misc.saveToDisk", .misc, "Save new documents to disk, not iCloud",
                          key: DefaultsKey(global, "NSDocumentSaveNewDocumentsToCloud"), control: toggle(true), default: .bool(true), keywords: ["icloud"]),
    ]

    public static let byID: [String: SettingDefinition] = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    public static func settings(in category: SettingCategory) -> [SettingDefinition] {
        all.filter { $0.category == category }
    }

    /// Dock spacer tiles are an action rather than a setting.
    public static func addSpacerCommand(small: Bool) -> ShellCommand {
        ShellCommand(DefaultsCommands.tool,
                     ["write", dock, "persistent-apps", "-array-add", small ? "{\"tile-type\"=\"small-spacer-tile\";}" : "{\"tile-type\"=\"spacer-tile\";}"],
                     label: small ? "Add small Dock spacer" : "Add Dock spacer")
    }
}

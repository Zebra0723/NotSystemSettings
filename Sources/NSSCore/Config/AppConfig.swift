import Foundation

public struct TailscaleConfig: Codable, Hashable, Sendable {
    public var cliPath: String
    public var ukExitNode: String
    public init(cliPath: String = "", ukExitNode: String = "") { self.cliPath = cliPath; self.ukExitNode = ukExitNode }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        cliPath = try c.decodeIfPresent(String.self, forKey: .cliPath) ?? ""
        ukExitNode = try c.decodeIfPresent(String.self, forKey: .ukExitNode) ?? ""
    }
}

public struct ScreenshotTidyConfig: Codable, Hashable, Sendable {
    public var enabled: Bool
    /// Empty = "<screenshot folder>/Screenshots"
    public var destinationRoot: String
    public init(enabled: Bool = false, destinationRoot: String = "") { self.enabled = enabled; self.destinationRoot = destinationRoot }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        destinationRoot = try c.decodeIfPresent(String.self, forKey: .destinationRoot) ?? ""
    }
}

public struct VerificationCache: Codable, Hashable, Sendable {
    public var osBuild: String
    public var results: [String: VerificationResult]
    public init(osBuild: String = "", results: [String: VerificationResult] = [:]) { self.osBuild = osBuild; self.results = results }
}

/// Everything the app stores, as one JSON file in Application Support. Every field decodes with a
/// default so older / hand-edited / imported files keep working.
public struct AppConfig: Codable, Hashable, Sendable {
    public var setupCompleted: Bool
    public var dryRun: Bool
    public var powerUserPreview: Bool
    public var launchAtLogin: Bool
    public var autoRelaunch: Bool
    public var showUnverified: Bool
    public var hiddenSettings: Set<String>
    public var comet: CometConfig
    public var server: ServerConfig
    public var tailscale: TailscaleConfig
    public var focus: FocusShortcuts
    public var modes: [Mode]
    public var paletteHotkey: Hotkey?
    public var screenshotTidy: ScreenshotTidyConfig
    public var downloadsAgeDays: Int
    public var verification: VerificationCache
    public var focusIsOn: Bool
    public var extraClock: ExtraClock?
    public var diets: [DietRecord]
    public var devApps: [String]
    public var distractionApps: [String]

    public init() {
        setupCompleted = false
        dryRun = false
        powerUserPreview = false
        launchAtLogin = false
        autoRelaunch = false
        showUnverified = false
        hiddenSettings = []
        comet = CometConfig()
        server = ServerConfig()
        tailscale = TailscaleConfig()
        focus = FocusShortcuts()
        modes = DefaultModes.make()
        paletteHotkey = Hotkey(keyCode: 40, modifiers: 2048 | 256, display: "⌥⌘K")
        screenshotTidy = ScreenshotTidyConfig()
        downloadsAgeDays = 30
        verification = VerificationCache()
        focusIsOn = false
        extraClock = nil
        diets = []
        devApps = []
        distractionApps = []
    }

    public init(from decoder: Decoder) throws {
        let d = AppConfig()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        setupCompleted = try c.decodeIfPresent(Bool.self, forKey: .setupCompleted) ?? d.setupCompleted
        dryRun = try c.decodeIfPresent(Bool.self, forKey: .dryRun) ?? d.dryRun
        powerUserPreview = try c.decodeIfPresent(Bool.self, forKey: .powerUserPreview) ?? d.powerUserPreview
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? d.launchAtLogin
        autoRelaunch = try c.decodeIfPresent(Bool.self, forKey: .autoRelaunch) ?? d.autoRelaunch
        showUnverified = try c.decodeIfPresent(Bool.self, forKey: .showUnverified) ?? d.showUnverified
        hiddenSettings = try c.decodeIfPresent(Set<String>.self, forKey: .hiddenSettings) ?? d.hiddenSettings
        comet = try c.decodeIfPresent(CometConfig.self, forKey: .comet) ?? d.comet
        server = try c.decodeIfPresent(ServerConfig.self, forKey: .server) ?? d.server
        tailscale = try c.decodeIfPresent(TailscaleConfig.self, forKey: .tailscale) ?? d.tailscale
        focus = try c.decodeIfPresent(FocusShortcuts.self, forKey: .focus) ?? d.focus
        modes = try c.decodeIfPresent([Mode].self, forKey: .modes) ?? d.modes
        paletteHotkey = try c.decodeIfPresent(Hotkey.self, forKey: .paletteHotkey) ?? d.paletteHotkey
        screenshotTidy = try c.decodeIfPresent(ScreenshotTidyConfig.self, forKey: .screenshotTidy) ?? d.screenshotTidy
        downloadsAgeDays = try c.decodeIfPresent(Int.self, forKey: .downloadsAgeDays) ?? d.downloadsAgeDays
        verification = try c.decodeIfPresent(VerificationCache.self, forKey: .verification) ?? d.verification
        focusIsOn = try c.decodeIfPresent(Bool.self, forKey: .focusIsOn) ?? d.focusIsOn
        extraClock = try c.decodeIfPresent(ExtraClock.self, forKey: .extraClock)
        diets = try c.decodeIfPresent([DietRecord].self, forKey: .diets) ?? d.diets
        devApps = try c.decodeIfPresent([String].self, forKey: .devApps) ?? d.devApps
        distractionApps = try c.decodeIfPresent([String].self, forKey: .distractionApps) ?? d.distractionApps
    }

    /// Config values the app still needs from you, by area.
    public var missingValues: [String] {
        var m: [String] = []
        if comet.logPath.isEmpty { m.append("Comet log file path") }
        if comet.restartCommand.isEmpty { m.append("Comet restart command") }
        if !server.isConfigured { m.append("Server host and SSH user") }
        if tailscale.ukExitNode.isEmpty { m.append("UK Tailscale exit node") }
        if devApps.isEmpty { m.append("Deep Work dev apps") }
        if distractionApps.isEmpty { m.append("Deep Work distraction apps") }
        return m
    }
}

public final class ConfigStore {
    public let directory: URL
    public var configURL: URL { directory.appendingPathComponent("config.json") }
    public var historyURL: URL { directory.appendingPathComponent("history.json") }
    public var activityURL: URL { directory.appendingPathComponent("activity.jsonl") }
    public var activeModesURL: URL { directory.appendingPathComponent("active-modes.json") }
    public var snapshotsDir: URL { directory.appendingPathComponent("snapshots", isDirectory: true) }

    public init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: snapshotsDir, withIntermediateDirectories: true)
    }

    public static func defaultDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("NotSystemSettings", isDirectory: true)
    }

    public func load() -> AppConfig {
        guard let data = try? Data(contentsOf: configURL) else { return AppConfig() }
        return (try? JSONDecoder().decode(AppConfig.self, from: data)) ?? AppConfig()
    }

    public func save(_ c: AppConfig) throws {
        try Self.encode(c).write(to: configURL, options: .atomic)
    }

    public static func encode(_ c: AppConfig) throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return try e.encode(c)
    }

    public static func decode(_ data: Data) throws -> AppConfig {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return try d.decode(AppConfig.self, from: data)
    }

    public func loadActiveModes() -> [ActiveModeRecord] {
        guard let data = try? Data(contentsOf: activeModesURL) else { return [] }
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        return (try? d.decode([ActiveModeRecord].self, from: data)) ?? []
    }

    public func saveActiveModes(_ r: [ActiveModeRecord]) {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = .prettyPrinted
        try? e.encode(r).write(to: activeModesURL, options: .atomic)
    }
}

import Foundation

/// Services that must NEVER be disabled. Checked in the planner, in the command builder,
/// and in the UI (locked rows). Matching is deliberately broad: when in doubt, keep.
public enum KeepList {
    /// Matched as a whole dot-separated label component or as the program name (short tokens
    /// that would otherwise collide with unrelated substrings).
    public static let exactTokens: [String] = [
        "akd", "secd", "lsd", "apsd", "pboard", "dock", "tts", "cloudd", "trustd", "imagent",
    ]
    /// Matched as case-insensitive substrings anywhere in the label.
    public static let substrings: [String] = [
        "imagent", "identityservicesd", "imdpersistenceagent", "imtransfer", "transparencyd",
        "secd", "trustd", "cloudd", "cfprefsd", "distnoted", "contactsd", "addressbook", "contacts.",
        "apsd", "keychain", "security", "accountsd", "pboard", "systemuiserver", "loginwindow",
        "windowserver", "biomeagent", "screentime", "familycontrols", "usagetracking",
        "speech", "texttospeech", "tts", "voiceover", "accessibility", "authkit", "coreauthd",
        "dock.agent", "com.apple.dock", "lsd", "launchservicesd", "tccd", "opendirectoryd",
        "notifyd", "usernoted", "universalaccess", "messages", "commcenter",
    ]

    public static func isProtected(_ label: String) -> Bool {
        let l = label.lowercased()
        let components = Set(l.split(separator: ".").map(String.init))
        if exactTokens.contains(where: { components.contains($0) }) { return true }
        if l == "tts" { return true }
        return substrings.contains { l.contains($0) }
    }

    public static func canDisable(_ label: String) -> Bool { !isProtected(label) }

    /// Human list for the UI.
    public static let displayList = [
        "imagent", "identityservicesd", "IMDPersistenceAgent", "imtransfer", "transparencyd", "akd", "secd", "trustd",
        "cloudd", "cfprefsd", "distnoted", "contactsd / AddressBook", "apsd", "keychain / security", "accountsd", "pboard",
        "Dock", "SystemUIServer", "loginwindow", "lsd", "WindowServer", "BiomeAgent", "Screen Time agents", "speech / TTS services",
    ]
}

public struct DietCategory: Codable, Hashable, Identifiable, Sendable {
    public init(id: String, title: String, patterns: [String]) { self.id = id; self.title = title; self.patterns = patterns }
    public var id: String
    public var title: String
    public var patterns: [String]
}

public enum DietCatalog {
    public static let categories: [DietCategory] = [
        DietCategory(id: "siri", title: "Siri & assistant", patterns: ["com.apple.siri", "assistantd", "assistant_service", "siriknowledged", "siriactionsd", "siriinferenced", "com.apple.parsec"]),
        DietCategory(id: "ai", title: "Apple Intelligence", patterns: ["intelligenceplatform", "intelligenceflow", "generativeexperiences", "knowledgeconstruction", "intelligencecontext", "com.apple.naturallanguaged", "modelcatalog"]),
        DietCategory(id: "photos", title: "Photos & media analysis", patterns: ["photoanalysisd", "mediaanalysisd", "photolibraryd", "cloudphotod", "com.apple.photos.", "visualintelligence"]),
        DietCategory(id: "spotlightKnowledge", title: "Spotlight knowledge", patterns: ["knowledge-agent", "spotlightknowledge", "duetexpertd", "com.apple.knowledged"]),
        DietCategory(id: "suggestions", title: "Suggestions", patterns: ["suggestd", "proactived", "peopled", "proactiveeventtracker", "com.apple.routined", "contextstored"]),
        DietCategory(id: "biome", title: "Biome sync", patterns: ["biomesyncd"]),
        DietCategory(id: "analytics", title: "Analytics & diagnostics", patterns: ["analyticsagent", "analyticsd", "diagnostics_agent", "spindump_agent", "reportcrash", "osanalytics", "com.apple.triald", "inputanalyticsd", "com.apple.ap.adprivacyd", "com.apple.ap.promotedcontentd", "feedbackd", "symptomsd-diag"]),
        DietCategory(id: "games", title: "Games", patterns: ["com.apple.gamed", "gamecontroller", "gameoverlay", "gamepolicy", "gamesave"]),
        DietCategory(id: "maps", title: "Maps", patterns: ["com.apple.maps", "com.apple.navd", "maps.pushdaemon", "mapssync"]),
        DietCategory(id: "news", title: "News", patterns: ["com.apple.newsd", "com.apple.news"]),
        DietCategory(id: "weather", title: "Weather", patterns: ["com.apple.weather", "weatherwidget"]),
        DietCategory(id: "stocks", title: "Stocks", patterns: ["com.apple.stocks"]),
        DietCategory(id: "tips", title: "Tips", patterns: ["com.apple.tipsd", "com.apple.tips"]),
        DietCategory(id: "findmy", title: "Find My (user agents)", patterns: ["findmy", "searchpartyuseragent", "searchparty", "findmydevice-user-agent"]),
        DietCategory(id: "family", title: "Family", patterns: ["familycircled", "familynotificationd"]),
        DietCategory(id: "home", title: "Home", patterns: ["com.apple.homed", "homeenergyd", "homekit", "com.apple.home."]),
        DietCategory(id: "wallpaper", title: "Wallpaper agent", patterns: ["wallpaper.agent", "wallpaperagent", "com.apple.wallpaper"]),
        DietCategory(id: "safari", title: "Safari agents", patterns: ["com.apple.safari", "safaribookmarkssync", "safaridavclient", "safaricloudhistory", "webprivacyd"]),
        DietCategory(id: "mail", title: "Mail agent", patterns: ["com.apple.email.maild", "com.apple.mail"]),
        DietCategory(id: "shazam", title: "Shazam", patterns: ["shazamd"]),
        DietCategory(id: "translation", title: "Translation", patterns: ["translationd", "com.apple.translation"]),
        DietCategory(id: "dictation", title: "Dictation", patterns: ["dictation", "assistivecontrol.dictation"]),
        DietCategory(id: "finance", title: "Finance / Wallet", patterns: ["financed", "financekit", "com.apple.passd"]),
        DietCategory(id: "appstore", title: "App Store agents", patterns: ["appstoreagent", "com.apple.commerce", "storeuid", "storeaccountd", "storeassetd", "storedownloadd", "storekitagent"]),
        DietCategory(id: "media", title: "Music / TV / Podcasts / Books", patterns: ["amplibraryagent", "ampdevicesagent", "ampartworkagent", "com.apple.podcasts", "videosubscriptionsd", "watchlistd", "bookassetd", "com.apple.ibooks", "itunescloudd", "mediaremoteagent"]),
    ]

    public static func category(for label: String) -> DietCategory? {
        let l = label.lowercased()
        return categories.first { $0.patterns.contains { l.contains($0) } }
    }
}

public struct DietCandidate: Codable, Hashable, Identifiable, Sendable {
    public init(label: String, category: String, running: Bool, alreadyDisabled: Bool, footprint: Int64? = nil, selected: Bool) { self.label = label; self.category = category; self.running = running; self.alreadyDisabled = alreadyDisabled; self.footprint = footprint; self.selected = selected }
    public var label: String
    public var category: String
    public var running: Bool
    public var alreadyDisabled: Bool
    public var footprint: Int64?
    public var selected: Bool
    public var id: String { label }
}

public struct DietPlan: Codable, Hashable, Sendable {
    public init(uid: Int, user: String, candidates: [DietCandidate], protectedMatches: [String]) { self.uid = uid; self.user = user; self.candidates = candidates; self.protectedMatches = protectedMatches }
    public var uid: Int
    public var user: String
    public var candidates: [DietCandidate]
    public var protectedMatches: [String]
}

public enum DietPlanner {
    /// Builds the dry-run list. Services on the keep-list are reported but never selectable.
    public static func plan(uid: Int, user: String, services: [LaunchService], disabled: [String: Bool]) -> DietPlan {
        var cands: [DietCandidate] = []
        var protected: [String] = []
        for s in services {
            guard let cat = DietCatalog.category(for: s.label) else { continue }
            if KeepList.isProtected(s.label) { protected.append(s.label); continue }
            let already = disabled[s.label] == true
            cands.append(DietCandidate(label: s.label, category: cat.title, running: s.running, alreadyDisabled: already,
                                       footprint: s.footprint, selected: !already))
        }
        // Also include disabled-list entries that match but are not currently loaded (so undo is complete).
        for (label, isDisabled) in disabled where !cands.contains(where: { $0.label == label }) && !services.contains(where: { $0.label == label }) {
            guard let cat = DietCatalog.category(for: label), !KeepList.isProtected(label) else { continue }
            cands.append(DietCandidate(label: label, category: cat.title, running: false, alreadyDisabled: isDisabled, footprint: nil, selected: !isDisabled))
        }
        cands.sort { ($0.category, $0.label) < ($1.category, $1.label) }
        return DietPlan(uid: uid, user: user, candidates: cands, protectedMatches: protected.sorted())
    }

    public static func toggles(for plan: DietPlan) -> [ServiceToggle] {
        plan.candidates.filter { $0.selected && !$0.alreadyDisabled && KeepList.canDisable($0.label) }.map {
            ServiceToggle(domain: "gui/\(plan.uid)", label: $0.label, uid: plan.uid, user: plan.user, beforeDisabled: false, afterDisabled: true)
        }
    }
}

public struct DietRecord: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var date: Date
    public var uid: Int
    public var user: String
    public var toggles: [ServiceToggle]
    public var memoryBefore: Int64
    public var memoryAfter: Int64?
    public var undone: Bool
    public init(id: UUID = UUID(), date: Date = Date(), uid: Int, user: String, toggles: [ServiceToggle], memoryBefore: Int64, memoryAfter: Int64? = nil, undone: Bool = false) {
        self.id = id; self.date = date; self.uid = uid; self.user = user; self.toggles = toggles
        self.memoryBefore = memoryBefore; self.memoryAfter = memoryAfter; self.undone = undone
    }
}

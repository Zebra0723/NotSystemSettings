import Foundation

/// Guards every file operation. The app only ever moves things to the Trash (never deletes) and
/// never touches SIP-protected or system locations.
public enum PathSafety {
    public static let forbiddenPrefixes = ["/System", "/usr", "/bin", "/sbin", "/private/var/db", "/Library/Apple",
                                           "/Applications/Utilities", "/private/etc", "/etc", "/var", "/cores", "/dev", "/Volumes/Recovery"]

    public static func isSafeToMove(_ path: String, home: String = NSHomeDirectory()) -> Bool {
        let p = (path as NSString).standardizingPath
        let h = (home as NSString).standardizingPath
        if p == "/" || p == h { return false }
        if p.hasPrefix("/usr/local/") { return false }
        if forbiddenPrefixes.contains(where: { p == $0 || p.hasPrefix($0 + "/") }) { return false }
        // Only inside the user's home folder, and never the top-level Library or the home folders themselves.
        guard p.hasPrefix(h + "/") else { return false }
        let rel = String(p.dropFirst(h.count + 1))
        let protectedRel = ["Library", "Library/Caches", "Desktop", "Documents", "Downloads", "Pictures", "Movies", "Music", ".Trash",
                            "Library/Keychains", "Library/Mail", "Library/Messages", "Library/Application Support", "Library/Preferences"]
        if protectedRel.contains(rel) { return false }
        if rel.hasPrefix("Library/Keychains/") || rel.hasPrefix("Library/Messages/") || rel.hasPrefix("Library/Mail/") { return false }
        return true
    }

    public static func assertSafeToMove(_ path: String, home: String = NSHomeDirectory()) throws {
        guard isSafeToMove(path, home: home) || path.contains("/.Trash/") else {
            throw CommandError.refused("Refusing to touch \(path): outside your home folder or a protected location.")
        }
    }
}

public enum FileKind: String, CaseIterable, Codable, Sendable {
    case images = "Images", videos = "Videos", audio = "Audio", archives = "Archives", diskImages = "Disk Images & Installers",
         documents = "Documents", code = "Code & Data", apps = "Apps", folders = "Folders", other = "Other"

    public var symbol: String {
        switch self {
        case .images: return "photo"
        case .videos: return "film"
        case .audio: return "waveform"
        case .archives: return "archivebox"
        case .diskImages: return "externaldrive"
        case .documents: return "doc.text"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .apps: return "app.dashed"
        case .folders: return "folder"
        case .other: return "questionmark.folder"
        }
    }

    public static func classify(_ name: String, isDirectory: Bool) -> FileKind {
        let ext = (name as NSString).pathExtension.lowercased()
        if ext == "app" { return .apps }
        if isDirectory { return .folders }
        switch ext {
        case "png", "jpg", "jpeg", "heic", "gif", "webp", "tiff", "tif", "bmp", "svg", "raw", "dng", "psd": return .images
        case "mov", "mp4", "m4v", "avi", "mkv", "webm": return .videos
        case "mp3", "m4a", "wav", "aiff", "flac", "aac", "ogg": return .audio
        case "zip", "gz", "tgz", "bz2", "xz", "7z", "rar", "tar": return .archives
        case "dmg", "pkg", "iso", "mpkg": return .diskImages
        case "pdf", "doc", "docx", "pages", "key", "numbers", "xls", "xlsx", "ppt", "pptx", "txt", "rtf", "md", "csv", "epub": return .documents
        case "json", "xml", "yml", "yaml", "swift", "js", "ts", "py", "sh", "html", "css", "sql", "ipynb", "log": return .code
        default: return .other
        }
    }
}

public struct ScannedItem: Hashable, Identifiable, Sendable {
    public init(path: String, name: String, kind: FileKind, size: Int64, date: Date) { self.path = path; self.name = name; self.kind = kind; self.size = size; self.date = date }
    public var path: String
    public var name: String
    public var kind: FileKind
    public var size: Int64
    public var date: Date
    public var id: String { path }
}

public enum FileScanner {
    /// Allocated size of a file or folder (recursive).
    public static func size(of url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey]
        guard let v = try? url.resourceValues(forKeys: keys) else { return 0 }
        if v.isDirectory != true {
            return Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? v.fileSize ?? 0)
        }
        var total: Int64 = 0
        if let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys), options: [], errorHandler: { _, _ in true }) {
            for case let f as URL in e {
                let fv = try? f.resourceValues(forKeys: keys)
                if fv?.isDirectory != true { total += Int64(fv?.totalFileAllocatedSize ?? fv?.fileAllocatedSize ?? fv?.fileSize ?? 0) }
            }
        }
        return total
    }

    /// Top-level items of a folder older than `days` (by date added where available, else modified).
    public static func scan(folder: URL, olderThanDays days: Int, now: Date = Date()) -> [ScannedItem] {
        var keys: [URLResourceKey] = [.isDirectoryKey, .contentModificationDateKey, .creationDateKey]
        #if os(macOS)
        keys.append(.addedToDirectoryDateKey)
        #endif
        guard let items = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return [] }
        let cutoff = now.addingTimeInterval(-Double(days) * 86400)
        return items.compactMap { url in
            let v = try? url.resourceValues(forKeys: Set(keys))
            #if os(macOS)
            let date = v?.addedToDirectoryDate ?? v?.contentModificationDate ?? v?.creationDate ?? now
            #else
            let date = v?.contentModificationDate ?? v?.creationDate ?? now
            #endif
            guard date < cutoff else { return nil }
            let name = url.lastPathComponent
            return ScannedItem(path: url.path, name: name, kind: FileKind.classify(name, isDirectory: v?.isDirectory == true), size: size(of: url), date: date)
        }.sorted { $0.size > $1.size }
    }

    public static func cacheFolders(home: URL = URL(fileURLWithPath: NSHomeDirectory())) -> [ScannedItem] {
        let caches = home.appendingPathComponent("Library/Caches")
        guard let items = try? FileManager.default.contentsOfDirectory(at: caches, includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey], options: []) else { return [] }
        return items.map { url in
            let v = try? url.resourceValues(forKeys: [.contentModificationDateKey])
            return ScannedItem(path: url.path, name: url.lastPathComponent, kind: .folders, size: size(of: url), date: v?.contentModificationDate ?? Date())
        }.sorted { $0.size > $1.size }
    }
}

/// Screenshot tidy: decides where a new screenshot should go.
public enum ScreenshotTidy {
    public static func isScreenshot(_ name: String, prefix: String) -> Bool {
        let lower = name.lowercased()
        let exts = ["png", "jpg", "jpeg", "heic", "pdf", "tiff", "mov"]
        guard exts.contains((name as NSString).pathExtension.lowercased()) else { return false }
        if name.hasPrefix(".") { return false }
        return lower.hasPrefix(prefix.lowercased()) || lower.hasPrefix("screenshot") || lower.hasPrefix("screen recording") || lower.hasPrefix("cleanshot")
    }

    public static func destination(for file: String, root: String, date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return (root as NSString).appendingPathComponent(f.string(from: date) + "/" + (file as NSString).lastPathComponent)
    }
}

public struct BTMItem: Hashable, Identifiable, Sendable {
    public init(name: String, developer: String, type: String, disposition: String, identifier: String, url: String) { self.name = name; self.developer = developer; self.type = type; self.disposition = disposition; self.identifier = identifier; self.url = url }
    public var name: String
    public var developer: String
    public var type: String
    public var disposition: String
    public var identifier: String
    public var url: String
    public var id: String { identifier + url + name }
    public var enabled: Bool { disposition.contains("enabled") }
}

public enum BTMParser {
    /// Parses `sfltool dumpbtm` (admin) output into items.
    public static func parse(_ text: String) -> [BTMItem] {
        var items: [BTMItem] = []
        var cur: [String: String]? = nil
        func flush() {
            if let c = cur, let name = c["Name"], !name.isEmpty {
                items.append(BTMItem(name: name, developer: c["Developer Name"] ?? "", type: c["Type"] ?? "",
                                     disposition: c["Disposition"] ?? "", identifier: c["Identifier"] ?? "", url: c["URL"] ?? ""))
            }
        }
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#"), line.hasSuffix(":") { flush(); cur = [:]; continue }
            guard cur != nil, let colon = line.firstIndex(of: ":") else { continue }
            let k = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
            let v = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if cur?[k] == nil { cur?[k] = v }
        }
        flush()
        // Deduplicate identical entries listed under several users.
        var seen = Set<String>()
        return items.filter { seen.insert($0.id).inserted }
    }
}

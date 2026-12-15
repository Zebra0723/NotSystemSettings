import Foundation

public struct ActivityEntry: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable { case command, change, undo, mode, dryRun, cancelled, error, info }
    public var id: UUID
    public var date: Date
    public var kind: Kind
    public var title: String
    public var detail: String
    public var success: Bool

    public init(id: UUID = UUID(), date: Date = Date(), kind: Kind, title: String, detail: String = "", success: Bool = true) {
        self.id = id; self.date = date; self.kind = kind; self.title = title; self.detail = detail; self.success = success
    }
}

/// Append-only JSON-lines activity log.
public final class ActivityLogStore {
    public private(set) var entries: [ActivityEntry] = []
    private let url: URL?
    private let maxEntries = 5000

    public init(url: URL?) {
        self.url = url
        if let url, let text = try? String(contentsOf: url, encoding: .utf8) {
            let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
            entries = text.split(separator: "\n").compactMap { try? dec.decode(ActivityEntry.self, from: Data($0.utf8)) }
            if entries.count > maxEntries { entries = Array(entries.suffix(maxEntries)) }
        }
    }

    public func append(_ e: ActivityEntry) {
        entries.append(e)
        guard let url else { return }
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        guard let data = try? enc.encode(e) else { return }
        let line = data + Data("\n".utf8)
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(line); try? h.close()
        } else {
            try? line.write(to: url)
        }
    }

    public func clear() {
        entries = []
        if let url { try? Data().write(to: url) }
    }
}

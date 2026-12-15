import Foundation

public struct HistoryEntry: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var date: Date
    public var title: String
    /// Where it came from: "Dock", "Mode: Deep Work", "Diet: cometai", "Undo"…
    public var source: String
    public var action: ChangeAction
    /// Exact commands that were run (for display / search).
    public var commands: [String]
    public var undone: Bool
    public var undoOf: UUID?

    public init(id: UUID = UUID(), date: Date = Date(), title: String, source: String, action: ChangeAction,
                commands: [String] = [], undone: Bool = false, undoOf: UUID? = nil) {
        self.id = id; self.date = date; self.title = title; self.source = source
        self.action = action; self.commands = commands; self.undone = undone; self.undoOf = undoOf
    }

    public var beforeText: String {
        switch action {
        case .defaults(let c): return c.map { "\($0.key): \($0.before?.description ?? "(not set)")" }.joined(separator: "\n")
        default: return action.inverse.summary
        }
    }
    public var afterText: String {
        switch action {
        case .defaults(let c): return c.map { "\($0.key): \($0.after?.description ?? "(not set)")" }.joined(separator: "\n")
        default: return action.summary
        }
    }

    public func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if q.isEmpty { return true }
        let hay = ([title, source, action.summary] + commands).joined(separator: " ").lowercased()
        return q.split(separator: " ").allSatisfy { hay.contains($0) }
    }
}

public final class HistoryStore {
    public private(set) var entries: [HistoryEntry] = []
    private let url: URL?

    public init(url: URL?) {
        self.url = url
        if let url, let data = try? Data(contentsOf: url) {
            let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
            entries = (try? d.decode([HistoryEntry].self, from: data)) ?? []
        }
    }

    @discardableResult
    public func record(_ e: HistoryEntry) -> HistoryEntry {
        entries.insert(e, at: 0)
        save()
        return e
    }

    public func markUndone(_ id: UUID) {
        if let i = entries.firstIndex(where: { $0.id == id }) { entries[i].undone = true; save() }
    }

    public func search(_ q: String) -> [HistoryEntry] { entries.filter { $0.matches(q) } }

    public func save() {
        guard let url else { return }
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? e.encode(entries).write(to: url, options: .atomic)
    }
}

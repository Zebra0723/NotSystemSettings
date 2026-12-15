import Foundation

public struct PaletteItem: Hashable, Identifiable, Sendable {
    public enum Kind: String, Sendable { case section, setting, mode, action }
    public var id: String
    public var kind: Kind
    public var title: String
    public var subtitle: String
    public var symbol: String
    public var keywords: String
    public init(id: String, kind: Kind, title: String, subtitle: String, symbol: String, keywords: String = "") {
        self.id = id; self.kind = kind; self.title = title; self.subtitle = subtitle; self.symbol = symbol; self.keywords = keywords
    }
}

/// Fuzzy ranking for the ⌘K palette.
public enum PaletteSearch {
    public static func score(_ item: PaletteItem, query: String) -> Int? {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return 1 }
        let title = item.title.lowercased()
        let hay = (item.title + " " + item.subtitle + " " + item.keywords).lowercased()
        if title == q { return 1000 }
        if title.hasPrefix(q) { return 800 - title.count }
        if title.split(separator: " ").contains(where: { $0.hasPrefix(q) }) { return 600 - title.count }
        let words = q.split(separator: " ")
        if words.allSatisfy({ hay.contains($0) }) { return 400 - title.count }
        // Subsequence match on the title ("dkas" → "Dock auto-hide …").
        var it = title.makeIterator()
        var matched = 0
        outer: for ch in q where ch != " " {
            while let c = it.next() { if c == ch { matched += 1; continue outer } }
            return nil
        }
        return matched > 0 ? 100 - title.count : nil
    }

    public static func search(_ items: [PaletteItem], query: String, limit: Int = 50) -> [PaletteItem] {
        items.compactMap { i in score(i, query: query).map { (i, $0) } }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.title < $1.0.title }
            .prefix(limit).map(\.0)
    }
}

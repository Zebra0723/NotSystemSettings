import SwiftUI
import NSSCore

/// ⌘K: search every setting, mode, action and section.
struct CommandPalette: View {
    @EnvironmentObject var app: AppModel
    @State private var query = ""
    @State private var index = 0
    @FocusState private var focused: Bool

    var results: [PaletteItem] { PaletteSearch.search(app.paletteItems, query: query, limit: 40) }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(0.12)
                .ignoresSafeArea()
                .onTapGesture { app.showPalette = false }
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search settings, modes, actions…", text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 18))
                        .focused($focused)
                        .onSubmit { run() }
                        .onChange(of: query) { _, _ in index = 0 }
                    Text("esc").font(.caption).foregroundStyle(.tertiary)
                }
                .padding(14)
                Divider()
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(results.enumerated()), id: \.element.id) { i, item in
                                PaletteRow(item: item, selected: i == index)
                                    .id(i)
                                    .onTapGesture { index = i; run() }
                            }
                            if results.isEmpty {
                                Text("No results").foregroundStyle(.secondary).padding(20)
                            }
                        }
                        .padding(6)
                    }
                    .frame(maxHeight: 360)
                    .onChange(of: index) { _, i in proxy.scrollTo(i) }
                }
            }
            .frame(width: 560)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.separator))
            .shadow(color: .black.opacity(0.25), radius: 24, y: 10)
            .padding(.top, 60)
        }
        .onAppear { focused = true }
        .onKeyPress(.downArrow) { index = min(index + 1, max(results.count - 1, 0)); return .handled }
        .onKeyPress(.upArrow) { index = max(index - 1, 0); return .handled }
        .onKeyPress(.escape) { app.showPalette = false; return .handled }
    }

    func run() {
        guard results.indices.contains(index) else { return }
        app.runPalette(results[index])
    }
}

struct PaletteRow: View {
    let item: PaletteItem
    let selected: Bool
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: item.symbol.isEmpty ? "circle" : item.symbol)
                .frame(width: 22)
                .foregroundStyle(selected ? .white : .secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).foregroundStyle(selected ? .white : .primary)
                Text(item.subtitle).font(.caption).foregroundStyle(selected ? .white.opacity(0.8) : .secondary)
            }
            Spacer()
            Text(item.kind.rawValue.capitalized).font(.caption2).foregroundStyle(selected ? .white.opacity(0.8) : .secondary)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(selected ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle())
    }
}

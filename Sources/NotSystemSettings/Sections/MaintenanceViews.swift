import SwiftUI
import AppKit
import NSSCore

func totalSize(_ items: [ScannedItem]) -> Int64 {
    var t: Int64 = 0
    for i in items { t += i.size }
    return t
}

struct DownloadsView: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var model = MaintenanceModel.shared
    @State private var confirm = false

    var groups: [(FileKind, [ScannedItem])] {
        FileKind.allCases.compactMap { k in
            let items = model.downloads.filter { $0.kind == k }
            return items.isEmpty ? nil : (k, items)
        }.sorted { a, b in totalSize(a.1) > totalSize(b.1) }
    }
    var selectedSize: Int64 { totalSize(model.downloads.filter { model.selected.contains($0.path) }) }

    var body: some View {
        Form {
            HeaderCard(pane: .downloads)
            Section {
                Stepper("Older than \(app.config.downloadsAgeDays) days", value: $app.config.downloadsAgeDays, in: 1...3650, step: app.config.downloadsAgeDays >= 30 ? 30 : 7)
                HStack {
                    Text("\(model.downloads.count) items · \(MemoryParser.format(totalSize(model.downloads)))").foregroundStyle(.secondary)
                    Spacer()
                    if model.scanning { ProgressView().controlSize(.small) }
                    Button("Scan") { Task { await model.scanDownloads() } }
                }
            }
            ForEach(groups, id: \.0) { kind, items in
                Section {
                    ForEach(items) { item in FileRow(item: item, selected: $model.selected) }
                } header: {
                    HStack {
                        Label(kind.rawValue, systemImage: kind.symbol)
                        Spacer()
                        Text(MemoryParser.format(totalSize(items)))
                        Button("Select All") { items.forEach { model.selected.insert($0.path) } }.buttonStyle(.link)
                    }
                }
            }
            if !model.selected.isEmpty {
                Section {
                    HStack {
                        Text("\(model.selected.count) selected · \(MemoryParser.format(selectedSize))")
                        Spacer()
                        Button("Deselect") { model.selected = [] }
                        Button("Move to Trash…") { confirm = true }
                    }
                } footer: {
                    Text("Items go to the Trash, never deleted. Undo puts them back.").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .task { if model.downloads.isEmpty { await model.scanDownloads() } }
        .onChange(of: app.config.downloadsAgeDays) { _, _ in Task { await model.scanDownloads() } }
        .confirmationDialog("Move \(model.selected.count) item(s) to the Trash?", isPresented: $confirm) {
            Button("Move to Trash") { Task { await model.trash(Array(model.selected), source: "Downloads Cleanup"); await model.scanDownloads() } }
        }
    }
}

struct FileRow: View {
    let item: ScannedItem
    @Binding var selected: Set<String>
    var body: some View {
        HStack {
            Toggle("", isOn: Binding(get: { selected.contains(item.path) }, set: { if $0 { selected.insert(item.path) } else { selected.remove(item.path) } }))
                .toggleStyle(.checkbox).labelsHidden()
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.path)).resizable().frame(width: 18, height: 18)
            Text(item.name).lineLimit(1).truncationMode(.middle)
            Spacer()
            Text(item.date.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(.secondary)
            Text(MemoryParser.format(item.size)).font(.caption.monospacedDigit()).frame(width: 74, alignment: .trailing)
            Button { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)]) } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.borderless).help("Show in Finder")
        }
    }
}

struct CachesView: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var model = MaintenanceModel.shared
    @State private var confirm = false

    var body: some View {
        Form {
            HeaderCard(pane: .caches)
            Section {
                ForEach(model.caches) { item in FileRow(item: item, selected: $model.selected) }
            } header: {
                HStack {
                    Text("~/Library/Caches · \(MemoryParser.format(totalSize(model.caches)))")
                    Spacer()
                    if model.scanning { ProgressView().controlSize(.small) }
                    Button { Task { await model.scanCaches() } } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(.borderless)
                }
            } footer: {
                Text("Quit an app before clearing its cache; apps rebuild caches as needed. Cleared folders go to the Trash.").font(.caption).foregroundStyle(.secondary)
            }
            if !model.selected.isEmpty {
                Section {
                    HStack {
                        Text("\(model.selected.count) selected")
                        Spacer()
                        Button("Clear Selected…") { confirm = true }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .task { await model.scanCaches() }
        .confirmationDialog("Move \(model.selected.count) cache folder(s) to the Trash?", isPresented: $confirm) {
            Button("Move to Trash") { Task { await model.trash(Array(model.selected), source: "Caches"); await model.scanCaches() } }
        }
    }
}

struct LoginItemsView: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var model = MaintenanceModel.shared

    var body: some View {
        Form {
            HeaderCard(pane: .loginItems)
            Section {
                LabeledContent("Change login items") {
                    Button("Open Login Items & Extensions") { NSWorkspace.shared.open(MaintenanceModel.loginItemsPane) }
                }
                Text("macOS has no public API to toggle other apps' login or background items, so changes are made in System Settings.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Open at Login") {
                if model.loginItemNames.isEmpty { Text("None found").foregroundStyle(.secondary) }
                ForEach(model.loginItemNames, id: \.self) { Text($0) }
            }
            Section {
                if model.btm.isEmpty {
                    Button("Read Full List (administrator)") { Task { await model.loadBTM() } }
                }
                ForEach(model.btm) { item in
                    HStack {
                        StatusDot(color: item.enabled ? Theme.ok : Theme.idle, size: 7)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.name)
                            Text([item.developer, item.type, item.identifier].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Text(item.enabled ? "Allowed" : "Off").font(.caption).foregroundStyle(.secondary)
                    }
                }
            } header: { Text("Allow in the Background (sfltool dumpbtm)") }
            Section("Launch agent & daemon files") {
                ForEach(model.agentPlists, id: \.path) { p in
                    HStack {
                        Text(p.label).font(.callout.monospaced()).lineLimit(1)
                        Spacer()
                        Button { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: p.path)]) } label: { Image(systemName: "magnifyingglass") }.buttonStyle(.borderless)
                    }
                }
                Button("Manage in Background Services") { app.go(.services) }
            }
        }
        .formStyle(.grouped)
        .task { await model.loadLoginItems() }
    }
}

struct ScreenshotTidyView: View {
    @EnvironmentObject var app: AppModel
    var body: some View {
        Form {
            HeaderCard(pane: .screenshotTidy)
            Section {
                Toggle("Tidy new screenshots", isOn: $app.config.screenshotTidy.enabled).toggleStyle(.switch)
                LabeledContent("Watching", value: ((app.values["shot.location"]?.stringValue ?? "~/Desktop") as NSString).abbreviatingWithTildeInPath)
                LabeledContent("Move into") {
                    HStack {
                        Text(app.config.screenshotTidy.destinationRoot.isEmpty ? "<screenshot folder>/Screenshots" : (app.config.screenshotTidy.destinationRoot as NSString).abbreviatingWithTildeInPath)
                            .foregroundStyle(.secondary).lineLimit(1)
                        Button("Choose…") {
                            let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
                            if p.runModal() == .OK, let u = p.url { app.config.screenshotTidy.destinationRoot = u.path }
                        }
                    }
                }
            } footer: {
                Text("Runs inside the menu bar app while NotSystemSettings is running. New files named like your screenshot prefix are moved into dated folders (YYYY-MM-DD) about 6 seconds after they appear. Each move is in Undo History.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - History & activity

struct HistoryView: View {
    @EnvironmentObject var app: AppModel
    @State private var query = ""
    var body: some View {
        Form {
            HeaderCard(pane: .history)
            Section {
                TextField("Search history (commands, settings, sources…)", text: $query)
            }
            Section {
                let items = app.history.filter { $0.matches(query) }
                if items.isEmpty { Text("Nothing yet").foregroundStyle(.secondary) }
                ForEach(items) { e in
                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 6) {
                            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 4) {
                                GridRow { Text("Before").foregroundStyle(.secondary); Text(e.beforeText).textSelection(.enabled) }
                                GridRow { Text("After").foregroundStyle(.secondary); Text(e.afterText).textSelection(.enabled) }
                                GridRow { Text("When").foregroundStyle(.secondary); Text(e.date.formatted(date: .abbreviated, time: .standard)) }
                            }
                            .font(.caption)
                            ForEach(e.commands, id: \.self) { Text($0).font(Theme.mono).textSelection(.enabled).foregroundStyle(.secondary) }
                        }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(e.title).strikethrough(e.undone).lineLimit(1)
                                Text("\(e.source) · \(e.date.formatted(.relative(presentation: .named)))").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if e.undone { Text("Undone").font(.caption).foregroundStyle(.secondary) }
                            else { Button("Undo") { Task { await app.undo(e) } } }
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct ActivityView: View {
    @EnvironmentObject var app: AppModel
    @State private var query = ""
    @State private var errorsOnly = false
    var body: some View {
        Form {
            HeaderCard(pane: .activity)
            Section {
                HStack {
                    TextField("Filter", text: $query)
                    Toggle("Failures only", isOn: $errorsOnly).toggleStyle(.checkbox)
                }
            }
            Section {
                let items = app.activity.reversed().filter { e in
                    (!errorsOnly || !e.success) && (query.isEmpty || (e.title + e.detail).localizedCaseInsensitiveContains(query))
                }.prefix(500)
                ForEach(Array(items)) { e in
                    HStack(alignment: .top) {
                        Image(systemName: e.success ? (e.kind == .dryRun ? "testtube.2" : "checkmark.circle") : "xmark.octagon")
                            .foregroundStyle(e.success ? (e.kind == .dryRun ? Color.orange : Color.green) : Color.red)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e.title)
                            if !e.detail.isEmpty { Text(e.detail).font(Theme.mono).foregroundStyle(.secondary).lineLimit(6).textSelection(.enabled) }
                        }
                        Spacer()
                        Text(e.date.formatted(date: .omitted, time: .standard)).font(.caption).foregroundStyle(.secondary)
                    }
                }
            } footer: {
                HStack { Spacer(); Button("Clear Log") { app.activityStore.clear(); app.activity = [] } }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - General (app preferences)

struct PreferencesView: View {
    @EnvironmentObject var app: AppModel
    @State private var loginError: String?
    @State private var loginOn = LoginItem.isEnabled

    var body: some View {
        Form {
            HeaderCard(pane: .preferences)
            Section {
                Toggle("Open at login", isOn: Binding(get: { loginOn }, set: { v in
                    do { try LoginItem.set(v); loginOn = LoginItem.isEnabled; app.config.launchAtLogin = v; loginError = nil }
                    catch { loginError = error.localizedDescription }
                }))
                if let loginError { Text(loginError).font(.caption).foregroundStyle(.red) }
                Text("Status: \(LoginItem.statusText)").font(.caption).foregroundStyle(.secondary)
            }
            Section("Safety") {
                Toggle("Dry-run (show commands, run nothing)", isOn: $app.config.dryRun)
                Toggle("Power-user preview (show commands before running)", isOn: $app.config.powerUserPreview)
                Toggle("Relaunch Dock / Finder automatically when needed", isOn: $app.config.autoRelaunch)
            }
            Section {
                LabeledContent("macOS", value: app.osBuild)
                let results = app.config.verification.results
                LabeledContent("Verified settings", value: "\(results.values.filter(\.verified).count) of \(SettingsCatalog.all.count)")
                Toggle("Show unverified settings too", isOn: $app.config.showUnverified)
                HStack {
                    if app.verifying { ProgressView(value: app.verifyProgress).frame(width: 160) }
                    Spacer()
                    Button("Re-verify Now") { Task { await app.verifyAll() } }.disabled(app.verifying)
                }
                let failing = results.values.filter { !$0.verified }.sorted { $0.settingID < $1.settingID }
                ForEach(failing, id: \.settingID) { r in
                    Text("\(SettingsCatalog.byID[r.settingID]?.title ?? r.settingID): \(r.note)").font(.caption).foregroundStyle(.secondary)
                }
                if !app.config.hiddenSettings.isEmpty {
                    LabeledContent("Hidden by you", value: "\(app.config.hiddenSettings.count)")
                    Button("Unhide All") { app.config.hiddenSettings = [] }
                }
            } header: { Text("Verification") } footer: {
                Text("A setting is shown only after it reads and writes correctly on this macOS build (the round-trip leaves your value unchanged). If a verified setting has no visible effect, right-click it → Hide.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Tailscale") {
                LabeledContent("Detected CLI", value: app.tailscalePath ?? "Not found")
                TextField("Custom CLI path (optional)", text: $app.config.tailscale.cliPath)
                TextField("UK exit node (for India Mode)", text: $app.config.tailscale.ukExitNode)
            }
            Section("Focus shortcuts") {
                TextField("Focus on shortcut", text: $app.config.focus.on)
                TextField("Focus off shortcut", text: $app.config.focus.off)
            }
            Section("Command palette") {
                LabeledContent("Global hotkey") { HotkeyRecorder(hotkey: $app.config.paletteHotkey) }
                Text("⌘K opens the palette inside the app.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Configuration") {
                LabeledContent("Stored in") {
                    Button(app.store.directory.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")) {
                        NSWorkspace.shared.activateFileViewerSelecting([app.store.configURL])
                    }.buttonStyle(.link)
                }
                HStack {
                    Button("Export…") { app.exportConfig() }
                    Button("Import…") { app.importConfig() }
                    Spacer()
                    Button("Setup Assistant…") { app.showSetup = true }
                }
            }
        }
        .formStyle(.grouped)
    }
}

import SwiftUI
import NSSCore

struct RootView: View {
    @EnvironmentObject var app: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        NavigationSplitView {
            Sidebar()
                .navigationSplitViewColumnWidth(min: Theme.sidebarMinWidth, ideal: Theme.sidebarWidth, max: 300)
        } detail: {
            DetailRouter(pane: app.selection ?? .settings(.dock))
                .id(app.selection?.key ?? "none")
                .frame(minWidth: Theme.detailMinWidth)
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                ControlGroup {
                    Button { app.goBack() } label: { Image(systemName: "chevron.left") }
                        .disabled(app.back.isEmpty)
                        .help("Back")
                    Button { app.goForward() } label: { Image(systemName: "chevron.right") }
                        .disabled(app.forward.isEmpty)
                        .help("Forward")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                if app.config.dryRun {
                    Label("Dry run", systemImage: "testtube.2")
                        .labelStyle(.titleAndIcon)
                        .foregroundStyle(.orange)
                        .help("Dry-run is on: commands are shown and logged, nothing is run.")
                }
            }
        }
        .navigationTitle(app.selection?.title ?? "")
        .overlay(alignment: .bottom) { ToastView() }
        .overlay { if app.showPalette { CommandPalette().transition(.opacity) } }
        .sheet(item: $app.preview) { req in CommandPreviewSheet(request: req) }
        .sheet(isPresented: $app.showSetup) { SetupAssistant().environmentObject(app) }
        .alert("Relaunch to apply?", isPresented: Binding(get: { app.relaunch != nil }, set: { if !$0 { app.relaunch = nil } }), presenting: app.relaunch) { req in
            Button("Relaunch \(req.targets.map(\.rawValue).joined(separator: " & "))") { Task { await app.doRelaunch(req.targets) } }
            Button("Later", role: .cancel) {}
        } message: { req in
            Text("This change needs \(req.targets.map(\.rawValue).joined(separator: ", ")) to restart. Open windows stay open.")
        }
        .alert("Something needs attention", isPresented: Binding(get: { app.errorAlert != nil }, set: { if !$0 { app.errorAlert = nil } })) {
            Button("Copy Details") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(app.errorAlert ?? "", forType: .string)
            }
            Button("OK", role: .cancel) {}
        } message: { Text(app.errorAlert ?? "") }
        .onAppear { OpenWindowBridge.open = { openWindow(id: "main") } }
        .animation(.easeOut(duration: 0.12), value: app.showPalette)
    }
}

// MARK: - Sidebar

struct Sidebar: View {
    @EnvironmentObject var app: AppModel

    var filteredGroups: [[Pane]] {
        let q = app.sidebarSearch.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return Pane.groups }
        return Pane.groups.map { group in
            group.filter { pane in
                if pane.title.lowercased().contains(q) || pane.blurb.lowercased().contains(q) { return true }
                if case .settings(let c) = pane {
                    return SettingsCatalog.settings(in: c).contains { app.isVisible($0) && $0.searchText.lowercased().contains(q) }
                }
                return false
            }
        }.filter { !$0.isEmpty }
    }

    var body: some View {
        List(selection: Binding(get: { app.selection }, set: { new in
            if let new { app.go(new) }
        })) {
            if app.sidebarSearch.isEmpty {
                Section {
                    AccountRow()
                    ForEach(app.config.modes.filter { app.isActive($0) }) { m in
                        HStack(spacing: 8) {
                            Image(systemName: m.symbol).foregroundStyle(.tint).frame(width: Theme.sidebarIconSize)
                            Text(m.name).font(.callout)
                            Spacer()
                            Text("On").font(.caption).foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { app.go(.modes) }
                    }
                }
            }
            ForEach(Array(filteredGroups.enumerated()), id: \.offset) { _, group in
                Section {
                    ForEach(group) { pane in
                        Label {
                            Text(pane.title)
                        } icon: {
                            SidebarIcon(pane: pane)
                        }
                        .tag(pane as Pane?)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .searchable(text: $app.sidebarSearch, placement: .sidebar, prompt: "Search")
    }
}

struct AccountRow: View {
    @EnvironmentObject var app: AppModel
    var initials: String {
        NSFullUserName().split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined()
    }
    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(LinearGradient(colors: [.gray.opacity(0.7), .gray], startPoint: .top, endPoint: .bottom))
                Text(initials).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
            }
            .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(NSFullUserName()).font(.system(size: 13, weight: .semibold))
                Text(app.config.missingValues.isEmpty ? "NotSystemSettings" : "Finish setup (\(app.config.missingValues.count))")
                    .font(.caption).foregroundStyle(app.config.missingValues.isEmpty ? Color.secondary : Color.orange)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture { app.showSetup = true }
    }
}

// MARK: - Router

struct DetailRouter: View {
    let pane: Pane
    var body: some View {
        switch pane {
        case .settings(let c): MacSettingsView(category: c)
        case .modes: ModesView()
        case .users: UsersView()
        case .services: ServicesView()
        case .comet: CometView()
        case .server: ServerView()
        case .tailscale: TailscaleView()
        case .downloads: DownloadsView()
        case .caches: CachesView()
        case .loginItems: LoginItemsView()
        case .screenshotTidy: ScreenshotTidyView()
        case .history: HistoryView()
        case .activity: ActivityView()
        case .preferences: PreferencesView()
        }
    }
}

// MARK: - Feedback

struct ToastView: View {
    @EnvironmentObject var app: AppModel
    var body: some View {
        if let t = app.toast {
            Text(t)
                .font(.callout)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(.regularMaterial, in: Capsule())
                .shadow(radius: 6, y: 2)
                .padding(.bottom, 18)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .onTapGesture { app.toast = nil }
        }
    }
}

/// Power-user preview: shows exactly what will run, with Run / Cancel.
struct CommandPreviewSheet: View {
    let request: PreviewRequest
    @EnvironmentObject var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var answered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Run \(request.commands.count) command\(request.commands.count == 1 ? "" : "s")?", systemImage: "terminal")
                .font(.headline)
            if request.commands.contains(where: \.requiresAdmin) {
                Label("Includes administrator commands — you'll get one password prompt.", systemImage: "lock.shield")
                    .font(.callout).foregroundStyle(.secondary)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(request.commands.enumerated()), id: \.offset) { _, c in
                        VStack(alignment: .leading, spacing: 2) {
                            if let l = c.label { Text(l).font(.caption).foregroundStyle(.secondary) }
                            Text((c.requiresAdmin ? "sudo " : "") + c.shellString)
                                .font(Theme.mono)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(8)
                                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                }
            }
            .frame(minHeight: 120, maxHeight: 360)
            HStack {
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(request.commands.map(\.shellString).joined(separator: "\n"), forType: .string)
                }
                Spacer()
                Button("Cancel", role: .cancel) { finish(false) }.keyboardShortcut(.cancelAction)
                Button("Run") { finish(true) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 560)
        .onDisappear { if !answered { request.resume(false) } }
    }

    func finish(_ ok: Bool) {
        answered = true
        request.resume(ok)
        app.preview = nil
        dismiss()
    }
}

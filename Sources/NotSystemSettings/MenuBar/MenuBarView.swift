import SwiftUI
import AppKit
import NSSCore

struct MenuBarLabel: View {
    @EnvironmentObject var app: AppModel
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: app.activeModeIDs.isEmpty ? Theme.menuBarSymbol : "gearshape.2.fill")
            if !app.clockText.isEmpty { Text(app.clockText).monospacedDigit() }
        }
    }
}

struct MenuBarView: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var users = UsersModel.shared
    @ObservedObject var comet = CometModel.shared
    @ObservedObject var server = ServerModel.shared
    @ObservedObject var ts = TailscaleModel.shared
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("NotSystemSettings").font(.headline)
                Spacer()
                if app.config.dryRun { Text("DRY RUN").font(.caption2.bold()).foregroundStyle(.orange) }
                Button { open(nil); app.showPalette = true } label: { Image(systemName: "command") }
                    .buttonStyle(.borderless).help("Command palette (⌘K)")
            }

            // Modes
            VStack(alignment: .leading, spacing: 4) {
                sectionTitle("Modes")
                ForEach(app.config.modes) { m in
                    HStack {
                        Image(systemName: m.symbol).frame(width: 18).foregroundStyle(app.isActive(m) ? Color.accentColor : .secondary)
                        Text(m.name)
                        Spacer()
                        if let hk = m.hotkey { Text(hk.display).font(.caption).foregroundStyle(.tertiary) }
                        if app.busyModes.contains(m.id) { ProgressView().controlSize(.mini) }
                        Toggle("", isOn: Binding(get: { app.isActive(m) }, set: { _ in Task { await app.toggle(m) } }))
                            .toggleStyle(.switch).labelsHidden().controlSize(.mini)
                    }
                }
            }

            if let c = app.config.extraClock, let tz = TimeZone(identifier: c.timeZone) {
                Divider()
                HStack {
                    Image(systemName: "clock")
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        Text("\(c.label): \(ctx.date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: tz)))")
                            .monospacedDigit()
                    }
                    Spacer()
                    Text(c.timeZone).font(.caption).foregroundStyle(.secondary)
                }
            }

            Divider()
            // Status dots
            VStack(alignment: .leading, spacing: 6) {
                sectionTitle("Status")
                HStack {
                    StatusDot(color: !comet.checked ? Theme.idle : (comet.running ? Theme.ok : Theme.bad))
                    Text("Comet")
                    Spacer()
                    Text(comet.running ? (comet.footprint.map(MemoryParser.format) ?? "running") : (comet.checked ? "stopped" : "…"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                .contentShape(Rectangle()).onTapGesture { open(.comet) }
                HStack {
                    StatusDot(color: server.reachable == nil ? Theme.idle : (server.reachable! ? Theme.ok : Theme.bad))
                    Text("Server")
                    Spacer()
                    if let h = server.health {
                        Text(String(format: "load %.2f · RAM %.0f%% · disk %.0f%%", h.load1, h.memUsedFraction * 100, h.diskUsedFraction * 100))
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text(app.config.server.isConfigured ? "…" : "not set up").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .contentShape(Rectangle()).onTapGesture { open(.server) }
            }

            Divider()
            // Memory per user
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    sectionTitle("Memory per user")
                    Spacer()
                    Button { Task { await users.refresh() } } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(.borderless).controlSize(.small)
                }
                ForEach(users.users.filter(\.loggedIn)) { u in
                    HStack {
                        Text(u.realName).lineLimit(1)
                        Spacer()
                        Text(users.memory[u.uid].map { MemoryParser.format($0.total) } ?? "—").monospacedDigit().foregroundStyle(.secondary)
                    }
                    .font(.callout)
                }
            }

            Divider()
            // Tailscale exit node
            HStack {
                Image(systemName: "point.3.connected.trianglepath.dotted")
                Picker("Exit node", selection: Binding(get: { ts.status?.currentExitNode?.displayName ?? "" },
                                                       set: { v in Task { await ts.setExitNode(v.isEmpty ? nil : v) } })) {
                    Text("No exit node").tag("")
                    ForEach(ts.status?.exitNodeOptions ?? []) { Text($0.displayName + ($0.online ? "" : " (offline)")).tag($0.displayName) }
                }
                .labelsHidden()
                .disabled(ts.status == nil)
            }

            Divider()
            HStack {
                Button("Open NotSystemSettings") { open(nil) }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: 330)
        .task {
            await ts.refresh()
            if users.users.isEmpty { await users.refresh() }
        }
    }

    func sectionTitle(_ s: String) -> some View {
        Text(s.uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
    }

    func open(_ pane: Pane?) {
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
        if let pane { app.go(pane) }
    }
}

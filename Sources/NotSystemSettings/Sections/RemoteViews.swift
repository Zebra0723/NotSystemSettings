import SwiftUI
import AppKit
import NSSCore

// MARK: - Comet

struct CometView: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var model = CometModel.shared
    @State private var confirmRestart = false
    @State private var follow = true

    var body: some View {
        Form {
            HeaderCard(pane: .comet)

            if !app.config.comet.isConfigured {
                Section {
                    Label("Comet isn't fully configured yet (log path / restart command).", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Button("Open Setup…") { app.showSetup = true }
                }
            }

            Section("Status") {
                LabeledContent("Status") {
                    HStack(spacing: 6) {
                        StatusDot(color: !model.checked ? Theme.idle : (model.running ? Theme.ok : Theme.bad))
                        Text(!model.checked ? "Checking…" : (model.running ? "Running" : "Not running"))
                    }
                }
                LabeledContent("User", value: app.config.comet.user)
                LabeledContent("PID", value: model.processes.map { String($0.pid) }.joined(separator: ", ").ifEmpty("—"))
                LabeledContent("Memory", value: model.footprint.map(MemoryParser.format) ?? "—")
                LabeledContent("Uptime", value: model.processes.first.map { MemoryParser.formatDuration($0.elapsedSeconds) } ?? "—")
                LabeledContent("Last activity") {
                    if let d = model.lastActivity {
                        Text(d, style: .relative) + Text(" ago")
                    } else { Text("—") }
                }
                if let cmd = model.processes.first?.command {
                    Text(cmd).font(Theme.mono).foregroundStyle(.secondary).lineLimit(2).textSelection(.enabled)
                }
                HStack {
                    Spacer()
                    Button(model.restarting ? "Restarting…" : "Restart Comet…") { confirmRestart = true }
                        .disabled(app.config.comet.restartCommand.isEmpty || model.restarting)
                }
            }

            Section {
                if !model.logReadable && !app.config.comet.logPath.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("You can't read \(app.config.comet.logPath) as \(NSUserName()) (it belongs to \(app.config.comet.user)).")
                            .foregroundStyle(.orange)
                        HStack {
                            Button("Read Once with Administrator") { Task { await model.readLogAsAdmin() } }
                            Text("For a live tail, make the log group-readable or put it in /Users/Shared.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 1) {
                            ForEach(Array(model.logLines.enumerated()), id: \.offset) { i, line in
                                Text(line).font(Theme.mono).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).id(i)
                            }
                        }
                        .padding(6)
                    }
                    .frame(height: 260)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                    .onChange(of: model.logLines.count) { _, n in if follow, n > 0 { proxy.scrollTo(n - 1, anchor: .bottom) } }
                }
            } header: {
                HStack {
                    Text("Log (live tail)")
                    Spacer()
                    Toggle("Follow", isOn: $follow).toggleStyle(.checkbox)
                    if let m = model.logModified { Text("updated \(m.formatted(date: .omitted, time: .standard))").font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { model.start() }
        .confirmationDialog("Restart Comet?", isPresented: $confirmRestart) {
            Button("Restart", role: .destructive) { Task { await model.restart() } }
        } message: {
            Text("Runs: \(app.config.comet.restartCommand)\(app.config.comet.restartAsCometUser ? "\nas \(app.config.comet.user) (needs your admin password)" : "")")
        }
    }
}

extension String {
    func ifEmpty(_ s: String) -> String { isEmpty ? s : self }
}

// MARK: - Server

struct ServerView: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var model = ServerModel.shared
    @State private var peek: (TmuxSession, String)?
    @State private var killTarget: TmuxSession?
    @State private var killConfirm = ""

    var body: some View {
        Form {
            HeaderCard(pane: .server)

            if !app.config.server.isConfigured {
                Section {
                    Label("Add your server's Tailscale host name and SSH user to start.", systemImage: "info.circle")
                    Button("Open Setup…") { app.showSetup = true }
                }
            } else {
                Section("Health") {
                    LabeledContent("Server") {
                        HStack(spacing: 6) {
                            StatusDot(color: model.reachable == nil ? Theme.idle : (model.reachable! ? Theme.ok : Theme.bad))
                            Text(app.config.server.target)
                        }
                    }
                    if let e = model.error, model.reachable == false {
                        Text(e).font(.caption).foregroundStyle(.red).textSelection(.enabled)
                    }
                    if let h = model.health {
                        LabeledContent("CPU load (1/5/15 min)", value: String(format: "%.2f  %.2f  %.2f  on %d cores", h.load1, h.load5, h.load15, h.cpus))
                        Gauge(value: min(h.load1 / Double(max(h.cpus, 1)), 1)) { Text("CPU") }
                            .gaugeStyle(.accessoryLinearCapacity).tint(h.load1 > Double(h.cpus) ? .red : .accentColor)
                        LabeledContent("Memory", value: "\(MemoryParser.format(h.memTotal - h.memAvailable)) of \(MemoryParser.format(h.memTotal))")
                        Gauge(value: h.memUsedFraction) { Text("RAM") }.gaugeStyle(.accessoryLinearCapacity)
                        LabeledContent("Disk /", value: "\(MemoryParser.format(h.diskUsed)) of \(MemoryParser.format(h.diskTotal))")
                        Gauge(value: h.diskUsedFraction) { Text("Disk") }.gaugeStyle(.accessoryLinearCapacity).tint(h.diskUsedFraction > 0.9 ? .red : .accentColor)
                        LabeledContent("Uptime", value: MemoryParser.formatDuration(h.uptimeSeconds))
                    }
                    HStack {
                        if let t = model.lastRefresh { Text("Refreshed \(t.formatted(date: .omitted, time: .standard)) · every \(app.config.server.refreshSeconds)s").font(.caption).foregroundStyle(.secondary) }
                        Spacer()
                        if model.loading { ProgressView().controlSize(.small) }
                        Button("Refresh") { Task { await model.refresh() } }
                    }
                }

                Section("tmux sessions") {
                    if model.sessions.isEmpty { Text(model.reachable == true ? "No tmux sessions" : "—").foregroundStyle(.secondary) }
                    ForEach(model.sessions) { s in
                        HStack {
                            Image(systemName: "terminal").foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(s.name).font(.body.monospaced())
                                Text("\(s.windows) window\(s.windows == 1 ? "" : "s")" + (s.created.map { " · started \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "") + (s.attached ? " · attached" : ""))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Peek") { Task { peek = (s, await model.peek(s)) } }
                            Button("Open in Terminal") { model.openInTerminal(s) }
                            Button(role: .destructive) { killConfirm = ""; killTarget = s } label: { Image(systemName: "xmark.circle") }
                                .buttonStyle(.borderless).help("Kill session")
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { model.start() }
        .sheet(isPresented: Binding(get: { peek != nil }, set: { if !$0 { peek = nil } })) {
            if let pk = peek {
                let s = pk.0
                let text = pk.1
                VStack(alignment: .leading) {
                    HStack {
                        Text("\(s.name) — last 100 lines").font(.headline)
                        Spacer()
                        Button("Refresh") { Task { peek = (s, await model.peek(s)) } }
                        Button("Open in Terminal") { model.openInTerminal(s) }
                        Button("Done") { peek = nil }.keyboardShortcut(.defaultAction)
                    }
                    ScrollView([.vertical, .horizontal]) {
                        Text(text).font(Theme.mono).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(8)
                    }
                    .background(Color.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 6))
                    .foregroundStyle(.white)
                }
                .padding()
                .frame(width: 760, height: 520)
            }
        }
        .sheet(item: $killTarget) { s in
            VStack(alignment: .leading, spacing: 12) {
                Text("Kill tmux session “\(s.name)”?").font(.headline)
                Text("Anything running in it (e.g. an overnight build) stops immediately. Type the session name to confirm.").foregroundStyle(.secondary)
                TextField(s.name, text: $killConfirm)
                HStack {
                    Spacer()
                    Button("Cancel", role: .cancel) { killTarget = nil }.keyboardShortcut(.cancelAction)
                    Button("Kill Session", role: .destructive) { Task { await model.kill(s) }; killTarget = nil }
                        .disabled(killConfirm != s.name)
                }
            }
            .padding(20).frame(width: 420)
        }
    }
}

// MARK: - Tailscale

struct TailscaleView: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var model = TailscaleModel.shared

    var body: some View {
        Form {
            HeaderCard(pane: .tailscale)
            Section("This Mac") {
                LabeledContent("CLI", value: app.tailscalePath ?? "Not found")
                if let s = model.status {
                    LabeledContent("State") {
                        HStack(spacing: 6) { StatusDot(color: s.backendState == "Running" ? Theme.ok : Theme.warn); Text(s.backendState) }
                    }
                    LabeledContent("Device", value: s.selfName)
                    Picker("Exit node", selection: Binding(get: { s.currentExitNode?.displayName ?? "" },
                                                           set: { v in Task { await model.setExitNode(v.isEmpty ? nil : v) } })) {
                        Text("None").tag("")
                        ForEach(s.exitNodeOptions) { p in Text(p.displayName + (p.online ? "" : " (offline)")).tag(p.displayName) }
                    }
                }
                if let e = model.error { Text(e).font(.caption).foregroundStyle(.orange) }
                HStack {
                    Spacer()
                    if model.loading { ProgressView().controlSize(.small) }
                    Button("Refresh") { Task { await model.refresh() } }
                }
            }
            if let s = model.status {
                Section("Peers — \(s.peers.filter(\.online).count) online, \(s.peers.filter { !$0.online }.count) offline") {
                    ForEach(s.peers) { p in
                        HStack {
                            StatusDot(color: p.online ? Theme.ok : Theme.idle, size: 7)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(p.displayName)
                                Text(([p.os] + p.ips.prefix(1)).filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if p.isExitNode { Text("Exit node").font(.caption).padding(.horizontal, 6).background(.tint.opacity(0.2), in: Capsule()) }
                            else if p.exitNodeOption { Button("Use as Exit Node") { Task { await model.setExitNode(p.displayName) } }.controlSize(.small) }
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .task { await model.refresh() }
    }
}

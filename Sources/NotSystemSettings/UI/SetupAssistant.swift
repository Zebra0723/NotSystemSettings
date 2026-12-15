import SwiftUI
import AppKit
import NSSCore

/// Asks for every config value the app needs (Comet, server, Tailscale node, Deep Work apps).
struct SetupAssistant: View {
    @EnvironmentObject var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var ts = TailscaleModel.shared
    @State private var cfg = AppConfig()
    @State private var devApps = ""
    @State private var distractions = ""
    @State private var rebuildModes = true
    @State private var sshTest: String?

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    VStack(spacing: 6) {
                        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64)
                        Text("Set up NotSystemSettings").font(.title2.bold())
                        Text("Everything here can be changed later in General, Comet, Server and Modes.").foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity)
                }

                Section {
                    TextField("macOS user", text: $cfg.comet.user)
                    TextField("Process match (substring, or /regex/)", text: $cfg.comet.processMatch)
                    PathField(title: "Log file", path: $cfg.comet.logPath)
                    TextField("Restart command", text: $cfg.comet.restartCommand, prompt: Text("e.g. launchctl kickstart -k gui/502/com.comet.agent"))
                    Toggle("Run restart as the Comet user (asks for admin password)", isOn: $cfg.comet.restartAsCometUser)
                } header: { Text("Comet") } footer: {
                    Text("Comet runs as its own macOS user (default cometai-by-dailyos, process bun).").font(.caption)
                }

                Section {
                    TextField("Host (Tailscale name or IP)", text: $cfg.server.host, prompt: Text("my-server or my-server.tailnet.ts.net"))
                    TextField("SSH user", text: $cfg.server.user)
                    TextField("Port", value: $cfg.server.port, format: .number)
                    PathField(title: "Identity file (optional)", path: $cfg.server.identityFile)
                    Stepper("Refresh every \(cfg.server.refreshSeconds)s", value: $cfg.server.refreshSeconds, in: 5...300, step: 5)
                    HStack {
                        Button("Test Connection") { Task { await testSSH() } }.disabled(!cfg.server.isConfigured)
                        if let sshTest { Text(sshTest).font(.caption).foregroundStyle(sshTest.hasPrefix("✓") ? .green : .red).lineLimit(3) }
                    }
                } header: { Text("Server (SSH key auth)") }

                Section("Tailscale") {
                    LabeledContent("CLI", value: TailscaleStatus.findCLI(configured: cfg.tailscale.cliPath) ?? "Not found — set a path below")
                    TextField("Custom CLI path (optional)", text: $cfg.tailscale.cliPath)
                    Picker("UK exit node (India Mode)", selection: $cfg.tailscale.ukExitNode) {
                        Text("Not set").tag("")
                        ForEach(ts.status?.exitNodeOptions ?? []) { Text($0.displayName).tag($0.displayName) }
                        if !cfg.tailscale.ukExitNode.isEmpty && !(ts.status?.exitNodeOptions.contains { $0.displayName == cfg.tailscale.ukExitNode } ?? false) {
                            Text(cfg.tailscale.ukExitNode).tag(cfg.tailscale.ukExitNode)
                        }
                    }
                }

                Section {
                    TextField("Dev apps to open and arrange (comma-separated)", text: $devApps, prompt: Text("Xcode, Terminal, Cursor"))
                    TextField("Distraction apps to quit", text: $distractions, prompt: Text("Messages, Slack, Discord, Safari"))
                    Toggle("Rebuild the four default modes with these apps", isOn: $rebuildModes)
                } header: { Text("Deep Work") } footer: {
                    Text("Rebuilding replaces Deep Work / Presentation / India Mode / Night with fresh defaults (hotkeys ⌃⌥⌘D/P/I/N). Your custom modes are kept.").font(.caption)
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                if !cfg.missingValues.isEmpty {
                    Text("Still missing: \(cfg.missingValues.joined(separator: ", "))").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer()
                Button("Later") { app.config.setupCompleted = true; dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction)
            }
            .padding(14)
        }
        .frame(width: 640, height: 700)
        .onAppear {
            cfg = app.config
            devApps = cfg.devApps.joined(separator: ", ")
            distractions = cfg.distractionApps.joined(separator: ", ")
            rebuildModes = cfg.devApps.isEmpty
        }
        .task { await ts.refresh() }
    }

    func split(_ s: String) -> [String] {
        s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    func testSSH() async {
        sshTest = "Connecting…"
        let r = await app.executor.runner.execute(SSHCommands.ssh(cfg.server, "echo ok; uname -sr"))
        sshTest = r.succeeded ? "✓ \(r.trimmedOut.replacingOccurrences(of: "\n", with: " "))" : "✗ \(r.stderr.trimmingCharacters(in: .whitespacesAndNewlines))"
    }

    func save() {
        var c = cfg
        c.devApps = split(devApps)
        c.distractionApps = split(distractions)
        if rebuildModes {
            let defaults = DefaultModes.make(devApps: c.devApps, distractionApps: c.distractionApps,
                                             ukExitNode: c.tailscale.ukExitNode.isEmpty ? nil : c.tailscale.ukExitNode)
            let names = Set(defaults.map(\.name))
            let custom = c.modes.filter { !names.contains($0.name) }
            // Keep ids of active default modes so turning them off still works.
            let rebuilt = defaults.map { d -> Mode in
                var m = d
                if let old = c.modes.first(where: { $0.name == d.name }) { m.id = old.id }
                return m
            }
            c.modes = rebuilt + custom
        }
        c.setupCompleted = true
        app.config = c
        ServerModel.shared.restart()
        Task { await CometModel.shared.refresh() }
        dismiss()
    }
}

struct PathField: View {
    let title: String
    @Binding var path: String
    var body: some View {
        HStack {
            TextField(title, text: $path)
            Button("Choose…") {
                let p = NSOpenPanel()
                p.showsHiddenFiles = true
                p.canChooseFiles = true
                if p.runModal() == .OK, let u = p.url { path = u.path }
            }
        }
    }
}

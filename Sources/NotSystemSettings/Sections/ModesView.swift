import SwiftUI
import AppKit
import UniformTypeIdentifiers
import NSSCore

struct ModesView: View {
    @EnvironmentObject var app: AppModel
    @State private var editing: Mode?
    @State private var shortcutNames: Set<String>?

    var body: some View {
        Form {
            HeaderCard(pane: .modes)

            Section {
                ForEach(app.config.modes) { mode in
                    HStack(spacing: 12) {
                        Image(systemName: mode.symbol)
                            .font(.title2)
                            .foregroundStyle(app.isActive(mode) ? Color.accentColor : .secondary)
                            .frame(width: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(mode.name).font(.body.weight(.medium))
                            Text("\(mode.steps.filter(\.enabled).count) actions" + (mode.hotkey.map { " · \($0.display)" } ?? ""))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if app.busyModes.contains(mode.id) { ProgressView().controlSize(.small) }
                        Button("Edit…") { editing = mode }
                        Toggle("", isOn: Binding(get: { app.isActive(mode) }, set: { _ in Task { await app.toggle(mode) } }))
                            .toggleStyle(.switch)
                            .labelsHidden()
                            .disabled(app.busyModes.contains(mode.id))
                    }
                    .padding(.vertical, 2)
                    .contextMenu {
                        Button("Edit…") { editing = mode }
                        Button("Duplicate") {
                            var copy = mode; copy.id = UUID(); copy.name += " copy"; copy.hotkey = nil
                            app.config.modes.append(copy)
                        }
                        Divider()
                        Button("Delete", role: .destructive) { app.config.modes.removeAll { $0.id == mode.id } }
                            .disabled(app.isActive(mode))
                    }
                }
                .onMove { app.config.modes.move(fromOffsets: $0, toOffset: $1) }
                Button {
                    let m = Mode(name: "New Mode", symbol: "sparkles", steps: [])
                    app.config.modes.append(m)
                    editing = m
                } label: { Label("Add Mode", systemImage: "plus") }
            } header: {
                Text("Modes")
            } footer: {
                Text("Turning a mode off restores everything it changed, in reverse order. If another active mode changed the same thing later, that mode keeps control until it turns off.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                FocusShortcutGuide(installed: shortcutNames)
            } header: {
                Text("Focus via Shortcuts")
            }

            if !HotkeyCenter.shared.conflicts.isEmpty {
                Section("Hotkey conflicts") {
                    ForEach(HotkeyCenter.shared.conflicts, id: \.self) { Text($0).foregroundStyle(.orange) }
                }
            }
        }
        .formStyle(.grouped)
        .sheet(item: $editing) { mode in
            ModeEditor(draft: mode).environmentObject(app)
        }
        .task {
            let r = await app.executor.read("/usr/bin/shortcuts", ["list"])
            shortcutNames = Set(r.stdout.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) })
        }
    }
}

struct FocusShortcutGuide: View {
    @EnvironmentObject var app: AppModel
    let installed: Set<String>?

    func status(_ name: String) -> some View {
        HStack {
            Text("“\(name)”").font(.body.monospaced())
            Spacer()
            if let installed {
                if installed.contains(name) {
                    Label("Found", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.ok)
                } else {
                    Label("Missing", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.warn)
                }
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("macOS has no public API to turn Focus on or off, so modes run two Shortcuts you create once:")
                .font(.callout)
            status(app.config.focus.on)
            status(app.config.focus.off)
            Text("""
            1. Open Shortcuts → File → New Shortcut, name it “\(app.config.focus.on)”.
            2. Add the action “Set Focus”, choose Do Not Disturb (or your Work focus), set it to Turn On, “Until Turned Off”.
            3. Make a second shortcut “\(app.config.focus.off)” with “Set Focus” → Turn Off.
            """)
            .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Open Shortcuts") { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Shortcuts.app")) }
                Button("Test Focus On") { Task { await app.perform(.focus(before: app.config.focusIsOn, after: true, onShortcut: app.config.focus.on, offShortcut: app.config.focus.off), title: "Focus on", source: "Modes") } }
                Button("Test Focus Off") { Task { await app.perform(.focus(before: app.config.focusIsOn, after: false, onShortcut: app.config.focus.on, offShortcut: app.config.focus.off), title: "Focus off", source: "Modes") } }
            }
        }
    }
}

// MARK: - Editor

struct ModeEditor: View {
    @EnvironmentObject var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State var draft: Mode

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Name", text: $draft.name)
                    HStack {
                        TextField("SF Symbol", text: $draft.symbol)
                        Image(systemName: draft.symbol).frame(width: 24)
                    }
                    LabeledContent("Global hotkey") {
                        HotkeyRecorder(hotkey: $draft.hotkey)
                    }
                    if app.isActive(draft) {
                        Text("This mode is on. Edits apply the next time it turns on; turning it off still restores what it actually changed.")
                            .font(.caption).foregroundStyle(.orange)
                    }
                }

                Section("Actions (run in order)") {
                    if draft.steps.isEmpty { Text("No actions yet").foregroundStyle(.secondary) }
                    ForEach($draft.steps) { $item in
                        StepRow(item: $item) { draft.steps.removeAll { $0.id == item.id } }
                    }
                    .onMove { draft.steps.move(fromOffsets: $0, toOffset: $1) }
                    AddStepMenu { draft.steps.append(ModeStepItem($0)) }
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                Text("Drag to reorder. Each action records what it changes so the mode can be turned off cleanly.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    if let i = app.config.modes.firstIndex(where: { $0.id == draft.id }) { app.config.modes[i] = draft }
                    else { app.config.modes.append(draft) }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(14)
        }
        .frame(width: 640, height: 620)
    }
}

struct AddStepMenu: View {
    let add: (ModeStep) -> Void
    var body: some View {
        Menu {
            Section("System") {
                Button("Turn Focus on") { add(.focus(on: true)) }
                Button("Silence notifications (Focus)") { add(.notifications(on: false)) }
                Button("Dark mode") { add(.darkMode(true)) }
                Button("Hide desktop icons") { add(.desktopIcons(false)) }
                Button("Set wallpaper…") { add(.wallpaper(path: "/System/Library/Desktop Pictures/Solid Colors/Black.png")) }
                Button("Change time zone") { add(.timeZone("Asia/Kolkata")) }
                Button("Change a hidden setting") { add(.setting(id: "dock.autohide", value: .bool(true))) }
            }
            Section("Apps") {
                Button("Open app") { add(.openApp("Terminal")) }
                Button("Quit app") { add(.quitApp("Messages")) }
                Button("Hide app") { add(.hideApp("Mail")) }
                Button("Arrange window") { add(.arrangeWindow(app: "Terminal", preset: .rightHalf)) }
                Button("Run a Shortcut") { add(.runShortcut(name: "My Shortcut", undoName: nil)) }
            }
            Section("Network & clock") {
                Button("Set Tailscale exit node") { add(.exitNode(AppModel.shared.config.tailscale.ukExitNode.isEmpty ? nil : AppModel.shared.config.tailscale.ukExitNode)) }
                Button("Clear Tailscale exit node") { add(.exitNode(nil)) }
                Button("Show extra menu bar clock") { add(.extraClock(ExtraClock(timeZone: "Europe/London", label: "UK"))) }
                Button("Hide extra menu bar clock") { add(.extraClock(nil)) }
            }
        } label: {
            Label("Add Action", systemImage: "plus")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }
}

struct StepRow: View {
    @Binding var item: ModeStepItem
    let delete: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: item.step.symbol).frame(width: 20).foregroundStyle(.secondary)
                Toggle("", isOn: $item.enabled).labelsHidden().toggleStyle(.checkbox)
                Text(item.step.title).lineLimit(1)
                Spacer()
                Toggle("Restore when off", isOn: $item.restoreOnDeactivate).toggleStyle(.checkbox).font(.caption)
                Button(role: .destructive, action: delete) { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
            }
            StepEditor(step: $item.step).padding(.leading, 28)
        }
        .opacity(item.enabled ? 1 : 0.5)
    }
}

/// Inline editor for one step's parameters.
struct StepEditor: View {
    @Binding var step: ModeStep
    @ObservedObject var ts = TailscaleModel.shared

    var body: some View {
        switch step {
        case let .setting(id, value):
            HStack {
                Picker("Setting", selection: Binding(get: { id }, set: { new in
                    let d = SettingsCatalog.byID[new]
                    step = .setting(id: new, value: d?.defaultValue ?? value)
                })) {
                    ForEach(SettingCategory.allCases, id: \.self) { c in
                        Section(c.title) { ForEach(SettingsCatalog.settings(in: c)) { Text($0.title).tag($0.id) } }
                    }
                }
                if let d = SettingsCatalog.byID[id] { SettingValueEditor(def: d, value: Binding(get: { value }, set: { step = .setting(id: id, value: $0) })) }
            }
        case .focus(let on):
            Toggle("Focus on", isOn: Binding(get: { on }, set: { step = .focus(on: $0) }))
        case .notifications(let on):
            Toggle("Notifications allowed", isOn: Binding(get: { on }, set: { step = .notifications(on: $0) }))
        case .darkMode(let on):
            Toggle("Dark", isOn: Binding(get: { on }, set: { step = .darkMode($0) }))
        case .desktopIcons(let on):
            Toggle("Desktop icons visible", isOn: Binding(get: { on }, set: { step = .desktopIcons($0) }))
        case let .runShortcut(name, undo):
            HStack {
                TextField("Shortcut", text: Binding(get: { name }, set: { step = .runShortcut(name: $0, undoName: undo) }))
                TextField("Undo shortcut (optional)", text: Binding(get: { undo ?? "" }, set: { step = .runShortcut(name: name, undoName: $0.isEmpty ? nil : $0) }))
            }
        case .openApp(let a):
            AppField(name: Binding(get: { a }, set: { step = .openApp($0) }))
        case .quitApp(let a):
            AppField(name: Binding(get: { a }, set: { step = .quitApp($0) }))
        case .hideApp(let a):
            AppField(name: Binding(get: { a }, set: { step = .hideApp($0) }))
        case let .arrangeWindow(a, preset):
            HStack {
                AppField(name: Binding(get: { a }, set: { step = .arrangeWindow(app: $0, preset: preset) }))
                Picker("", selection: Binding(get: { preset }, set: { step = .arrangeWindow(app: a, preset: $0) })) {
                    ForEach(WindowPreset.allCases, id: \.self) { Text($0.title).tag($0) }
                }.labelsHidden().frame(width: 160)
            }
        case .wallpaper(let path):
            HStack {
                Text((path as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                Spacer()
                Button("Choose…") {
                    let p = NSOpenPanel()
                    p.allowedContentTypes = [.image]
                    p.directoryURL = URL(fileURLWithPath: "/System/Library/Desktop Pictures")
                    if p.runModal() == .OK, let u = p.url { step = .wallpaper(path: u.path) }
                }
            }
        case .timeZone(let tz):
            HStack {
                TextField("Time zone", text: Binding(get: { tz }, set: { step = .timeZone($0) }))
                Menu("Common") {
                    ForEach(["Asia/Kolkata", "Europe/London", "America/New_York", "America/Los_Angeles", "Asia/Dubai", "Asia/Singapore"], id: \.self) { z in
                        Button(z) { step = .timeZone(z) }
                    }
                }.fixedSize()
                if !TimeZoneValidator.isValid(tz) { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).help("Unknown time zone") }
            }
        case .exitNode(let node):
            Picker("Exit node", selection: Binding(get: { node ?? "" }, set: { step = .exitNode($0.isEmpty ? nil : $0) })) {
                Text("None (off)").tag("")
                ForEach(ts.status?.exitNodeOptions ?? []) { Text($0.displayName + ($0.online ? "" : " (offline)")).tag($0.displayName) }
                if let node, !(ts.status?.exitNodeOptions.contains { $0.displayName == node } ?? false) { Text(node).tag(node) }
            }
        case .extraClock(let c):
            if let c {
                HStack {
                    TextField("Label", text: Binding(get: { c.label }, set: { step = .extraClock(ExtraClock(timeZone: c.timeZone, label: $0)) })).frame(width: 80)
                    TextField("Time zone", text: Binding(get: { c.timeZone }, set: { step = .extraClock(ExtraClock(timeZone: $0, label: c.label)) }))
                }
            } else {
                Text("Hides the extra clock").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct SettingValueEditor: View {
    let def: SettingDefinition
    @Binding var value: DefaultsValue
    var body: some View {
        switch def.control {
        case let .toggle(on, off):
            Toggle("", isOn: Binding(get: { value.looselyEquals(on) }, set: { value = $0 ? on : off })).labelsHidden()
        case .picker(let opts):
            Picker("", selection: Binding(get: { opts.first { $0.value.looselyEquals(value) }?.id ?? "" }, set: { id in
                if let o = opts.first(where: { $0.id == id }) { value = o.value }
            })) { ForEach(opts) { Text($0.label).tag($0.id) } }.labelsHidden().frame(width: 170)
        case let .slider(_, _, _, unit, type):
            HStack {
                TextField("", value: Binding(get: { value.doubleValue ?? 0 }, set: { value = type == .int ? .int(Int($0)) : .float($0) }), format: .number)
                    .frame(width: 70)
                Text(unit).foregroundStyle(.secondary)
            }
        case .text, .folder:
            TextField("", text: Binding(get: { value.stringValue }, set: { value = .string($0) })).frame(width: 170)
        }
    }
}

struct AppField: View {
    @Binding var name: String
    var body: some View {
        HStack {
            TextField("App name", text: $name)
            Button("Choose…") {
                let p = NSOpenPanel()
                p.allowedContentTypes = [.applicationBundle]
                p.directoryURL = URL(fileURLWithPath: "/Applications")
                if p.runModal() == .OK, let u = p.url { name = u.deletingPathExtension().lastPathComponent }
            }
        }
    }
}

/// Click, then press a key combination (needs at least one modifier).
struct HotkeyRecorder: View {
    @Binding var hotkey: Hotkey?
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        HStack {
            Button(recording ? "Press keys…" : (hotkey?.display ?? "Record")) {
                recording ? stop() : start()
            }
            .frame(minWidth: 110)
            if hotkey != nil {
                Button { hotkey = nil } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.borderless)
            }
        }
        .onDisappear { stop() }
    }

    func start() {
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            let mods = e.modifierFlags.intersection([.command, .option, .control, .shift])
            if e.keyCode == 53 { stop(); return nil } // esc cancels
            guard !mods.isEmpty else { return nil }
            hotkey = Hotkey(keyCode: UInt32(e.keyCode), modifiers: HotkeyCenter.carbonModifiers(mods),
                            display: HotkeyCenter.display(mods, key: HotkeyCenter.keyName(e)))
            stop()
            return nil
        }
    }

    func stop() {
        recording = false
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
    }
}

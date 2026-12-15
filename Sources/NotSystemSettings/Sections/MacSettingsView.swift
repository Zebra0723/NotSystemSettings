import SwiftUI
import AppKit
import NSSCore

struct MacSettingsView: View {
    let category: SettingCategory
    @EnvironmentObject var app: AppModel

    var all: [SettingDefinition] { SettingsCatalog.settings(in: category) }
    var visible: [SettingDefinition] { all.filter(app.isVisible) }
    var hiddenCount: Int { all.count - visible.count }

    var body: some View {
        Form {
            HeaderCard(pane: .settings(category))

            if app.verifying {
                Section {
                    HStack {
                        ProgressView(value: app.verifyProgress).frame(maxWidth: 200)
                        Text("Verifying settings on this macOS build…").foregroundStyle(.secondary)
                    }
                }
            }

            if category == .hotCorners {
                Section { HotCornerPreview() }
            }

            Section {
                if visible.isEmpty && !app.verifying {
                    Text("No settings here have passed verification yet.").foregroundStyle(.secondary)
                }
                ForEach(visible) { def in
                    SettingRow(def: def)
                }
            } footer: {
                if hiddenCount > 0 && !app.verifying {
                    HStack {
                        Text("\(hiddenCount) setting\(hiddenCount == 1 ? "" : "s") hidden: not verified on this macOS build or hidden by you.")
                        Spacer()
                        Button("Show in General…") { app.go(.preferences) }.buttonStyle(.link)
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
            }

            if category == .dock {
                Section("Spacer tiles") {
                    LabeledContent("Add an empty space to the Dock") {
                        HStack {
                            Button("Add Spacer") { Task { await app.addDockSpacer(small: false) } }
                            Button("Add Small Spacer") { Task { await app.addDockSpacer(small: true) } }
                        }
                    }
                    Text("Drag a spacer out of the Dock to remove it. Undo restores the whole Dock layout from before.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            if let r = visible.compactMap(\.relaunch).first, r != .logout {
                Section {
                    LabeledContent("Some changes need \(r.rawValue) to restart") {
                        Button("Relaunch \(r.rawValue)") { Task { await app.doRelaunch([r]) } }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .task { await app.refreshValues(all) }
    }
}

struct SettingRow: View {
    let def: SettingDefinition
    @EnvironmentObject var app: AppModel
    @State private var draft: Double = 0
    @State private var editing = false
    @State private var text = ""

    var current: DefaultsValue? { app.effective(def) }
    var highlighted: Bool { app.highlightedSetting == def.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            control
            HStack(spacing: 6) {
                if !def.subtitle.isEmpty { Text(def.subtitle) }
                Spacer(minLength: 0)
                Text("Default: \(def.display(def.defaultValue))")
                if !app.isDefault(def) {
                    Button {
                        Task { await app.set(def, to: nil) }
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                    }
                    .buttonStyle(.borderless)
                    .help("Reset to default (removes the key)")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .background(highlighted ? Color.accentColor.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 6))
        .contextMenu {
            Button("Reset to Default") { Task { await app.set(def, to: nil) } }
            Button("Copy Command") {
                let v = current ?? def.defaultValue ?? .string("")
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(def.writeCommands(v).map(\.shellString).joined(separator: "\n"), forType: .string)
            }
            Divider()
            Button("Hide This Setting (doesn't work for me)") { app.config.hiddenSettings.insert(def.id) }
        }
        .onAppear {
            if highlighted { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { app.highlightedSetting = nil } }
        }
    }

    @ViewBuilder var control: some View {
        switch def.control {
        case let .toggle(on, off):
            Toggle(def.title, isOn: Binding(
                get: { current.map { $0.looselyEquals(on) } ?? false },
                set: { new in Task { await app.set(def, to: new ? on : off) } }))
                .toggleStyle(.switch)

        case let .slider(min, max, step, unit, type):
            LabeledContent(def.title) {
                HStack(spacing: 8) {
                    Slider(value: Binding(get: { editing ? draft : (current?.doubleValue ?? min) }, set: { draft = $0 }),
                           in: min...max, step: step, onEditingChanged: { e in
                        if e { draft = current?.doubleValue ?? min; editing = true }
                        else {
                            editing = false
                            let v: DefaultsValue = type == .int ? .int(Int(draft.rounded())) : .float(draft)
                            Task { await app.set(def, to: v) }
                        }
                    })
                    .frame(width: 170)
                    Text(DefaultsValue.format(editing ? draft : (current?.doubleValue ?? min)) + (unit.isEmpty ? "" : " \(unit)"))
                        .monospacedDigit()
                        .frame(width: 58, alignment: .trailing)
                        .foregroundStyle(.secondary)
                }
            }

        case .picker(let options):
            Picker(def.title, selection: Binding(
                get: { options.first { current.map($0.value.looselyEquals) ?? false }?.id ?? options.first?.id ?? "" },
                set: { id in if let o = options.first(where: { $0.id == id }) { Task { await app.set(def, to: o.value) } } })) {
                ForEach(options) { Text($0.label).tag($0.id) }
            }
            .pickerStyle(.menu)

        case .text(let placeholder):
            LabeledContent(def.title) {
                TextField(placeholder, text: $text)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 200)
                    .onSubmit { Task { await app.set(def, to: text.isEmpty ? nil : .string(text)) } }
                    .onAppear { text = app.value(def)?.stringValue ?? "" }
            }

        case .folder:
            LabeledContent(def.title) {
                HStack {
                    Text(((current?.stringValue ?? "~/Desktop") as NSString).abbreviatingWithTildeInPath)
                        .lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(.secondary)
                    Button("Choose…") {
                        let p = NSOpenPanel()
                        p.canChooseDirectories = true
                        p.canChooseFiles = false
                        p.canCreateDirectories = true
                        if p.runModal() == .OK, let url = p.url { Task { await app.set(def, to: .string(url.path)) } }
                    }
                }
            }
        }
    }
}

/// A little screen diagram showing the four corner actions.
struct HotCornerPreview: View {
    @EnvironmentObject var app: AppModel
    func label(_ code: String) -> String {
        guard let d = SettingsCatalog.byID["hotcorner.\(code)"] else { return "" }
        return d.display(app.effective(d))
    }
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(LinearGradient(colors: [.blue.opacity(0.35), .purple.opacity(0.35)], startPoint: .topLeading, endPoint: .bottomTrailing))
            VStack {
                HStack { cornerTag("tl"); Spacer(); cornerTag("tr") }
                Spacer()
                HStack { cornerTag("bl"); Spacer(); cornerTag("br") }
            }.padding(8)
        }
        .frame(height: 150)
    }
    func cornerTag(_ c: String) -> some View {
        Text(label(c)).font(.caption).padding(.horizontal, 6).padding(.vertical, 3).background(.thinMaterial, in: Capsule())
    }
}

import SwiftUI
import AppKit
import NSSCore

struct UsersView: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var model = UsersModel.shared
    @State private var dietUser: MacUser?
    @State private var expanded: Set<Int> = []

    var body: some View {
        Form {
            HeaderCard(pane: .users)

            Section {
                ForEach(model.users) { u in
                    let mem = model.memory[u.uid]
                    DisclosureGroup(isExpanded: Binding(get: { expanded.contains(u.uid) }, set: { if $0 { expanded.insert(u.uid) } else { expanded.remove(u.uid) } })) {
                        if let mem, !mem.top.isEmpty {
                            ForEach(mem.top) { p in
                                HStack {
                                    Text(p.command).lineLimit(1)
                                    Text("PID \(p.pid)").font(.caption).foregroundStyle(.secondary)
                                    Spacer()
                                    Text(MemoryParser.format(p.footprint)).monospacedDigit().foregroundStyle(.secondary)
                                }
                                .font(.callout)
                            }
                        } else {
                            Text("No processes").foregroundStyle(.secondary)
                        }
                    } label: {
                        HStack(spacing: 10) {
                            ZStack {
                                Circle().fill(.gray.gradient)
                                Text(String(u.realName.prefix(1))).foregroundStyle(.white).font(.headline)
                            }.frame(width: 30, height: 30)
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(spacing: 6) {
                                    Text(u.realName).font(.body.weight(.medium))
                                    if u.uid == app.currentUID { Text("You").font(.caption2).padding(.horizontal, 5).background(.quaternary, in: Capsule()) }
                                }
                                HStack(spacing: 6) {
                                    StatusDot(color: u.loggedIn ? Theme.ok : Theme.idle, size: 7)
                                    Text("\(u.name) · UID \(u.uid) · \(u.loggedIn ? "Logged in" : "Not logged in")")
                                }
                                .font(.caption).foregroundStyle(.secondary)
                                if model.recentlyLoggedIn(u.uid) {
                                    Text("Logged in under 10 min ago — memory reads high while it settles.")
                                        .font(.caption2).foregroundStyle(.orange)
                                }
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 1) {
                                Text(mem.map { MemoryParser.format($0.total) } ?? "—").font(.body.monospacedDigit())
                                Text(mem.map { "\($0.processCount) processes" } ?? "").font(.caption).foregroundStyle(.secondary)
                            }
                            Button("Diet…") { dietUser = u }
                        }
                    }
                }
            } header: {
                HStack {
                    Text("Users")
                    Spacer()
                    if model.loading { ProgressView().controlSize(.small) }
                    Button { Task { await model.refresh() } } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(.borderless)
                }
            } footer: {
                Text("Memory is each process's physical footprint, the same figure as Activity Monitor's “Memory” column (expect within about ±5%). It is not RSS: summing RSS counts shared memory once per process and overstates usage. A freshly logged-in user reads high for about 10 minutes while caches settle and launch-time services exit.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            if !app.config.diets.isEmpty {
                Section("Diet history") {
                    ForEach(app.config.diets) { d in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(d.user): \(d.toggles.count) services disabled").strikethrough(d.undone)
                                Text("\(d.date.formatted(date: .abbreviated, time: .shortened)) · before \(MemoryParser.format(d.memoryBefore))" +
                                     (d.memoryAfter.map { " → after \(MemoryParser.format($0)) (\(MemoryParser.format(d.memoryBefore - $0)) saved)" } ?? ""))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if !d.undone {
                                Button("Measure Now") { Task { await DietModel.measureAfter(d) } }
                                Button("Undo Diet") { Task { await DietModel.undo(d) } }
                            } else {
                                Text("Undone").foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .task { await model.refresh() }
        .sheet(item: $dietUser) { u in DietSheet(model: DietModel(user: u)).environmentObject(app) }
    }
}

struct DietSheet: View {
    @EnvironmentObject var app: AppModel
    @StateObject var model: DietModel
    @Environment(\.dismiss) private var dismiss
    @State private var confirmLogout = ""
    @State private var showKeep = false

    var groups: [(String, [DietCandidate])] {
        let cands = model.plan?.candidates ?? []
        return Dictionary(grouping: cands, by: \.category).sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    var selectedCount: Int { model.plan?.candidates.filter { $0.selected && !$0.alreadyDisabled }.count ?? 0 }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading) {
                    Text("Diet for \(model.user.realName)").font(.title2.bold())
                    Text("Disables non-essential per-user background services in gui/\(model.user.uid). Dry run below — nothing changes until you click Apply.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding()
            Divider()

            if let rec = model.applied {
                appliedView(rec)
            } else if model.loading {
                ProgressView("Reading services…").frame(maxHeight: .infinity)
            } else if let err = model.error, model.plan == nil {
                VStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle").font(.largeTitle).foregroundStyle(.orange)
                    Text(err).multilineTextAlignment(.center)
                }.padding().frame(maxHeight: .infinity)
            } else {
                planList
            }

            Divider()
            HStack {
                Button("Keep-list…") { showKeep.toggle() }
                    .popover(isPresented: $showKeep) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Never disabled").font(.headline)
                            ForEach(KeepList.displayList, id: \.self) { Text("• \($0)").font(.caption) }
                        }.padding().frame(width: 280)
                    }
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                if model.applied == nil {
                    Button(model.applying ? "Applying…" : "Apply (\(selectedCount))") { Task { await model.apply() } }
                        .keyboardShortcut(.defaultAction)
                        .disabled(selectedCount == 0 || model.applying)
                }
            }
            .padding()
        }
        .frame(width: 680, height: 640)
        .task { await model.buildPlan() }
    }

    var planList: some View {
        List {
            ForEach(groups, id: \.0) { title, items in
                Section(title) {
                    ForEach(items) { c in
                        HStack {
                            Toggle(isOn: Binding(get: { c.selected }, set: { v in
                                if let i = model.plan?.candidates.firstIndex(where: { $0.id == c.id }) { model.plan?.candidates[i].selected = v }
                            })) {
                                Text(c.label).font(.callout.monospaced()).lineLimit(1)
                            }
                            .toggleStyle(.checkbox)
                            .disabled(c.alreadyDisabled)
                            Spacer()
                            if c.alreadyDisabled { Text("already disabled").font(.caption).foregroundStyle(.secondary) }
                            else if c.running { Text(c.footprint.map(MemoryParser.format) ?? "running").font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                        }
                    }
                }
            }
            if let p = model.plan, !p.protectedMatches.isEmpty {
                Section("Locked (keep-list)") {
                    ForEach(p.protectedMatches, id: \.self) { l in
                        Label(l, systemImage: "lock.fill").font(.callout.monospaced()).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    func appliedView(_ rec: DietRecord) -> some View {
        List {
            Section("Result") {
                Text("\(rec.toggles.count) services disabled for \(rec.user). Memory before: \(MemoryParser.format(rec.memoryBefore)).")
                let confirmed = model.verified.values.filter { $0 }.count
                Label("\(confirmed) of \(model.verified.count) confirmed by launchctl print-disabled", systemImage: confirmed == model.verified.count ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(confirmed == model.verified.count ? Theme.ok : Theme.warn)
                ForEach(model.verified.sorted { $0.key < $1.key }, id: \.key) { label, ok in
                    HStack { Image(systemName: ok ? "checkmark" : "xmark").foregroundStyle(ok ? Theme.ok : Theme.bad); Text(label).font(.caption.monospaced()) }
                }
            }
            Section("Next: log out and back in") {
                Text("Disables only take effect after \(rec.user) logs out and back in.")
                if model.user.uid == app.currentUID {
                    Button("Log Out Now…") { Task { await DietModel.logOut(model.user) } }
                    Text("Apps will ask to save first.").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Best: switch to \(rec.user) (fast user switching), choose Apple menu → Log Out, then log back in.")
                    Text("Or force it from here. Anything unsaved in \(rec.user)'s session is lost. Type the username to confirm:")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        TextField(rec.user, text: $confirmLogout).frame(width: 200)
                        Button("Log Out \(rec.user)", role: .destructive) { Task { await DietModel.logOut(model.user) } }
                            .disabled(confirmLogout != rec.user)
                    }
                }
                Text("After they log back in, use “Measure Now” in Diet history to record the after-memory (give it about 10 minutes).")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Button("Undo This Diet") { Task { await DietModel.undo(rec); dismiss() } }
            }
        }
    }
}

// MARK: - Background services

struct ServicesView: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var model = ServicesModel.shared
    @ObservedObject var users = UsersModel.shared
    @State private var search = ""
    @State private var filter = 0 // 0 all, 1 apple, 2 third-party

    var domains: [(String, String)] {
        var d = users.users.filter(\.loggedIn).map { ("gui/\($0.uid)", "\($0.realName) (gui/\($0.uid))") }
        if !d.contains(where: { $0.0 == "gui/\(app.currentUID)" }) { d.insert(("gui/\(app.currentUID)", "You (gui/\(app.currentUID))"), at: 0) }
        d.append(("system", "System daemons (system)"))
        return d
    }

    var shown: [LaunchService] {
        model.services.filter { s in
            (filter == 0 || (filter == 1) == s.isApple) &&
            (search.isEmpty || s.label.localizedCaseInsensitiveContains(search))
        }
    }

    func meta(_ s: LaunchService) -> String {
        var parts: [String] = [s.pid.map { "PID \($0)" } ?? "not running"]
        if let f = s.footprint { parts.append(MemoryParser.format(f)) }
        parts.append(s.isApple ? "Apple" : "Third-party")
        if s.disabled { parts.append("disabled") }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        Form {
            HeaderCard(pane: .services)
            Section {
                Picker("Domain", selection: $model.domain) {
                    ForEach(domains, id: \.0) { Text($0.1).tag($0.0) }
                }
                Picker("Show", selection: $filter) {
                    Text("All").tag(0)
                    Text("Apple").tag(1)
                    Text("Third-party").tag(2)
                }.pickerStyle(.segmented)
                TextField("Search labels", text: $search)
            }
            Section {
                if let e = model.error { Text(e).foregroundStyle(.orange) }
                ForEach(shown) { s in
                    let locked = KeepList.isProtected(s.label)
                    HStack {
                        StatusDot(color: s.disabled ? Theme.bad : (s.running ? Theme.ok : Theme.idle), size: 7)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(s.label).font(.callout.monospaced()).lineLimit(1)
                            Text(meta(s))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if locked {
                            Image(systemName: "lock.fill").foregroundStyle(.secondary).help("On the keep-list — can't be disabled")
                        }
                        Toggle("", isOn: Binding(get: { !s.disabled }, set: { on in Task { await model.setDisabled(s, !on) } }))
                            .toggleStyle(.switch).labelsHidden().controlSize(.small)
                            .disabled(locked && !s.disabled)
                    }
                }
            } header: {
                HStack {
                    Text("\(shown.count) services")
                    Spacer()
                    if model.loading { ProgressView().controlSize(.small) }
                    Button { Task { await model.refresh() } } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(.borderless)
                }
            } footer: {
                Text("Switches are enable/disable (persistent, takes effect at next login). Reading or changing another user's domain asks for your administrator password. Every change is in Undo History.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .task(id: model.domain) { await model.refresh() }
    }
}

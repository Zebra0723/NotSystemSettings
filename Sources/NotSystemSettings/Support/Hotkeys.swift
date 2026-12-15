import AppKit
import Carbon.HIToolbox
import NSSCore

/// System-wide hotkeys via Carbon RegisterEventHotKey (no Accessibility permission needed).
@MainActor
final class HotkeyCenter {
    static let shared = HotkeyCenter()
    private var refs: [EventHotKeyRef] = []
    private var actions: [UInt32: () -> Void] = [:]
    private var nextID: UInt32 = 1
    private var installed = false
    private(set) var conflicts: [String] = []

    private func install() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            let id = hk.id
            DispatchQueue.main.async { MainActor.assumeIsolated { HotkeyCenter.shared.fire(id) } }
            return noErr
        }, 1, &spec, nil, nil)
    }

    private func fire(_ id: UInt32) { actions[id]?() }

    private func register(_ hk: Hotkey, name: String, _ action: @escaping () -> Void) {
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: OSType(0x4E53_5353), id: nextID) // 'NSSS'
        let status = RegisterEventHotKey(hk.keyCode, hk.modifiers, id, GetApplicationEventTarget(), 0, &ref)
        if status == noErr, let ref {
            refs.append(ref)
            actions[nextID] = action
        } else {
            conflicts.append("\(hk.display) (\(name)) is already used by another app")
        }
        nextID += 1
    }

    func reload(_ app: AppModel) {
        install()
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []; actions = [:]; conflicts = []
        for mode in app.config.modes {
            guard let hk = mode.hotkey else { continue }
            let id = mode.id
            register(hk, name: mode.name) {
                guard let m = AppModel.shared.config.modes.first(where: { $0.id == id }) else { return }
                Task { await AppModel.shared.toggle(m) }
            }
        }
        if let hk = app.config.paletteHotkey {
            register(hk, name: "Command palette") {
                AppDelegate.showMainWindow()
                AppModel.shared.showPalette = true
            }
        }
        if !conflicts.isEmpty { app.info("Hotkey conflicts", conflicts.joined(separator: "\n")) }
    }

    // MARK: Conversion helpers for the recorder

    static func carbonModifiers(_ f: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if f.contains(.command) { m |= UInt32(cmdKey) }
        if f.contains(.shift) { m |= UInt32(shiftKey) }
        if f.contains(.option) { m |= UInt32(optionKey) }
        if f.contains(.control) { m |= UInt32(controlKey) }
        return m
    }

    static func display(_ f: NSEvent.ModifierFlags, key: String) -> String {
        var s = ""
        if f.contains(.control) { s += "⌃" }
        if f.contains(.option) { s += "⌥" }
        if f.contains(.shift) { s += "⇧" }
        if f.contains(.command) { s += "⌘" }
        return s + key.uppercased()
    }

    static func keyName(_ e: NSEvent) -> String {
        switch Int(e.keyCode) {
        case kVK_Space: return "Space"
        case kVK_Return: return "↩"
        case kVK_Escape: return "⎋"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        default: return e.charactersIgnoringModifiers ?? "?"
        }
    }
}

import SwiftUI
import AppKit
import NSSCore

@main
struct NotSystemSettingsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var model = AppModel.shared

    init() {
        // Build-script hook: `NotSystemSettings --export-icon <dir>` writes the .iconset and exits
        // before any window, menu bar item or config is created.
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--export-icon"), i + 1 < args.count {
            AppIconRenderer.exportIconset(to: args[i + 1])
            exit(0)
        }
    }

    var body: some Scene {
        Window("NotSystemSettings", id: "main") {
            RootView()
                .environmentObject(model)
                .frame(minWidth: Theme.sidebarMinWidth + Theme.detailMinWidth, minHeight: 500)
        }
        .defaultSize(width: Theme.windowSize.width, height: Theme.windowSize.height)
        .commands {
            CommandGroup(after: .textEditing) {
                Button("Command Palette…") { model.showPalette = true }
                    .keyboardShortcut("k", modifiers: .command)
            }
            CommandGroup(after: .toolbar) {
                Button("Back") { model.goBack() }.keyboardShortcut("[", modifiers: .command)
                Button("Forward") { model.goForward() }.keyboardShortcut("]", modifiers: .command)
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Undo Last Change") {
                    if let e = model.history.first(where: { !$0.undone && $0.source != "Undo" }) { Task { await model.undo(e) } }
                }
                .keyboardShortcut("z", modifiers: [.command, .option])
            }
        }

        MenuBarExtra {
            MenuBarView()
                .environmentObject(model)
        } label: {
            MenuBarLabel()
                .environmentObject(model)
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.applicationIconImage = AppIconRenderer.render(size: 512)
        Task { @MainActor in
            let app = AppModel.shared
            HotkeyCenter.shared.reload(app)
            await app.refreshValues()
            ScreenshotWatcher.shared.configure(app)
            await app.verifyIfNeeded()
            CometModel.shared.start()
            ServerModel.shared.start()
            await TailscaleModel.shared.refresh()
            await UsersModel.shared.refresh()
            app.info("NotSystemSettings started", app.osBuild)
        }
    }

    /// Keep running in the menu bar when the window is closed.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    @MainActor static func showMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        if let w = NSApp.windows.first(where: { $0.identifier?.rawValue == "main" || $0.title == "NotSystemSettings" }) {
            w.makeKeyAndOrderFront(nil)
        } else {
            OpenWindowBridge.open?()
        }
    }
}

/// Lets non-SwiftUI code (hotkeys) open the main window via SwiftUI's openWindow.
enum OpenWindowBridge {
    @MainActor static var open: (() -> Void)?
}

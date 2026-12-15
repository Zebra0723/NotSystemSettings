import AppKit
import ServiceManagement
import NSSCore

// MARK: - Launch at login

enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }
    static var statusText: String {
        switch SMAppService.mainApp.status {
        case .enabled: return "On"
        case .notRegistered: return "Off"
        case .requiresApproval: return "Needs approval in System Settings → General → Login Items"
        case .notFound: return "Unavailable (run the app from /Applications as a bundled .app)"
        @unknown default: return "Unknown"
        }
    }

    static func set(_ on: Bool) throws {
        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }
}

// MARK: - App icon

/// Our icon = the System Settings icon, same colours, transformed (upside down by default — see Theme).
enum AppIconRenderer {
    static func systemSettingsIcon() -> NSImage {
        for path in ["/System/Applications/System Settings.app", "/System/Applications/System Preferences.app"]
            where FileManager.default.fileExists(atPath: path) {
            return NSWorkspace.shared.icon(forFile: path)
        }
        return NSImage(systemSymbolName: "gearshape.fill", accessibilityDescription: nil) ?? NSImage()
    }

    static func render(size: CGFloat) -> NSImage {
        let src = systemSettingsIcon()
        let img = NSImage(size: NSSize(width: size, height: size))
        img.lockFocus()
        if let ctx = NSGraphicsContext.current?.cgContext {
            ctx.interpolationQuality = .high
            ctx.translateBy(x: size / 2, y: size / 2)
            switch Theme.appIconTransform {
            case .upsideDown: ctx.rotate(by: .pi)
            case .mirrored: ctx.scaleBy(x: -1, y: 1)
            case .rotated90: ctx.rotate(by: .pi / 2)
            case .mirroredAndUpsideDown: ctx.scaleBy(x: -1, y: 1); ctx.rotate(by: .pi)
            }
            ctx.translateBy(x: -size / 2, y: -size / 2)
        }
        src.draw(in: NSRect(x: 0, y: 0, width: size, height: size), from: .zero, operation: .sourceOver, fraction: 1)
        img.unlockFocus()
        return img
    }

    /// `NotSystemSettings --export-icon <dir>` writes an .iconset for the build script.
    static func exportIconset(to dir: String) {
        let fm = FileManager.default
        try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for base in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let px = CGFloat(base * scale)
                let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
                let image = render(size: px)
                guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                      let png = rep.representation(using: .png, properties: [:]) else { continue }
                try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name))
            }
        }
    }
}

// MARK: - Screenshot tidy

/// Watches the screenshot folder and moves new screenshots into <root>/YYYY-MM-DD/.
@MainActor
final class ScreenshotWatcher {
    static let shared = ScreenshotWatcher()
    private var source: DispatchSourceFileSystemObject?
    private var fd: Int32 = -1
    private var known: Set<String> = []
    private(set) var watchedFolder: String?
    private(set) var root: String?

    func configure(_ app: AppModel) {
        stop()
        guard app.config.screenshotTidy.enabled else { return }
        let loc = (app.values["shot.location"]?.stringValue ?? "~/Desktop")
        let folder = (loc as NSString).expandingTildeInPath
        let dest = app.config.screenshotTidy.destinationRoot.isEmpty
            ? (folder as NSString).appendingPathComponent("Screenshots")
            : (app.config.screenshotTidy.destinationRoot as NSString).expandingTildeInPath
        watchedFolder = folder
        root = dest
        known = Set((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [])
        fd = open(folder, O_EVTONLY)
        guard fd >= 0 else { app.info("Screenshot tidy: can't watch \(folder)"); return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
        src.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.scan() }
        }
        src.setCancelHandler { [fd] in close(fd) }
        source = src
        src.resume()
        app.info("Screenshot tidy watching \(folder) → \(dest)")
    }

    func stop() {
        source?.cancel()
        source = nil
        fd = -1
    }

    private func scan() {
        guard let folder = watchedFolder, let root else { return }
        let now = Set((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [])
        let new = now.subtracting(known)
        known = now
        let app = AppModel.shared
        let prefix = app.values["shot.name"]?.stringValue ?? "Screenshot"
        for name in new where ScreenshotTidy.isScreenshot(name, prefix: prefix) {
            let from = (folder as NSString).appendingPathComponent(name)
            // Wait until macOS has finished writing (and the floating thumbnail has gone).
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
                guard FileManager.default.fileExists(atPath: from) else { return }
                let to = ScreenshotTidy.destination(for: from, root: root, date: Date())
                guard !FileManager.default.fileExists(atPath: to) else { return }
                Task { await app.perform(.moveItems([MovePair(from: from, to: to)]), title: "Tidy \(name)", source: "Screenshot Tidy") }
            }
        }
    }
}

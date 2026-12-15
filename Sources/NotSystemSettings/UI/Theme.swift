import SwiftUI

/// ─────────────────────────────────────────────────────────────────────────────
///  THEME — restyle the whole app from here.
///
///  The window itself uses native macOS components (NavigationSplitView, grouped
///  Form, switch toggles, menu pickers) so it automatically matches the current
///  System Settings look, including on macOS 27. Everything that is custom-drawn
///  (sidebar icon tiles, header cards, status dots, the app icon) reads from here.
/// ─────────────────────────────────────────────────────────────────────────────
enum Theme {
    // MARK: Window
    static let windowSize = CGSize(width: 715, height: 680)
    static let sidebarWidth: CGFloat = 215
    static let sidebarMinWidth: CGFloat = 190
    static let detailMinWidth: CGFloat = 480

    // MARK: Sidebar icon tiles
    enum IconStyle { case clear, tinted, coloured }
    /// `.clear` = grey glass tiles with white glyphs, like the screenshots (macOS 26/27 "Clear" icons).
    static let iconStyle: IconStyle = .clear
    static let sidebarIconSize: CGFloat = 22
    static let sidebarIconCorner: CGFloat = 6
    static let headerIconSize: CGFloat = 64

    /// Per-section tint, used when iconStyle is `.tinted` or `.coloured`.
    static func tint(for pane: Pane) -> Color {
        switch pane {
        case .settings(let c):
            switch c {
            case .dock: return .gray
            case .finder: return .blue
            case .screenshots: return .gray
            case .keyboard: return .gray
            case .animations: return .purple
            case .hotCorners: return .indigo
            case .menuBar: return .gray
            case .misc: return .gray
            }
        case .modes: return .indigo
        case .users, .services: return .blue
        case .comet: return .orange
        case .server, .tailscale: return .teal
        case .downloads, .caches, .loginItems, .screenshotTidy: return .gray
        case .history, .activity: return .gray
        case .preferences: return .gray
        }
    }

    static func tileFill(for pane: Pane) -> AnyShapeStyle {
        switch iconStyle {
        case .clear:
            return AnyShapeStyle(LinearGradient(colors: [Color(white: 0.62), Color(white: 0.48)], startPoint: .top, endPoint: .bottom))
        case .tinted:
            return AnyShapeStyle(tint(for: pane).opacity(0.85).gradient)
        case .coloured:
            return AnyShapeStyle(tint(for: pane).gradient)
        }
    }
    static let tileGlyph = Color.white
    static let tileStroke = Color.white.opacity(0.25)

    // MARK: Status colours
    static let ok = Color.green
    static let warn = Color.orange
    static let bad = Color.red
    static let idle = Color.secondary

    // MARK: Type
    static let headerTitle = Font.system(size: 26, weight: .bold)
    static let headerBlurb = Font.system(size: 13)
    static let mono = Font.system(.caption, design: .monospaced)

    // MARK: App icon
    /// How the System Settings icon is transformed to make ours: same colours, obviously different.
    enum IconTransform { case upsideDown, mirrored, rotated90, mirroredAndUpsideDown }
    static let appIconTransform: IconTransform = .upsideDown
    /// Menu bar glyph.
    static let menuBarSymbol = "gearshape.2"
}

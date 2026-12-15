import SwiftUI
import NSSCore

enum Pane: Hashable, Identifiable {
    case settings(SettingCategory)
    case modes
    case users, services
    case comet
    case server, tailscale
    case downloads, caches, loginItems, screenshotTidy
    case history, activity
    case preferences

    var id: String { key }

    var key: String {
        switch self {
        case .settings(let c): return "settings.\(c.rawValue)"
        default: return String(describing: self)
        }
    }

    var title: String {
        switch self {
        case .settings(let c): return c.title
        case .modes: return "Modes"
        case .users: return "Mac Users"
        case .services: return "Background Services"
        case .comet: return "Comet"
        case .server: return "Server"
        case .tailscale: return "Tailscale"
        case .downloads: return "Downloads Cleanup"
        case .caches: return "Caches"
        case .loginItems: return "Login Items"
        case .screenshotTidy: return "Screenshot Tidy"
        case .history: return "Undo History"
        case .activity: return "Activity Log"
        case .preferences: return "General"
        }
    }

    var symbol: String {
        switch self {
        case .settings(let c): return c.symbol
        case .modes: return "moon.circle.fill"
        case .users: return "person.2.fill"
        case .services: return "gearshape.2.fill"
        case .comet: return "bubble.left.and.text.bubble.right.fill"
        case .server: return "server.rack"
        case .tailscale: return "point.3.connected.trianglepath.dotted"
        case .downloads: return "arrow.down.circle.fill"
        case .caches: return "internaldrive.fill"
        case .loginItems: return "power.circle.fill"
        case .screenshotTidy: return "photo.stack.fill"
        case .history: return "clock.arrow.circlepath"
        case .activity: return "list.bullet.rectangle.portrait.fill"
        case .preferences: return "gearshape.fill"
        }
    }

    var blurb: String {
        switch self {
        case .settings(let c): return c.blurb
        case .modes: return "Ordered lists of actions you can switch on and off. Turning a mode off restores everything it changed."
        case .users: return "Every account on this Mac, its real memory use (same as Activity Monitor) and a per-user Diet."
        case .services: return "Launch agents and daemons per user, with status, PID and memory. Enable or disable with undo."
        case .comet: return "Your iMessage assistant running in its own macOS account."
        case .server: return "Health and tmux sessions on your Linux server over Tailscale SSH."
        case .tailscale: return "Status, peers and exit node for this Mac."
        case .downloads: return "Find old files in Downloads, grouped by type and size, and move them to the Trash."
        case .caches: return "Per-app cache sizes in ~/Library/Caches. Cleared caches go to the Trash."
        case .loginItems: return "What starts when you log in, and where to change it."
        case .screenshotTidy: return "Automatically move new screenshots into dated folders."
        case .history: return "Every change this app made, with before and after values. Anything can be undone."
        case .activity: return "Every action and its result."
        case .preferences: return "Launch at login, dry-run, power-user preview, configuration and verification."
        }
    }

    /// Sidebar groups, in System Settings style.
    static let groups: [[Pane]] = [
        [.modes, .users, .services],
        SettingCategory.allCases.map { .settings($0) },
        [.comet, .server, .tailscale],
        [.downloads, .caches, .loginItems, .screenshotTidy],
        [.history, .activity, .preferences],
    ]

    static var all: [Pane] { groups.flatMap { $0 } }
}

/// Grey squircle tile with a white glyph — the System Settings sidebar look.
struct SidebarIcon: View {
    let pane: Pane
    var size: CGFloat = Theme.sidebarIconSize
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * Theme.sidebarIconCorner / Theme.sidebarIconSize, style: .continuous)
                .fill(Theme.tileFill(for: pane))
                .overlay(RoundedRectangle(cornerRadius: size * Theme.sidebarIconCorner / Theme.sidebarIconSize, style: .continuous)
                    .strokeBorder(Theme.tileStroke, lineWidth: 0.5))
            Image(systemName: pane.symbol)
                .font(.system(size: size * 0.55, weight: .medium))
                .foregroundStyle(Theme.tileGlyph)
        }
        .frame(width: size, height: size)
    }
}

/// The big centred card at the top of a pane (like "General" in System Settings).
struct HeaderCard: View {
    let pane: Pane
    var body: some View {
        Section {
            VStack(spacing: 8) {
                SidebarIcon(pane: pane, size: Theme.headerIconSize)
                    .shadow(color: .black.opacity(0.15), radius: 3, y: 1)
                Text(pane.title).font(Theme.headerTitle)
                Text(pane.blurb)
                    .font(Theme.headerBlurb)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
        }
    }
}

struct StatusDot: View {
    let color: Color
    var size: CGFloat = 9
    var body: some View { Circle().fill(color).frame(width: size, height: size) }
}

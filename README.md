# NotSystemSettings

A personal macOS settings app for **my** Mac and setup. It looks like System Settings, ships with a menu bar mini app, and is built locally with free signing. It covers:

- **Mac**: hidden `defaults` settings. Each one shows its current value and default, and can be reset.
- **Modes**: ordered actions you can switch on and off. Turning a mode off restores exactly what it changed.
- **Mac Users**: real per-user memory, matching Activity Monitor. Also a per-user **Diet** and a background services manager.
- **Comet**: status, memory, uptime and a live log tail for the iMessage assistant, plus a Restart button.
- **Server**: health and tmux sessions over Tailscale SSH, plus a Tailscale exit-node panel.
- **Maintenance**: Downloads cleanup, caches, login items and screenshot tidy.
- **Everywhere**: ⌘K command palette, undo history for every change, activity log, global dry-run and power-user preview.

> Safety rules baked in:
> - Nothing is ever deleted; files only go to the Trash, and undo puts them back.
> - System and SIP-protected paths are refused in code (`PathSafety`).
> - The service keep-list can never be disabled. This is enforced in the planner, the command builder and the UI.
> - Destructive actions (killing a tmux session, force log-out, restarting Comet, trashing files) always ask first. The two worst ones need you to type the name.

---

## 1. Requirements

- macOS 27 on Apple silicon. It also runs on macOS 14 and later.
- Xcode, or the Xcode Command Line Tools with Swift 5.9 or newer. Run `xcode-select --install` if you don't have them.
- No paid developer account. The build is ad-hoc signed for free.

## 2. Build, install, run

```bash
git clone <this repo> NotSystemSettings && cd NotSystemSettings
./scripts/build-app.sh --install     # runs tests, builds, signs, asks before copying to /Applications
open /Applications/NotSystemSettings.app
```

- `./scripts/build-app.sh` on its own builds `build/NotSystemSettings.app` without installing it.
- To sign with your free Apple ID "Personal Team" certificate instead of ad-hoc signing: `SIGN_IDENTITY="Apple Development: you@example.com (TEAMID)" ./scripts/build-app.sh`.
- **First launch:** if Gatekeeper complains, right-click the app → **Open**, or go to System Settings → Privacy & Security → **Open Anyway**.
- To work on it in Xcode, open `Package.swift` in Xcode and choose the `NotSystemSettings` scheme. When run from Xcode, it isn't a bundled `.app`, so launch at login shows "Unavailable".

### Permissions macOS will ask for

| Permission | Why | Where |
|---|---|---|
| Automation → System Events | dark mode, wallpaper, quit/hide apps, window positions, log out | prompt on first use |
| Automation → Terminal | "Open in Terminal" for tmux | prompt on first use |
| **Accessibility** | arranging windows (Deep Work) | System Settings → Privacy & Security → Accessibility → add NotSystemSettings |
| Administrator password | time zone, other users' services, Comet restart, reading `sfltool dumpbtm` | one prompt per batch |

## 3. First-run setup assistant

The setup assistant opens on first launch. You can reopen it from the account row at the top of the sidebar, from **General → Setup Assistant**, or from ⌘K → "setup". It asks for:

| Value | Used by |
|---|---|
| Comet user, process match, **log file path**, **restart command** | Comet |
| Server **host** (Tailscale name/IP), **SSH user**, port, identity file | Server |
| **UK exit node** | India Mode |
| **Dev apps** to open and arrange; **distraction apps** to quit | Deep Work |

Everything is stored in `~/Library/Application Support/NotSystemSettings/config.json`. **General → Export / Import** backs it up or moves it between Macs. An import first saves a backup of the current config.

## 4. Focus: the two Shortcuts you need to create

macOS has no public API for Focus, so modes run two Shortcuts. Their names are configurable in **General → Focus shortcuts**.

1. Open **Shortcuts** → **File → New Shortcut**, and name it exactly **`NSS Focus On`**.
2. Add the action **Set Focus**. Choose **Do Not Disturb** (or your Work focus), set it to **Turn On**, until **Turned Off**.
3. Make a second shortcut, **`NSS Focus Off`**, with **Set Focus** → **Turn Off**.
4. Check it: **Modes → Focus via Shortcuts** shows ✓ Found for both, and the **Test** buttons should toggle Focus.

"Silence notifications" in a mode is the same thing: it turns Focus on.

## 5. Tailscale CLI path

The app looks in this order:

1. The custom path in **General → Tailscale**, if you set one.
2. `/Applications/Tailscale.app/Contents/MacOS/Tailscale`. This is the App Store and standalone app, and the binary is the CLI.
3. `/opt/homebrew/bin/tailscale` (Homebrew).
4. `/usr/local/bin/tailscale`.

To check on your Mac: `ls -l /Applications/Tailscale.app/Contents/MacOS/Tailscale; which tailscale`. The app uses `tailscale status --json` to read status and `tailscale set --exit-node=<name>` to switch. An empty name turns the exit node off. Set the UK node in the setup assistant or under **General → Tailscale**.

## 6. SSH setup (server panel)

The app uses `/usr/bin/ssh -o BatchMode=yes`, so **key auth must work without a prompt**.

```bash
ssh-keygen -t ed25519 -C "notsystemsettings"          # skip if you already have a key
ssh-copy-id <user>@<server-tailscale-name>
ssh <user>@<server-tailscale-name> 'echo ok; tmux ls'   # must not ask for a password
```

- If your key has a passphrase, add it to the agent and keychain: `ssh-add --apple-use-keychain ~/.ssh/id_ed25519`.
- An `~/.ssh/config` entry also works. Just put its Host alias in the Host field.
- Health reads `/proc/loadavg`, `/proc/meminfo`, `df` and `/proc/uptime`, so the server must be Linux.
- **Open in Terminal** runs `ssh -t user@host 'tmux attach -t <session>'` in Terminal.
- **Kill** asks you to type the session name first.
- **Test Connection** in the setup assistant checks everything above.

## 7. Comet config

| Field | Default | Notes |
|---|---|---|
| macOS user | `cometai-by-dailyos` | Comet's own account |
| Process match | `bun` | Matched against the full command line of that user's processes. Use `/regex/` for a regex, e.g. `/bun run .*index/` |
| Log file | — | Live tail needs read access. If the file is only readable by the Comet user, use "Read Once with Administrator", or make the log group-readable or move it to `/Users/Shared` |
| Restart command | — | e.g. `launchctl kickstart -k gui/<comet-uid>/<label>` or `cd ~/comet && bun run restart` |
| Run restart as Comet user | on | Runs `sudo -u <user> -i /bin/sh -c '<cmd>'` through the admin prompt |

"Last activity" is the newest timestamp found in the log (ISO-8601 or `YYYY-MM-DD HH:MM:SS`). If there isn't one, it falls back to the log's modification time.

## 8. Restyling: `Sources/NotSystemSettings/UI/Theme.swift`

The window is built from native SwiftUI parts: `NavigationSplitView`, a sidebar list with search, grouped `Form` cards, switch toggles and menu pickers. That means it tracks System Settings' look on each macOS release automatically. Everything custom-drawn reads from `Theme`:

- `iconStyle`: `.clear` (grey glass tiles, like the reference screenshots), `.tinted`, or `.coloured`.
- `tint(for:)`: the colour for each section.
- `sidebarWidth`, `windowSize`, `headerIconSize` and the font settings.
- `appIconTransform`: our icon *is* the System Settings icon, transformed. The default `.upsideDown` keeps the same colours but is obviously different. Other options are `.mirrored`, `.rotated90` and `.mirroredAndUpsideDown`. Rebuild to regenerate `AppIcon.icns`.
- `menuBarSymbol`: the menu bar glyph.

## 9. How it works

```
Sources/NSSCore/            Foundation-only logic (builds + tests on macOS and Linux)
  Shell/                    ShellCommand, Executor (dry-run, preview, admin batching), AdminBatch, activity log
  Settings/                 DefaultsValue/Key/Commands, SettingsCatalog (all hidden settings), SettingVerifier
  Undo/                     ChangeAction (every change type + exact inverse), HistoryStore
  Modes/                    Mode, ModeStep, ModeEngine (capture → apply → restore), SystemDriver (+ live driver)
  Users/                    Memory (top footprint parser), Launchctl parsers/commands, KeepList, Diet planner
  Integrations/             Tailscale, Server (SSH/tmux), Comet
  Maintenance/              PathSafety, FileScanner, ScreenshotTidy, BTM parser
  Config/                   AppConfig (JSON, tolerant decoding), ConfigStore, Palette search
Sources/NotSystemSettings/  SwiftUI app + MenuBarExtra
Tests/NSSCoreTests/         Unit tests
```

- **Command runner.** Every command is a `ShellCommand` that goes through `Executor`.
  - Read-only commands always run.
  - Mutating commands are skipped in **dry-run** (logged as such) and shown first when **power-user preview** is on (Run / Cancel).
  - Consecutive admin commands are joined into **one** `osascript … with administrator privileges` call, so you get one password prompt. Each command's exit code is parsed back out.
- **Undo.** Before any change, the app reads the current state. The change is stored as a `ChangeAction` with before, after, the exact commands and a timestamp. Every action type has an exact inverse:
  - `defaults` write ↔ write back or delete
  - launchctl disable ↔ enable
  - dark mode, time zone, wallpaper, exit node, app running/hidden/quit, window frame, extra clock and Focus all restore their previous value
  - a Trash move ↔ move back
  - a Dock spacer ↔ the Dock domain snapshot is restored
  - **Undo History** is searchable.
- **Modes.**
  - Activating a mode captures the "before" state for each step, applies it, and saves the record to `active-modes.json`, so a mode can still be turned off correctly after a relaunch.
  - Deactivating restores in reverse order.
  - If two active modes touch the same thing (say both turn Focus on), the one turned off first leaves that state alone and hands its "before" value to the other mode. So the last one off restores the true original.
  - Each step has a "Restore when off" checkbox.
- **Verification.** On first launch, and again whenever the macOS build changes, each setting does a read/write round-trip that leaves your value unchanged. Only settings that pass are shown. You can re-run it from General, and a right-click → **Hide** removes any setting that "works" but has no visible effect.
- **Memory.** `top -l 1 -stats pid,uid,mem,command`. On modern macOS, the MEM column is the process's **physical footprint**, the same figure as Activity Monitor's Memory column. It is summed per UID. The app never sums RSS, which counts shared pages once per process and overstates usage.
- **Diet.**
  1. A dry-run list shows the categories and the keep-list matches, which are locked.
  2. Applying it runs `launchctl asuser <uid> sudo -u <user> launchctl disable gui/<uid>/<label>` *inside that user's session*, all under one admin prompt.
  3. If that fails, it retries with `launchctl disable gui/<uid>/<label>` as root.
  4. If that still fails (for example the `125: Domain does not support specified action` error from a stuck session), it shows the exact commands to paste while logged in as that user.
  5. It then verifies the result with `launchctl print-disabled gui/<uid>`.
  6. Next comes a guided log-out: polite for you; for another user it requires typing their username.
  7. "Measure Now" records memory after the diet, and **Undo Diet** re-enables exactly what that diet disabled.

## 10. Testing

```bash
swift test
```

The 54 unit tests cover:

- Command builders: `defaults`, admin batching and parsing, launchctl in both its own-session and fallback forms, SSH/tmux with injection refusal, the Comet restart, and every `ChangeAction` type.
- Undo: the inverse of every action type, double inverse = identity, and apply + undo restores the world.
- Modes: turning each default mode on and then off restores the **exact** previous state. Also covered: overlapping modes in both orders, Focus running "off" exactly once, failures, disabled steps, and the restore-on-off flag.
- Keep-list: every keep-list item is protected and can never be disabled through any path. The planner never selects them, even from a tampered plan.
- Memory parsing: top/ps/dscl output, size suffixes, per-user aggregation from footprint, and elapsed-time parsing.
- Parsers: launchctl print and print-disabled, Tailscale JSON, server health, tmux, BTM, Comet logs.
- Path safety, palette search, and config decoding with missing keys.

**Dry-run mode** is in General, the ⌘K palette, and the toolbar badge. When it's on, every mutating command is shown and logged instead of run.

## 11. Manual QA checklist (things unit tests can't cover)

Run these once after installing, and again after each macOS update.

**App and look**
- [ ] The window matches System Settings: sidebar search, grouped cards, ‹ › buttons, header card on each pane.
- [ ] The app icon is the System Settings icon upside down, in the Dock and Finder.
- [ ] Closing the window leaves the menu bar item running. ⌘K works in the window, and ⌥⌘K works system-wide.
- [ ] **General → Open at login** shows "On". After a log out and back in, the menu bar item is there.
- [ ] Export the config, change something, import it again: the value comes back and a backup file appears.

**Mac settings** (for each category)
- [ ] Toggle Dock auto-hide → relaunch prompt → the Dock auto-hides. Reset to default → it stops auto-hiding. Undo in History works.
- [ ] Finder: hidden files, path bar, status bar and POSIX title each visibly change after the Finder relaunch.
- [ ] Screenshots: change the location, format, shadow, prefix and thumbnail, take a ⌘⇧4 screenshot, and check the result.
- [ ] Keyboard repeat and delay apply in a newly opened app. Press-and-hold off makes holding `e` repeat it.
- [ ] Animations: changes to resize speed, Quick Look and Mission Control are visible.
- [ ] Hot corners: the bottom-right corner set to Lock Screen works.
- [ ] Menu bar: 24-hour and seconds show up after the ControlCenter relaunch. Spacing applies after a log out.
- [ ] Misc: Save dialogs open expanded. A new TextEdit document is plain text.
- [ ] Add a Dock spacer → it appears → Undo restores the previous Dock.
- [ ] Power-user preview on → any change shows the exact command → Cancel runs nothing.
- [ ] Dry-run on → changes are only logged; the Activity log shows `[Dry run]`.

**Modes**
- [ ] Deep Work: Focus turns on, the distraction apps quit, the dev apps open and get arranged. Turning it off brings back the apps and the previous Focus state, and quits the dev apps if they weren't open before.
- [ ] Presentation: desktop icons are hidden, the wallpaper goes plain, Focus is on. Turning it off restores the original wallpaper and icons.
- [ ] India Mode: the time zone becomes Asia/Kolkata (admin prompt), a UK clock appears in the menu bar, and the exit node is the UK node. Turning it off restores all three.
- [ ] Night: dark mode and Focus on. Turning it off brings back light mode.
- [ ] Night on → Presentation on → Night off: Focus stays on. Presentation off: Focus turns off.
- [ ] Each hotkey (⌃⌥⌘D/P/I/N) toggles its mode, and the menu bar toggles reflect the state.
- [ ] Quit the app with a mode on, relaunch, turn the mode off: everything is still restored.

**Users and memory**
- [ ] For every logged-in user, the per-user total is within ±5% of the sum of Activity Monitor's Memory column for that user. Use View → All Processes and sort by User.
- [ ] A user who logged in less than 10 minutes ago shows the "reads high" note.
- [ ] Diet on the Comet user: the dry-run list shows the keep-list items as locked; apply needs one admin prompt; print-disabled verification is all ✓; after a log out and back in, "Measure Now" shows less memory; Undo Diet re-enables the services.
- [ ] Force that user's session into a bad state: you get clear instructions with the manual commands.
- [ ] Background Services: keep-list rows can't be switched off; disabling a third-party agent can be undone from History.

**Comet, server, Tailscale**
- [ ] Comet shows Running with the right PID, memory and uptime; the log tails live; Restart (after confirming) restarts it and the PID changes.
- [ ] Server: the health numbers match `uptime` / `free -h` / `df -h /` on the server; Peek shows the last 100 lines; Open in Terminal attaches; Kill needs the typed name.
- [ ] Tailscale: the peers' online/offline state matches the Tailscale app; switching the exit node from the menu bar works, and so does "No exit node".

**Maintenance**
- [ ] Downloads: items older than N days are grouped by type and sorted by size; Move to Trash puts them in the Trash; Undo puts them back where they were.
- [ ] Caches: the sizes look right; clearing a quit app's cache moves the folder to the Trash.
- [ ] Login Items: the "Open at Login" list matches System Settings; the deep link opens the right pane; the admin "Read Full List" shows the background items.
- [ ] Screenshot tidy on: a new screenshot moves into `Screenshots/YYYY-MM-DD/` after about 6 seconds, and Undo moves it back.

## 12. Known limits

- macOS has no public API for Focus. That's why the Shortcuts are needed, and why "Focus state" means "last set by this app".
- Login and background items belonging to other apps can only be changed in System Settings. The app deep-links you there.
- Setting verification proves a value reads and writes correctly. Whether macOS still *acts* on a key is covered by the manual QA list; hide any setting that doesn't.
- The SwiftUI app was written against the macOS 14+ SDK APIs. If a newer SDK deprecates something, the compiler will say so.

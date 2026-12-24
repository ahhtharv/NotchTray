# NotchTray

> **Status:** macOS Beta (`v1.0.0-beta.1`) — ready for testing on Apple Silicon Macs.

A free, open-source, temporary file shelf tucked right inside your MacBook notch (and shown as a clean floating pill on external or non-notch monitors).

Gather scattered files from different folders, Spaces, browser tabs, and apps, carry them with zero clutter, offload them together — **drag, ZIP, copy, AirDrop, or reveal a temporary folder for stubborn upload dialogs** — and let the tray clean up after itself.

**One job, done cleanly:** no music players, no calendars, no subscriptions, no accounts, and 100% local on your Mac.

---

## Requirements

- **macOS 14 (Sonoma) or later**
- **Apple Silicon Mac (M1, M2, M3, M4, or M5)**

---

## Installation (Beta)

### Option 1: Download the `.dmg` Installer

1. Open the **Releases** page on this repository and download `NotchTray-1.0.0.dmg` from the latest beta release.
2. Double-click `NotchTray-1.0.0.dmg` and drag **NotchTray** into your **Applications** folder.
3. **First-launch security note (important):** Because this is a free open-source build without a paid Apple developer certificate, macOS will block it the first time you open it. To allow it once:
   - **Easy way:** Try opening NotchTray, then go to **System Settings → Privacy & Security**, scroll down to the NotchTray message, and click **Open Anyway**.
   - **Terminal alternative:** Run this one command after moving the app to Applications:
     ```bash
     xattr -cr /Applications/NotchTray.app
     ```
4. Launch **NotchTray** once from **Applications** so macOS automatically registers **Right-click → Services → Send to NotchTray** in Finder.

### Option 2: One-Line Homebrew Install

Install NotchTray directly with Homebrew (automatically clears the macOS first-launch security warning):

```bash
brew install --cask ahhtharv/notchtray/notchtray
```

Then launch **NotchTray** once from **Applications** so macOS registers **Right-click → Services → Send to NotchTray** in Finder. *(The cask recipe is also kept at [homebrew/notchtray.rb](./homebrew/notchtray.rb).)*

---

## How to Use NotchTray

### 1. Add Files & Captures

- **Drag to the notch:** Grab any file, folder, screenshot, web image, or text snippet and drag it up to the MacBook notch (or top-center pill on external displays). The tray wakes up immediately and stays open for **5 seconds** after you drop so you can switch to another app.
- **Summon at your cursor while dragging (`⌥⌥`):** Double-tap the `Option` key while dragging files so you don't have to pull them all the way to the top of the screen. After you drop, the floating tray smoothly fades out and reopens docked at the notch.
- **Global shortcut (`⌥Space`):** Open or close the tray from anywhere.
- **Paste from clipboard:** Press `⌘V` while the tray is open, or `⌥⇧V` from anywhere.
- **Finder right-click:** Select one or more files in Finder and choose **Right-click → Services → Send to NotchTray**.
- **Drop onto the app icon:** Drop files directly onto `NotchTray.app`.

### 2. Organize & Preview

- **Select a subset:** `⌘`-click to toggle individual items, `⇧`-click to select a range, `⌘A` to select all, or click any blank space inside the tray (or a plain click on a selected card) to deselect.
- **Quick Look (`Space`):** Press `Space` on any file to preview it natively, or press `Space` / click the **`N files`** badge on a `.zip` card to open a spacious popup viewer with file icons, sizes, and instant search.
- **Rename temporary captures:** Double-click a snippet/image card (or press `↩`) to give it a cleaner filename before sending.
- **Remove a single item:** Click the `×` button on any card or press `⌫`.
- **Pin the tray open:** Click the **Pin** button in the header to stop the tray from auto-closing or auto-clearing until you unpin it.

### 3. Offload Your Files (5 Ways)

- **Drag All / Drag N:** Drag everything (or only your selected items) out in one gesture with a fanned-stack preview. Dragging out a subset dims the sent cards with a green **Sent** badge while keeping the rest ready.
- **Zip All / Zip N:** Pack everything (or just your selection) into a smartly named `.zip` and drop it straight into the tray.
  - Drop more files directly onto a `.zip` card to add them inside.
  - Source cards show an **`In ZIP`** badge — when you drag the `.zip` out, both the archive and its bundled source cards clear cleanly together (with **Undo** available).
- **Copy All (`⌘C`):** Put your items on the clipboard to paste directly into Slack, Discord, Messages, Mail, or other apps.
- **Folder (`⌘⇧G → ⌘V`):** For websites or upload dialogs that reject drag-and-drop, click **Folder** to create a temporary hard-linked folder and copy its path. In the upload dialog, press `⌘⇧G`, paste (`⌘V`), hit Enter, and select all — or click the reveal arrow to open it in Finder.
- **AirDrop:** Click the **AirDrop** button in the header to share all tray items — or only your selected items (`((•)) N`) — in one click. The tray stays open while you pick a recipient and clears sent items once finished.

### 4. Smart Auto-Clear

After you offload items, a **6-second countdown** starts (visible as a progress bar on the pill) before clearing the tray. It pauses automatically while you hover, drag, rename, preview, or keep the tray pinned. Click **Keep** to cancel, or **Undo Clear** if you want your batch back.

---

## Keyboard Shortcuts

| Shortcut | Action |
|---|---|
| `⌥Space` | Open or close the tray |
| `⌥⌥` *(while dragging)* | Summon the tray right at your cursor |
| `⌥⇧V` | Paste clipboard directly into the tray from anywhere |
| `⌘V` | Paste clipboard (when tray is open) |
| `⌘C` | Copy all or selected items out |
| `Space` | Quick Look selected file or inspect `.zip` contents |
| `←` / `→` | Move selection across cards |
| `⌘`-click / `⇧`-click / `⌘A` | Multi-select items (click blank space to deselect) |
| `↩` *(or double-click)* | Inline rename for ephemeral captures |
| `⌫` | Remove selected item(s) |
| `Esc` | Close Quick Look, cancel rename, or dismiss tray |

---

## Full Feature List

### Core Features
1. Zero-copy multi-file staging & single-gesture drag-out
2. Smart auto-clear with ~6-second countdown, hover/drag/rename/pin pause, pill progress bar, **Keep**, and **Undo Clear**
3. Snappy loaded-tray hover (0.08s dwell with expanded invisible hitbox, instant stop detection & upward-flick intent) plus guarded predictive fast-drag wakeup and deliberate ~250ms empty-tray dwell
4. Multi-display support with dynamic floating top-center pill fallback on external and non-notch monitors
5. Mixed-source capture: local files, folders, file promises, web images (PNG, JPEG, WebP, GIF, HEIC, SVG, AVIF), screenshots, and text snippets
6. File-picker staging **Folder** (`⌘⇧G → ⌘V` hard-linked temporary folder + Finder reveal button)
7. Smart on-the-fly **`.zip` bundles** with content-aware naming, **`In ZIP`** source lineage, spacious searchable ZIP Quick Look popup window, and **drop-to-add-to-ZIP** repacking
8. Clipboard bridge (`⌘V` / `⌥⇧V` in, `Copy All` / `⌘C` out)
9. Quick Look (`Space`) & per-item eject (`×` / `⌫`)
10. Multi-select subset drag (`⌘`-click, `⇧`-click, `⌘A`, click blank space to deselect)
11. Global hotkey (`⌥Space`) and double-tap `Option` (`⌥⌥`) mid-drag cursor summon
12. Pin toggle to keep the tray open and pause auto-clear & drag-away retract
13. Missing-file guard & live disk status check
14. Inline rename for temporary captures
15. Partial-offload tracking (dims sent items with a green **Sent** badge)
16. One-click selectable AirDrop (sends all items or selected subset)
17. Finder **Right-click → Services → Send to NotchTray** & drop-onto-app icon

### Polish & Quality-of-Life Details
- **Smart duplicate pulse & twin naming:** Dropping a duplicate pulses its existing card (`"Already in tray"`). Same-name files from different folders (e.g., `ProjectA/logo.png` and `ProjectB/logo.png`) show parent folder hints and export as `logo (ProjectA).png` / `logo (ProjectB).png`.
- **Velocity-gated hover & quiet guards:** Ignores fast horizontal mouse sweeps across the menu bar and stays tucked away while menus are open or during full-screen video.
- **Safe-margin collapse & 5s post-drop linger:** Generous invisible margin + short exit grace prevent accidental closes, and modal states (pin, rename, Quick Look, dragging, zipping, AirDrop) keep the tray open until you're done.
- **Cancel-safe drag-out:** Pressing `Esc` or dropping back onto the tray never marks items as sent or triggers auto-clear. Dragging away smoothly tucks the tray back in.
- **Fanned-stack drag preview:** Custom stacked drag thumbnail with item count badge.
- **Smart auto-naming:** Gives dropped text snippets readable heading-based names with `.json`, `.md`, or `.txt` detection, and keeps clean filenames for web images.
- **Optional haptic feedback:** Subtle Force Touch tick on lock, drop, copy, and summon (toggleable in Settings).
- **Mouse-wheel horizontal scrolling:** Vertical scroll wheels scroll the card strip sideways, with soft edge fade cues when more than 5 items are staged.
- **iCloud cloud-only warning:** Flags un-downloaded iCloud placeholders with a cyan cloud badge so nothing fails silently.
- **Menu bar controls:** Live item count badge, **Pause Hover for 1 Hour** / **Until Resumed**, **Reset Window Position**, **Settings**, and **Launch at Login**.

---

## Caveats, Permissions & Good to Know

- **First-launch security warning:** Because NotchTray is free, open-source, and does not use a paid Apple developer certificate, macOS displays an unverified-developer warning on first launch. Follow Step 3 in [Installation](#installation-beta) once and it won't ask again.
- **Folder permissions:** Normal drag-in and drag-out from **Desktop**, **Documents**, or **Downloads** asks for **zero permissions**. macOS will only prompt once if you explicitly pack protected files into a **ZIP** or temporary **Folder**.
- **100% local & private:** NotchTray makes no network calls, runs no analytics, and requires no accounts. Everything stays on your Mac.
- **Your original files are safe:** Clearing the tray only removes NotchTray's references — it never deletes your original files. Temporary copies created by NotchTray (pasted snippets, web images, temporary `.zip` archives) are cleaned up automatically after clearing, with a 60-second grace window on freshly dragged ZIPs so destination apps finish reading them.
- **iCloud Drive files:** Items showing a cyan cloud badge are stored only in iCloud and haven't been downloaded yet. Download them in Finder before zipping or sharing.
- **Multi-monitor & full-screen behavior:** On non-notch or external monitors, NotchTray appears as a centered pill at the top edge of the screen your cursor is on. It stays tucked away during full-screen video so it won't distract you.
- **Beta software:** This is an early beta release. If you run into a bug, glitch, or awkward edge case, please open an issue on this repository with what happened and your macOS version.

---

## Build from Source

Requires Swift 6 (included with Xcode or Xcode Command Line Tools on macOS 14+):

```bash
# Run core automated tests
swift run NotchTrayCoreTests

# Regenerate the app icon (Resources/AppIcon.icns)
swift scripts/generate_icon.swift

# Build & sign ./dist/NotchTray.app
./scripts/build_app.sh

# Build distributable installer at ./dist/NotchTray-1.0.0.dmg (+ print SHA256)
./scripts/build_dmg.sh

# (Optional, one-time) Create a local signing cert so macOS remembers folder permissions across rebuilds
./scripts/setup_dev_cert.sh

# Launch the built app
open dist/NotchTray.app
```

---

## License

Released under the [MIT License](./LICENSE).

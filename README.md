<div align="center">

<img src="assets/icon.png" alt="NotchDrawer app icon" width="104" height="104">

# NotchDrawer

**A temporary file drawer tucked inside your MacBook notch.**

Gather scattered files from folders, apps, and Spaces. Offload them together — then watch it vanish.

<p>
  <a href="https://github.com/ahhtharv/NotchDrawer/releases/latest/download/NotchDrawer-1.0.0.dmg"><img src="assets/btn-download.svg" alt="Download for macOS (.dmg)" height="42"></a>
  &nbsp;&nbsp;
  <a href="#install-in-10-seconds"><picture><source media="(prefers-color-scheme: dark)" srcset="assets/btn-homebrew-dark.svg"><img src="assets/btn-homebrew-light.svg" alt="Install via Homebrew" height="42"></picture></a>
</p>

<sub>Free &amp; Open Source (MIT) &nbsp;·&nbsp; macOS 14+ &nbsp;·&nbsp; Apple Silicon &nbsp;·&nbsp; 100% Local &amp; Private</sub>

<br><br>

<!-- VIDEO SWAP: Open README.md on GitHub, click Edit, delete the <img> line below, and drag dist/notch_demo_web.mp4 here to activate GitHub's native HD video player. -->
<img src="assets/demo-preview.png" alt="NotchDrawer demo — dragging a web image straight into the MacBook notch alongside staged files" width="820">

<br>

<sub><em>Drag in &nbsp;·&nbsp; Double-tap Option mid-drag &nbsp;·&nbsp; Zip &amp; press Space to peek &nbsp;·&nbsp; Drag out &amp; auto-clear</em></sub>

</div>

---

<div align="center">

## One Job, Done Cleanly

No extra widgets to learn — just gather, carry, offload, and disappear.

</div>

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>📥 Gather from anywhere</h3>
      Drag to the notch, double-tap <kbd>⌥</kbd> <kbd>⌥</kbd> while dragging to bring it to your cursor, paste with <kbd>⌘V</kbd>, or use Finder right-click. Works with files, folders, web images, screenshots, and text snippets.
    </td>
    <td width="50%" valign="top">
      <h3>🚀 5 ways to offload</h3>
      <strong>Drag</strong> all (or just selected items), pack a smart <strong>.zip</strong> with <kbd>Space</kbd> peek and drop-to-add, <strong>Copy All</strong>, one-click <strong>AirDrop</strong>, or open a temporary <strong>Folder</strong> (<kbd>⌘⇧G</kbd> → <kbd>⌘V</kbd>) for stubborn upload popups.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>✨ Vanishes when you're done</h3>
      After sending, a gentle 6-second countdown clears the drawer automatically. Hovering or pinning pauses it, <strong>Keep</strong> cancels it, and <strong>Undo Clear</strong> brings a batch right back — while never deleting your original files.
    </td>
    <td width="50%" valign="top">
      <h3>🤫 Zero clutter, 100% private</h3>
      No music players, calendars, accounts, subscriptions, or internet calls. Everything stays locally on your Mac, and on external monitors it appears as a clean pill at the top center.
    </td>
  </tr>
</table>

---

<div align="center">

## How NotchDrawer Compares

A calm, honest look at where NotchDrawer fits alongside other great Mac tools.

</div>

| What matters | NotchDrawer | Paid File Shelves *(Dropover, Yoink)* | All-in-One Notch Apps *(NotchNook, Boring Notch)* |
|---|---|---|---|
| **Price** | **100% free & open source** | Paid (or wait timer on free tier) | Paid or free |
| **Focus** | **Strictly a quiet file drawer** | File shelf + extras | Music, calendar, widgets & more |
| **Stubborn web upload dialogs** | **Built-in Folder trick (<kbd>⌘⇧G</kbd> → <kbd>⌘V</kbd>)** | Varies / manual drag | Not usually included |
| **On-the-fly ZIP + peek** | **Smart ZIP, searchable popup & drop-to-add** | Limited or separate step | Not usually included |
| **Privacy & footprint** | **100% local, ~1.9 MB installer** | Local, polished | Larger, more background features |

---

## Install in 10 Seconds

Requires **macOS 14 (Sonoma) or later** on an **Apple Silicon Mac (M1, M2, M3, M4, or M5)**.

### Option 1: Homebrew *(Fastest — skips Mac's first-launch popup)*

Paste this one line into Terminal. It installs NotchDrawer and clears the first-launch warning automatically:

```bash
brew install --cask ahhtharv/notchdrawer/notchdrawer
```

### Option 2: Direct `.dmg` Download

1. Download **`NotchDrawer-1.0.0.dmg`** from the [Releases page](https://github.com/ahhtharv/NotchDrawer/releases/latest) and drag **NotchDrawer** into **Applications**.
2. Open **NotchDrawer** once from **Applications** so macOS turns on **Right-click → Services → Send to NotchDrawer** in Finder.

> [!NOTE]
> **One-time Mac security warning:** Because NotchDrawer is a free open-source project without Apple's paid \$99/year developer badge, macOS shows a warning the very first time you open the downloaded `.dmg`. To allow it once: try opening NotchDrawer, go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway**.
>
> <details>
> <summary>Prefer a one-line Terminal alternative?</summary>
>
> ```bash
> xattr -cr /Applications/NotchDrawer.app
> ```
>
> </details>

---

## Explore Everything Else

<details>
<summary><strong>How to Use NotchDrawer (Add, Organize, Offload &amp; Auto-Clear)</strong></summary>

<br>

#### 1. Add Files & Captures
- **Drag to the notch:** Grab any file, folder, screenshot, web image, or text snippet and drag it up to the MacBook notch (or top-center pill on external displays). The drawer wakes up immediately and lingers open for **5 seconds** after dropping so you can switch to another app.
- **Summon at your cursor (<kbd>⌥⌥</kbd>):** Double-tap `Option` while dragging so you don't have to pull files all the way to the top of the screen. After you drop, the floating drawer smoothly fades out and reopens docked at the notch.
- **Global shortcut (<kbd>⌥Space</kbd>):** Open or close the drawer from anywhere.
- **Paste from clipboard:** Press <kbd>⌘V</kbd> while open, or <kbd>⌥⇧V</kbd> from anywhere.
- **Finder right-click:** Select files in Finder and choose **Right-click → Services → Send to NotchDrawer**, or drop files directly onto `NotchDrawer.app`.

#### 2. Organize & Preview
- **Select a subset:** <kbd>⌘</kbd>-click to toggle items, <kbd>⇧</kbd>-click for a range, <kbd>⌘A</kbd> for all, or click any blank space to deselect.
- **Quick Look (<kbd>Space</kbd>):** Preview any file natively, or press <kbd>Space</kbd> / click the **`N files`** badge on a `.zip` card to open a spacious searchable popup viewer.
- **Rename temporary captures:** Double-click a snippet or image card (or press <kbd>↩</kbd>) to give it a cleaner filename.
- **Remove a single item:** Click the `×` button on any card or press <kbd>⌫</kbd>.
- **Pin the drawer open:** Click the **Pin** button in the header to stop auto-closing or auto-clearing until you unpin it.

#### 3. Offload Your Files (5 Ways)
- **Drag All / Drag N:** Drag everything (or only selected items) out in one gesture with a fanned-stack preview. Sending a subset dims sent cards with a green **Sent** badge while keeping the rest ready.
- **Zip All / Zip N:** Pack everything (or your selection) into a smartly named `.zip` directly inside the drawer. Drop more files onto a `.zip` card to add them inside; dragging the `.zip` out clears both the archive and its **`In ZIP`** source cards together (with **Undo** available).
- **Copy All (<kbd>⌘C</kbd>):** Put items on the clipboard to paste directly into Slack, Discord, Messages, Mail, or other apps.
- **Folder (<kbd>⌘⇧G</kbd> → <kbd>⌘V</kbd>):** For websites or upload dialogs that reject drag-and-drop, click **Folder** to create a temporary hard-linked folder and copy its path — or click the reveal arrow to open it in Finder.
- **AirDrop:** Click the **AirDrop** button in the header to share all items — or only your selected items (`((•)) N`) — in one click.

#### 4. Smart Auto-Clear
After you offload items, a **6-second countdown** starts (visible as a progress bar on the pill) before clearing the drawer. It pauses automatically while you hover, drag, rename, preview, or keep the drawer pinned. Click **Keep** to cancel, or **Undo Clear** to bring your batch back.

</details>

<details>
<summary><strong>Keyboard Shortcuts (11 Shortcuts)</strong></summary>

<br>

| Shortcut | Action |
|---|---|
| <kbd>⌥Space</kbd> | Open or close the drawer |
| <kbd>⌥⌥</kbd> *(while dragging)* | Summon the drawer right at your cursor |
| <kbd>⌥⇧V</kbd> | Paste clipboard directly into the drawer from anywhere |
| <kbd>⌘V</kbd> | Paste clipboard (when drawer is open) |
| <kbd>⌘C</kbd> | Copy all or selected items out |
| <kbd>Space</kbd> | Quick Look selected file or inspect `.zip` contents |
| <kbd>←</kbd> / <kbd>→</kbd> | Move selection across cards |
| <kbd>⌘</kbd>-click / <kbd>⇧</kbd>-click / <kbd>⌘A</kbd> | Multi-select items (click blank space to deselect) |
| <kbd>↩</kbd> *(or double-click)* | Inline rename for temporary captures |
| <kbd>⌫</kbd> | Remove selected item(s) |
| <kbd>Esc</kbd> | Close Quick Look, cancel rename, or dismiss drawer |

</details>

<details>
<summary><strong>Full Feature List (17 Core Features + 10 Polish Details)</strong></summary>

<br>

#### Core Features
1. Zero-copy multi-file staging & single-gesture drag-out
2. Smart auto-clear with ~6-second countdown, hover/drag/rename/pin pause, pill progress bar, **Keep**, and **Undo Clear**
3. Snappy loaded-drawer hover (0.08s dwell with expanded invisible hitbox, instant stop detection & upward-flick intent) plus guarded predictive fast-drag wakeup and deliberate ~250ms empty-drawer dwell
4. Multi-display support with dynamic floating top-center pill fallback on external and non-notch monitors
5. Mixed-source capture: local files, folders, file promises, web images (PNG, JPEG, WebP, GIF, HEIC, SVG, AVIF), screenshots, and text snippets
6. File-picker staging **Folder** (<kbd>⌘⇧G</kbd> → <kbd>⌘V</kbd> hard-linked temporary folder + Finder reveal button)
7. Smart on-the-fly **`.zip` bundles** with content-aware naming, **`In ZIP`** source lineage, spacious searchable ZIP Quick Look popup window, and **drop-to-add-to-ZIP** repacking
8. Clipboard bridge (<kbd>⌘V</kbd> / <kbd>⌥⇧V</kbd> in, **Copy All** / <kbd>⌘C</kbd> out)
9. Quick Look (<kbd>Space</kbd>) & per-item eject (`×` / <kbd>⌫</kbd>)
10. Multi-select subset drag (<kbd>⌘</kbd>-click, <kbd>⇧</kbd>-click, <kbd>⌘A</kbd>, click blank space to deselect)
11. Global hotkey (<kbd>⌥Space</kbd>) and double-tap `Option` (<kbd>⌥⌥</kbd>) mid-drag cursor summon
12. Pin toggle to keep the drawer open and pause auto-clear & drag-away retract
13. Missing-file guard & live disk status check
14. Inline rename for temporary captures
15. Partial-offload tracking (dims sent items with a green **Sent** badge)
16. One-click selectable AirDrop (sends all items or selected subset)
17. Finder **Right-click → Services → Send to NotchDrawer** & drop-onto-app icon

#### Polish & Quality-of-Life Details
- **Smart duplicate pulse & twin naming:** Dropping a duplicate pulses its existing card (`"Already in tray"`). Same-name files from different folders show parent folder hints and export as `logo (ProjectA).png` / `logo (ProjectB).png`.
- **Velocity-gated hover & quiet guards:** Ignores fast horizontal mouse sweeps across the menu bar and stays tucked away while menus are open or during full-screen video.
- **Safe-margin collapse & 5s post-drop linger:** Generous invisible margin + short exit grace prevent accidental closes, and active tasks (pin, rename, Quick Look, dragging, zipping, AirDrop) keep the drawer open until you're done.
- **Cancel-safe drag-out:** Pressing <kbd>Esc</kbd> or dropping back onto the drawer never marks items as sent or triggers auto-clear. Dragging away smoothly tucks the drawer back in.
- **Fanned-stack drag preview:** Custom stacked drag thumbnail with item count badge.
- **Smart auto-naming:** Gives dropped text snippets readable heading-based names with `.json`, `.md`, or `.txt` detection, and cleans up random-hash web image names while keeping real extensions.
- **Optional haptic feedback:** Subtle Force Touch tick on lock, drop, copy, and summon (toggleable in Settings).
- **Mouse-wheel horizontal scrolling:** Vertical scroll wheels scroll the card strip sideways, with soft edge fade cues when more than 5 items are staged.
- **iCloud cloud-only warning:** Flags un-downloaded iCloud placeholders with a cyan cloud badge so nothing fails silently.
- **Menu bar controls:** Live item count badge, **Pause Hover for 1 Hour** / **Until Resumed**, **Reset Window Position**, **Settings**, and **Launch at Login**.

</details>

<details>
<summary><strong>Good to Know &amp; Permissions (Privacy, Files, iCloud, Multi-Monitor)</strong></summary>

<br>

- **100% local & private:** NotchDrawer makes no network calls, runs no analytics, and requires no accounts. Everything stays on your Mac.
- **Your original files are safe:** Clearing the drawer only removes NotchDrawer's references — it never deletes your original files. Temporary copies created by NotchDrawer (pasted snippets, web images, temporary `.zip` archives) clean up automatically after clearing, with a 60-second grace window on freshly dragged ZIPs so destination apps finish reading them.
- **Folder permissions:** Normal drag-in and drag-out from **Desktop**, **Documents**, or **Downloads** works immediately. macOS may ask once per folder so NotchDrawer can show real thumbnails, file sizes, or pack files into a **ZIP** or temporary **Folder** — if you decline, NotchDrawer still works cleanly using standard file icons.
- **iCloud Drive files:** Items showing a cyan cloud badge are stored only in iCloud and haven't been downloaded yet. Download them in Finder before zipping or sharing.
- **Multi-monitor & full-screen behavior:** On non-notch or external monitors, NotchDrawer appears as a centered pill at the top edge of the screen your cursor is on. It stays tucked away during full-screen video so it won't distract you.

</details>

<details>
<summary><strong>Build from Source (For Developers)</strong></summary>

<br>

Requires Swift 6 (included with Xcode or Xcode Command Line Tools on macOS 14+):

```bash
# Run core automated tests
swift run NotchDrawerCoreTests

# Regenerate the app icon (Resources/AppIcon.icns)
swift scripts/generate_icon.swift

# Build & sign ./dist/NotchDrawer.app
./scripts/build_app.sh

# Build distributable installer at ./dist/NotchDrawer-1.0.0.dmg (+ print SHA256)
./scripts/build_dmg.sh

# (Optional, one-time) Create a local signing cert so macOS remembers folder permissions across rebuilds
./scripts/setup_dev_cert.sh

# Launch the built app
open dist/NotchDrawer.app
```

</details>

---

<div align="center">

<sub><a href="./LICENSE">MIT License</a> &nbsp;·&nbsp; Built natively for macOS 14+ (Apple Silicon) &nbsp;·&nbsp; <a href="https://github.com/ahhtharv/NotchDrawer/issues">Report a Bug</a></sub>

<sub>Made to do one job cleanly — and get out of your way.</sub>

</div>

import AppKit
import NotchDrawerCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let store = TrayStore()
    private var windowController: NotchWindowController!
    private let hotkeys = HotkeyController()
    private var statusItem: NSStatusItem!
    private var settingsWindow: NSWindow?
    private var pendingOpenURLs: [URL] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        store.stagingManager.cleanupOrphanedArtifacts()

        windowController = NotchWindowController(store: store)
        windowController.onItemsUpdated = { [weak self] in
            self?.updateStatusIcon()
        }
        windowController.start()

        hotkeys.onToggleSummon = { [weak self] in
            self?.windowController.toggleSummonAtCursor()
        }
        hotkeys.onGlobalPaste = { [weak self] in
            self?.windowController.pasteClipboardAndPeek()
        }
        hotkeys.register()

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.store.handleSystemWillSleep()
            }
        }

        setupStatusItem()
        updateStatusIcon()

        NSApp.servicesProvider = self
        NSUpdateDynamicServices()

        if !pendingOpenURLs.isEmpty {
            let buffered = pendingOpenURLs
            pendingOpenURLs = []
            windowController.receiveExternalFiles(buffered, sourceLabel: "Finder")
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let resolved = Self.resolveFileURLs(urls)
        guard !resolved.isEmpty else { return }
        guard windowController != nil else {
            pendingOpenURLs.append(contentsOf: resolved)
            return
        }
        windowController.receiveExternalFiles(resolved, sourceLabel: "Finder")
    }

    @objc func sendFilesToNotchDrawer(
        _ pboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString?>
    ) {
        let urls = Self.extractFileURLs(from: pboard)
        guard !urls.isEmpty else {
            error.pointee = "No files were provided to NotchDrawer." as NSString
            return
        }
        Task { @MainActor [weak self] in
            self?.windowController?.receiveExternalFiles(urls, sourceLabel: "Finder")
        }
    }

    private static func extractFileURLs(from pboard: NSPasteboard) -> [URL] {
        var collected: [URL] = []

        if let paths = pboard.propertyList(forType: NSPasteboard.PasteboardType("NSFilenamesPboardType")) as? [String],
           !paths.isEmpty {
            collected = paths.map { URL(fileURLWithPath: $0) }
        } else if let nsURLs = pboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [NSURL],
                  !nsURLs.isEmpty {
            for nsURL in nsURLs {
                if nsURL.isFileReferenceURL() {
                    if let filePathURL = nsURL.filePathURL {
                        collected.append(filePathURL)
                    }
                } else {
                    collected.append(nsURL as URL)
                }
            }
        } else if let items = pboard.pasteboardItems {
            for item in items {
                if let raw = item.string(forType: .fileURL),
                   let nsURL = NSURL(string: raw) {
                    if nsURL.isFileReferenceURL() {
                        if let filePathURL = nsURL.filePathURL {
                            collected.append(filePathURL)
                        }
                    } else if nsURL.isFileURL {
                        collected.append(nsURL as URL)
                    }
                }
            }
        }

        return deduplicateFileURLs(collected)
    }

    private static func resolveFileURLs(_ urls: [URL]) -> [URL] {
        let resolved: [URL] = urls.compactMap { url in
            let nsURL = url as NSURL
            if nsURL.isFileReferenceURL() {
                return nsURL.filePathURL
            }
            return url.isFileURL ? url : nil
        }
        return deduplicateFileURLs(resolved)
    }

    private static func deduplicateFileURLs(_ urls: [URL]) -> [URL] {
        var seen = Set<String>()
        var result: [URL] = []
        for url in urls {
            let std = url.standardizedFileURL
            guard std.isFileURL else { continue }
            if seen.insert(std.path).inserted {
                result.append(std)
            }
        }
        return result
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotkeys.unregister()
        windowController.stop()
        store.stagingManager.cleanupOrphanedArtifacts()
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        updateStatusIcon()

        let summonItem = NSMenuItem(
            title: "Open / Hide Tray (⌥Space)",
            action: #selector(toggleTray),
            keyEquivalent: ""
        )
        summonItem.target = self
        menu.addItem(summonItem)

        let pasteItem = NSMenuItem(
            title: "Paste from Clipboard (⌥⇧V)",
            action: #selector(pasteClipboard),
            keyEquivalent: ""
        )
        pasteItem.target = self
        menu.addItem(pasteItem)

        if !store.isEmpty {
            let clearItem = NSMenuItem(
                title: "Clear Tray (\(store.items.count) item\(store.items.count == 1 ? "" : "s"))",
                action: #selector(clearTray),
                keyEquivalent: ""
            )
            clearItem.target = self
            menu.addItem(clearItem)
        } else if store.canUndoClear {
            let undoItem = NSMenuItem(
                title: "Undo Last Clear",
                action: #selector(undoClear),
                keyEquivalent: ""
            )
            undoItem.target = self
            menu.addItem(undoItem)
        }

        menu.addItem(.separator())

        if store.settings.isHoverPaused() {
            let resumeItem = NSMenuItem(
                title: "Resume Notch Hover",
                action: #selector(resumeHover),
                keyEquivalent: ""
            )
            resumeItem.target = self
            menu.addItem(resumeItem)
        } else {
            let pause1h = NSMenuItem(
                title: "Pause Hover for 1 Hour",
                action: #selector(pauseHoverOneHour),
                keyEquivalent: ""
            )
            pause1h.target = self
            menu.addItem(pause1h)

            let pauseUntil = NSMenuItem(
                title: "Pause Hover Until Resumed",
                action: #selector(pauseHoverIndefinitely),
                keyEquivalent: ""
            )
            pauseUntil.target = self
            menu.addItem(pauseUntil)
        }

        let resetItem = NSMenuItem(
            title: "Reset Window Position",
            action: #selector(resetPosition),
            keyEquivalent: ""
        )
        resetItem.target = self
        menu.addItem(resetItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(
            title: "Settings…",
            action: #selector(openSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        let quitItem = NSMenuItem(
            title: "Quit NotchDrawer",
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)
    }

    private func updateStatusIcon() {
        guard let button = statusItem.button else { return }
        let symbolName = store.isEmpty ? "tray" : "tray.fill"
        button.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "NotchDrawer")
        button.title = store.isEmpty ? "" : " \(store.items.count)"
    }

    @objc private func toggleTray() {
        windowController.toggleSummonAtCursor()
    }

    @objc private func pasteClipboard() {
        windowController.pasteClipboardAndPeek()
    }

    @objc private func clearTray() {
        store.clearTray(saveForUndo: true)
        updateStatusIcon()
    }

    @objc private func undoClear() {
        store.undoLastClear()
        updateStatusIcon()
    }

    @objc private func pauseHoverOneHour() {
        store.pauseHover(for: 3600)
    }

    @objc private func pauseHoverIndefinitely() {
        store.pauseHover(for: nil)
    }

    @objc private func resumeHover() {
        store.resumeHover()
    }

    @objc private func resetPosition() {
        windowController.resetPosition()
    }

    @objc private func openSettings() {
        if let settingsWindow {
            settingsWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 420),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "NotchDrawer Settings"
        window.isReleasedWhenClosed = false
        window.center()
        window.contentView = NSHostingView(rootView: SettingsView(store: store))
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow = window
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}

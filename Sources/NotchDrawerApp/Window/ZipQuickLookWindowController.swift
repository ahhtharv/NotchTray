import AppKit
import NotchDrawerCore
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class ZipQuickLookWindowController: NSObject, NSWindowDelegate {
    var onVisibilityChanged: ((Bool, UUID?) -> Void)?

    private var panel: ZipQuickLookPanel?
    private var hostingView: NSHostingView<ZipQuickLookView>?
    private(set) var activeZipID: UUID?

    var isCurrentlyVisible: Bool {
        panel?.isVisible ?? false
    }

    func toggle(for item: TrayItem, on screen: NSScreen?) {
        if isCurrentlyVisible && activeZipID == item.id {
            closeIfVisible()
            return
        }
        show(item: item, on: screen)
    }

    func show(item: TrayItem, on screen: NSScreen?) {
        guard item.isTrayZipBundle else { return }
        activeZipID = item.id

        let view = ZipQuickLookView(
            zipID: item.id,
            zipName: item.displayName,
            zipSizeBytes: item.fileSizeBytes,
            entries: item.bundledEntries,
            onClose: { [weak self] in
                self?.closeIfVisible()
            }
        )

        if let panel, let hostingView {
            hostingView.rootView = view
            if !panel.isVisible {
                center(panel: panel, on: screen)
            }
            panel.makeKeyAndOrderFront(nil)
            onVisibilityChanged?(true, item.id)
            return
        }

        let rect = NSRect(x: 0, y: 0, width: 540, height: 440)
        let newPanel = ZipQuickLookPanel(contentRect: rect)
        newPanel.delegate = self
        newPanel.minSize = NSSize(width: 420, height: 300)
        newPanel.onDismissShortcut = { [weak self] in
            self?.closeIfVisible()
        }

        let effect = NSVisualEffectView(frame: rect)
        effect.autoresizingMask = [.width, .height]
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.appearance = NSAppearance(named: .vibrantDark)

        let host = NSHostingView(rootView: view)
        host.autoresizingMask = [.width, .height]
        host.frame = effect.bounds
        effect.addSubview(host)

        newPanel.contentView = effect
        center(panel: newPanel, on: screen)
        newPanel.makeKeyAndOrderFront(nil)

        self.panel = newPanel
        self.hostingView = host
        onVisibilityChanged?(true, item.id)
    }

    func refreshIfShowing(item: TrayItem) {
        guard isCurrentlyVisible, activeZipID == item.id, let hostingView else { return }
        hostingView.rootView = ZipQuickLookView(
            zipID: item.id,
            zipName: item.displayName,
            zipSizeBytes: item.fileSizeBytes,
            entries: item.bundledEntries,
            onClose: { [weak self] in
                self?.closeIfVisible()
            }
        )
    }

    func closeIfVisible() {
        guard let panel, panel.isVisible else {
            activeZipID = nil
            onVisibilityChanged?(false, nil)
            return
        }
        activeZipID = nil
        panel.orderOut(nil)
        onVisibilityChanged?(false, nil)
    }

    nonisolated func windowWillClose(_ notification: Notification) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.activeZipID = nil
            self.onVisibilityChanged?(false, nil)
        }
    }

    private func center(panel: NSPanel, on screen: NSScreen?) {
        let targetScreen = screen ?? NSScreen.main
        guard let visible = targetScreen?.visibleFrame else {
            panel.center()
            return
        }
        let size = panel.frame.size
        let x = visible.midX - size.width / 2
        let y = visible.midY - size.height / 2 + 20
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }
}

// MARK: - Custom Quick Look HUD Panel

private final class ZipQuickLookPanel: NSPanel {
    var onDismissShortcut: (() -> Void)?

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        appearance = NSAppearance(named: .darkAqua)
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 2)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        standardWindowButton(.closeButton)?.isHidden = true
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func keyDown(with event: NSEvent) {
        if handleQuickLookDismiss(event) {
            return
        }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        onDismissShortcut?()
    }

    private func handleQuickLookDismiss(_ event: NSEvent) -> Bool {
        // Esc always closes the Quick Look popup.
        if event.keyCode == 53 {
            onDismissShortcut?()
            return true
        }
        // Space closes the Quick Look popup unless the user is typing in the search field.
        if event.keyCode == 49 {
            if firstResponder is NSTextView {
                return false
            }
            onDismissShortcut?()
            return true
        }
        return false
    }
}

// MARK: - Spacious Readable Contents View

private struct ZipQuickLookView: View {
    let zipID: UUID
    let zipName: String
    let zipSizeBytes: Int64?
    let entries: [ZipBundleEntry]
    let onClose: () -> Void

    @State private var searchText = ""

    private var filteredEntries: [ZipBundleEntry] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return entries }
        return entries.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
                .padding(.horizontal, 18)
                .padding(.top, 16)
                .padding(.bottom, 12)

            if entries.count > 6 {
                searchBar
                    .padding(.horizontal, 18)
                    .padding(.bottom, 10)
            }

            Divider()
                .overlay(Color.white.opacity(0.1))

            if filteredEntries.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 22))
                        .foregroundStyle(.white.opacity(0.4))
                    Text("No matching items inside this ZIP")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(filteredEntries.enumerated()), id: \.element.id) { index, entry in
                            ZipEntryRow(entry: entry, isAlternate: index % 2 == 1)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
            }

            Divider()
                .overlay(Color.white.opacity(0.1))

            footerBar
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(red: 0.06, green: 0.06, blue: 0.08).opacity(0.82))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.white.opacity(0.14), lineWidth: 1)
                .allowsHitTesting(false)
        )
        .onChange(of: zipID) { _, _ in
            searchText = ""
        }
    }

    private var headerBar: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSWorkspace.shared.icon(for: .zip))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 2) {
                Text(zipName)
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.96))
                    .lineLimit(1)
                    .truncationMode(.middle)

                HStack(spacing: 6) {
                    Text("\(entries.count) item\(entries.count == 1 ? "" : "s") inside")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.74))

                    if let size = zipSizeBytes, size > 0 {
                        Text("· " + ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.64))
                    }
                }
            }

            Spacer()

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white.opacity(0.82))
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Color.white.opacity(0.12)))
            }
            .buttonStyle(.plain)
            .help("Close (Space or Esc)")
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.62))

            TextField("Filter \(entries.count) items…", text: $searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(.white)

            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.62))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.white.opacity(0.10))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Color.white.opacity(0.16), lineWidth: 0.8)
                )
        )
    }

    private var footerBar: some View {
        HStack {
            Text("Press Space or Esc to close")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.68))

            Spacer()

            Text("Drop files onto the ZIP card to add more")
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.58))
        }
    }
}

private struct ZipEntryRow: View {
    let entry: ZipBundleEntry
    let isAlternate: Bool
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: iconForEntry())
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 22, height: 22)

            Text(entry.name)
                .font(.system(size: 13.5, weight: .regular))
                .foregroundStyle(.white.opacity(0.94))
                .lineLimit(1)
                .truncationMode(.middle)
                .help(entry.name)

            Spacer(minLength: 12)

            if entry.isDirectory {
                Text("Folder")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.65))
            } else if let size = entry.fileSizeBytes {
                Text(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.70))
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.white.opacity(isHovered ? 0.12 : (isAlternate ? 0.045 : 0.0)))
        )
        .onHover { hovering in
            isHovered = hovering
        }
    }

    private func iconForEntry() -> NSImage {
        if entry.isDirectory {
            return NSWorkspace.shared.icon(for: .folder)
        }
        let ext = (entry.name as NSString).pathExtension
        if !ext.isEmpty, let utType = UTType(filenameExtension: ext) {
            return NSWorkspace.shared.icon(for: utType)
        }
        return NSWorkspace.shared.icon(for: .data)
    }
}

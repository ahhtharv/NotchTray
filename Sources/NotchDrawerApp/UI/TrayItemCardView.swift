import AppKit
import ImageIO
import NotchDrawerCore
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

struct TrayItemCardView: View {
    let item: TrayItem
    let isSelected: Bool
    let isFocused: Bool
    let isDuplicatePulse: Bool
    let isBundledInZip: Bool
    let isPeekingContents: Bool
    let showParentSubtitle: Bool
    let isRenaming: Bool
    let onTap: (NSEvent.ModifierFlags) -> Void
    let onDoubleClick: () -> Void
    let onRemove: () -> Void
    let onCommitRename: (String) -> Void
    let onCancelRename: () -> Void
    let onStartDrag: (NSView, NSEvent) -> Void
    let onDropURLsOntoZip: (([URL]) -> Void)?
    let onToggleZipPeek: (() -> Void)?

    @State private var thumbnail: NSImage?
    @State private var isRichThumbnail = false
    @State private var isHovered = false
    @State private var isZipDropTargeted = false
    @State private var draftName: String = ""
    @FocusState private var renameFocused: Bool

    var body: some View {
        ZStack(alignment: .topTrailing) {
            cardContent
                .opacity(item.isOffloaded || item.health == .missing ? 0.48 : 1.0)
                .scaleEffect(isDuplicatePulse || isZipDropTargeted ? 1.06 : 1.0)
                .animation(.spring(response: 0.25, dampingFraction: 0.55), value: isDuplicatePulse)
                .animation(.spring(response: 0.22, dampingFraction: 0.72), value: isZipDropTargeted)

            if isDuplicatePulse {
                Text("Already in tray")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.accentColor))
                    .offset(x: 0, y: 34)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    .zIndex(6)
            }

            if isZipDropTargeted {
                Text("+ Add to ZIP")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.accentColor))
                    .offset(x: 0, y: 34)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    .zIndex(6)
            }
        }
        .frame(width: NotchGeometry.cardWidth, height: 108)
        .help(cardTooltip)
        .onHover { hovering in
            isHovered = hovering
        }
        .task(id: item.url) {
            await loadThumbnail()
        }
        .onChange(of: isRenaming) { _, nowRenaming in
            if nowRenaming {
                draftName = item.displayName
                DispatchQueue.main.async {
                    renameFocused = true
                }
            }
        }
        .onChange(of: renameFocused) { wasFocused, nowFocused in
            if wasFocused && !nowFocused && isRenaming {
                onCommitRename(draftName)
            }
        }
        .overlay {
            if !isRenaming {
                CardInteractionOverlay(
                    acceptsZipDrops: item.isTrayZipBundle,
                    onClick: { flags in onTap(flags) },
                    onDoubleClick: onDoubleClick,
                    onBeginDrag: onStartDrag,
                    onZipDropTargetedChanged: { targeted in isZipDropTargeted = targeted },
                    onDropURLs: onDropURLsOntoZip
                )
            }
        }
        .overlay(alignment: .topTrailing) {
            if isHovered && !isRenaming {
                Button(action: onRemove) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 18, height: 18)
                        .background(Circle().fill(Color.black.opacity(0.88)))
                        .overlay(Circle().stroke(Color.white.opacity(0.28), lineWidth: 0.8))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .offset(x: 4, y: -4)
                .help("Remove from tray")
            }
        }
        .overlay(alignment: .bottom) {
            if item.isTrayZipBundle && !isRenaming {
                Button {
                    onToggleZipPeek?()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "eye.fill")
                            .font(.system(size: 7, weight: .bold))
                        Text("\(item.bundledFileNames.count) file\(item.bundledFileNames.count == 1 ? "" : "s")")
                    }
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(isPeekingContents ? Color.white : Color.accentColor)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(isPeekingContents ? Color.accentColor : Color.accentColor.opacity(0.2)))
                }
                .buttonStyle(.plain)
                .padding(.bottom, 5)
                .help("Peek inside ZIP (or press Space)")
            }
        }
    }

    private var cardTooltip: String {
        if item.isTrayZipBundle {
            let list = item.bundledFileNames.map { "• \($0)" }.joined(separator: "\n")
            return "Inside \(item.displayName):\n\(list)\n\nClick pill or press Space to peek. Drop a file here to add it."
        }
        if isBundledInZip {
            return "\(item.displayName) — packed inside a ZIP in this tray (auto-clears when that ZIP is dragged out)"
        }
        return item.displayName
    }

    private var cardContent: some View {
        VStack(spacing: 5) {
            ZStack(alignment: .bottomTrailing) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.white.opacity(0.08))
                    .frame(width: 78, height: 60)
                    .overlay {
                        if let thumbnail {
                            Image(nsImage: thumbnail)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(
                                    maxWidth: isRichThumbnail ? 70 : 58,
                                    maxHeight: isRichThumbnail ? 52 : 50
                                )
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        } else {
                            Image(systemName: item.isDirectory ? "folder.fill" : "doc.fill")
                                .font(.system(size: 24))
                                .foregroundStyle(.white.opacity(0.6))
                        }
                    }

                statusBadge
                    .offset(x: 3, y: 3)
            }

            if isRenaming {
                TextField("", text: $draftName)
                    .textFieldStyle(.plain)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 5)
                            .fill(Color.white.opacity(0.16))
                            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.accentColor, lineWidth: 1))
                    )
                    .focused($renameFocused)
                    .onSubmit { onCommitRename(draftName) }
                    .onExitCommand { onCancelRename() }
            } else {
                VStack(spacing: 1) {
                    Text(item.displayName)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.92))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: 86)

                    if item.isTrayZipBundle {
                        // Space reserved for interactive "N files" peek pill overlay.
                        Spacer().frame(height: 12)
                    } else if showParentSubtitle && !item.parentFolderName.isEmpty {
                        Text(item.parentFolderName)
                            .font(.system(size: 8.5))
                            .foregroundStyle(.white.opacity(0.5))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: 86)
                    } else if isBundledInZip {
                        Text("In ZIP")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(Color.accentColor.opacity(0.95))
                    } else if item.isOffloaded {
                        Text("Sent")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(.green.opacity(0.9))
                    } else if item.health == .missing {
                        Text("Missing")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(.red.opacity(0.9))
                    } else if item.health == .cloudOnly {
                        Text("iCloud")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(.cyan.opacity(0.9))
                    } else if let size = item.fileSizeBytes {
                        Text(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
                            .font(.system(size: 8.5))
                            .foregroundStyle(.white.opacity(0.45))
                    }
                }
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isSelected || isZipDropTargeted ? Color.accentColor.opacity(0.22) : Color.white.opacity(isHovered ? 0.11 : 0.06))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(borderColor, lineWidth: borderWidth)
                )
        )
    }

    @ViewBuilder
    private var statusBadge: some View {
        if item.health == .missing {
            badgeIcon("exclamationmark.triangle.fill", color: .red)
        } else if item.health == .cloudOnly {
            badgeIcon("icloud.and.arrow.down.fill", color: .cyan)
        } else if item.isOffloaded {
            badgeIcon("checkmark.circle.fill", color: .green)
        } else if isBundledInZip {
            badgeIcon("archivebox.fill", color: .accentColor)
        } else if item.kind == .ephemeralTemp {
            badgeIcon("sparkles", color: .orange)
        }
    }

    private func badgeIcon(_ name: String, color: Color) -> some View {
        Image(systemName: name)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(color)
            .padding(2)
            .background(Circle().fill(Color.black.opacity(0.88)))
    }

    private var borderColor: Color {
        if isDuplicatePulse || isZipDropTargeted { return .accentColor }
        if isSelected { return .accentColor.opacity(0.95) }
        if isFocused { return .white.opacity(0.45) }
        return .white.opacity(0.1)
    }

    private var borderWidth: CGFloat {
        (isDuplicatePulse || isSelected || isZipDropTargeted) ? 1.5 : 0.8
    }

    private func loadThumbnail() async {
        let url = item.url
        guard item.health != .missing else {
            thumbnail = nil
            isRichThumbnail = false
            return
        }

        if item.isDirectory {
            let folderIcon = NSWorkspace.shared.icon(for: .folder)
            folderIcon.size = NSSize(width: 96, height: 96)
            thumbnail = folderIcon
            isRichThumbnail = false
            return
        }

        // Fast fallback icon first without blocking the main thread.
        let fallback: NSImage
        if ProtectedFolderGuard.isProtectedUserFolder(url) {
            let utType = UTType(filenameExtension: item.fileExtension) ?? .data
            fallback = NSWorkspace.shared.icon(for: utType)
        } else {
            fallback = NSWorkspace.shared.icon(forFile: url.path)
        }
        fallback.size = NSSize(width: 96, height: 96)
        thumbnail = fallback
        isRichThumbnail = false

        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: 156, height: 120),
            scale: NSScreen.main?.backingScaleFactor ?? 2.0,
            representationTypes: .thumbnail
        )
        if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) {
            guard !Task.isCancelled else { return }
            thumbnail = rep.nsImage
            isRichThumbnail = true
            return
        }

        guard !Task.isCancelled else { return }
        if UTType(filenameExtension: item.fileExtension)?.conforms(to: .image) == true {
            let cgImage = await Task.detached(priority: .utility) { () -> CGImage? in
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 256
                ]
                return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            }.value
            if let cgImage, !Task.isCancelled {
                thumbnail = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
                isRichThumbnail = true
            }
        }
    }
}

/// AppKit mouse & drop overlay giving crisp click/double-click, modifier flags, drag-out,
/// and direct drop-onto-ZIP-card repacking.
private struct CardInteractionOverlay: NSViewRepresentable {
    let acceptsZipDrops: Bool
    let onClick: (NSEvent.ModifierFlags) -> Void
    let onDoubleClick: () -> Void
    let onBeginDrag: (NSView, NSEvent) -> Void
    let onZipDropTargetedChanged: ((Bool) -> Void)?
    let onDropURLs: (([URL]) -> Void)?

    func makeNSView(context: Context) -> CardOverlayNSView {
        let view = CardOverlayNSView()
        view.update(
            acceptsZipDrops: acceptsZipDrops,
            onClick: onClick,
            onDoubleClick: onDoubleClick,
            onBeginDrag: onBeginDrag,
            onZipDropTargetedChanged: onZipDropTargetedChanged,
            onDropURLs: onDropURLs
        )
        return view
    }

    func updateNSView(_ nsView: CardOverlayNSView, context: Context) {
        nsView.update(
            acceptsZipDrops: acceptsZipDrops,
            onClick: onClick,
            onDoubleClick: onDoubleClick,
            onBeginDrag: onBeginDrag,
            onZipDropTargetedChanged: onZipDropTargetedChanged,
            onDropURLs: onDropURLs
        )
    }
}

private final class CardOverlayNSView: NSView {
    private var acceptsZipDrops = false
    var onClick: ((NSEvent.ModifierFlags) -> Void)?
    var onDoubleClick: (() -> Void)?
    var onBeginDrag: ((NSView, NSEvent) -> Void)?
    var onZipDropTargetedChanged: ((Bool) -> Void)?
    var onDropURLs: (([URL]) -> Void)?

    private var mouseDownEvent: NSEvent?
    private var didStartDrag = false

    func update(
        acceptsZipDrops: Bool,
        onClick: @escaping (NSEvent.ModifierFlags) -> Void,
        onDoubleClick: @escaping () -> Void,
        onBeginDrag: @escaping (NSView, NSEvent) -> Void,
        onZipDropTargetedChanged: ((Bool) -> Void)?,
        onDropURLs: (([URL]) -> Void)?
    ) {
        self.onClick = onClick
        self.onDoubleClick = onDoubleClick
        self.onBeginDrag = onBeginDrag
        self.onZipDropTargetedChanged = onZipDropTargetedChanged
        self.onDropURLs = onDropURLs

        if self.acceptsZipDrops != acceptsZipDrops {
            self.acceptsZipDrops = acceptsZipDrops
            if acceptsZipDrops {
                registerForDraggedTypes([.fileURL])
            } else {
                unregisterDraggedTypes()
            }
        }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard acceptsZipDrops else { return [] }
        onZipDropTargetedChanged?(true)
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        guard acceptsZipDrops else { return }
        onZipDropTargetedChanged?(false)
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        guard acceptsZipDrops else { return }
        onZipDropTargetedChanged?(false)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard acceptsZipDrops else { return false }
        onZipDropTargetedChanged?(false)
        let pb = sender.draggingPasteboard
        guard let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
              !urls.isEmpty else {
            return false
        }
        onDropURLs?(urls)
        return true
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownEvent = event
        didStartDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let down = mouseDownEvent, !didStartDrag else { return }
        let dx = event.locationInWindow.x - down.locationInWindow.x
        let dy = event.locationInWindow.y - down.locationInWindow.y
        if hypot(dx, dy) >= 4 {
            didStartDrag = true
            onBeginDrag?(self, down)
        }
    }

    override func mouseUp(with event: NSEvent) {
        defer { mouseDownEvent = nil }
        guard !didStartDrag else { return }
        if event.clickCount >= 2 {
            onDoubleClick?()
        } else {
            onClick?(event.modifierFlags)
        }
    }
}

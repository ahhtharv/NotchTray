import AppKit
import NotchDrawerCore
import SwiftUI

struct NotchDrawerRootView: View {
    let store: TrayStore
    let presentation: NotchPresentationModel

    let onExpandFromPill: () -> Void
    let onCollapse: () -> Void
    let onPasteClipboard: () -> Void
    let onAirDrop: () -> Void
    let onCopyAll: () -> Void
    let onClickZip: () -> Void
    let onCopyStagingPath: () -> Void
    let onRevealStagingFolder: () -> Void
    let onQuickLookItem: (TrayItem) -> Void
    let onDragActionItems: (NSView, NSEvent) -> Void
    let onDragSingleItem: (TrayItem, NSView, NSEvent) -> Void
    let onDragZip: (NSView, NSEvent) -> Void
    let onDropURLsOntoZip: (UUID, [URL]) -> Void
    let onToggleZipPeek: (UUID) -> Void
    let onClearTray: () -> Void
    let onUndoClear: () -> Void

    private static let maxAnimatedDeckCards = 5

    private var displayState: TrayDisplayState { presentation.displayState }
    private var hasHardwareNotch: Bool { presentation.hasHardwareNotch }
    private var notchHeight: CGFloat { presentation.notchHeight }
    private var isDropTargeted: Bool { presentation.isDropTargeted }
    private var dockedToNotch: Bool { presentation.dockedToNotch }
    private var isFloating: Bool { displayState == .floatingAtCursor }
    private var isExpandedContentVisible: Bool {
        displayState == .expanded || (isFloating && presentation.isFloatingVisible)
    }

    var body: some View {
        ZStack(alignment: isFloating ? .center : .top) {
            if isFloating {
                floatingShell
                    .scaleEffect(presentation.isFloatingVisible ? 1.0 : 0.91)
                    .opacity(presentation.isFloatingVisible ? 1.0 : 0.0)
            } else {
                dockedMorphingShell
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isFloating ? .center : .top)
    }

    // MARK: - Persistent Docked Morphing Shell

    private var dockedMorphingShell: some View {
        let shape = NotchShape(
            dockedToNotch: hasHardwareNotch,
            topEarRadius: presentation.topEarRadius,
            bottomRadius: presentation.bottomRadius
        )
        let size = presentation.visualSize
        let isHidden = (displayState == .hidden)
        let isAnticipating = (displayState == .anticipating)
        let isPill = (displayState == .loadedPill)
        let isExpanded = (displayState == .expanded)

        return ZStack(alignment: .top) {
            // Pill content layer
            loadedPillContent
                .frame(width: presentation.pillSize.width, height: presentation.pillSize.height)
                .opacity(isPill ? 1.0 : 0.0)
                .scaleEffect(isPill ? 1.0 : 0.88, anchor: .top)
                .allowsHitTesting(isPill)
                .animation(.easeInOut(duration: 0.22), value: isPill)

            // Expanded content layer (staged radial center-top bloom on open; closing untouched)
            expandedTrayContent
                .frame(width: presentation.expandedSize.width, height: presentation.expandedSize.height)
                .opacity(isExpanded ? 1.0 : 0.0)
                .scaleEffect(isExpanded ? 1.0 : 0.90, anchor: .top)
                .blur(radius: isExpanded ? 0 : 3.5)
                .offset(y: isExpanded ? 0 : -6)
                .allowsHitTesting(isExpanded)
                .animation(
                    isExpanded
                        ? .spring(response: 0.34, dampingFraction: 0.86).delay(0.11)
                        : .easeOut(duration: 0.14),
                    value: isExpanded
                )
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .background(shape.fill(Color.black))
        .clipShape(shape)
        .overlay(
            shape.stroke(
                borderStrokeColor(isAnticipating: isAnticipating, isExpanded: isExpanded),
                lineWidth: (isDropTargeted || isAnticipating) ? 1.8 : (hasHardwareNotch ? 0.75 : 1.0)
            )
        )
        .shadow(
            color: shadowColor(isHidden: isHidden, isAnticipating: isAnticipating, isExpanded: isExpanded),
            radius: isExpanded ? 20 : (isAnticipating ? 10 : 8),
            x: 0,
            y: isExpanded ? 10 : 4
        )
        .opacity(isHidden ? 0.0 : 1.0)
        .animation(.easeInOut(duration: isHidden ? 0.24 : 0.12), value: isHidden)
        .padding(.top, hasHardwareNotch ? 0 : 6)
    }

    private func borderStrokeColor(isAnticipating: Bool, isExpanded: Bool) -> Color {
        if isDropTargeted { return Color.accentColor }
        if isAnticipating { return Color.accentColor.opacity(0.85) }
        if isExpanded { return Color.white.opacity(hasHardwareNotch ? 0.08 : 0.16) }
        return Color.white.opacity(hasHardwareNotch ? 0.07 : 0.15)
    }

    private func shadowColor(isHidden: Bool, isAnticipating: Bool, isExpanded: Bool) -> Color {
        if isHidden { return .clear }
        if isAnticipating { return Color.accentColor.opacity(0.35) }
        return Color.black.opacity(isExpanded ? 0.52 : (hasHardwareNotch ? 0.28 : 0.42))
    }

    // MARK: - Floating Cursor Shell

    private var floatingShell: some View {
        let shape = NotchShape(dockedToNotch: false, topEarRadius: 8, bottomRadius: 22)
        return expandedTrayContent
            .frame(width: presentation.expandedSize.width, height: presentation.expandedSize.height)
            .background(shape.fill(Color.black))
            .clipShape(shape)
            .overlay(
                shape.stroke(
                    isDropTargeted ? Color.accentColor : Color.white.opacity(0.16),
                    lineWidth: isDropTargeted ? 2 : 1
                )
            )
            .shadow(color: .black.opacity(0.54), radius: 22, x: 0, y: 12)
    }

    // MARK: - Loaded Pill Content

    private var loadedPillContent: some View {
        Button(action: onExpandFromPill) {
            VStack(spacing: 0) {
                if hasHardwareNotch {
                    Spacer().frame(height: notchHeight)
                }

                ZStack(alignment: .bottom) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(store.isPinned ? Color.orange : Color.accentColor)
                            .frame(width: 6, height: 6)

                        Text("\(store.items.count) file\(store.items.count == 1 ? "" : "s")")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.95))

                        if let remaining = store.pendingClearRemaining {
                            Text(store.isCountdownPaused ? "Paused" : "\(Int(ceil(remaining)))s")
                                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.65))
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if let remaining = store.pendingClearRemaining, store.pendingClearTotal > 0 {
                        GeometryReader { geo in
                            Rectangle()
                                .fill(store.isCountdownPaused ? Color.orange.opacity(0.85) : Color.accentColor)
                                .frame(width: geo.size.width * max(0, min(1, remaining / store.pendingClearTotal)), height: 2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(height: 2)
                        .padding(.horizontal, hasHardwareNotch ? 18 : 10)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Expanded Tray Content

    private var expandedTrayContent: some View {
        let earInset: CGFloat = dockedToNotch ? NotchGeometry.earRadius + 10 : 14
        let topClearance: CGFloat = dockedToNotch ? notchHeight + 4 : 10
        let duplicateIDs = store.duplicateFilenameIDs

        return VStack(spacing: 8) {
            Spacer().frame(height: topClearance)

            headerBar
                .padding(.horizontal, earInset)

            if store.items.isEmpty {
                emptyDropZone
                    .padding(.horizontal, earInset)
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
            } else {
                itemStrip(
                    duplicateIDs: duplicateIDs,
                    stripWidth: max(0, presentation.expandedSize.width - (earInset - 2) * 2)
                )
                .padding(.horizontal, earInset - 2)

                actionBar
                    .padding(.horizontal, earInset)
            }

            if store.isCreatingZip || store.pendingClearRemaining != nil || store.toastMessage != nil {
                footerBanner
                    .padding(.horizontal, earInset)
                    .padding(.bottom, 8)
            } else {
                Spacer().frame(height: 6)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    handleBlankSpaceClick()
                }
        }
    }

    private func handleBlankSpaceClick() {
        guard store.renamingItemID == nil, !store.selectedIDs.isEmpty else { return }
        store.clearSelection()
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "tray.and.arrow.down.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isDropTargeted ? Color.accentColor : .white.opacity(0.85))

                if store.items.isEmpty {
                    Text("NotchDrawer")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))
                } else {
                    Text("\(store.items.count) item\(store.items.count == 1 ? "" : "s")")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.95))

                    if store.totalSizeBytes > 0 && !store.hasUnknownRegularFileSizes {
                        Text("· " + ByteCountFormatter.string(fromByteCount: store.totalSizeBytes, countStyle: .file))
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.5))
                    }

                    if store.isTargetingSubset {
                        Button {
                            store.clearSelection()
                        } label: {
                            HStack(spacing: 3) {
                                Text("\(store.selectedIDs.count) selected")
                                Image(systemName: "xmark")
                                    .font(.system(size: 7.5, weight: .bold))
                            }
                        }
                        .buttonStyle(TrayPillButtonStyle(background: Color.accentColor.opacity(0.28), foreground: .white))
                        .help("Clear selection")
                    }
                }
            }

            Spacer()

            if store.canUndoClear {
                Button("Undo Clear") {
                    onUndoClear()
                }
                .buttonStyle(TrayPillButtonStyle(background: Color.accentColor.opacity(0.32), foreground: .white))
            }

            if !store.items.isEmpty {
                let airDropCount = store.activeActionItems.count
                if store.isTargetingSubset {
                    Button(action: onAirDrop) {
                        HStack(spacing: 4) {
                            Image(systemName: "dot.radiowaves.left.and.right")
                                .font(.system(size: 9.5, weight: .semibold))
                            Text("\(airDropCount)")
                        }
                    }
                    .buttonStyle(TrayPillButtonStyle(background: Color.accentColor.opacity(0.32), foreground: .white))
                    .help("AirDrop \(airDropCount) selected item\(airDropCount == 1 ? "" : "s")")
                } else {
                    Button(action: onAirDrop) {
                        Image(systemName: "dot.radiowaves.left.and.right")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.accentColor.opacity(0.95))
                    }
                    .buttonStyle(HeaderIconStyle())
                    .help("AirDrop all \(airDropCount) item\(airDropCount == 1 ? "" : "s")")
                }
            }

            Button(action: onPasteClipboard) {
                Image(systemName: "doc.on.clipboard")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(HeaderIconStyle())
            .help("Paste from clipboard (⌘V / ⌥⇧V)")

            Button {
                store.isPinned.toggle()
            } label: {
                Image(systemName: store.isPinned ? "pin.fill" : "pin")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(store.isPinned ? Color.orange : .white.opacity(0.75))
            }
            .buttonStyle(HeaderIconStyle())
            .help(store.isPinned ? "Unpin (allow auto-collapse & auto-clear)" : "Pin open (keep tray open & prevent auto-clear)")

            if !store.items.isEmpty {
                Button {
                    onClearTray()
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(HeaderIconStyle())
                .help("Clear tray")
            }

            Button(action: onCollapse) {
                Image(systemName: "chevron.up")
                    .font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(HeaderIconStyle())
            .help("Collapse (Esc)")
        }
        .frame(height: 24)
    }

    private var emptyDropZone: some View {
        VStack(spacing: 5) {
            Text(isDropTargeted ? "Release to drop into NotchDrawer" : "Drop files, web images, screenshots, or text")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(isDropTargeted ? Color.accentColor : .white.opacity(0.86))

            Text("⌘V paste  ·  ⌥Space summon  ·  ⌥⌥ mid-drag summon")
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.42))
        }
        .frame(maxWidth: .infinity)
        .frame(height: 102)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    isDropTargeted ? Color.accentColor : Color.white.opacity(0.18),
                    style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])
                )
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(isDropTargeted ? Color.accentColor.opacity(0.10) : Color.white.opacity(0.03))
                )
        )
    }

    private func itemStrip(duplicateIDs: Set<UUID>, stripWidth: CGFloat) -> some View {
        let overflows = store.items.count > Self.maxAnimatedDeckCards
        let bundledIDs = store.bundledIntoZipSourceIDs
        let animatedCount = min(store.items.count, Self.maxAnimatedDeckCards)
        return ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: NotchGeometry.cardSpacing) {
                    ForEach(Array(store.items.enumerated()), id: \.element.id) { index, item in
                        let transform = deckCardTransform(for: index, animatedCount: animatedCount)
                        TrayItemCardView(
                            item: item,
                            isSelected: store.selectedIDs.contains(item.id),
                            isFocused: store.focusedItemID == item.id,
                            isDuplicatePulse: store.pulsingDuplicateID == item.id,
                            isBundledInZip: bundledIDs.contains(item.id),
                            isPeekingContents: store.peekingZipID == item.id,
                            showParentSubtitle: duplicateIDs.contains(item.id),
                            isRenaming: store.renamingItemID == item.id,
                            onTap: { flags in
                                var mods: SelectionModifiers = []
                                if flags.contains(.command) { mods.insert(.command) }
                                if flags.contains(.shift) { mods.insert(.shift) }
                                store.selectItem(item.id, modifiers: mods)
                            },
                            onDoubleClick: {
                                if item.kind == .ephemeralTemp {
                                    store.beginRenaming(id: item.id)
                                } else {
                                    onQuickLookItem(item)
                                }
                            },
                            onRemove: {
                                withAnimation(.spring(response: 0.30, dampingFraction: 0.85)) {
                                    store.removeItem(id: item.id)
                                }
                            },
                            onCommitRename: { newName in store.commitRename(id: item.id, newName: newName) },
                            onCancelRename: { store.cancelRenaming() },
                            onStartDrag: { view, event in onDragSingleItem(item, view, event) },
                            onDropURLsOntoZip: item.isTrayZipBundle ? { urls in
                                onDropURLsOntoZip(item.id, urls)
                            } : nil,
                            onToggleZipPeek: item.isTrayZipBundle ? {
                                onToggleZipPeek(item.id)
                            } : nil
                        )
                        .id(item.id)
                        .zIndex(Double(100 - min(index, 99)))
                        .scaleEffect(transform.scale)
                        .offset(x: transform.offsetX, y: transform.offsetY)
                        .blur(radius: transform.blur)
                        .opacity(transform.opacity)
                        .animation(
                            deckCardAnimation(for: index, animatedCount: animatedCount),
                            value: presentation.deckPhase
                        )
                    }
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 3)
                .frame(minWidth: stripWidth, alignment: .leading)
                .background {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture {
                            handleBlankSpaceClick()
                        }
                }
            }
            .onChange(of: presentation.deckScrollResetToken) { _, _ in
                guard let firstID = store.items.first?.id else { return }
                var tx = Transaction()
                tx.disablesAnimations = true
                withTransaction(tx) {
                    proxy.scrollTo(firstID, anchor: .leading)
                }
            }
            .onChange(of: presentation.scrollToItemToken) { _, _ in
                guard let targetID = presentation.scrollToItemID else { return }
                let isLast = (store.items.last?.id == targetID)
                DispatchQueue.main.async {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                        proxy.scrollTo(targetID, anchor: isLast ? .trailing : nil)
                    }
                }
            }
        }
        .frame(height: 114)
        .mask {
            if overflows && !presentation.isDeckAnimating {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: .black, location: 0.045),
                        .init(color: .black, location: 0.955),
                        .init(color: .clear, location: 1.0)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            } else {
                Rectangle()
            }
        }
    }

    private struct DeckCardTransform {
        let offsetX: CGFloat
        let offsetY: CGFloat
        let scale: CGFloat
        let opacity: Double
        let blur: CGFloat
    }

    private func deckCardTransform(for index: Int, animatedCount: Int) -> DeckCardTransform {
        let phase = presentation.deckPhase
        if index >= Self.maxAnimatedDeckCards {
            return DeckCardTransform(
                offsetX: 0,
                offsetY: 0,
                scale: 1.0,
                opacity: phase == .spread ? 1.0 : 0.0,
                blur: 0
            )
        }

        let centerIndex = CGFloat(max(1, animatedCount) - 1) / 2.0
        let distanceFromCenter = CGFloat(index) - centerIndex

        switch phase {
        case .spread:
            return DeckCardTransform(offsetX: 0, offsetY: 0, scale: 1.0, opacity: 1.0, blur: 0)
        case .accordionPinched:
            return DeckCardTransform(
                offsetX: -distanceFromCenter * 26.0,
                offsetY: 0,
                scale: 0.91,
                opacity: 0.0,
                blur: 1.5
            )
        case .accordionClosing:
            return DeckCardTransform(
                offsetX: -distanceFromCenter * 30.0,
                offsetY: -3,
                scale: 0.88,
                opacity: 0.0,
                blur: 2.0
            )
        }
    }

    private func deckCardAnimation(for index: Int, animatedCount: Int) -> Animation? {
        switch presentation.deckPhase {
        case .accordionPinched:
            return nil
        case .spread:
            if index < Self.maxAnimatedDeckCards {
                let centerIndex = CGFloat(max(1, animatedCount) - 1) / 2.0
                let ring = Double(abs(CGFloat(index) - centerIndex))
                return .spring(response: 0.46, dampingFraction: 0.85, blendDuration: 0.08)
                    .delay(ring * 0.022)
            }
            return .easeOut(duration: 0.18).delay(0.16)
        case .accordionClosing:
            if index < Self.maxAnimatedDeckCards {
                let maxRing = CGFloat(max(1, animatedCount) - 1) / 2.0
                let ring = abs(CGFloat(index) - maxRing)
                let inwardOrder = Double(max(0, maxRing - ring))
                return .easeInOut(duration: 0.25)
                    .delay(inwardOrder * 0.018)
            }
            return .easeOut(duration: 0.12)
        }
    }

    private var actionBar: some View {
        let targets = store.activeActionItems
        let count = targets.count
        let dragTitle = store.isTargetingSubset ? "Drag \(count)" : "Drag All"
        let copyTitle = store.isTargetingSubset ? "Copy \(count)" : "Copy All"
        let isSingleSelectedZip = (targets.count == 1 && targets[0].isTrayZipBundle)
        let zipTitle = store.isCreatingZip
            ? "Zipping…"
            : (isSingleSelectedZip ? "Zipped" : (store.isTargetingSubset ? "Zip \(count)" : "Zip All"))
        let zipIcon = isSingleSelectedZip ? "checkmark.circle.fill" : "archivebox.fill"

        return HStack(spacing: 8) {
            DragHandleNSButton(
                title: dragTitle,
                systemImage: "arrow.up.right.square.fill",
                isPrimary: true,
                onClick: nil,
                onDragStart: onDragActionItems
            )
            .help("Drag \(store.isTargetingSubset ? "selected" : "all") items out together")

            DragHandleNSButton(
                title: zipTitle,
                systemImage: zipIcon,
                isPrimary: false,
                isDisabled: isSingleSelectedZip || store.isCreatingZip,
                onClick: onClickZip,
                onDragStart: onDragZip
            )
            .help(
                isSingleSelectedZip
                    ? "Selected item is already a ZIP"
                    : "Click to create .zip in tray (⌘-click items to zip a subset), or drag straight out"
            )

            Button(action: onCopyAll) {
                Label(copyTitle, systemImage: "doc.on.doc")
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
            }
            .buttonStyle(ActionBarButtonStyle())
            .help("Copy files to paste into Slack, Mail, or Finder (⌘C)")

            HStack(spacing: 0) {
                Button(action: onCopyStagingPath) {
                    Label("Folder", systemImage: "folder.badge.gearshape")
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                }
                .buttonStyle(ActionBarButtonStyle(roundRight: false))
                .help("Copy temporary folder path for ⌘⇧G → ⌘V in Choose File dialogs")

                Button(action: onRevealStagingFolder) {
                    Image(systemName: "arrow.up.forward")
                        .font(.system(size: 9.5, weight: .bold))
                        .frame(width: 22, height: 26)
                }
                .buttonStyle(ActionBarIconCapStyle())
                .help("Open staging folder in Finder")
            }
        }
        .frame(height: 28)
        .opacity(presentation.deckPhase == .accordionClosing ? 0.0 : 1.0)
        .scaleEffect(presentation.deckPhase == .accordionClosing ? 0.97 : 1.0)
        .animation(.easeOut(duration: 0.20), value: presentation.deckPhase)
    }

    @ViewBuilder
    private var footerBanner: some View {
        if store.isCreatingZip {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text(store.zipProgressLabel ?? "Creating ZIP…")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.88))
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.08)))
        } else if let remaining = store.pendingClearRemaining {
            HStack(spacing: 8) {
                ProgressView(value: max(0, min(remaining, store.pendingClearTotal)), total: max(1, store.pendingClearTotal))
                    .tint(store.isCountdownPaused ? .orange : .accentColor)
                    .frame(width: 72)

                Text(
                    store.isCountdownPaused
                        ? "Auto-clear paused"
                        : "\(store.pendingClearReason ?? "Sent") · clearing in \(Int(ceil(remaining)))s"
                )
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(1)

                Spacer()

                Button("Keep") {
                    store.cancelAutoClear()
                }
                .buttonStyle(TrayPillButtonStyle(background: Color.white.opacity(0.16), foreground: .white))

                Button("Clear") {
                    onClearTray()
                }
                .buttonStyle(TrayPillButtonStyle(background: Color.red.opacity(0.28), foreground: .white))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.07)))
        } else if let toast = store.toastMessage {
            HStack(spacing: 6) {
                Text(toast)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.22)))
        }
    }
}

// MARK: - Drag Handle Button

private struct DragHandleNSButton: NSViewRepresentable {
    let title: String
    let systemImage: String
    let isPrimary: Bool
    var isDisabled: Bool = false
    let onClick: (() -> Void)?
    let onDragStart: (NSView, NSEvent) -> Void

    func makeNSView(context: Context) -> DragHandleControl {
        let view = DragHandleControl()
        view.update(
            title: title,
            systemImage: systemImage,
            isPrimary: isPrimary,
            isDisabled: isDisabled,
            onClick: onClick,
            onDragStart: onDragStart
        )
        return view
    }

    func updateNSView(_ nsView: DragHandleControl, context: Context) {
        nsView.update(
            title: title,
            systemImage: systemImage,
            isPrimary: isPrimary,
            isDisabled: isDisabled,
            onClick: onClick,
            onDragStart: onDragStart
        )
    }
}

private final class DragHandleControl: NSView {
    private let iconView = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private var isPrimary = false
    private var isDisabled = false
    private var isHovered = false
    private var onClick: (() -> Void)?
    private var onDragStart: ((NSView, NSEvent) -> Void)?
    private var mouseDownEvent: NSEvent?
    private var startedDrag = false
    private var tracking: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 8

        iconView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .semibold)
        iconView.contentTintColor = .white

        label.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        label.textColor = .white
        label.lineBreakMode = .byClipping

        let stack = NSStackView(views: [iconView, label])
        stack.orientation = .horizontal
        stack.spacing = 5
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 26),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -10)
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func update(
        title: String,
        systemImage: String,
        isPrimary: Bool,
        isDisabled: Bool,
        onClick: (() -> Void)?,
        onDragStart: @escaping (NSView, NSEvent) -> Void
    ) {
        self.label.stringValue = title
        self.iconView.image = NSImage(systemSymbolName: systemImage, accessibilityDescription: title)
        self.isPrimary = isPrimary
        self.isDisabled = isDisabled
        if isDisabled {
            self.isHovered = false
        }
        self.onClick = onClick
        self.onDragStart = onDragStart
        refreshAppearance()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        guard !isDisabled else { return }
        isHovered = true
        refreshAppearance()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        refreshAppearance()
    }

    override func mouseDown(with event: NSEvent) {
        guard !isDisabled else { return }
        mouseDownEvent = event
        startedDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard !isDisabled, let down = mouseDownEvent, !startedDrag else { return }
        let dist = hypot(event.locationInWindow.x - down.locationInWindow.x, event.locationInWindow.y - down.locationInWindow.y)
        if dist >= 3 {
            startedDrag = true
            onDragStart?(self, down)
        }
    }

    override func mouseUp(with event: NSEvent) {
        defer { mouseDownEvent = nil }
        guard !isDisabled else { return }
        if !startedDrag {
            onClick?()
        }
    }

    private func refreshAppearance() {
        if isDisabled {
            layer?.backgroundColor = NSColor.white.withAlphaComponent(0.06).cgColor
            label.textColor = .white.withAlphaComponent(0.42)
            iconView.contentTintColor = .white.withAlphaComponent(0.42)
        } else if isPrimary {
            layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(isHovered ? 0.95 : 0.82).cgColor
            label.textColor = .white
            iconView.contentTintColor = .white
        } else {
            layer?.backgroundColor = NSColor.white.withAlphaComponent(isHovered ? 0.2 : 0.12).cgColor
            label.textColor = .white
            iconView.contentTintColor = .white
        }
    }
}

// MARK: - Button Styles

private struct HeaderIconStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white.opacity(configuration.isPressed ? 1.0 : 0.78))
            .frame(width: 24, height: 22)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.white.opacity(configuration.isPressed ? 0.2 : 0.08))
            )
    }
}

private struct ActionBarButtonStyle: ButtonStyle {
    var roundRight: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white.opacity(0.95))
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(
                UnevenRoundedRectangle(
                    topLeadingRadius: 8,
                    bottomLeadingRadius: 8,
                    bottomTrailingRadius: roundRight ? 8 : 0,
                    topTrailingRadius: roundRight ? 8 : 0,
                    style: .continuous
                )
                .fill(Color.white.opacity(configuration.isPressed ? 0.24 : 0.12))
            )
    }
}

private struct ActionBarIconCapStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white.opacity(0.85))
            .background(
                UnevenRoundedRectangle(
                    topLeadingRadius: 0,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 8,
                    topTrailingRadius: 8,
                    style: .continuous
                )
                .fill(Color.white.opacity(configuration.isPressed ? 0.28 : 0.17))
            )
    }
}

private struct TrayPillButtonStyle: ButtonStyle {
    let background: Color
    let foreground: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(background.opacity(configuration.isPressed ? 0.85 : 1.0)))
    }
}

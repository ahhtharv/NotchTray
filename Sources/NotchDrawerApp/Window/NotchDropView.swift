import AppKit
import Foundation
import NotchDrawerCore
import UniformTypeIdentifiers

private final class PromiseBatchState: @unchecked Sendable {
    private let lock = NSLock()
    private var urls: [URL] = []
    private var remainingByReceiver: [Int]
    private var completed = false

    init(expectedCounts: [Int]) {
        self.remainingByReceiver = expectedCounts.map { max(1, $0) }
    }

    /// Records a single receiver callback and returns the final URL list exactly once when all receivers finish.
    func record(receiverIndex: Int, fileURL: URL?, succeeded: Bool) -> [URL]? {
        lock.lock()
        defer { lock.unlock() }
        if succeeded, let fileURL {
            urls.append(fileURL)
        }
        guard receiverIndex < remainingByReceiver.count, remainingByReceiver[receiverIndex] > 0 else {
            return nil
        }
        remainingByReceiver[receiverIndex] -= 1
        if !completed && remainingByReceiver.allSatisfy({ $0 == 0 }) {
            completed = true
            return urls
        }
        return nil
    }

    /// Forces completion if any provider never called back for all expected fileNames.
    func finishIfNeeded() -> [URL]? {
        lock.lock()
        defer { lock.unlock() }
        guard !completed else { return nil }
        completed = true
        return urls
    }
}

@MainActor
final class NotchDropView: NSView, NSDraggingSource {
    var onDragEntered: (() -> Void)?
    var onDropTargetedChanged: ((Bool) -> Void)?
    var onHandleDroppedPasteboard: ((NSPasteboard) -> Bool)?
    var onPromiseDropStarted: (() -> Void)?
    var onPromiseDropReceived: (([URL], DroppedImagePayload?) -> Void)?
    var promiseDirectoryProvider: (() throws -> URL)?
    var onDragOutBegan: (([UUID]) -> Void)?
    var onDragOutLeftTray: (() -> Void)?
    var onDragOutEnded: (([UUID], Bool, Bool) -> Void)?
    var activeHitRectProvider: (() -> CGRect?)?

    private var activeDraggedIDs: [UUID] = []
    private var didAutoRetractForDrag = false
    private let filePromiseQueue = OperationQueue()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        filePromiseQueue.name = "com.notchdrawer.filepromises"
        filePromiseQueue.maxConcurrentOperationCount = 2

        var types: [NSPasteboard.PasteboardType] = [
            .fileURL,
            .png,
            PasteboardBridge.jpegPasteboardType,
            PasteboardBridge.webpPasteboardType,
            PasteboardBridge.gifPasteboardType,
            PasteboardBridge.heicPasteboardType,
            PasteboardBridge.svgPasteboardType,
            PasteboardBridge.avifPasteboardType,
            .tiff,
            .string,
            .URL
        ]
        types.append(contentsOf: NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) })
        registerForDraggedTypes(types)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? {
        if let provider = activeHitRectProvider, let hitRect = provider() {
            let localPoint = superview?.convert(point, to: self) ?? point
            if !hitRect.contains(localPoint) {
                return nil
            }
        }
        return super.hitTest(point)
    }

    // MARK: - NSDraggingDestination

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        onDropTargetedChanged?(true)
        onDragEntered?()
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        onDropTargetedChanged?(false)
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        onDropTargetedChanged?(false)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onDropTargetedChanged?(false)
        let pb = sender.draggingPasteboard

        // Prefer existing real file URLs first when provided (avoids unnecessary promise round-trips).
        if let fileURLs = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !fileURLs.isEmpty {
            return onHandleDroppedPasteboard?(pb) ?? false
        }

        // Handle NSFilePromiseReceiver asynchronously (e.g. Photos, Mail attachments, web images).
        if let receivers = pb.readObjects(forClasses: [NSFilePromiseReceiver.self], options: nil) as? [NSFilePromiseReceiver],
           !receivers.isEmpty {
            let fallbackImage = PasteboardBridge.extractImage(from: pb)
            onPromiseDropStarted?()

            let destRoot: URL
            if let provided = try? promiseDirectoryProvider?() {
                destRoot = provided
            } else {
                let fallbackDir = FileManager.default.temporaryDirectory
                    .appendingPathComponent("NotchDrawer/promise-\(UUID().uuidString.prefix(8))", isDirectory: true)
                try? FileManager.default.createDirectory(at: fallbackDir, withIntermediateDirectories: true)
                destRoot = fallbackDir
            }

            Self.collectPromisedFiles(
                from: receivers,
                destination: destRoot,
                queue: filePromiseQueue
            ) { [weak self] receivedURLs in
                Task { @MainActor [weak self] in
                    self?.onPromiseDropReceived?(receivedURLs, fallbackImage)
                }
            }
            return true
        }

        return onHandleDroppedPasteboard?(pb) ?? false
    }

    // Must be `nonisolated` so the completion closure handed to `NSFilePromiseReceiver`
    // does not inherit `@MainActor` isolation and crash when called on `filePromiseQueue`.
    // Uses bounded per-receiver tracking instead of `DispatchGroup.leave()` so multi-file
    // promises can never underflow and crash the app.
    private nonisolated static func collectPromisedFiles(
        from receivers: [NSFilePromiseReceiver],
        destination: URL,
        queue: OperationQueue,
        onComplete: @escaping @Sendable ([URL]) -> Void
    ) {
        let batch = PromiseBatchState(expectedCounts: receivers.map { $0.fileNames.count })

        for (index, receiver) in receivers.enumerated() {
            receiver.receivePromisedFiles(
                atDestination: destination,
                options: [:],
                operationQueue: queue
            ) { fileURL, error in
                if let finalURLs = batch.record(receiverIndex: index, fileURL: fileURL, succeeded: error == nil) {
                    DispatchQueue.main.async {
                        onComplete(finalURLs)
                    }
                }
            }
        }

        // Safety barrier in case a source delivers fewer files than declared.
        queue.addBarrierBlock {
            if let finalURLs = batch.finishIfNeeded() {
                DispatchQueue.main.async {
                    onComplete(finalURLs)
                }
            }
        }
    }

    // MARK: - Outgoing Drag Session (Fanned-Stack Preview + Auto-Retract)

    func beginDragSession(items: [TrayItem], from sourceView: NSView, event: NSEvent) {
        let healthy = items.filter {
            $0.health != .missing &&
            (ProtectedFolderGuard.isProtectedUserFolder($0.url) || FileManager.default.fileExists(atPath: $0.url.path))
        }
        guard !healthy.isEmpty else { return }

        activeDraggedIDs = healthy.map(\.id)
        didAutoRetractForDrag = false
        onDragOutBegan?(activeDraggedIDs)

        let stackImage = makeFannedStackPreview(for: healthy)
        let originInSelf = convert(event.locationInWindow, from: nil)

        let draggingItems: [NSDraggingItem] = healthy.enumerated().map { index, item in
            let dragItem = NSDraggingItem(pasteboardWriter: item.url as NSURL)
            let frame = NSRect(
                x: originInSelf.x - stackImage.size.width / 2,
                y: originInSelf.y - stackImage.size.height / 2,
                width: stackImage.size.width,
                height: stackImage.size.height
            )
            // Draw the fanned stack once on the top item so the preview stays super crisp.
            if index == 0 {
                dragItem.setDraggingFrame(frame, contents: stackImage)
            } else {
                dragItem.setDraggingFrame(frame, contents: NSImage(size: NSSize(width: 1, height: 1)))
            }
            return dragItem
        }

        beginDraggingSession(with: draggingItems, event: event, source: self)
    }

    func beginZipDragSession(zipURL: URL, itemIDs: [UUID], from sourceView: NSView, event: NSEvent) {
        activeDraggedIDs = itemIDs
        didAutoRetractForDrag = false
        onDragOutBegan?(itemIDs)

        let icon = NSWorkspace.shared.icon(forFile: zipURL.path)
        icon.size = NSSize(width: 64, height: 64)
        let originInSelf = convert(event.locationInWindow, from: nil)
        let frame = NSRect(x: originInSelf.x - 32, y: originInSelf.y - 32, width: 64, height: 64)

        let dragItem = NSDraggingItem(pasteboardWriter: zipURL as NSURL)
        dragItem.setDraggingFrame(frame, contents: icon)
        beginDraggingSession(with: [dragItem], event: event, source: self)
    }

    // MARK: - NSDraggingSource

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .generic] : [.copy, .move]
    }

    func draggingSession(_ session: NSDraggingSession, movedTo screenPoint: NSPoint) {
        guard !didAutoRetractForDrag, let winFrame = window?.frame else { return }
        let safeZone = winFrame.insetBy(dx: -28, dy: -28)
        if !safeZone.contains(screenPoint) {
            didAutoRetractForDrag = true
            onDragOutLeftTray?()
        }
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        let droppedInsideSelf: Bool
        if let window, let hitRect = activeHitRectProvider?() {
            let winPoint = window.convertPoint(fromScreen: screenPoint)
            let localPoint = convert(winPoint, from: nil)
            droppedInsideSelf = hitRect.contains(localPoint)
        } else {
            droppedInsideSelf = window?.frame.contains(screenPoint) ?? false
        }
        let ids = activeDraggedIDs
        activeDraggedIDs = []
        didAutoRetractForDrag = false
        onDragOutEnded?(ids, operation != [], droppedInsideSelf)
    }

    // MARK: - Vertical Mouse Wheel → Horizontal Card Strip Scroll

    override func scrollWheel(with event: NSEvent) {
        // Convert non-trackpad vertical wheel ticks into smooth horizontal scrolling.
        if !event.hasPreciseScrollingDeltas,
           abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX),
           let horizontalScroll = findHorizontalScrollView(in: self) {
            let clip = horizontalScroll.contentView
            var newOrigin = clip.bounds.origin
            let maxX = max(0, (horizontalScroll.documentView?.bounds.width ?? 0) - clip.bounds.width)
            newOrigin.x = max(0, min(maxX, newOrigin.x - event.scrollingDeltaY * 14))
            clip.scroll(to: newOrigin)
            horizontalScroll.reflectScrolledClipView(clip)
            return
        }
        super.scrollWheel(with: event)
    }

    private func findHorizontalScrollView(in root: NSView) -> NSScrollView? {
        for subview in root.subviews {
            if let sv = subview as? NSScrollView,
               let doc = sv.documentView,
               doc.bounds.width > sv.contentView.bounds.width + 2 {
                return sv
            }
            if let found = findHorizontalScrollView(in: subview) {
                return found
            }
        }
        return nil
    }

    // MARK: - Fanned-Stack Drag Preview Renderer

    private func makeFannedStackPreview(for items: [TrayItem]) -> NSImage {
        let size = NSSize(width: 96, height: 96)
        let image = NSImage(size: size)
        image.lockFocus()

        let sample = Array(items.prefix(3).reversed())
        let angles: [CGFloat] = sample.count == 1 ? [0] : (sample.count == 2 ? [8, -4] : [12, -9, 0])

        for (idx, item) in sample.enumerated() {
            let ctx = NSGraphicsContext.current?.cgContext
            ctx?.saveGState()
            ctx?.translateBy(x: size.width / 2, y: size.height / 2)
            ctx?.rotate(by: angles[idx] * .pi / 180)

            let cardRect = NSRect(x: -28, y: -30, width: 56, height: 60)
            let path = NSBezierPath(roundedRect: cardRect, xRadius: 10, yRadius: 10)
            NSColor(white: 0.12, alpha: 0.96).setFill()
            path.fill()
            NSColor(white: 1.0, alpha: 0.22).setStroke()
            path.lineWidth = 1.2
            path.stroke()

            let icon: NSImage
            if item.isDirectory {
                icon = NSWorkspace.shared.icon(for: .folder)
            } else if ProtectedFolderGuard.isProtectedUserFolder(item.url) {
                let utType = UTType(filenameExtension: item.fileExtension) ?? .data
                icon = NSWorkspace.shared.icon(for: utType)
            } else {
                icon = NSWorkspace.shared.icon(forFile: item.url.path)
            }
            icon.draw(in: NSRect(x: -18, y: -18, width: 36, height: 36))
            ctx?.restoreGState()
        }

        if items.count > 1 {
            let badgeText = "\(items.count)" as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 12, weight: .bold),
                .foregroundColor: NSColor.white
            ]
            let textSize = badgeText.size(withAttributes: attrs)
            let bw = max(24, textSize.width + 12)
            let bh: CGFloat = 22
            let badgeRect = NSRect(x: size.width - bw - 4, y: size.height - bh - 6, width: bw, height: bh)
            let badgePath = NSBezierPath(roundedRect: badgeRect, xRadius: bh / 2, yRadius: bh / 2)
            NSColor.controlAccentColor.setFill()
            badgePath.fill()
            NSColor.white.withAlphaComponent(0.35).setStroke()
            badgePath.lineWidth = 1
            badgePath.stroke()

            badgeText.draw(
                at: NSPoint(x: badgeRect.midX - textSize.width / 2, y: badgeRect.midY - textSize.height / 2),
                withAttributes: attrs
            )
        }

        image.unlockFocus()
        return image
    }
}

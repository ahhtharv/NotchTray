import AppKit
import NotchDrawerCore
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class NotchWindowController {
    let store: TrayStore
    private let presentation = NotchPresentationModel()
    private let panel: NotchPanel
    private let dropView: NotchDropView
    private let hostingView: NSHostingView<NotchDrawerRootView>

    private let pointerTracker = GlobalPointerTracker()
    private let quickLook = QuickLookCoordinator()
    private let zipQuickLook = ZipQuickLookWindowController()
    private let airDrop = AirDropCoordinator()
    private var stateMachine = HoverStateMachine()

    private(set) var displayState: TrayDisplayState = .hidden
    private var currentScreen: NSScreen?
    private var floatingAnchor: CGPoint?
    private var healthTimer: Timer?
    private var shrinkWindowTask: Task<Void, Never>?
    private var expandAnimationTask: Task<Void, Never>?
    private var deckAnimationTask: Task<Void, Never>?
    private var geometryAnimationTask: Task<Void, Never>?
    private var animatedLayoutItemCountOverride: Int?
    private var isTransitioningFromFloating = false
    private var draggingOutMouseUpElapsed: TimeInterval = 0
    private var lastStagingFolderURL: URL?

    private let shadowPadX: CGFloat = 28
    private let shadowPadBottom: CGFloat = 28

    var onStateChanged: ((TrayDisplayState) -> Void)?
    var onItemsUpdated: (() -> Void)?

    init(store: TrayStore) {
        self.store = store
        self.panel = NotchPanel(contentRect: NSRect(x: 0, y: 0, width: 220, height: 34))
        self.dropView = NotchDropView(frame: NSRect(x: 0, y: 0, width: 220, height: 34))

        weak var weakSelf: NotchWindowController?
        let rootView = NotchDrawerRootView(
            store: store,
            presentation: presentation,
            onExpandFromPill: { weakSelf?.expandAtNotch() },
            onCollapse: { weakSelf?.collapse() },
            onPasteClipboard: { weakSelf?.pasteClipboardAndPeek() },
            onAirDrop: { weakSelf?.handleAirDrop() },
            onCopyAll: { weakSelf?.handleCopyAll() },
            onClickZip: { weakSelf?.handleClickZip() },
            onCopyStagingPath: { weakSelf?.handleCopyStagingPath() },
            onRevealStagingFolder: { weakSelf?.handleRevealStagingFolder() },
            onQuickLookItem: { item in weakSelf?.quickLook.togglePreview(for: [item]) },
            onDragActionItems: { view, event in
                guard let self = weakSelf else { return }
                self.dropView.beginDragSession(items: self.store.activeActionItems, from: view, event: event)
            },
            onDragSingleItem: { item, view, event in
                guard let self = weakSelf else { return }
                if self.store.selectedIDs.contains(item.id) && self.store.selectedIDs.count > 1 {
                    self.dropView.beginDragSession(items: self.store.activeActionItems, from: view, event: event)
                } else {
                    self.dropView.beginDragSession(items: [item], from: view, event: event)
                }
            },
            onDragZip: { view, event in
                weakSelf?.handleDragZip(from: view, event: event)
            },
            onDropURLsOntoZip: { zipID, urls in
                weakSelf?.handleDropURLsOntoZip(zipItemID: zipID, urls: urls)
            },
            onToggleZipPeek: { zipID in
                weakSelf?.handleToggleZipPeek(zipID: zipID)
            },
            onClearTray: {
                weakSelf?.handleAnimatedClearTray()
            },
            onUndoClear: {
                weakSelf?.handleAnimatedUndoClear()
            }
        )
        self.hostingView = NSHostingView(rootView: rootView)
        hostingView.autoresizingMask = [.width, .height]
        hostingView.frame = dropView.bounds
        dropView.addSubview(hostingView)
        panel.contentView = dropView
        weakSelf = self

        dropView.activeHitRectProvider = { [weak self] in
            self?.activeLocalHitRect()
        }

        wireCallbacks()
    }

    func start() {
        currentScreen = screenForCursor() ?? NSScreen.main
        stateMachine.dwellSeconds = TimeInterval(store.settings.hoverDwellMilliseconds) / 1000.0

        store.onItemsCountChanged = { [weak self] in
            self?.handleItemsCountChanged()
        }
        store.onBannerStateChanged = { [weak self] in
            self?.updatePanelGeometry(animated: true)
        }

        updatePanelGeometry(animated: false)
        panel.orderFrontRegardless()
        updateMousePassthrough(isDragging: false)

        pointerTracker.start()

        healthTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.store.isEmpty else { return }
                self.store.refreshFileHealth()
            }
        }

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.resetPosition()
            }
        }

        NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: panel,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.store.renamingItemID != nil else { return }
                self.store.cancelRenaming()
            }
        }
    }

    func stop() {
        cancelDeckAnimationIfNeeded()
        geometryAnimationTask?.cancel()
        geometryAnimationTask = nil
        expandAnimationTask?.cancel()
        expandAnimationTask = nil
        shrinkWindowTask?.cancel()
        shrinkWindowTask = nil
        isTransitioningFromFloating = false
        pointerTracker.stop()
        healthTimer?.invalidate()
        healthTimer = nil
        quickLook.closeIfVisible()
        zipQuickLook.closeIfVisible()
    }

    // MARK: - External Triggers

    func toggleSummonAtCursor() {
        if displayState == .floatingAtCursor || displayState == .expanded {
            collapse()
        } else {
            summonAtCursor(NSEvent.mouseLocation)
        }
    }

    func summonAtCursor(_ location: CGPoint) {
        currentScreen = screenContaining(point: location) ?? screenForCursor() ?? NSScreen.main
        floatingAnchor = location
        store.refreshFileHealth()
        transition(to: .floatingAtCursor, animated: true)
        performHaptic()
    }

    func expandAtNotch() {
        currentScreen = screenForCursor() ?? NSScreen.main
        floatingAnchor = nil
        store.refreshFileHealth()
        transition(to: .expanded, animated: true)
    }

    func collapse() {
        cancelDeckAnimationIfNeeded()
        store.peekingZipID = nil
        store.cancelRenaming()
        quickLook.closeIfVisible()
        zipQuickLook.closeIfVisible()
        stateMachine.cancelLinger()
        floatingAnchor = nil
        let target: TrayDisplayState = store.isEmpty ? .hidden : .loadedPill
        transition(to: target, animated: true)
    }

    func receiveExternalFiles(_ urls: [URL], sourceLabel: String = "Finder") {
        cancelDeckAnimationIfNeeded()
        var added = 0
        for url in urls {
            if store.stagingManager.isManagedPath(url) {
                if store.addEphemeralFile(at: url) { added += 1 }
            } else if store.addFileURL(url) {
                added += 1
            }
        }
        if added > 0 {
            performHaptic()
            expandAtNotch()
            stateMachine.triggerPostDropLinger()
            if store.items.count > 5, let focused = store.focusedItemID {
                presentation.requestScroll(to: focused)
            }
            store.showToast("Added \(added) item\(added == 1 ? "" : "s") from \(sourceLabel)")
        } else {
            expandAtNotch()
        }
    }

    func pasteClipboardAndPeek() {
        cancelDeckAnimationIfNeeded()
        let added = PasteboardBridge.ingestFromClipboard(into: store)
        if added > 0 {
            performHaptic()
            if displayState == .hidden {
                transition(to: .loadedPill, animated: true)
            } else if displayState == .expanded || displayState == .floatingAtCursor {
                stateMachine.triggerPostDropLinger()
            }
            if store.items.count > 5, let focused = store.focusedItemID {
                presentation.requestScroll(to: focused)
            }
            store.showToast("Added \(added) item\(added == 1 ? "" : "s") from clipboard")
        } else {
            store.showToast("Nothing new on clipboard")
        }
        renderView()
    }

    func resetPosition() {
        cancelDeckAnimationIfNeeded()
        geometryAnimationTask?.cancel()
        geometryAnimationTask = nil
        expandAnimationTask?.cancel()
        expandAnimationTask = nil
        shrinkWindowTask?.cancel()
        shrinkWindowTask = nil
        isTransitioningFromFloating = false
        store.cancelRenaming()
        quickLook.closeIfVisible()
        zipQuickLook.closeIfVisible()
        stateMachine.resetTimers()
        floatingAnchor = nil
        currentScreen = screenForCursor() ?? NSScreen.main
        let target: TrayDisplayState = store.isEmpty ? .hidden : .loadedPill
        displayState = target
        presentation.isFloatingVisible = false
        presentation.displayState = target
        updatePanelGeometry(animated: false)
        panel.orderFrontRegardless()
        updateMousePassthrough(isDragging: false)
        store.showToast("Position reset")
    }

    // MARK: - Callback Wiring

    private func wireCallbacks() {
        pointerTracker.onTick = { [weak self] snapshot in
            self?.handlePointerTick(snapshot)
        }

        pointerTracker.onOptionDoubleTapDuringDrag = { [weak self] cursor in
            guard let self, !self.store.isDraggingOut else { return }
            self.summonAtCursor(cursor)
        }

        quickLook.onVisibilityChanged = { [weak self] visible in
            guard let self else { return }
            self.store.isQuickLookOpen = visible || self.zipQuickLook.isCurrentlyVisible
            if !visible && (self.displayState == .expanded || self.displayState == .floatingAtCursor) {
                self.stateMachine.triggerPostDropLinger(seconds: 2.5)
                self.panel.makeKey()
            }
        }

        zipQuickLook.onVisibilityChanged = { [weak self] visible, activeID in
            guard let self else { return }
            self.store.peekingZipID = visible ? activeID : nil
            self.store.isQuickLookOpen = visible || self.quickLook.isCurrentlyVisible
            if !visible && (self.displayState == .expanded || self.displayState == .floatingAtCursor) {
                self.stateMachine.triggerPostDropLinger(seconds: 2.5)
                self.panel.makeKey()
            }
        }

        airDrop.onCompleted = { [weak self] ids, succeeded in
            guard let self else { return }
            self.store.isAirDropOpen = false
            self.store.handleDragOutCompleted(
                itemIDs: ids,
                succeeded: succeeded,
                droppedInsideSelf: false
            )
            if succeeded {
                self.performHaptic()
            }
            self.renderView()
        }

        panel.onKeyEvent = { [weak self] event in
            self?.handleKeyEvent(event) ?? false
        }

        dropView.onDragEntered = { [weak self] in
            guard let self else { return }
            if self.displayState != .expanded && self.displayState != .floatingAtCursor {
                self.expandAtNotch()
                self.performHaptic()
            }
        }

        dropView.onDropTargetedChanged = { [weak self] targeted in
            guard let self, self.presentation.isDropTargeted != targeted else { return }
            withAnimation(.easeInOut(duration: 0.14)) {
                self.presentation.isDropTargeted = targeted
            }
        }

        dropView.onHandleDroppedPasteboard = { [weak self] pb in
            self?.ingestDroppedPasteboard(pb) ?? false
        }

        dropView.onPromiseDropStarted = { [weak self] in
            self?.stateMachine.triggerPostDropLinger()
        }

        dropView.onPromiseDropReceived = { [weak self] urls, fallbackImage in
            self?.ingestPromisedDrop(urls: urls, fallbackImage: fallbackImage)
        }

        dropView.promiseDirectoryProvider = { [weak self] in
            guard let self else {
                throw StagingError.noHealthyItems
            }
            return try self.store.stagingManager.makePromiseDirectory()
        }

        dropView.onDragOutBegan = { [weak self] _ in
            self?.store.isDraggingOut = true
        }

        dropView.onDragOutLeftTray = { [weak self] in
            guard let self else { return }
            self.stateMachine.cancelLinger()
            // Auto-retract once dragged away so we don't block top-of-screen drop targets (unless pinned).
            if !self.store.isPinned && (self.displayState == .expanded || self.displayState == .floatingAtCursor) {
                self.transition(to: self.store.isEmpty ? .hidden : .loadedPill, animated: true)
            }
        }

        dropView.onDragOutEnded = { [weak self] ids, succeeded, droppedInsideSelf in
            guard let self else { return }
            self.store.handleDragOutCompleted(
                itemIDs: ids,
                succeeded: succeeded,
                droppedInsideSelf: droppedInsideSelf
            )
            if succeeded && !droppedInsideSelf {
                self.performHaptic()
            }
            self.renderView()
        }
    }

    // MARK: - Pointer & State Machine Loop

    private var zipPeekExtraHeight: CGFloat { 0 }

    private func handleToggleZipPeek(zipID: UUID) {
        guard let item = store.items.first(where: { $0.id == zipID && $0.isTrayZipBundle }) else {
            zipQuickLook.closeIfVisible()
            return
        }
        quickLook.closeIfVisible()
        zipQuickLook.toggle(for: item, on: currentScreen ?? NSScreen.main)
    }

    private func handlePointerTick(_ snapshot: TrackedPointerSnapshot) {
        stateMachine.dwellSeconds = TimeInterval(store.settings.hoverDwellMilliseconds) / 1000.0

        // Self-healing modal locks: never allow stale Quick Look or missed drag-end events to wedge auto-close.
        let anyQLVisible = quickLook.isCurrentlyVisible || zipQuickLook.isCurrentlyVisible
        if store.isQuickLookOpen != anyQLVisible {
            store.isQuickLookOpen = anyQLVisible
            if !anyQLVisible && (displayState == .expanded || displayState == .floatingAtCursor) {
                stateMachine.triggerPostDropLinger(seconds: 2.5)
            }
        }
        if store.peekingZipID != zipQuickLook.activeZipID {
            store.peekingZipID = zipQuickLook.activeZipID
        }
        if store.isDraggingOut && !snapshot.isLeftMouseDown {
            draggingOutMouseUpElapsed += snapshot.deltaTime
            if draggingOutMouseUpElapsed >= 0.35 {
                store.isDraggingOut = false
                draggingOutMouseUpElapsed = 0
            }
        } else {
            draggingOutMouseUpElapsed = 0
        }

        // Follow cursor across monitors whenever tray is closed or anticipating.
        if displayState == .hidden || displayState == .anticipating || displayState == .loadedPill {
            if let screen = screenContaining(point: snapshot.location), screen != currentScreen {
                currentScreen = screen
                updatePanelGeometry(animated: false)
            }
        }

        guard let screen = currentScreen ?? NSScreen.main else { return }
        let metrics = makeMetrics(for: screen)
        let layout = NotchGeometry.layout(
            for: metrics,
            itemCount: store.items.count,
            hasBanner: hasActiveBanner,
            extraHeight: zipPeekExtraHeight
        )

        let activeExpandedRect = (displayState == .floatingAtCursor)
            ? layout.frame(for: .floatingAtCursor, cursorLocation: floatingAnchor ?? snapshot.location, screen: metrics)
            : layout.expandedRect

        let zones = layout.hoverZones(activeExpandedRect: activeExpandedRect)
        let activeVisualRect = activeVisualScreenRect(layout: layout, metrics: metrics, cursorLocation: snapshot.location)
        store.isPointerOverTray = (displayState == .expanded || displayState == .floatingAtCursor || displayState == .loadedPill)
            && activeVisualRect.insetBy(dx: -8, dy: -8).contains(snapshot.location)

        let menuOpen = (displayState == .hidden || displayState == .loadedPill) &&
            zones.notchTriggerRect.contains(snapshot.location) &&
            pointerTracker.isMenuDropdownLikelyOpen()

        let sample = PointerSample(
            location: snapshot.location,
            horizontalVelocity: snapshot.horizontalVelocity,
            verticalVelocity: snapshot.verticalVelocity,
            deltaTime: snapshot.deltaTime,
            isSystemDragActive: snapshot.isSystemDragActive,
            isDroppableDrag: snapshot.isDroppableDrag,
            isDraggingOutOfTray: store.isDraggingOut,
            isHoverPaused: store.settings.isHoverPaused(),
            isMenuDropdownOpen: menuOpen,
            isCursorVisible: snapshot.isCursorVisible,
            isModalLocked: store.isModalLocked,
            hasItems: !store.isEmpty
        )

        let transitionResult = stateMachine.step(
            currentState: displayState,
            sample: sample,
            zones: zones
        )

        if transitionResult.shouldTriggerAnticipationHaptic {
            performHaptic()
        }

        if transitionResult.nextState != displayState {
            transition(to: transitionResult.nextState, animated: true)
        } else {
            updateMousePassthrough(isDragging: snapshot.isSystemDragActive)
        }
    }

    private func transition(to nextState: TrayDisplayState, animated: Bool) {
        let prevState = displayState
        let wasExpanded = (prevState == .expanded || prevState == .floatingAtCursor)
        let willBeExpanded = (nextState == .expanded || nextState == .floatingAtCursor)
        let enteringFloating = (nextState == .floatingAtCursor)
        let leavingFloating = (prevState == .floatingAtCursor && !enteringFloating)

        shrinkWindowTask?.cancel()
        shrinkWindowTask = nil
        expandAnimationTask?.cancel()
        expandAnimationTask = nil
        geometryAnimationTask?.cancel()
        geometryAnimationTask = nil
        isTransitioningFromFloating = false

        if willBeExpanded && !wasExpanded {
            store.refreshFileHealth()
        } else if !willBeExpanded {
            store.peekingZipID = nil
        }

        displayState = nextState
        panel.allowsKeyStatus = willBeExpanded

        guard let screen = currentScreen ?? NSScreen.main else { return }
        let metrics = makeMetrics(for: screen)
        let layout = NotchGeometry.layout(
            for: metrics,
            itemCount: store.items.count,
            hasBanner: hasActiveBanner,
            extraHeight: zipPeekExtraHeight
        )
        syncPresentationMetrics(from: layout)

        // Ensure window canvas is large enough BEFORE running the spring morph so shadows/ears never clip.
        if enteringFloating {
            let floatingRect = layout.frame(
                for: .floatingAtCursor,
                cursorLocation: floatingAnchor ?? NSEvent.mouseLocation,
                screen: metrics
            )
            let canvas = floatingRect.insetBy(dx: -shadowPadX, dy: -shadowPadBottom)
            panel.setFrame(canvas, display: true)
            presentation.isFloatingVisible = false
            presentation.displayState = .floatingAtCursor
            withAnimation(.spring(response: 0.40, dampingFraction: 0.82, blendDuration: 0.1)) {
                presentation.isFloatingVisible = true
            }
        } else if leavingFloating {
            isTransitioningFromFloating = true
            let fadeDuration: TimeInterval = (nextState == .expanded) ? 0.16 : 0.22
            let delayMs = animated ? ((nextState == .expanded) ? 185 : 250) : 0

            withAnimation(.easeOut(duration: fadeDuration)) {
                presentation.isFloatingVisible = false
            }

            if nextState == .expanded {
                scheduleWindowShrink(delayMs: delayMs) { [weak self] in
                    guard let self, self.displayState == .expanded else { return }
                    self.isTransitioningFromFloating = false
                    self.floatingAnchor = nil

                    guard let activeScreen = self.currentScreen ?? NSScreen.main else { return }
                    let freshMetrics = self.makeMetrics(for: activeScreen)
                    let freshLayout = NotchGeometry.layout(
                        for: freshMetrics,
                        itemCount: self.store.items.count,
                        hasBanner: self.hasActiveBanner,
                        extraHeight: self.zipPeekExtraHeight
                    )
                    let fullCanvas = self.dockedCanvasRect(for: freshLayout, metrics: freshMetrics)

                    // Pre-position the transparent canvas at the notch while compact, then bloom open cleanly.
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    self.syncPresentationMetrics(from: freshLayout)
                    self.presentation.displayState = self.store.isEmpty ? .hidden : .loadedPill
                    self.panel.setFrame(fullCanvas, display: true)
                    self.hostingView.layoutSubtreeIfNeeded()
                    CATransaction.commit()

                    self.expandAnimationTask = Task { @MainActor [weak self] in
                        await Task.yield()
                        guard let self, !Task.isCancelled, self.displayState == .expanded else { return }
                        self.stateMachine.triggerPostDropLinger()
                        withAnimation(.spring(response: 0.40, dampingFraction: 0.82, blendDuration: 0.12)) {
                            self.presentation.displayState = .expanded
                        }
                        self.panel.makeKey()
                        self.updateMousePassthrough(isDragging: self.pointerTracker.currentIsSystemDragActive)
                    }
                }
            } else {
                let restingFrame = restingCanvasRect(for: nextState, layout: layout, metrics: metrics)
                scheduleWindowShrink(delayMs: delayMs) { [weak self] in
                    guard let self, self.displayState == nextState else { return }
                    self.isTransitioningFromFloating = false
                    self.presentation.displayState = nextState
                    self.panel.setFrame(restingFrame, display: true)
                    self.updateMousePassthrough(isDragging: self.pointerTracker.currentIsSystemDragActive)
                }
            }
        } else {
            let fullCanvas = dockedCanvasRect(for: layout, metrics: metrics)
            let shouldExpandCanvasFirst = (nextState == .expanded || nextState == .anticipating)
            let shouldStayExpandedCanvas = shouldExpandCanvasFirst || (wasExpanded && nextState != .expanded)

            if shouldExpandCanvasFirst && animated {
                // Step 1: Pre-size the transparent canvas with zero implicit animation while the
                // notch shape is still at its compact size so expansion radiates purely from center.
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                panel.setFrame(fullCanvas, display: true)
                hostingView.layoutSubtreeIfNeeded()
                CATransaction.commit()

                // Step 2: Launch the radial spring on the next run-loop turn after layout settles.
                expandAnimationTask = Task { @MainActor [weak self] in
                    await Task.yield()
                    guard let self, !Task.isCancelled, self.displayState == nextState else { return }
                    withAnimation(.spring(response: 0.40, dampingFraction: 0.82, blendDuration: 0.12)) {
                        self.presentation.displayState = nextState
                    }
                }
            } else {
                if shouldStayExpandedCanvas {
                    panel.setFrame(fullCanvas, display: true)
                }

                // Closing animation intentionally kept identical.
                let morphAnimation: Animation = willBeExpanded
                    ? .spring(response: 0.40, dampingFraction: 0.82, blendDuration: 0.12)
                    : .spring(response: 0.46, dampingFraction: 0.88, blendDuration: 0.12)

                if animated {
                    withAnimation(morphAnimation) {
                        presentation.displayState = nextState
                    }
                } else {
                    presentation.displayState = nextState
                }

                if !willBeExpanded && nextState != .anticipating {
                    let restingFrame = restingCanvasRect(for: nextState, layout: layout, metrics: metrics)
                    scheduleWindowShrink(delayMs: animated ? 480 : 0) { [weak self] in
                        guard let self, self.displayState == nextState else { return }
                        self.panel.setFrame(restingFrame, display: true)
                        self.updateMousePassthrough(isDragging: self.pointerTracker.currentIsSystemDragActive)
                    }
                }
            }
        }

        updateMousePassthrough(isDragging: pointerTracker.currentIsSystemDragActive)
        onStateChanged?(nextState)

        if willBeExpanded {
            panel.makeKey()
        } else if wasExpanded {
            panel.resignKey()
        }
    }

    private func scheduleWindowShrink(delayMs: Int, action: @escaping @MainActor () -> Void) {
        shrinkWindowTask?.cancel()
        if delayMs <= 0 {
            action()
            return
        }
        shrinkWindowTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(delayMs))
            guard let _ = self, !Task.isCancelled else { return }
            action()
        }
    }

    private func updateMousePassthrough(isDragging: Bool) {
        switch displayState {
        case .hidden:
            // When dragging a file, accept drops on the sensor rect; otherwise stay click-through so menu bar works!
            panel.ignoresMouseEvents = !isDragging
        case .anticipating:
            panel.ignoresMouseEvents = !isDragging
        case .loadedPill, .expanded, .floatingAtCursor:
            panel.ignoresMouseEvents = false
        }
    }

    private func updatePanelGeometry(
        animated: Bool,
        springResponse: Double = 0.40,
        springDamping: Double = 0.85
    ) {
        guard let screen = currentScreen ?? NSScreen.main else { return }
        let metrics = makeMetrics(for: screen)
        let layout = NotchGeometry.layout(
            for: metrics,
            itemCount: animatedLayoutItemCountOverride ?? store.items.count,
            hasBanner: hasActiveBanner,
            extraHeight: zipPeekExtraHeight
        )

        // Don't move or resize the window mid-fade-out while handing off from cursor to notch.
        if isTransitioningFromFloating {
            if animated {
                withAnimation(.spring(response: springResponse, dampingFraction: springDamping, blendDuration: 0.1)) {
                    self.syncPresentationMetrics(from: layout)
                }
            } else {
                syncPresentationMetrics(from: layout)
            }
            return
        }

        let targetCanvas: CGRect
        switch displayState {
        case .floatingAtCursor:
            let floatingRect = layout.frame(
                for: .floatingAtCursor,
                cursorLocation: floatingAnchor ?? NSEvent.mouseLocation,
                screen: metrics
            )
            targetCanvas = floatingRect.insetBy(dx: -shadowPadX, dy: -shadowPadBottom)
        case .expanded, .anticipating:
            targetCanvas = dockedCanvasRect(for: layout, metrics: metrics)
        case .loadedPill, .hidden:
            targetCanvas = restingCanvasRect(for: displayState, layout: layout, metrics: metrics)
        }

        if animated && displayState == .expanded {
            let currentFrame = panel.frame
            let needsExpand = targetCanvas.width > currentFrame.width + 0.5 || targetCanvas.height > currentFrame.height + 0.5
            let needsShrink = targetCanvas.width < currentFrame.width - 0.5 || targetCanvas.height < currentFrame.height - 0.5

            if needsExpand {
                shrinkWindowTask?.cancel()
                shrinkWindowTask = nil
                geometryAnimationTask?.cancel()

                let preWidth = max(currentFrame.width, targetCanvas.width)
                let preHeight = max(currentFrame.height, targetCanvas.height)
                let preExpandCanvas = CGRect(
                    x: targetCanvas.midX - preWidth / 2,
                    y: targetCanvas.maxY - preHeight,
                    width: preWidth,
                    height: preHeight
                )

                CATransaction.begin()
                CATransaction.setDisableActions(true)
                panel.setFrame(preExpandCanvas, display: true)
                hostingView.layoutSubtreeIfNeeded()
                CATransaction.commit()

                geometryAnimationTask = Task { @MainActor [weak self] in
                    await Task.yield()
                    guard let self, !Task.isCancelled else { return }
                    withAnimation(.spring(response: springResponse, dampingFraction: springDamping, blendDuration: 0.1)) {
                        self.syncPresentationMetrics(from: layout)
                    }
                    self.geometryAnimationTask = nil
                }

                if preExpandCanvas != targetCanvas {
                    scheduleWindowShrink(delayMs: 500) { [weak self] in
                        guard let self, self.displayState == .expanded else { return }
                        self.panel.setFrame(targetCanvas, display: true)
                    }
                }
            } else if needsShrink {
                geometryAnimationTask?.cancel()
                geometryAnimationTask = nil

                withAnimation(.spring(response: springResponse, dampingFraction: springDamping, blendDuration: 0.1)) {
                    self.syncPresentationMetrics(from: layout)
                }

                scheduleWindowShrink(delayMs: 500) { [weak self] in
                    guard let self, self.displayState == .expanded else { return }
                    self.panel.setFrame(targetCanvas, display: true)
                }
            } else {
                geometryAnimationTask?.cancel()
                geometryAnimationTask = nil
                withAnimation(.spring(response: springResponse, dampingFraction: springDamping, blendDuration: 0.1)) {
                    self.syncPresentationMetrics(from: layout)
                }
            }
            return
        }

        geometryAnimationTask?.cancel()
        geometryAnimationTask = nil
        if animated {
            withAnimation(.spring(response: springResponse, dampingFraction: springDamping, blendDuration: 0.1)) {
                self.syncPresentationMetrics(from: layout)
            }
        } else {
            syncPresentationMetrics(from: layout)
        }

        if shrinkWindowTask == nil || targetCanvas.width > panel.frame.width || targetCanvas.height > panel.frame.height {
            panel.setFrame(targetCanvas, display: true)
        }
    }

    private func syncPresentationMetrics(from layout: NotchLayout) {
        presentation.hasHardwareNotch = layout.hasHardwareNotch
        presentation.notchWidth = layout.notchWidth
        presentation.notchHeight = layout.notchHeight
        presentation.pillSize = layout.loadedPillRect.size
        presentation.expandedSize = layout.expandedRect.size
    }

    private func dockedCanvasRect(for layout: NotchLayout, metrics: ScreenMetrics) -> CGRect {
        let width = layout.expandedRect.width + shadowPadX * 2
        let height = layout.expandedRect.height + shadowPadBottom + (layout.hasHardwareNotch ? 0 : 8)
        let topY = metrics.frame.maxY - (layout.hasHardwareNotch ? 0 : (metrics.frame.maxY - metrics.visibleFrame.maxY + 2))
        return CGRect(
            x: metrics.frame.midX - width / 2,
            y: topY - height,
            width: width,
            height: height
        )
    }

    private func restingCanvasRect(for state: TrayDisplayState, layout: NotchLayout, metrics: ScreenMetrics) -> CGRect {
        switch state {
        case .loadedPill:
            let pill = layout.loadedPillRect
            let topPad: CGFloat = layout.hasHardwareNotch ? 0 : 6
            let width = pill.width + 24
            let height = pill.height + topPad + 16
            return CGRect(
                x: pill.midX - width / 2,
                y: pill.maxY + topPad - height,
                width: width,
                height: height
            )
        default:
            return layout.sensorRect
        }
    }

    private func activeVisualScreenRect(layout: NotchLayout, metrics: ScreenMetrics, cursorLocation: CGPoint) -> CGRect {
        switch displayState {
        case .floatingAtCursor:
            return layout.frame(for: .floatingAtCursor, cursorLocation: floatingAnchor ?? cursorLocation, screen: metrics)
        default:
            return layout.frame(for: displayState, cursorLocation: cursorLocation, screen: metrics)
        }
    }

    private func activeLocalHitRect() -> CGRect? {
        guard let screen = currentScreen ?? NSScreen.main else { return nil }
        let metrics = makeMetrics(for: screen)
        let layout = NotchGeometry.layout(
            for: metrics,
            itemCount: store.items.count,
            hasBanner: hasActiveBanner,
            extraHeight: zipPeekExtraHeight
        )
        let screenRect = activeVisualScreenRect(layout: layout, metrics: metrics, cursorLocation: NSEvent.mouseLocation)
        let winRect = panel.convertFromScreen(screenRect)
        return dropView.convert(winRect, from: nil).insetBy(dx: -4, dy: -4)
    }

    private func handleItemsCountChanged() {
        onItemsUpdated?()
        if let activeZip = zipQuickLook.activeZipID,
           !store.items.contains(where: { $0.id == activeZip }) {
            zipQuickLook.closeIfVisible()
        }
        if store.isEmpty && (displayState == .loadedPill) {
            transition(to: .hidden, animated: true)
            return
        }
        if !store.isEmpty && displayState == .hidden {
            transition(to: .loadedPill, animated: true)
            return
        }
        updatePanelGeometry(animated: true)
    }

    private var hasActiveBanner: Bool {
        store.isCreatingZip || store.pendingClearRemaining != nil || store.toastMessage != nil
    }

    private func renderView() {
        // Persistent @Observable presentation model updates SwiftUI automatically;
        // just keep the dynamic height in sync when banners appear/disappear.
        updatePanelGeometry(animated: true)
    }

    // MARK: - Actions

    private func cancelDeckAnimationIfNeeded() {
        let wasClosing = (presentation.deckPhase == .accordionClosing)
        deckAnimationTask?.cancel()
        deckAnimationTask = nil
        animatedLayoutItemCountOverride = nil
        if wasClosing && !store.isEmpty {
            store.clearTray(saveForUndo: true)
        }
        if presentation.deckPhase != .spread {
            var tx = Transaction()
            tx.disablesAnimations = true
            withTransaction(tx) {
                presentation.deckPhase = .spread
            }
        }
    }

    private func handleAnimatedUndoClear() {
        guard store.canUndoClear else { return }
        deckAnimationTask?.cancel()
        deckAnimationTask = nil
        geometryAnimationTask?.cancel()
        geometryAnimationTask = nil

        // Keep notch width compact while the restored items mount invisibly in their pinched center pose.
        animatedLayoutItemCountOverride = 0
        var tx = Transaction()
        tx.disablesAnimations = true
        withTransaction(tx) {
            presentation.deckPhase = .accordionPinched
        }

        store.undoLastClear()
        presentation.deckScrollResetToken += 1
        performHaptic()
        stateMachine.triggerPostDropLinger()

        // Pre-expand only the invisible outer canvas before gliding the visible black notch wider.
        if let screen = currentScreen ?? NSScreen.main {
            let metrics = makeMetrics(for: screen)
            let targetLayout = NotchGeometry.layout(
                for: metrics,
                itemCount: store.items.count,
                hasBanner: hasActiveBanner,
                extraHeight: zipPeekExtraHeight
            )
            let targetCanvas: CGRect
            if displayState == .floatingAtCursor {
                targetCanvas = targetLayout.frame(
                    for: .floatingAtCursor,
                    cursorLocation: floatingAnchor ?? NSEvent.mouseLocation,
                    screen: metrics
                ).insetBy(dx: -shadowPadX, dy: -shadowPadBottom)
            } else if displayState == .expanded {
                targetCanvas = dockedCanvasRect(for: targetLayout, metrics: metrics)
            } else {
                targetCanvas = panel.frame
            }
            if targetCanvas.width > panel.frame.width + 0.5 || targetCanvas.height > panel.frame.height + 0.5 {
                shrinkWindowTask?.cancel()
                shrinkWindowTask = nil
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                panel.setFrame(targetCanvas, display: true)
                hostingView.layoutSubtreeIfNeeded()
                CATransaction.commit()
            }
        }

        deckAnimationTask = Task { @MainActor [weak self] in
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(25))
            guard let self, !Task.isCancelled else { return }
            self.animatedLayoutItemCountOverride = nil

            if let screen = self.currentScreen ?? NSScreen.main {
                let metrics = self.makeMetrics(for: screen)
                let layout = NotchGeometry.layout(
                    for: metrics,
                    itemCount: self.store.items.count,
                    hasBanner: self.hasActiveBanner,
                    extraHeight: self.zipPeekExtraHeight
                )
                withAnimation(.spring(response: 0.46, dampingFraction: 0.85, blendDuration: 0.08)) {
                    self.syncPresentationMetrics(from: layout)
                    self.presentation.deckPhase = .spread
                }
            } else {
                self.presentation.deckPhase = .spread
            }
            self.deckAnimationTask = nil
        }
    }

    private func handleAnimatedClearTray() {
        guard !store.isEmpty else { return }
        if presentation.deckPhase == .accordionClosing {
            return
        }
        deckAnimationTask?.cancel()
        deckAnimationTask = nil
        geometryAnimationTask?.cancel()
        geometryAnimationTask = nil

        guard displayState == .expanded || displayState == .floatingAtCursor else {
            store.clearTray(saveForUndo: true)
            return
        }

        presentation.deckScrollResetToken += 1
        stateMachine.triggerPostDropLinger()

        // Start gliding the black notch smoothly narrower right alongside the inward accordion pinch.
        animatedLayoutItemCountOverride = 0
        updatePanelGeometry(animated: true, springResponse: 0.44, springDamping: 0.88)

        deckAnimationTask = Task { @MainActor [weak self] in
            await Task.yield()
            guard let self, !Task.isCancelled else { return }
            self.presentation.deckPhase = .accordionClosing
            try? await Task.sleep(for: .milliseconds(285))
            guard !Task.isCancelled else { return }
            self.animatedLayoutItemCountOverride = nil
            withAnimation(.easeOut(duration: 0.16)) {
                self.store.clearTray(saveForUndo: true)
            }
            self.performHaptic()
            var tx = Transaction()
            tx.disablesAnimations = true
            withTransaction(tx) {
                self.presentation.deckPhase = .spread
            }
            self.stateMachine.triggerPostDropLinger()
            self.deckAnimationTask = nil
        }
    }

    private func handleAirDrop() {
        guard !airDrop.isSending else { return }
        let targets = store.activeActionItems
        guard !targets.isEmpty else {
            store.showToast("No available items to AirDrop")
            return
        }
        let isSubset = store.isTargetingSubset
        let sentCount = airDrop.send(items: targets)
        if sentCount > 0 {
            store.isAirDropOpen = true
            performHaptic()
            if isSubset {
                store.showToast("AirDropping \(sentCount) selected item\(sentCount == 1 ? "" : "s")…")
            } else {
                store.showToast("AirDropping all \(sentCount) item\(sentCount == 1 ? "" : "s")…")
            }
        } else {
            store.showToast("AirDrop isn't available for these items")
        }
    }

    private func handleCopyAll() {
        let targets = store.activeActionItems
        let copiedCount = PasteboardBridge.copyItems(targets)
        guard copiedCount > 0 else {
            store.showToast("No available files to copy")
            return
        }
        performHaptic()
        store.showToast("Copied \(copiedCount) item\(copiedCount == 1 ? "" : "s")")
        if !store.isTargetingSubset {
            store.scheduleAutoClear(reason: "Copied")
        }
    }

    private func handleClickZip() {
        guard !store.isCreatingZip else { return }
        Task {
            do {
                let zipItem = try await store.createZipIntoTray()
                performHaptic()
                stateMachine.triggerPostDropLinger()
                presentation.requestScroll(to: zipItem.id)
                store.showToast("Added \(zipItem.displayName) to tray")
                renderView()
            } catch {
                store.showToast(error.localizedDescription)
                renderView()
            }
        }
    }

    private func handleDropURLsOntoZip(zipItemID: UUID, urls: [URL]) {
        guard !store.isCreatingZip else { return }
        Task {
            do {
                let updated = try await store.addItemsToZipBundle(zipItemID: zipItemID, newURLs: urls)
                zipQuickLook.refreshIfShowing(item: updated)
                presentation.requestScroll(to: updated.id)
                store.showToast("Updated \(updated.displayName) (\(updated.bundledFileNames.count) files)")
                handleSuccessfulDropIntoTray()
            } catch {
                store.showToast(error.localizedDescription)
                renderView()
            }
        }
    }

    private func handleDragZip(from view: NSView, event: NSEvent) {
        guard !store.isCreatingZip else { return }
        let targets = store.activeActionItems
        guard !targets.isEmpty else { return }

        // Synchronously build on userInitiated drag gesture for crisp instant drag start.
        do {
            let zipURL = try store.stagingManager.createZipArchive(for: targets)
            store.stagingManager.protectForDeferredRemoval(zipURL, after: 60)
            dropView.beginZipDragSession(
                zipURL: zipURL,
                itemIDs: targets.map(\.id),
                from: view,
                event: event
            )
        } catch {
            store.showToast(error.localizedDescription)
        }
    }

    private func handleCopyStagingPath() {
        store.showToast("Preparing folder…", duration: 1.5)
        Task {
            do {
                let folderURL = try await store.createStagingFolderForActionItemsAsync()
                lastStagingFolderURL = folderURL
                _ = PasteboardBridge.copyPlainText(folderURL.path)
                performHaptic()
                store.showToast("Path copied — press ⌘⇧G → ⌘V in Open dialog", duration: 3.0)
                renderView()
            } catch {
                store.showToast(error.localizedDescription)
            }
        }
    }

    private func handleRevealStagingFolder() {
        if let existing = lastStagingFolderURL, FileManager.default.fileExists(atPath: existing.path) {
            NSWorkspace.shared.activateFileViewerSelecting([existing])
            return
        }
        store.showToast("Preparing folder…", duration: 1.5)
        Task {
            do {
                let folderURL = try await store.createStagingFolderForActionItemsAsync()
                lastStagingFolderURL = folderURL
                NSWorkspace.shared.activateFileViewerSelecting([folderURL])
            } catch {
                store.showToast(error.localizedDescription)
            }
        }
    }

    // MARK: - Dropped Pasteboard Ingestion

    private func handleSuccessfulDropIntoTray() {
        cancelDeckAnimationIfNeeded()
        performHaptic()
        stateMachine.triggerPostDropLinger()
        if store.items.count > 5, let focused = store.focusedItemID {
            presentation.requestScroll(to: focused)
        }
        if displayState == .floatingAtCursor {
            floatingAnchor = nil
            transition(to: .expanded, animated: true)
        } else {
            renderView()
        }
    }

    private func ingestPromisedDrop(urls: [URL], fallbackImage: DroppedImagePayload?) {
        var added = 0
        for url in urls {
            if store.stagingManager.isManagedPath(url) {
                var finalURL = url
                if UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true,
                   SmartNamer.shouldReplaceWebImageName(url.lastPathComponent) {
                    let friendlyName = SmartNamer.webImageFileName(
                        preferredName: url.lastPathComponent,
                        fallbackExtension: url.pathExtension
                    )
                    finalURL = (try? store.stagingManager.renameEphemeralFile(at: url, to: friendlyName)) ?? url
                }
                if store.addEphemeralFile(at: finalURL) { added += 1 }
            } else if store.addFileURL(url) {
                added += 1
            }
        }

        if added == 0, let fallback = fallbackImage {
            let name = SmartNamer.webImageFileName(preferredName: fallback.preferredName, fallbackExtension: fallback.fileExtension)
            if let saved = try? store.stagingManager.saveEphemeralData(fallback.data, fileName: name),
               store.addEphemeralFile(at: saved) {
                added += 1
            }
        }

        if added > 0 {
            handleSuccessfulDropIntoTray()
        } else {
            store.showToast("Could not save dropped image")
            renderView()
        }
    }

    private func ingestDroppedPasteboard(_ pb: NSPasteboard) -> Bool {
        var added = 0

        // 1. Existing file URLs (zero-copy references).
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            for url in urls {
                if store.stagingManager.isManagedPath(url) {
                    if store.addEphemeralFile(at: url) { added += 1 }
                } else if store.addFileURL(url) {
                    added += 1
                }
            }
            if added > 0 {
                handleSuccessfulDropIntoTray()
            } else {
                renderView()
            }
            return true
        }

        // 2. Dropped image bytes (web images, screenshots).
        if let image = PasteboardBridge.extractImage(from: pb) {
            let name = SmartNamer.webImageFileName(preferredName: image.preferredName, fallbackExtension: image.fileExtension)
            if let saved = try? store.stagingManager.saveEphemeralData(image.data, fileName: name),
               store.addEphemeralFile(at: saved) {
                handleSuccessfulDropIntoTray()
                return true
            }
        }

        // 3. Dropped plain text snippet (smart slug + extension detection).
        if let text = pb.string(forType: .string),
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if let saved = try? store.stagingManager.saveEphemeralText(text),
               store.addEphemeralFile(at: saved) {
                handleSuccessfulDropIntoTray()
                return true
            }
        }

        return false
    }

    // MARK: - Keyboard Control

    private func handleKeyEvent(_ event: NSEvent) -> Bool {
        // Don't hijack typing while inline-renaming an item.
        if store.renamingItemID != nil {
            if event.keyCode == 53 { // Esc
                store.cancelRenaming()
                return true
            }
            return false
        }

        let cmd = event.modifierFlags.contains(.command)
        if cmd {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "a":
                store.selectAll()
                return true
            case "c":
                handleCopyAll()
                return true
            case "v":
                pasteClipboardAndPeek()
                return true
            default:
                return false
            }
        }

        switch event.keyCode {
        case 53: // Esc
            if zipQuickLook.isCurrentlyVisible {
                zipQuickLook.closeIfVisible()
                return true
            }
            collapse()
            return true
        case 123: // Left arrow
            store.moveFocus(delta: -1)
            if let focused = store.focusedItemID {
                presentation.requestScroll(to: focused)
            }
            if quickLook.isCurrentlyVisible,
               let id = store.focusedItemID,
               let item = store.items.first(where: { $0.id == id }) {
                quickLook.updatePreview(for: [item])
            }
            return true
        case 124: // Right arrow
            store.moveFocus(delta: 1)
            if let focused = store.focusedItemID {
                presentation.requestScroll(to: focused)
            }
            if quickLook.isCurrentlyVisible,
               let id = store.focusedItemID,
               let item = store.items.first(where: { $0.id == id }) {
                quickLook.updatePreview(for: [item])
            }
            return true
        case 49: // Space → separate ZIP Quick Look window for tray ZIP bundles, else native Quick Look
            if zipQuickLook.isCurrentlyVisible {
                zipQuickLook.closeIfVisible()
                return true
            }
            let targets = store.activeActionItems
            let focusedItem = store.focusedItemID.flatMap { id in store.items.first(where: { $0.id == id }) }
            let previewCandidate = focusedItem ?? (targets.count == 1 ? targets.first : nil)

            if let candidate = previewCandidate, candidate.isTrayZipBundle {
                quickLook.closeIfVisible()
                handleToggleZipPeek(zipID: candidate.id)
                return true
            }

            if let focusedItem {
                quickLook.togglePreview(for: [focusedItem])
            } else {
                quickLook.togglePreview(for: targets)
            }
            return true
        case 51, 117: // Delete / Forward Delete
            store.removeSelectedItems()
            return true
        case 36: // Return → inline rename ephemeral item
            if let focused = store.focusedItemID {
                store.beginRenaming(id: focused)
                return true
            }
            return false
        default:
            return false
        }
    }

    // MARK: - Screen & Haptics Helpers

    private func makeMetrics(for screen: NSScreen) -> ScreenMetrics {
        ScreenMetrics(
            frame: screen.frame,
            visibleFrame: screen.visibleFrame,
            safeAreaTop: screen.safeAreaInsets.top,
            auxiliaryTopLeftArea: screen.auxiliaryTopLeftArea,
            auxiliaryTopRightArea: screen.auxiliaryTopRightArea
        )
    }

    private func screenForCursor() -> NSScreen? {
        screenContaining(point: NSEvent.mouseLocation)
    }

    private func screenContaining(point: CGPoint) -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(point) }
    }

    private func performHaptic() {
        guard store.settings.enableHaptics else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }
}

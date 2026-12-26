import CoreGraphics
import Foundation

public struct PointerSample: Equatable, Sendable {
    public let location: CGPoint
    public let horizontalVelocity: CGFloat
    public let verticalVelocity: CGFloat
    public let deltaTime: TimeInterval
    public let isSystemDragActive: Bool
    public let isDroppableDrag: Bool
    public let isDraggingOutOfTray: Bool
    public let isHoverPaused: Bool
    public let isMenuDropdownOpen: Bool
    public let isCursorVisible: Bool
    public let isModalLocked: Bool
    public let hasItems: Bool

    public init(
        location: CGPoint,
        horizontalVelocity: CGFloat = 0,
        verticalVelocity: CGFloat = 0,
        deltaTime: TimeInterval,
        isSystemDragActive: Bool = false,
        isDroppableDrag: Bool = true,
        isDraggingOutOfTray: Bool = false,
        isHoverPaused: Bool = false,
        isMenuDropdownOpen: Bool = false,
        isCursorVisible: Bool = true,
        isModalLocked: Bool = false,
        hasItems: Bool = false
    ) {
        self.location = location
        self.horizontalVelocity = horizontalVelocity
        self.verticalVelocity = verticalVelocity
        self.deltaTime = deltaTime
        self.isSystemDragActive = isSystemDragActive
        self.isDroppableDrag = isDroppableDrag
        self.isDraggingOutOfTray = isDraggingOutOfTray
        self.isHoverPaused = isHoverPaused
        self.isMenuDropdownOpen = isMenuDropdownOpen
        self.isCursorVisible = isCursorVisible
        self.isModalLocked = isModalLocked
        self.hasItems = hasItems
    }
}

public struct HoverZones: Equatable, Sendable {
    public let notchTriggerRect: CGRect
    public let anticipationRect: CGRect
    public let pillRect: CGRect
    public let loadedHoverRect: CGRect
    public let dragOpenRect: CGRect
    public let expandedRect: CGRect

    public init(
        notchTriggerRect: CGRect,
        anticipationRect: CGRect,
        pillRect: CGRect,
        loadedHoverRect: CGRect? = nil,
        dragOpenRect: CGRect? = nil,
        expandedRect: CGRect
    ) {
        self.notchTriggerRect = notchTriggerRect
        self.anticipationRect = anticipationRect
        self.pillRect = pillRect
        self.loadedHoverRect = loadedHoverRect ?? pillRect
        self.dragOpenRect = dragOpenRect ?? notchTriggerRect
        self.expandedRect = expandedRect
    }
}

public struct HoverTransition: Equatable, Sendable {
    public let nextState: TrayDisplayState
    public let shouldTriggerAnticipationHaptic: Bool

    public init(nextState: TrayDisplayState, shouldTriggerAnticipationHaptic: Bool = false) {
        self.nextState = nextState
        self.shouldTriggerAnticipationHaptic = shouldTriggerAnticipationHaptic
    }
}

/// Deterministic, platform-agnostic hover/drag wakeup and collapse-hysteresis state machine.
public struct HoverStateMachine: Sendable {
    public var dwellSeconds: TimeInterval
    public var loadedDwellSeconds: TimeInterval
    public var maxHorizontalHoverVelocity: CGFloat
    public var collapseGraceSeconds: TimeInterval
    public var predictiveExitGraceSeconds: TimeInterval
    public var collapseSafeMargin: CGFloat
    public var postDropLingerSeconds: TimeInterval
    public var anticipationAutoOpenSeconds: TimeInterval
    public var predictiveMinUpwardVelocity: CGFloat

    public private(set) var dwellElapsed: TimeInterval = 0
    public private(set) var exitElapsed: TimeInterval = 0
    public private(set) var lingerRemaining: TimeInterval = 0
    public private(set) var anticipationElapsed: TimeInterval = 0
    public private(set) var openedPredictively: Bool = false

    public init(
        dwellSeconds: TimeInterval = 0.25,
        loadedDwellSeconds: TimeInterval = 0.08,
        maxHorizontalHoverVelocity: CGFloat = 280,
        collapseGraceSeconds: TimeInterval = 0.30,
        predictiveExitGraceSeconds: TimeInterval = 0.22,
        collapseSafeMargin: CGFloat = 24,
        postDropLingerSeconds: TimeInterval = 5.0,
        anticipationAutoOpenSeconds: TimeInterval = 0.11,
        predictiveMinUpwardVelocity: CGFloat = 340
    ) {
        self.dwellSeconds = dwellSeconds
        self.loadedDwellSeconds = loadedDwellSeconds
        self.maxHorizontalHoverVelocity = maxHorizontalHoverVelocity
        self.collapseGraceSeconds = collapseGraceSeconds
        self.predictiveExitGraceSeconds = predictiveExitGraceSeconds
        self.collapseSafeMargin = collapseSafeMargin
        self.postDropLingerSeconds = postDropLingerSeconds
        self.anticipationAutoOpenSeconds = anticipationAutoOpenSeconds
        self.predictiveMinUpwardVelocity = predictiveMinUpwardVelocity
    }

    public mutating func triggerPostDropLinger(seconds: TimeInterval? = nil) {
        lingerRemaining = max(lingerRemaining, seconds ?? postDropLingerSeconds)
        exitElapsed = 0
    }

    public mutating func cancelLinger() {
        lingerRemaining = 0
    }

    public mutating func resetTimers() {
        dwellElapsed = 0
        exitElapsed = 0
        lingerRemaining = 0
        anticipationElapsed = 0
        openedPredictively = false
    }

    public mutating func step(
        currentState: TrayDisplayState,
        sample: PointerSample,
        zones: HoverZones
    ) -> HoverTransition {
        let restingState: TrayDisplayState = sample.hasItems ? .loadedPill : .hidden
        let dt = (sample.deltaTime.isFinite && sample.deltaTime > 0) ? sample.deltaTime : 0

        let wasLingering = lingerRemaining > 0
        if lingerRemaining > 0 {
            lingerRemaining = max(0, lingerRemaining - dt)
        }

        // 1. System drag-over-notch wakeup (widened catch zone + 5-shield predictive pre-open + lip auto-open).
        if sample.isSystemDragActive {
            // Shield #4: never wake or re-open while the user is dragging files out of NotchDrawer.
            if sample.isDraggingOutOfTray {
                dwellElapsed = 0
                anticipationElapsed = 0
                return HoverTransition(nextState: currentState)
            }

            exitElapsed = 0
            switch currentState {
            case .expanded, .floatingAtCursor:
                if zones.expandedRect.contains(sample.location) {
                    openedPredictively = false
                }
                return HoverTransition(nextState: currentState)

            case .hidden, .anticipating, .loadedPill:
                let directDragZone = sample.hasItems
                    ? zones.dragOpenRect.union(zones.notchTriggerRect).union(zones.loadedHoverRect)
                    : zones.dragOpenRect.union(zones.notchTriggerRect)

                if directDragZone.contains(sample.location) {
                    dwellElapsed = 0
                    anticipationElapsed = 0
                    openedPredictively = false
                    return HoverTransition(
                        nextState: .expanded,
                        shouldTriggerAnticipationHaptic: currentState != .anticipating
                    )
                }

                if zones.anticipationRect.contains(sample.location) {
                    dwellElapsed = 0
                    let entered = currentState != .anticipating

                    // 5-shield guarded predictive opening:
                    // (1) real droppable content (blocks window/tab drags),
                    // (2) not dragging out (checked above),
                    // (3) brisk upward velocity,
                    // (4) clearly upward trajectory toward the notch,
                    // (5) upper-screen anticipation runway only.
                    if sample.isDroppableDrag &&
                        sample.verticalVelocity >= predictiveMinUpwardVelocity &&
                        sample.verticalVelocity >= abs(sample.horizontalVelocity) * 1.15 {
                        let topY = zones.notchTriggerRect.maxY
                        let dy = max(0, topY - sample.location.y)
                        let projectedX = sample.location.x + sample.horizontalVelocity * (dy / max(1, sample.verticalVelocity))
                        if projectedX >= zones.dragOpenRect.minX && projectedX <= zones.dragOpenRect.maxX {
                            anticipationElapsed = 0
                            openedPredictively = true
                            return HoverTransition(
                                nextState: .expanded,
                                shouldTriggerAnticipationHaptic: entered
                            )
                        }
                    }

                    // Auto-open if holding a real droppable drag inside the magnetic lip briefly.
                    if sample.isDroppableDrag {
                        anticipationElapsed += dt
                        if anticipationElapsed >= anticipationAutoOpenSeconds {
                            anticipationElapsed = 0
                            openedPredictively = false
                            return HoverTransition(
                                nextState: .expanded,
                                shouldTriggerAnticipationHaptic: entered
                            )
                        }
                    } else {
                        anticipationElapsed = 0
                    }

                    return HoverTransition(
                        nextState: .anticipating,
                        shouldTriggerAnticipationHaptic: entered
                    )
                }

                dwellElapsed = 0
                anticipationElapsed = 0
                return HoverTransition(nextState: restingState)
            }
        }

        // 2. Non-drag state transitions.
        anticipationElapsed = 0
        switch currentState {
        case .anticipating:
            dwellElapsed = 0
            exitElapsed = 0
            openedPredictively = false
            return HoverTransition(nextState: restingState)

        case .hidden, .loadedPill:
            exitElapsed = 0
            openedPredictively = false
            if sample.isHoverPaused || sample.isMenuDropdownOpen || !sample.isCursorVisible {
                dwellElapsed = 0
                return HoverTransition(nextState: restingState)
            }

            if currentState == .loadedPill {
                let targetRect = zones.loadedHoverRect.union(zones.pillRect).union(zones.notchTriggerRect)
                let isSlowEnough = abs(sample.horizontalVelocity) < maxHorizontalHoverVelocity
                let isUpwardIntent = sample.verticalVelocity > 120 && sample.verticalVelocity >= abs(sample.horizontalVelocity) * 0.45

                if targetRect.contains(sample.location) && (isSlowEnough || isUpwardIntent) {
                    dwellElapsed += dt
                    if dwellElapsed >= min(dwellSeconds, loadedDwellSeconds) {
                        dwellElapsed = 0
                        return HoverTransition(nextState: .expanded)
                    }
                } else {
                    dwellElapsed = 0
                }
            } else {
                if zones.notchTriggerRect.contains(sample.location) && abs(sample.horizontalVelocity) < maxHorizontalHoverVelocity {
                    dwellElapsed += dt
                    if dwellElapsed >= dwellSeconds {
                        dwellElapsed = 0
                        return HoverTransition(nextState: .expanded)
                    }
                } else {
                    dwellElapsed = 0
                }
            }
            return HoverTransition(nextState: restingState)

        case .expanded, .floatingAtCursor:
            dwellElapsed = 0
            if zones.expandedRect.contains(sample.location) {
                openedPredictively = false
            }
            if sample.isModalLocked || wasLingering {
                exitElapsed = 0
                return HoverTransition(nextState: currentState)
            }

            let safeZone = zones.expandedRect.insetBy(dx: -collapseSafeMargin, dy: -collapseSafeMargin)
            if safeZone.contains(sample.location) {
                exitElapsed = 0
                return HoverTransition(nextState: currentState)
            }

            // Shield #5: retreat quietly and promptly if a predictive pre-open is abandoned mid-flick.
            let requiredGrace = openedPredictively
                ? min(collapseGraceSeconds, predictiveExitGraceSeconds)
                : collapseGraceSeconds
            exitElapsed += dt
            if exitElapsed >= requiredGrace {
                exitElapsed = 0
                openedPredictively = false
                return HoverTransition(nextState: restingState)
            }
            return HoverTransition(nextState: currentState)
        }
    }
}

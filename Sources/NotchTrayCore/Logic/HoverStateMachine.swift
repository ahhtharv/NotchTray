import CoreGraphics
import Foundation

public struct PointerSample: Equatable, Sendable {
    public let location: CGPoint
    public let horizontalVelocity: CGFloat
    public let deltaTime: TimeInterval
    public let isSystemDragActive: Bool
    public let isHoverPaused: Bool
    public let isMenuDropdownOpen: Bool
    public let isCursorVisible: Bool
    public let isModalLocked: Bool
    public let hasItems: Bool

    public init(
        location: CGPoint,
        horizontalVelocity: CGFloat = 0,
        deltaTime: TimeInterval,
        isSystemDragActive: Bool = false,
        isHoverPaused: Bool = false,
        isMenuDropdownOpen: Bool = false,
        isCursorVisible: Bool = true,
        isModalLocked: Bool = false,
        hasItems: Bool = false
    ) {
        self.location = location
        self.horizontalVelocity = horizontalVelocity
        self.deltaTime = deltaTime
        self.isSystemDragActive = isSystemDragActive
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
    public let expandedRect: CGRect

    public init(
        notchTriggerRect: CGRect,
        anticipationRect: CGRect,
        pillRect: CGRect,
        expandedRect: CGRect
    ) {
        self.notchTriggerRect = notchTriggerRect
        self.anticipationRect = anticipationRect
        self.pillRect = pillRect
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
    public var maxHorizontalHoverVelocity: CGFloat
    public var collapseGraceSeconds: TimeInterval
    public var collapseSafeMargin: CGFloat
    public var postDropLingerSeconds: TimeInterval

    public private(set) var dwellElapsed: TimeInterval = 0
    public private(set) var exitElapsed: TimeInterval = 0
    public private(set) var lingerRemaining: TimeInterval = 0

    public init(
        dwellSeconds: TimeInterval = 0.25,
        maxHorizontalHoverVelocity: CGFloat = 280,
        collapseGraceSeconds: TimeInterval = 0.30,
        collapseSafeMargin: CGFloat = 24,
        postDropLingerSeconds: TimeInterval = 5.0
    ) {
        self.dwellSeconds = dwellSeconds
        self.maxHorizontalHoverVelocity = maxHorizontalHoverVelocity
        self.collapseGraceSeconds = collapseGraceSeconds
        self.collapseSafeMargin = collapseSafeMargin
        self.postDropLingerSeconds = postDropLingerSeconds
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

        // 1. System drag-over-notch wakeup (0ms dwell in trigger rect, magnetic lip in anticipation rect).
        if sample.isSystemDragActive {
            exitElapsed = 0
            switch currentState {
            case .expanded, .floatingAtCursor:
                return HoverTransition(nextState: currentState)

            case .hidden, .anticipating, .loadedPill:
                if zones.notchTriggerRect.contains(sample.location) ||
                    (sample.hasItems && zones.pillRect.contains(sample.location)) {
                    dwellElapsed = 0
                    return HoverTransition(
                        nextState: .expanded,
                        shouldTriggerAnticipationHaptic: currentState != .anticipating
                    )
                }
                if zones.anticipationRect.contains(sample.location) {
                    dwellElapsed = 0
                    let entered = currentState != .anticipating
                    return HoverTransition(
                        nextState: .anticipating,
                        shouldTriggerAnticipationHaptic: entered
                    )
                }
                dwellElapsed = 0
                return HoverTransition(nextState: restingState)
            }
        }

        // 2. Non-drag state transitions.
        switch currentState {
        case .anticipating:
            dwellElapsed = 0
            exitElapsed = 0
            return HoverTransition(nextState: restingState)

        case .hidden, .loadedPill:
            exitElapsed = 0
            if sample.isHoverPaused || sample.isMenuDropdownOpen || !sample.isCursorVisible {
                dwellElapsed = 0
                return HoverTransition(nextState: restingState)
            }

            let targetRect = (currentState == .loadedPill)
                ? zones.pillRect.union(zones.notchTriggerRect)
                : zones.notchTriggerRect

            if targetRect.contains(sample.location) && abs(sample.horizontalVelocity) < maxHorizontalHoverVelocity {
                dwellElapsed += dt
                if dwellElapsed >= dwellSeconds {
                    dwellElapsed = 0
                    return HoverTransition(nextState: .expanded)
                }
            } else {
                dwellElapsed = 0
            }
            return HoverTransition(nextState: restingState)

        case .expanded, .floatingAtCursor:
            dwellElapsed = 0
            if sample.isModalLocked || wasLingering {
                exitElapsed = 0
                return HoverTransition(nextState: currentState)
            }

            let safeZone = zones.expandedRect.insetBy(dx: -collapseSafeMargin, dy: -collapseSafeMargin)
            if safeZone.contains(sample.location) {
                exitElapsed = 0
                return HoverTransition(nextState: currentState)
            }

            exitElapsed += dt
            if exitElapsed >= collapseGraceSeconds {
                exitElapsed = 0
                return HoverTransition(nextState: restingState)
            }
            return HoverTransition(nextState: currentState)
        }
    }
}

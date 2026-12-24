import CoreGraphics
import Foundation

public struct ScreenMetrics: Equatable, Sendable {
    public let frame: CGRect
    public let visibleFrame: CGRect
    public let safeAreaTop: CGFloat
    public let auxiliaryTopLeftArea: CGRect?
    public let auxiliaryTopRightArea: CGRect?

    public init(
        frame: CGRect,
        visibleFrame: CGRect,
        safeAreaTop: CGFloat = 0,
        auxiliaryTopLeftArea: CGRect? = nil,
        auxiliaryTopRightArea: CGRect? = nil
    ) {
        self.frame = frame
        self.visibleFrame = visibleFrame
        self.safeAreaTop = safeAreaTop
        self.auxiliaryTopLeftArea = auxiliaryTopLeftArea
        self.auxiliaryTopRightArea = auxiliaryTopRightArea
    }
}

public struct NotchLayout: Equatable, Sendable {
    public let hasHardwareNotch: Bool
    public let notchWidth: CGFloat
    public let notchHeight: CGFloat
    public let sensorRect: CGRect
    public let anticipationRect: CGRect
    public let loadedPillRect: CGRect
    public let loadedHoverRect: CGRect
    public let dragOpenRect: CGRect
    public let expandedRect: CGRect

    public init(
        hasHardwareNotch: Bool,
        notchWidth: CGFloat,
        notchHeight: CGFloat,
        sensorRect: CGRect,
        anticipationRect: CGRect,
        loadedPillRect: CGRect,
        loadedHoverRect: CGRect? = nil,
        dragOpenRect: CGRect? = nil,
        expandedRect: CGRect
    ) {
        self.hasHardwareNotch = hasHardwareNotch
        self.notchWidth = notchWidth
        self.notchHeight = notchHeight
        self.sensorRect = sensorRect
        self.anticipationRect = anticipationRect
        self.loadedPillRect = loadedPillRect
        self.loadedHoverRect = loadedHoverRect ?? loadedPillRect
        self.dragOpenRect = dragOpenRect ?? sensorRect
        self.expandedRect = expandedRect
    }

    public func hoverZones(activeExpandedRect: CGRect? = nil) -> HoverZones {
        HoverZones(
            notchTriggerRect: sensorRect,
            anticipationRect: anticipationRect,
            pillRect: loadedPillRect,
            loadedHoverRect: loadedHoverRect,
            dragOpenRect: dragOpenRect,
            expandedRect: activeExpandedRect ?? expandedRect
        )
    }

    public func frame(for state: TrayDisplayState, cursorLocation: CGPoint, screen: ScreenMetrics) -> CGRect {
        switch state {
        case .hidden:
            return sensorRect
        case .anticipating:
            let height = hasHardwareNotch ? notchHeight + 14 : 18
            let width = hasHardwareNotch ? notchWidth + 32 : 176
            return CGRect(
                x: screen.frame.midX - width / 2,
                y: screen.frame.maxY - height,
                width: width,
                height: height
            )
        case .loadedPill:
            return loadedPillRect
        case .expanded:
            return expandedRect
        case .floatingAtCursor:
            return NotchGeometry.floatingRect(
                centeredNear: cursorLocation,
                size: CGSize(width: expandedRect.width, height: expandedRect.height - (hasHardwareNotch ? max(0, notchHeight - 10) : 0)),
                in: screen.visibleFrame
            )
        }
    }
}

public enum NotchGeometry {
    public static let cardWidth: CGFloat = 96
    public static let cardSpacing: CGFloat = 10
    public static let horizontalPadding: CGFloat = 34 // accounts for concave ears + inner padding
    public static let minExpandedWidth: CGFloat = 464
    public static let maxExpandedWidth: CGFloat = 628
    public static let earRadius: CGFloat = 14

    public static func layout(
        for screen: ScreenMetrics,
        itemCount: Int,
        hasBanner: Bool = false,
        extraHeight: CGFloat = 0
    ) -> NotchLayout {
        let hasNotch = screen.safeAreaTop > 0 &&
            screen.auxiliaryTopLeftArea != nil &&
            screen.auxiliaryTopRightArea != nil

        let notchWidth: CGFloat
        let notchHeight: CGFloat

        if hasNotch,
           let left = screen.auxiliaryTopLeftArea,
           let right = screen.auxiliaryTopRightArea {
            notchWidth = max(160, right.minX - left.maxX)
            notchHeight = max(24, screen.safeAreaTop)
        } else {
            notchWidth = 180
            notchHeight = 0
        }

        let topY = screen.frame.maxY
        let centerX = screen.frame.midX

        // Tight trigger zone directly over the notch / top-center edge.
        let sensorWidth = hasNotch ? notchWidth + 44 : 210
        let sensorHeight = hasNotch ? notchHeight + 10 : 14
        let sensorRect = CGRect(
            x: centerX - sensorWidth / 2,
            y: topY - sensorHeight,
            width: sensorWidth,
            height: sensorHeight
        )

        // Larger proximity band so dragging nearby shows the magnetic lip & gives a predictive upward runway.
        let anticipationWidth = sensorWidth + 240
        let anticipationHeight = (hasNotch ? notchHeight : 24) + 170
        let anticipationRect = CGRect(
            x: centerX - anticipationWidth / 2,
            y: topY - anticipationHeight,
            width: anticipationWidth,
            height: anticipationHeight
        )

        // Generous drag-open zone so fast drags never overshoot a tiny 10px strip.
        let dragOpenWidth = hasNotch ? max(sensorWidth + 52, notchWidth + 96) : 250
        let dragOpenHeight = hasNotch ? notchHeight + 34 : 36
        let dragOpenRect = CGRect(
            x: centerX - dragOpenWidth / 2,
            y: topY - dragOpenHeight,
            width: dragOpenWidth,
            height: dragOpenHeight
        )

        // Loaded pill hugs the notch cleanly on notched Macs or sits just below the menu bar on external displays.
        let pillWidth: CGFloat = hasNotch ? notchWidth + 14 : 112
        let pillHeight: CGFloat = hasNotch ? notchHeight + 24 : 28
        let pillTopY: CGFloat = hasNotch ? topY : (screen.visibleFrame.maxY - 6)
        let loadedPillRect = CGRect(
            x: centerX - pillWidth / 2,
            y: pillTopY - pillHeight,
            width: pillWidth,
            height: pillHeight
        )

        // Expanded invisible hover cushion around the loaded pill (+24pt sides, +12pt below; visual pill unchanged).
        let loadedHoverRect = CGRect(
            x: loadedPillRect.minX - 24,
            y: loadedPillRect.minY - 12,
            width: loadedPillRect.width + 48,
            height: loadedPillRect.height + 12
        )

        // Dynamic width scaling cleanly up to ~5 visible cards.
        let visibleCards = CGFloat(min(max(itemCount, 1), 5))
        let stripWidth = visibleCards * cardWidth + max(0, visibleCards - 1) * cardSpacing
        let rawWidth = itemCount == 0
            ? minExpandedWidth
            : stripWidth + horizontalPadding * 2 + 12
        let clampedWidth = min(max(rawWidth, minExpandedWidth), min(maxExpandedWidth, screen.frame.width - 48))

        let topClearance: CGFloat = hasNotch ? notchHeight + 6 : 12
        let contentHeight: CGFloat = itemCount == 0 ? 116 : 158
        let bannerHeight: CGFloat = hasBanner ? 34 : 0
        let expandedHeight = topClearance + 36 + contentHeight + bannerHeight + extraHeight + 12
        let expandedTopY: CGFloat = hasNotch ? topY : (screen.visibleFrame.maxY - 8)

        let expandedRect = CGRect(
            x: centerX - clampedWidth / 2,
            y: expandedTopY - expandedHeight,
            width: clampedWidth,
            height: expandedHeight
        )

        return NotchLayout(
            hasHardwareNotch: hasNotch,
            notchWidth: notchWidth,
            notchHeight: notchHeight,
            sensorRect: sensorRect,
            anticipationRect: anticipationRect,
            loadedPillRect: loadedPillRect,
            loadedHoverRect: loadedHoverRect,
            dragOpenRect: dragOpenRect,
            expandedRect: expandedRect
        )
    }

    public static func floatingRect(
        centeredNear cursor: CGPoint,
        size: CGSize,
        in visibleFrame: CGRect
    ) -> CGRect {
        let padding: CGFloat = 12
        let maxW = max(240, visibleFrame.width - padding * 2)
        let maxH = max(140, visibleFrame.height - padding * 2)
        let w = min(size.width, maxW)
        let h = min(size.height, maxH)

        var x = cursor.x - w / 2
        var y = cursor.y - h / 2

        x = max(visibleFrame.minX + padding, min(x, visibleFrame.maxX - w - padding))
        y = max(visibleFrame.minY + padding, min(y, visibleFrame.maxY - h - padding))

        return CGRect(x: x, y: y, width: w, height: h)
    }
}

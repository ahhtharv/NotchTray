import CoreGraphics
import Foundation
import NotchDrawerCore
import Observation

enum DeckAnimationPhase: Equatable {
    case spread
    case accordionPinched
    case accordionClosing
}

/// Observable presentation state driving smooth, interruptible SwiftUI spring morphing
/// inside a persistent view hierarchy (avoiding destructive rootView replacements).
@MainActor
@Observable
final class NotchPresentationModel {
    var displayState: TrayDisplayState = .hidden
    var hasHardwareNotch: Bool = false
    var notchWidth: CGFloat = 180
    var notchHeight: CGFloat = 0
    var pillSize: CGSize = CGSize(width: 194, height: 56)
    var expandedSize: CGSize = CGSize(width: 480, height: 220)
    var isDropTargeted: Bool = false
    var isFloatingVisible: Bool = false
    var deckPhase: DeckAnimationPhase = .spread
    var deckScrollResetToken: Int = 0
    var scrollToItemID: UUID? = nil
    var scrollToItemToken: Int = 0

    func requestScroll(to id: UUID) {
        scrollToItemID = id
        scrollToItemToken += 1
    }

    var isDeckAnimating: Bool {
        deckPhase != .spread
    }

    var dockedToNotch: Bool {
        hasHardwareNotch && displayState != .floatingAtCursor
    }

    var visualSize: CGSize {
        switch displayState {
        case .hidden:
            return CGSize(width: hasHardwareNotch ? notchWidth : 152, height: max(notchHeight, 8))
        case .anticipating:
            return CGSize(
                width: hasHardwareNotch ? notchWidth + 32 : 176,
                height: hasHardwareNotch ? notchHeight + 14 : 18
            )
        case .loadedPill:
            return pillSize
        case .expanded, .floatingAtCursor:
            return expandedSize
        }
    }

    var topEarRadius: CGFloat {
        switch displayState {
        case .expanded:
            return NotchGeometry.earRadius
        case .loadedPill, .anticipating:
            return 10
        case .hidden, .floatingAtCursor:
            return 8
        }
    }

    var bottomRadius: CGFloat {
        switch displayState {
        case .expanded, .floatingAtCursor:
            return 22
        case .loadedPill:
            return 14
        case .anticipating, .hidden:
            return 10
        }
    }
}

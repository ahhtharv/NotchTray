import Foundation

public enum TrayDisplayState: String, Equatable, Sendable {
    /// Completely invisible when empty and idle.
    case hidden
    /// Subtle magnetic lip peeking below the notch while dragging nearby.
    case anticipating
    /// Compact pill showing item count (and countdown progress when auto-clearing).
    case loadedPill
    /// Full expanded tray docked to the top notch / top-center of the active screen.
    case expanded
    /// Expanded tray summoned directly near the cursor (⌥Space or Option double-tap mid-drag).
    case floatingAtCursor
}

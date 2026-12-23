import Foundation

public struct TraySettings: Equatable, Sendable {
    public var autoClearDelaySeconds: Double
    public var idleTimeoutMinutes: Double
    public var clearOnSleep: Bool
    public var hoverDwellMilliseconds: Int
    public var enableHaptics: Bool
    public var hoverPausedUntil: Date?
    public var hoverPausedIndefinitely: Bool

    public init(
        autoClearDelaySeconds: Double = 6.0,
        idleTimeoutMinutes: Double = 15.0,
        clearOnSleep: Bool = true,
        hoverDwellMilliseconds: Int = 250,
        enableHaptics: Bool = true,
        hoverPausedUntil: Date? = nil,
        hoverPausedIndefinitely: Bool = false
    ) {
        self.autoClearDelaySeconds = autoClearDelaySeconds
        self.idleTimeoutMinutes = idleTimeoutMinutes
        self.clearOnSleep = clearOnSleep
        self.hoverDwellMilliseconds = hoverDwellMilliseconds
        self.enableHaptics = enableHaptics
        self.hoverPausedUntil = hoverPausedUntil
        self.hoverPausedIndefinitely = hoverPausedIndefinitely
    }

    public func isHoverPaused(at now: Date = Date()) -> Bool {
        if hoverPausedIndefinitely {
            return true
        }
        if let until = hoverPausedUntil {
            return now < until
        }
        return false
    }
}

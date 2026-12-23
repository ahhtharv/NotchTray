import AppKit
import CoreGraphics
import Foundation

struct TrackedPointerSnapshot {
    let location: CGPoint
    let horizontalVelocity: CGFloat
    let deltaTime: TimeInterval
    let isSystemDragActive: Bool
    let isLeftMouseDown: Bool
    let isCursorVisible: Bool
}

@MainActor
final class GlobalPointerTracker {
    var onTick: ((TrackedPointerSnapshot) -> Void)?
    var onOptionDoubleTapDuringDrag: ((CGPoint) -> Void)?

    private var timer: Timer?
    private var globalFlagsMonitor: Any?
    private var localFlagsMonitor: Any?

    private var lastLocation: CGPoint = NSEvent.mouseLocation
    private var lastTimestamp: CFTimeInterval = CACurrentMediaTime()
    private var smoothedHorizontalVelocity: CGFloat = 0

    private let dragPasteboard = NSPasteboard(name: .drag)
    private var lastIdleDragChangeCount: Int
    private var optionWasDown = false
    private var lastOptionReleaseTime: CFTimeInterval = 0
    private var lastFullscreenCheckTime: CFTimeInterval = 0
    private var cachedFullscreenActive = false

    init() {
        self.lastIdleDragChangeCount = dragPasteboard.changeCount
    }

    func start() {
        guard timer == nil else { return }
        lastLocation = NSEvent.mouseLocation
        lastTimestamp = CACurrentMediaTime()
        lastIdleDragChangeCount = dragPasteboard.changeCount

        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t

        globalFlagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            let flags = event.modifierFlags
            Task { @MainActor in
                self?.handleFlagsChanged(flags)
            }
        }
        localFlagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            let flags = event.modifierFlags
            Task { @MainActor in
                self?.handleFlagsChanged(flags)
            }
            return event
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let globalFlagsMonitor {
            NSEvent.removeMonitor(globalFlagsMonitor)
            self.globalFlagsMonitor = nil
        }
        if let localFlagsMonitor {
            NSEvent.removeMonitor(localFlagsMonitor)
            self.localFlagsMonitor = nil
        }
    }

    var currentIsSystemDragActive: Bool {
        let leftDown = (NSEvent.pressedMouseButtons & 1) != 0
        if !leftDown {
            return false
        }
        return dragPasteboard.changeCount != lastIdleDragChangeCount
    }

    /// Lightweight check for an active macOS menu dropdown covering the menu bar.
    func isMenuDropdownLikelyOpen() -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        let popupLevel = Int(CGWindowLevelForKey(.popUpMenuWindow))
        for info in list {
            guard let layer = info[kCGWindowLayer as String] as? Int else { continue }
            if layer == popupLevel {
                return true
            }
        }
        return false
    }

    /// Returns true if a non-system window appears to be occupying the full screen (e.g. fullscreen video/game),
    /// where accidental empty-tray hover opening should be suppressed.
    private func isFullscreenMediaLikelyActive(at point: CGPoint) -> Bool {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }),
              let screenNumber = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return false
        }
        let displayID = CGDirectDisplayID(screenNumber.uint32Value)
        let displayBounds = CGDisplayBounds(displayID)

        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }

        let autoHideMenuBar = (UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["_HIHideMenuBar"] as? Bool) ?? false
        let mainMenuLevel = Int(CGWindowLevelForKey(.mainMenuWindow))
        var menuBarVisibleOnScreen = false
        var fullScreenCover = false

        for info in list {
            guard let layer = info[kCGWindowLayer as String] as? Int,
                  let boundsDict = info[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = boundsDict["X"],
                  let y = boundsDict["Y"],
                  let w = boundsDict["Width"],
                  let h = boundsDict["Height"] else { continue }
            let winRect = CGRect(x: x, y: y, width: w, height: h)
            let onTargetDisplay = winRect.minX >= displayBounds.minX - 4 && winRect.maxX <= displayBounds.maxX + 4

            if layer == mainMenuLevel && onTargetDisplay && w >= displayBounds.width * 0.85 {
                menuBarVisibleOnScreen = true
            }
            if layer == 0 &&
                abs(x - displayBounds.minX) < 4 &&
                abs(y - displayBounds.minY) < 4 &&
                w >= displayBounds.width - 2 &&
                h >= displayBounds.height - 2 {
                fullScreenCover = true
            }
        }

        guard fullScreenCover else { return false }
        if autoHideMenuBar {
            // In auto-hide menu bar mode, only treat a window as true fullscreen video/Space
            // if the Dock is also absent (visibleFrame matches the entire physical screen).
            return abs(screen.visibleFrame.width - screen.frame.width) < 1 &&
                abs(screen.visibleFrame.height - screen.frame.height) < 1
        }
        return !menuBarVisibleOnScreen
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let dt = max(0.001, min(0.1, now - lastTimestamp))
        let location = NSEvent.mouseLocation
        let leftDown = (NSEvent.pressedMouseButtons & 1) != 0

        if !leftDown {
            lastIdleDragChangeCount = dragPasteboard.changeCount
        }
        let isDragging = leftDown && (dragPasteboard.changeCount != lastIdleDragChangeCount)

        let rawVX = (location.x - lastLocation.x) / CGFloat(dt)
        smoothedHorizontalVelocity = smoothedHorizontalVelocity * 0.65 + rawVX * 0.35

        lastLocation = location
        lastTimestamp = now

        if !isDragging && (now - lastFullscreenCheckTime >= 0.4) {
            lastFullscreenCheckTime = now
            cachedFullscreenActive = isFullscreenMediaLikelyActive(at: location)
        }
        let cursorVisibleForHover = isDragging || !cachedFullscreenActive

        let snapshot = TrackedPointerSnapshot(
            location: location,
            horizontalVelocity: smoothedHorizontalVelocity,
            deltaTime: dt,
            isSystemDragActive: isDragging,
            isLeftMouseDown: leftDown,
            isCursorVisible: cursorVisibleForHover
        )
        onTick?(snapshot)
    }

    private func handleFlagsChanged(_ flags: NSEvent.ModifierFlags) {
        let relevant = flags.intersection([.option, .command, .control, .shift])
        let optionOnlyDown = relevant == [.option]

        if optionOnlyDown && !optionWasDown {
            optionWasDown = true
        } else if relevant.isEmpty && optionWasDown {
            optionWasDown = false
            let now = CACurrentMediaTime()
            if now - lastOptionReleaseTime <= 0.35 {
                lastOptionReleaseTime = 0
                if currentIsSystemDragActive {
                    onOptionDoubleTapDuringDrag?(NSEvent.mouseLocation)
                }
            } else {
                lastOptionReleaseTime = now
            }
        } else if !relevant.isEmpty && !optionOnlyDown {
            // Reset if user combined Option with another modifier (e.g. Option+Shift).
            optionWasDown = false
            lastOptionReleaseTime = 0
        }
    }
}

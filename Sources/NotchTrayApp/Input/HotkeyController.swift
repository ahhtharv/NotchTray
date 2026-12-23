import Carbon
import Foundation

@MainActor
final class HotkeyController {
    var onToggleSummon: (() -> Void)?
    var onGlobalPaste: (() -> Void)?

    private var summonRef: EventHotKeyRef?
    private var pasteRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?

    private static weak var sharedInstance: HotkeyController?
    private static let signature: OSType = 0x4E545259 // "NTRY"
    private static let summonID: UInt32 = 1
    private static let pasteID: UInt32 = 2

    func register() {
        Self.sharedInstance = self

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        InstallEventHandler(
            GetEventDispatcherTarget(),
            { _, event, _ in
                guard let event else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr, hotKeyID.signature == HotkeyController.signature else {
                    return OSStatus(eventNotHandledErr)
                }

                let capturedID = hotKeyID.id
                Task { @MainActor in
                    guard let controller = HotkeyController.sharedInstance else { return }
                    if capturedID == HotkeyController.summonID {
                        controller.onToggleSummon?()
                    } else if capturedID == HotkeyController.pasteID {
                        controller.onGlobalPaste?()
                    }
                }
                return noErr
            },
            1,
            &eventType,
            nil,
            &handlerRef
        )

        // ⌥Space — summon / toggle tray at cursor.
        let summonHotKeyID = EventHotKeyID(signature: Self.signature, id: Self.summonID)
        RegisterEventHotKey(
            UInt32(kVK_Space),
            UInt32(optionKey),
            summonHotKeyID,
            GetEventDispatcherTarget(),
            0,
            &summonRef
        )

        // ⌥⇧V — global paste into tray.
        let pasteHotKeyID = EventHotKeyID(signature: Self.signature, id: Self.pasteID)
        RegisterEventHotKey(
            UInt32(kVK_ANSI_V),
            UInt32(optionKey | shiftKey),
            pasteHotKeyID,
            GetEventDispatcherTarget(),
            0,
            &pasteRef
        )
    }

    func unregister() {
        if let summonRef {
            UnregisterEventHotKey(summonRef)
            self.summonRef = nil
        }
        if let pasteRef {
            UnregisterEventHotKey(pasteRef)
            self.pasteRef = nil
        }
        if let handlerRef {
            RemoveEventHandler(handlerRef)
            self.handlerRef = nil
        }
    }
}

import Carbon
import Foundation
import DoubaoTranslateCore

@MainActor
final class GlobalHotKeyManager {
    private var eventHandler: EventHandlerRef?
    private var hotKey: EventHotKeyRef?
    private var onPressed: (() -> Void)?

    init(onPressed: @escaping () -> Void) {
        self.onPressed = onPressed
        installHandler()
    }

    func register(_ option: GlobalShortcutOption) {
        unregister()
        guard let descriptor = descriptor(for: option) else {
            return
        }

        let eventID = EventHotKeyID(signature: OSType(0x4442544C), id: 1)
        let status = RegisterEventHotKey(
            descriptor.keyCode,
            descriptor.modifiers,
            eventID,
            GetApplicationEventTarget(),
            0,
            &hotKey
        )
        if status != noErr {
            hotKey = nil
        }
    }

    func invoke() {
        onPressed?()
    }

    private func installHandler() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            globalHotKeyCallback,
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandler
        )
        if status != noErr {
            eventHandler = nil
        }
    }

    private func unregister() {
        if let hotKey {
            UnregisterEventHotKey(hotKey)
        }
        hotKey = nil
    }

    private func descriptor(for option: GlobalShortcutOption) -> (keyCode: UInt32, modifiers: UInt32)? {
        switch option {
        case .optionD:
            return (UInt32(kVK_ANSI_D), UInt32(optionKey))
        case .controlOptionT:
            return (UInt32(kVK_ANSI_T), UInt32(controlKey | optionKey))
        case .commandShiftT:
            return (UInt32(kVK_ANSI_T), UInt32(cmdKey | shiftKey))
        case .disabled:
            return nil
        }
    }
}

private func globalHotKeyCallback(
    _ nextHandler: EventHandlerCallRef?,
    _ event: EventRef?,
    _ userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let userData else {
        return OSStatus(eventNotHandledErr)
    }
    let manager = Unmanaged<GlobalHotKeyManager>.fromOpaque(userData).takeUnretainedValue()
    Task { @MainActor in
        manager.invoke()
    }
    return noErr
}

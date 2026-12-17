import AppKit
import BlackoutCore
import Carbon.HIToolbox

enum HotKeyRegistrationOutcome: Equatable {
    case registered
    case previousRestored(newStatus: OSStatus)
    case registrationFailed(status: OSStatus)
    case rollbackFailed(newStatus: OSStatus, rollbackStatus: OSStatus)
}

/// Registers global hotkeys through Carbon's RegisterEventHotKey (no Accessibility permission needed).
/// Carbon delivers hotkey events on the main thread, so the whole manager is main-actor isolated.
@MainActor
final class HotKeyManager {
    static let offID: UInt32 = 1
    static let onID: UInt32 = 2
    private static let signature: OSType = 0x424C_4B54  // 'BLKT'

    private(set) var installError: OSStatus?
    private var eventHandler: EventHandlerRef?
    private var hotKeyRefs: [UInt32: EventHotKeyRef] = [:]
    private var registeredHotKeys: [UInt32: HotKeyConfig] = [:]
    private var actions: [UInt32: @MainActor () -> Void] = [:]

    init() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        var handler: EventHandlerRef?
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let event, let userData else { return noErr }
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
                guard status == noErr, hotKeyID.signature == HotKeyManager.signature else { return status }
                let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                MainActor.assumeIsolated {
                    manager.fire(id: hotKeyID.id)
                }
                return noErr
            },
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &handler
        )
        eventHandler = handler
        installError = status == noErr ? nil : status
    }

    /// Registers or replaces a hotkey. If the new shortcut cannot be registered, the previously
    /// registered shortcut is restored and the exact outcome (including a failed rollback) is returned.
    @discardableResult
    func register(id: UInt32, hotKey: HotKeyConfig, action: @escaping @MainActor () -> Void)
        -> HotKeyRegistrationOutcome
    {
        if registeredHotKeys[id] == hotKey, hotKeyRefs[id] != nil {
            actions[id] = action
            return .registered
        }
        let previousHotKey = registeredHotKeys[id]
        let previousAction = actions[id]
        unregister(id: id)

        if let status = attemptRegister(id: id, hotKey: hotKey, action: action) {
            if let previousHotKey, let previousAction {
                if let rollbackStatus = attemptRegister(id: id, hotKey: previousHotKey, action: previousAction) {
                    return .rollbackFailed(newStatus: status, rollbackStatus: rollbackStatus)
                }
                return .previousRestored(newStatus: status)
            }
            return .registrationFailed(status: status)
        }
        return .registered
    }

    private func attemptRegister(id: UInt32, hotKey: HotKeyConfig, action: @escaping @MainActor () -> Void) -> OSStatus?
    {
        var reference: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: HotKeyManager.signature, id: id)
        let status = RegisterEventHotKey(
            hotKey.keyCode,
            hotKey.modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &reference
        )
        guard status == noErr, let reference else {
            return status == noErr ? -1 : status
        }
        hotKeyRefs[id] = reference
        registeredHotKeys[id] = hotKey
        actions[id] = action
        return nil
    }

    func unregister(id: UInt32) {
        if let reference = hotKeyRefs.removeValue(forKey: id) {
            UnregisterEventHotKey(reference)
        }
        registeredHotKeys.removeValue(forKey: id)
        actions.removeValue(forKey: id)
    }

    func unregisterAll() {
        for id in Array(hotKeyRefs.keys) {
            unregister(id: id)
        }
    }

    /// Releases all Carbon resources. Called from `AppController.stop()`.
    func shutdown() {
        unregisterAll()
        if let eventHandler {
            RemoveEventHandler(eventHandler)
            self.eventHandler = nil
        }
    }

    private func fire(id: UInt32) {
        actions[id]?()
    }
}

enum HotKeyFormatting {
    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.control) { result |= HotKeyConfig.modifierControl }
        if flags.contains(.option) { result |= HotKeyConfig.modifierOption }
        if flags.contains(.shift) { result |= HotKeyConfig.modifierShift }
        if flags.contains(.command) { result |= HotKeyConfig.modifierCommand }
        return result
    }
}

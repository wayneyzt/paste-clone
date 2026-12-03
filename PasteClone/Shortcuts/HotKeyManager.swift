import Carbon
import Foundation

private let hotKeySignature: OSType = 0x50434C4E // PCLN

private func hotKeyEventHandler(
    _ nextHandler: EventHandlerCallRef?,
    _ event: EventRef?,
    _ userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let event, let userData else {
        return OSStatus(eventNotHandledErr)
    }

    var hotKeyID = EventHotKeyID(signature: 0, id: 0)
    let status = GetEventParameter(
        event,
        EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID),
        nil,
        MemoryLayout<EventHotKeyID>.size,
        nil,
        &hotKeyID
    )
    guard status == noErr else {
        return status
    }

    let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
    let id = hotKeyID.id
    Task { @MainActor in
        manager.handleHotKey(id: id)
    }
    return noErr
}

@MainActor
final class HotKeyManager {
    private struct Registration {
        let action: () -> Void
        let ref: EventHotKeyRef
    }

    private var handlerRef: EventHandlerRef?
    private var registrations: [UInt32: Registration] = [:]
    private var nextID: UInt32 = 1

    init() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        InstallEventHandler(
            GetApplicationEventTarget(),
            hotKeyEventHandler,
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &handlerRef
        )
    }

    @discardableResult
    func apply(
        activation: ShortcutBinding,
        stack: ShortcutBinding,
        onActivate: @escaping () -> Void,
        onStack: @escaping () -> Void
    ) -> String? {
        unregisterAll()

        guard register(activation, action: onActivate) else {
            return "全局呼出快捷键注册失败，可能与系统或其他应用冲突。"
        }
        guard register(stack, action: onStack) else {
            return "Paste Stack 快捷键注册失败，可能与系统或其他应用冲突。"
        }
        return nil
    }

    func shutdown() {
        unregisterAll()
        if let handlerRef {
            RemoveEventHandler(handlerRef)
            self.handlerRef = nil
        }
    }

    fileprivate func handleHotKey(id: UInt32) {
        registrations[id]?.action()
    }

    private func register(_ binding: ShortcutBinding, action: @escaping () -> Void) -> Bool {
        guard binding.isValid else { return false }

        let id = nextID
        nextID += 1
        let hotKeyID = EventHotKeyID(signature: hotKeySignature, id: id)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            binding.keyCode,
            binding.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )

        guard status == noErr, let ref else {
            return false
        }

        registrations[id] = Registration(action: action, ref: ref)
        return true
    }

    private func unregisterAll() {
        for registration in registrations.values {
            UnregisterEventHotKey(registration.ref)
        }
        registrations.removeAll()
    }
}

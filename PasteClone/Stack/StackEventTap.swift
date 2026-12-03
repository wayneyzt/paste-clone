import AppKit
import CoreGraphics
import Foundation

private let stackPasteMarker: Int64 = 0x50434C53 // PCLS

private func stackEventTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon else {
        return Unmanaged.passUnretained(event)
    }

    let tap = Unmanaged<StackEventTap>.fromOpaque(refcon).takeUnretainedValue()

    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        tap.reenable()
        return Unmanaged.passUnretained(event)
    }

    guard type == .keyDown else {
        return Unmanaged.passUnretained(event)
    }

    let marker = event.getIntegerValueField(.eventSourceUserData)
    if marker == stackPasteMarker {
        return Unmanaged.passUnretained(event)
    }

    let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
    let flags = event.flags
    let commandOnly = flags.contains(.maskCommand)
        && !flags.contains(.maskShift)
        && !flags.contains(.maskControl)
        && !flags.contains(.maskAlternate)
    let requiredFlags = NSEvent.ModifierFlags(
        rawValue: tap.pasteAllBinding.modifierFlags
    ).intersection([.command, .option, .control, .shift])
    let actualFlags = NSEvent.ModifierFlags(
        rawValue: UInt(event.flags.rawValue)
    ).intersection([.command, .option, .control, .shift])
    let pasteAll = keyCode == Int64(tap.pasteAllBinding.keyCode)
        && actualFlags == requiredFlags

    guard keyCode == 9 else {
        if pasteAll {
            tap.handlePasteAllKey()
            return nil
        }
        return Unmanaged.passUnretained(event)
    }
    if pasteAll {
        tap.handlePasteAllKey()
        return nil
    }
    guard commandOnly else {
        return Unmanaged.passUnretained(event)
    }

    tap.handlePasteKey()
    return nil
}

final class StackEventTap {
    static let marker = stackPasteMarker

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    let pasteAllBinding: ShortcutBinding
    private let onPaste: @MainActor () -> Void
    private let onPasteAll: @MainActor () -> Void

    init(
        pasteAllBinding: ShortcutBinding,
        onPaste: @escaping @MainActor () -> Void,
        onPasteAll: @escaping @MainActor () -> Void
    ) {
        self.pasteAllBinding = pasteAllBinding
        self.onPaste = onPaste
        self.onPasteAll = onPasteAll
    }

    func start() -> Bool {
        guard tap == nil else { return true }
        guard AccessibilityService.isTrusted else { return false }

        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: stackEventTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            return false
        }

        guard let source = CFMachPortCreateRunLoopSource(
            kCFAllocatorDefault,
            tap,
            0
        ) else {
            CFMachPortInvalidate(tap)
            return false
        }

        self.tap = tap
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    func stop() {
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            self.source = nil
        }
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            self.tap = nil
        }
    }

    func reenable() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    fileprivate func handlePasteKey() {
        Task { @MainActor [onPaste] in
            onPaste()
        }
    }

    fileprivate func handlePasteAllKey() {
        Task { @MainActor [onPasteAll] in
            onPasteAll()
        }
    }

    deinit {
        stop()
    }
}

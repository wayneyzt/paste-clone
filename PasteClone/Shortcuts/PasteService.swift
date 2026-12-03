import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

@MainActor
enum PasteService {
    static func activate(_ target: SourceApp) async -> Bool {
        guard AccessibilityService.isTrusted,
              !AccessibilityService.isSecureInputEnabled,
              let pid = target.processIdentifier,
              let app = NSRunningApplication(processIdentifier: pid) else {
            return false
        }

        func isFrontmost() -> Bool {
            NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
        }

        if !isFrontmost() {
            if app.isHidden {
                app.unhide()
            }
            app.activate(options: [.activateAllWindows])
            for _ in 0..<24 {
                if isFrontmost() { break }
                try? await Task.sleep(for: .milliseconds(25))
            }
        }

        return isFrontmost() && !AccessibilityService.isSecureInputEnabled
    }

    static func sendPaste(to target: SourceApp) async -> Bool {
        guard await activate(target) else { return false }
        return postCommandKey(keyCode: 9) // V
    }

    static func sendPasteKey() -> Bool {
        guard AccessibilityService.isTrusted,
              !AccessibilityService.isSecureInputEnabled else {
            return false
        }
        return postCommandKey(keyCode: 9)
    }

    static func sendCopyToFrontmost() -> Bool {
        guard AccessibilityService.isTrusted,
              !AccessibilityService.isSecureInputEnabled else {
            return false
        }
        return postCommandKey(keyCode: 8) // C
    }

    static func sendPasteToFrontmost(marker: Int64? = nil) -> Bool {
        guard AccessibilityService.isTrusted,
              !AccessibilityService.isSecureInputEnabled else {
            return false
        }
        return postCommandKey(keyCode: 9, marker: marker)
    }

    private static func postCommandKey(keyCode: CGKeyCode, marker: Int64? = nil) -> Bool {
        guard let source = CGEventSource(stateID: .combinedSessionState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else {
            return false
        }

        if let marker {
            down.setIntegerValueField(.eventSourceUserData, value: marker)
            up.setIntegerValueField(.eventSourceUserData, value: marker)
        }

        down.flags = .maskCommand
        up.flags = .maskCommand
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        return true
    }
}

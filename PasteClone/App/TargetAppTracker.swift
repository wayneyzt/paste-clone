import AppKit
import Foundation

struct SourceApp: Sendable, Equatable {
    let bundleID: String?
    let name: String?
    let processIdentifier: pid_t?
}

@MainActor
final class TargetAppTracker {
    private var lastExternalApp: SourceApp?

    init() {
        if let app = NSWorkspace.shared.frontmostApplication,
           app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            lastExternalApp = SourceApp(
                bundleID: app.bundleIdentifier,
                name: app.localizedName,
                processIdentifier: app.processIdentifier
            )
        }

        _ = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey]
                    as? NSRunningApplication else {
                return
            }
            let processIdentifier = app.processIdentifier
            let bundleID = app.bundleIdentifier
            let name = app.localizedName

            Task { @MainActor [weak self] in
                guard processIdentifier != ProcessInfo.processInfo.processIdentifier else {
                    return
                }
                self?.lastExternalApp = SourceApp(
                    bundleID: bundleID,
                    name: name,
                    processIdentifier: processIdentifier
                )
            }
        }
    }

    func source() -> SourceApp? {
        lastExternalApp
    }
}

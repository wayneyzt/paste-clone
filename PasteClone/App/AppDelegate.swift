import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var environment: AppEnvironment?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        do {
            let environment = try AppEnvironment()
            self.environment = environment
            environment.start()

            if ProcessInfo.processInfo.arguments.contains("--show-panel") {
                Task { @MainActor [weak environment] in
                    try? await Task.sleep(for: .milliseconds(400))
                    environment?.panelController.show()

                    #if DEBUG
                    if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "--search"),
                       ProcessInfo.processInfo.arguments.indices.contains(index + 1) {
                        environment?.model.searchText = ProcessInfo.processInfo.arguments[index + 1]
                        environment?.model.searchTextDidChange()
                        try? await Task.sleep(for: .milliseconds(350))
                    }

                    if ProcessInfo.processInfo.arguments.contains("--quicklook-file") {
                        if let environment,
                           let file = environment.model.items.first(where: { $0.kind == .file }) {
                            environment.model.selectedItemID = file.id
                            environment.model.selectedItemIDs = [file.id]
                            try? await Task.sleep(for: .milliseconds(400))
                            environment.panelController.quickLookSelection()
                            try? await Task.sleep(for: .milliseconds(800))
                        }
                    }

                    if ProcessInfo.processInfo.arguments.contains("--quicklook-first") {
                        try? await Task.sleep(for: .milliseconds(700))
                        environment?.panelController.quickLookSelection()
                        try? await Task.sleep(for: .milliseconds(800))
                    }

                    if ProcessInfo.processInfo.arguments.contains("--quick-mode") {
                        environment?.model.isQuickPasteMode = true
                        try? await Task.sleep(for: .milliseconds(250))
                    }

                    if ProcessInfo.processInfo.arguments.contains("--pinboard-demo") {
                        if let environment {
                            if let first = environment.model.items.first {
                                let board = try? await environment.store.createPinboard(
                                    name: "设计参考",
                                    colorHex: "#4F8EF7"
                                )
                                if let board {
                                    _ = try? await environment.store.pinItem(first.id, to: board.id)
                                }
                            }
                            if environment.model.items.count > 1 {
                                let second = environment.model.items[1]
                                let board = try? await environment.store.createPinboard(
                                    name: "常用代码",
                                    colorHex: "#10B981"
                                )
                                if let board {
                                    _ = try? await environment.store.pinItem(second.id, to: board.id)
                                }
                            }
                            await environment.model.loadPinboards()
                            if let board = environment.model.pinboards.first {
                                environment.model.selectPinboard(board.id)
                            }
                            try? await Task.sleep(for: .milliseconds(400))
                        }
                    }

                    if ProcessInfo.processInfo.arguments.contains("--pinboard-editor") {
                        environment?.model.requestCreatePinboard()
                        try? await Task.sleep(for: .milliseconds(600))
                    }

                    if ProcessInfo.processInfo.arguments.contains("--multi-select-demo") {
                        if let environment {
                            let candidates = environment.model.items.filter {
                                [.text, .link, .color].contains($0.kind)
                            }
                            let chosen = Array(candidates.prefix(2))
                            environment.model.selectedItemIDs = Set(chosen.map(\.id))
                            environment.model.selectedItemID = chosen.first?.id
                            try? await Task.sleep(for: .milliseconds(800))
                        }
                    }

                    if ProcessInfo.processInfo.arguments.contains("--copy-selection") {
                        try? await Task.sleep(for: .milliseconds(1200))
                        await environment?.model.copySelectedOrFirst()
                    }

                    if ProcessInfo.processInfo.arguments.contains("--compact-mode") {
                        environment?.panelController.toggleCompactMode()
                        try? await Task.sleep(for: .milliseconds(300))
                    }

                    if ProcessInfo.processInfo.arguments.contains("--pause-demo") {
                        PauseController.shared.pause(for: nil)
                        try? await Task.sleep(for: .milliseconds(250))
                    }

                    if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "--snapshot"),
                       ProcessInfo.processInfo.arguments.indices.contains(index + 1) {
                        try? await Task.sleep(for: .milliseconds(700))
                        let path = ProcessInfo.processInfo.arguments[index + 1]
                        try? environment?.panelController.writeSnapshot(
                            to: URL(fileURLWithPath: path)
                        )
                    }

                    if ProcessInfo.processInfo.arguments.contains("--delete-first") {
                        try? await Task.sleep(for: .milliseconds(500))
                        if let first = environment?.model.items.first {
                            await environment?.model.delete(first)
                        }
                    }

                    if ProcessInfo.processInfo.arguments.contains("--copy-first") {
                        try? await Task.sleep(for: .milliseconds(400))
                        if let first = environment?.model.items.first {
                            await environment?.model.copy(first)
                        }
                    }

                    if ProcessInfo.processInfo.arguments.contains("--show-filters") {
                        try? await Task.sleep(for: .milliseconds(500))
                        environment?.model.filterPopoverRequest += 1
                    }

                    if ProcessInfo.processInfo.arguments.contains("--preview-first") {
                        try? await Task.sleep(for: .milliseconds(400))
                        if let first = environment?.model.items.first {
                            environment?.model.showPreview(first)
                        }
                    }

                    if ProcessInfo.processInfo.arguments.contains("--show-settings") {
                        try? await Task.sleep(for: .milliseconds(400))
                        environment?.settingsWindowController.show()

                        if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "--settings-snapshot"),
                           ProcessInfo.processInfo.arguments.indices.contains(index + 1) {
                            try? await Task.sleep(for: .milliseconds(600))
                            let path = ProcessInfo.processInfo.arguments[index + 1]
                            try? environment?.settingsWindowController.writeSnapshot(
                                to: URL(fileURLWithPath: path)
                            )
                        }
                    }

                    if ProcessInfo.processInfo.arguments.contains("--show-stack-demo") {
                        try? await Task.sleep(for: .milliseconds(400))
                        if let environment {
                            environment.stackCoordinator.showDemo(
                                items: Array(environment.model.items.prefix(3))
                            )
                        }

                        if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "--stack-snapshot"),
                           ProcessInfo.processInfo.arguments.indices.contains(index + 1) {
                            try? await Task.sleep(for: .milliseconds(600))
                            let path = ProcessInfo.processInfo.arguments[index + 1]
                            try? environment?.stackPanelController.writeSnapshot(
                                to: URL(fileURLWithPath: path)
                            )
                        }
                    }

                    if ProcessInfo.processInfo.arguments.contains("--edit-first") {
                        try? await Task.sleep(for: .milliseconds(400))
                        if let first = environment?.model.items.first(where: { $0.kind == .text }) {
                            environment?.model.showEdit(first)
                        }
                    }

                    if ProcessInfo.processInfo.arguments.contains("--rename-first") {
                        try? await Task.sleep(for: .milliseconds(400))
                        if let first = environment?.model.items.first {
                            environment?.model.showRename(first)
                        }
                    }

                    if ProcessInfo.processInfo.arguments.contains("--preview-first")
                        || ProcessInfo.processInfo.arguments.contains("--edit-first")
                        || ProcessInfo.processInfo.arguments.contains("--rename-first")
                        || ProcessInfo.processInfo.arguments.contains("--pinboard-editor") {
                        try? await Task.sleep(for: .milliseconds(700))
                        if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "--sheet-snapshot"),
                           ProcessInfo.processInfo.arguments.indices.contains(index + 1) {
                            let path = ProcessInfo.processInfo.arguments[index + 1]
                            try? environment?.panelController.writeSheetSnapshot(
                                to: URL(fileURLWithPath: path)
                            )
                        }
                    }
                    #endif
                }
            }

            let hasDebugArguments = ProcessInfo.processInfo.arguments.contains {
                $0.hasPrefix("--")
            }
            if !hasDebugArguments {
                environment.onboardingWindowController.showIfNeeded()
            }
        } catch {
            presentFatalError(error)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        environment?.stop()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    private func presentFatalError(_ error: Error) {
        NSApp.activate(ignoringOtherApps: true)

        let alert = NSAlert()
        alert.messageText = "Paste Clone 无法启动"
        alert.informativeText = (error as? LocalizedError)?.errorDescription
            ?? "初始化本地数据库失败。"
        alert.alertStyle = .critical
        alert.addButton(withTitle: "退出")
        alert.runModal()
        NSApp.terminate(nil)
    }
}

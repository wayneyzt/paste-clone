import AppKit
import Foundation

@MainActor
final class MenuBarController: NSObject {
    private let model: AppModel
    private let panel: PanelController
    private let dataDirectory: URL
    private let settings: ShortcutSettings

    var openSettingsAction: (() -> Void)?
    var openStackAction: (() -> Void)?

    private let statusItem: NSStatusItem
    private let menu = NSMenu()
    private var pauseTask: Task<Void, Never>?
    private weak var settingsItem: NSMenuItem?
    private weak var quitItem: NSMenuItem?

    init(
        model: AppModel,
        panel: PanelController,
        dataDirectory: URL,
        settings: ShortcutSettings
    ) {
        self.model = model
        self.panel = panel
        self.dataDirectory = dataDirectory
        self.settings = settings
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        if let button = statusItem.button {
            button.image = NSImage(
                systemSymbolName: "doc.on.clipboard",
                accessibilityDescription: "Paste Clone"
            )
            button.image?.isTemplate = true
            button.toolTip = "Paste Clone"
            button.target = self
            button.action = #selector(statusButtonClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        buildMenu()
        updatePauseIndicator()
        applySettings()

        pauseTask = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .pauseStateDidChange) {
                guard let self else { return }
                self.updatePauseIndicator()
            }
        }
    }

    func applySettings() {
        statusItem.isVisible = settings.showMenuBarIcon
        applyMenuShortcut(settingsItem, action: .settings)
        applyMenuShortcut(quitItem, action: .quit)
    }

    private func applyMenuShortcut(_ item: NSMenuItem?, action: CommandAction) {
        guard let item else { return }
        let binding = settings.binding(for: action)
        if binding.keyLabel.count == 1 {
            item.keyEquivalent = binding.keyLabel.lowercased()
        } else {
            item.keyEquivalent = ""
        }
        item.keyEquivalentModifierMask = binding.flags
    }

    private func updatePauseIndicator() {
        let paused = PauseController.shared.isPaused
        if let button = statusItem.button {
            button.image = NSImage(
                systemSymbolName: paused ? "pause.circle" : "doc.on.clipboard",
                accessibilityDescription: paused ? "Paste Clone 已暂停" : "Paste Clone"
            )
            button.image?.isTemplate = true
            button.toolTip = paused ? PauseController.shared.statusText : "Paste Clone"
        }
    }

    private func buildMenu() {
        menu.autoenablesItems = false

        let openItem = NSMenuItem(title: "打开 Paste Clone", action: #selector(togglePanel), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)

        let stackItem = NSMenuItem(title: "Paste Stack", action: #selector(openStack), keyEquivalent: "")
        stackItem.target = self
        menu.addItem(stackItem)

        let pauseMenu = NSMenu()
        let pause15 = NSMenuItem(title: "暂停 15 分钟", action: #selector(pause15Minutes), keyEquivalent: "")
        pause15.target = self
        pauseMenu.addItem(pause15)
        let pauseHour = NSMenuItem(title: "暂停 1 小时", action: #selector(pauseOneHour), keyEquivalent: "")
        pauseHour.target = self
        pauseMenu.addItem(pauseHour)
        let pauseIndefinite = NSMenuItem(title: "暂停直到手动恢复", action: #selector(pauseIndefinitely), keyEquivalent: "")
        pauseIndefinite.target = self
        pauseMenu.addItem(pauseIndefinite)
        pauseMenu.addItem(.separator())
        let resume = NSMenuItem(title: "恢复捕获", action: #selector(resumeCapture), keyEquivalent: "")
        resume.target = self
        pauseMenu.addItem(resume)

        let pauseItem = NSMenuItem(title: "暂停捕获", action: nil, keyEquivalent: "")
        pauseItem.submenu = pauseMenu
        menu.addItem(pauseItem)

        menu.addItem(.separator())

        let clearItem = NSMenuItem(title: "清空历史…", action: #selector(clearHistory), keyEquivalent: "")
        clearItem.target = self
        menu.addItem(clearItem)

        let dataItem = NSMenuItem(title: "打开数据目录", action: #selector(openDataDirectory), keyEquivalent: "")
        dataItem.target = self
        menu.addItem(dataItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "设置…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let aboutItem = NSMenuItem(title: "关于 Paste Clone", action: #selector(showAbout), keyEquivalent: "")
        aboutItem.target = self
        menu.addItem(aboutItem)

        let quitItem = NSMenuItem(title: "退出 Paste Clone", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    @objc
    private func statusButtonClicked(_ sender: Any?) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            statusItem.menu = menu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
        } else {
            panel.toggle()
        }
    }

    @objc
    private func togglePanel() {
        panel.toggle()
    }

    @objc
    private func openStack() {
        openStackAction?()
    }

    @objc
    private func openSettings() {
        openSettingsAction?()
    }

    @objc
    private func pause15Minutes() {
        PauseController.shared.pause(for: 15 * 60)
    }

    @objc
    private func pauseOneHour() {
        PauseController.shared.pause(for: 60 * 60)
    }

    @objc
    private func pauseIndefinitely() {
        PauseController.shared.pause(for: nil)
    }

    @objc
    private func resumeCapture() {
        PauseController.shared.resume()
    }

    @objc
    private func clearHistory() {
        NSApp.activate(ignoringOtherApps: true)

        let alert = NSAlert()
        alert.messageText = "清空剪贴板历史？"
        alert.informativeText = "未固定的历史会被永久删除。此操作不会影响之后复制的内容。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "清空")
        alert.addButton(withTitle: "取消")

        guard alert.runModal() == .alertFirstButtonReturn else { return }

        Task {
            await model.clearHistory()
        }
    }

    @objc
    private func openDataDirectory() {
        NSWorkspace.shared.open(dataDirectory)
    }

    @objc
    private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
        let alert = NSAlert()
        alert.messageText = "Paste Clone"
        alert.informativeText = """
            版本 \(version)（\(build)）
            macOS 单机剪贴板管理器
            功能基线：Paste macOS 2026-12-02
            """
        alert.addButton(withTitle: "好")
        alert.runModal()
    }

    @objc
    private func quit() {
        NSApp.terminate(nil)
    }
}

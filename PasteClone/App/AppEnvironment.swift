import AppKit
import Foundation
import PasteCloneCore

@MainActor
final class AppEnvironment {
    let dataDirectory: URL
    let store: HistoryStore
    let pasteboard: PasteboardService
    let targetTracker: TargetAppTracker
    let ocrService: OCRService
    let captureService: CaptureService
    let monitor: ClipboardMonitor
    let settings: ShortcutSettings
    let model: AppModel
    let panelController: PanelController
    let stackCoordinator: StackCoordinator
    let stackPanelController: StackPanelController
    let settingsWindowController: SettingsWindowController
    let onboardingWindowController: OnboardingWindowController
    let hotKeyManager: HotKeyManager
    let toastPresenter: ToastPresenter
    let menuBarController: MenuBarController

    init() throws {
        let fileManager = FileManager.default
        guard let applicationSupport = fileManager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first else {
            throw HistoryStoreError.invalidDatabasePath
        }

        dataDirectory = applicationSupport.appendingPathComponent("PasteClone", isDirectory: true)
        try fileManager.createDirectory(
            at: dataDirectory,
            withIntermediateDirectories: true
        )
        try? fileManager.setAttributes(
            [.posixPermissions: 0o700],
            ofItemAtPath: dataDirectory.path
        )

        let databaseURL = dataDirectory.appendingPathComponent("PasteClone.sqlite")
        store = try HistoryStore(path: databaseURL.path)
        pasteboard = PasteboardService()
        targetTracker = TargetAppTracker()
        ocrService = OCRService()
        settings = .shared
        captureService = CaptureService(
            store: store,
            targetTracker: targetTracker,
            ocrService: ocrService,
            settings: settings
        )
        monitor = ClipboardMonitor(pasteboard: pasteboard, capture: captureService)
        model = AppModel(
            store: store,
            pasteboard: pasteboard,
            settings: settings,
            targetTracker: targetTracker
        )
        panelController = PanelController(
            model: model,
            settings: settings,
            store: store
        )
        stackCoordinator = StackCoordinator(
            store: store,
            pasteboard: pasteboard,
            settings: settings
        )
        stackPanelController = StackPanelController(
            coordinator: stackCoordinator,
            settings: settings
        )
        settingsWindowController = SettingsWindowController(
            settings: settings,
            store: store
        )
        onboardingWindowController = OnboardingWindowController(settings: settings)
        hotKeyManager = HotKeyManager()
        toastPresenter = ToastPresenter()
        menuBarController = MenuBarController(
            model: model,
            panel: panelController,
            dataDirectory: dataDirectory,
            settings: settings
        )

        menuBarController.openSettingsAction = { [weak self] in
            self?.settingsWindowController.show()
        }
        menuBarController.openStackAction = { [weak self] in
            self?.activateStack()
        }

        let toast = toastPresenter
        model.showToast = { [weak toast] message in
            toast?.show(message)
        }
        model.openSettings = { [weak self] in
            self?.settingsWindowController.show()
        }
        model.openDataDirectory = { [dataDirectory] in
            NSWorkspace.shared.open(dataDirectory)
        }
        stackCoordinator.showToast = { [weak toast] message in
            toast?.show(message)
        }
        stackCoordinator.showPanel = { [weak stackPanelController] in
            stackPanelController?.show()
        }
        stackCoordinator.hidePanel = { [weak stackPanelController] in
            stackPanelController?.hide()
        }
        stackCoordinator.hideMainPanel = { [weak panelController] in
            panelController?.hide()
        }

        settings.onChange = { [weak self] in
            self?.settingsDidChange()
        }
    }

    func start() {
        settingsDidChange()
        Task {
            await monitor.start()
            await model.refresh()
            Task {
                await captureService.resumePendingOCR()
            }
        }
    }

    func stop() {
        hotKeyManager.shutdown()
        stackCoordinator.close()
        Task {
            await monitor.stop()
        }
    }

    private func reloadHotKeys() {
        let error = hotKeyManager.apply(
            activation: settings.activation,
            stack: settings.stack,
            onActivate: { [weak self] in
                self?.panelController.toggle()
            },
            onStack: { [weak self] in
                self?.activateStack()
            }
        )
        if let error {
            toastPresenter.show(error)
        }
    }

    private func settingsDidChange() {
        reloadHotKeys()
        panelController.applyPrivacySettings()
        stackPanelController.applyPrivacySettings()
        menuBarController.applySettings()
        model.refreshAccessibilityStatus()

        guard let interval = settings.retention.interval else { return }
        Task {
            let removed = try? await store.cleanup(olderThan: interval)
            if let removed, removed > 0 {
                try? await store.vacuum()
            }
            await model.refresh()
        }
    }

    private func activateStack() {
        let selectedItem = model.selectedItem
        let mainPanelWasVisible = model.isPanelVisible
        Task {
            await stackCoordinator.activate(
                initialItem: selectedItem,
                mainPanelWasVisible: mainPanelWasVisible,
                target: targetTracker.source()
            )
        }
    }
}

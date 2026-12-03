import AppKit
import PasteCloneCore
import SwiftUI

final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class PanelController: NSObject, NSWindowDelegate {
    private let model: AppModel
    private let settings: ShortcutSettings
    private let quickLook: QuickLookController
    private let panel: KeyablePanel
    private var measureOpenTimes: [Double] = []
    private var isMeasuringOpen = ProcessInfo.processInfo.environment["PASTECLONE_MEASURE_Q02"] == "1"
    private var escapeMonitor: Any?
    private var scrollMonitor: Any?
    private var animationID = 0

    init(model: AppModel, settings: ShortcutSettings, store: HistoryStore) {
        self.model = model
        self.settings = settings
        quickLook = QuickLookController(store: store)
        panel = KeyablePanel(
            contentRect: NSRect(x: 0, y: 0, width: 1100, height: 380),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        super.init()

        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.animationBehavior = .utilityWindow
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.contentView = NSHostingView(
            rootView: PanelRootView(model: model, onClose: { [weak self] in
                self?.hide()
            })
        )

        model.closePanel = { [weak self] in
            self?.hide()
        }
        model.focusList = { [weak self] in
            self?.panel.makeFirstResponder(nil)
        }
        model.restorePanelFocus = { [weak self] in
            self?.panel.makeKey()
        }
        model.toggleCompactMode = { [weak self] in
            self?.toggleCompactMode()
        }
        model.resizePanel = { [weak self] delta in
            self?.resize(by: delta)
        }
        applyPrivacySettings()
    }

    func applyPrivacySettings() {
        panel.sharingType = settings.hideDuringScreenSharing ? .none : .readOnly
    }

    func toggle() {
        if panel.isVisible {
            hide()
        } else {
            let start = CFAbsoluteTimeGetCurrent()
            show()
            if isMeasuringOpen {
                measureOpenTimes.append(CFAbsoluteTimeGetCurrent() - start)
                if measureOpenTimes.count >= 100 {
                    isMeasuringOpen = false
                    let sorted = measureOpenTimes.sorted()
                    let p95 = sorted[Int(Double(sorted.count - 1) * 0.95)]
                    try? String(format: "q02P95=%.4f samples=%d", p95, sorted.count)
                        .write(
                            to: URL(fileURLWithPath: "/tmp/pasteclone-q02.txt"),
                            atomically: true,
                            encoding: .utf8
                        )
                }
            }
        }
    }

    func show() {
        animationID += 1
        let generation = animationID
        applyPrivacySettings()
        positionPanel()
        let finalFrame = panel.frame
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        model.panelDidShow()
        NSApp.activate(ignoringOtherApps: true)
        NSRunningApplication.current.activate(options: [.activateAllWindows])
        if reduceMotion {
            panel.alphaValue = 1
            panel.setFrame(finalFrame, display: false)
        } else {
            var startFrame = finalFrame
            startFrame.origin.y -= 18
            panel.setFrame(startFrame, display: false)
            panel.alphaValue = 0
        }

        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
        installEscapeMonitor()
        installScrollMonitor()

        guard !reduceMotion else { return }
        if generation == animationID {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.20
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(finalFrame, display: true)
                panel.animator().alphaValue = 1
            }
        }
    }

    func hide() {
        animationID += 1
        let generation = animationID
        removeEscapeMonitor()
        removeScrollMonitor()
        model.panelDidHide()

        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            panel.orderOut(nil)
            panel.alphaValue = 1
            return
        }

        var targetFrame = panel.frame
        targetFrame.origin.y -= 18
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().setFrame(targetFrame, display: true)
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, self.animationID == generation else { return }
                self.panel.orderOut(nil)
                self.panel.alphaValue = 1
            }
        }
    }

    func quickLookSelection() {
        if let item = model.selectedItem ?? model.items.first {
            Task { _ = await quickLook.present(item) }
        }
    }

    func toggleCompactMode() {
        model.isCompactMode.toggle()
        positionPanel(height: model.isCompactMode ? 300 : 380)
    }

    func resize(by delta: CGFloat) {
        let height = min(max(panel.frame.height - delta, 240), 600)
        model.isCompactMode = height < 320
        positionPanel(height: height)
    }

    #if DEBUG
    func writeSnapshot(to url: URL) throws {
        guard let view = panel.contentView,
              let representation = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            return
        }
        view.cacheDisplay(in: view.bounds, to: representation)
        guard let data = representation.representation(using: .png, properties: [:]) else {
            return
        }
        try data.write(to: url, options: [.atomic])
    }

    func writeSheetSnapshot(to url: URL) throws {
        guard let sheet = panel.attachedSheet ?? NSApp.windows.first(where: { $0.sheetParent != nil }),
              let view = sheet.contentView,
              let representation = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            return
        }
        view.cacheDisplay(in: view.bounds, to: representation)
        guard let data = representation.representation(using: .png, properties: [:]) else {
            return
        }
        try data.write(to: url, options: [.atomic])
    }
    #endif

    func windowDidResignKey(_ notification: Notification) {
        guard panel.isVisible,
              panel.attachedSheet == nil,
              model.activeSheet == nil else {
            return
        }
        hide()
    }

    private func positionPanel(height: CGFloat? = nil) {
        guard let screen = activeScreen() else { return }
        let visible = screen.visibleFrame
        let width = min(max(860, visible.width * 0.88), 1320)
        let height = height ?? (model.isCompactMode ? 300 : 380)
        let frame = NSRect(
            x: visible.midX - width / 2,
            y: visible.minY + 22,
            width: width,
            height: height
        )
        panel.setFrame(frame, display: false)
    }

    private func activeScreen() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(mouse) }
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

    private func installScrollMonitor() {
        guard scrollMonitor == nil else { return }
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self,
                  self.panel.isVisible,
                  self.panel.isKeyWindow,
                  let contentView = self.panel.contentView else {
                return event
            }

            let point = contentView.convert(event.locationInWindow, from: nil)
            guard contentView.bounds.contains(point),
                  var hit = contentView.hitTest(point) else {
                return event
            }

            while true {
                if let scrollView = hit as? NSScrollView,
                   let documentView = scrollView.documentView {
                    let maxX = max(0, documentView.frame.width - scrollView.contentView.bounds.width)
                    if maxX > 0 {
                        let delta = abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX)
                            ? event.scrollingDeltaY
                            : event.scrollingDeltaX
                        guard abs(delta) > 0.01 else { return event }
                        var origin = scrollView.contentView.bounds.origin
                        origin.x = min(max(origin.x + delta, 0), maxX)
                        scrollView.contentView.scroll(to: origin)
                        scrollView.reflectScrolledClipView(scrollView.contentView)
                        return nil
                    }
                }
                guard let superview = hit.superview else { break }
                hit = superview
            }
            return event
        }
    }

    private func removeScrollMonitor() {
        if let scrollMonitor {
            NSEvent.removeMonitor(scrollMonitor)
            self.scrollMonitor = nil
        }
    }

    private func installEscapeMonitor() {
        guard escapeMonitor == nil else { return }
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            guard let self else { return event }

            if event.type == .flagsChanged {
                self.model.isQuickPasteMode = event.modifierFlags.contains(
                    self.settings.quickPasteModifier.flags
                )
                return event
            }

            if event.keyCode == 53 {
                if self.panel.attachedSheet == nil, self.model.activeSheet == nil {
                    self.hide()
                    return nil
                }
                return event
            }

            guard self.panel.attachedSheet == nil,
                  self.model.activeSheet == nil else {
                return event
            }

            let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])

            if self.isTextInput(self.panel.firstResponder),
               !self.settings.quickPasteModifier.flags.contains(.command),
               !self.settings.quickPasteModifier.flags.contains(.control) {
                // Shift/Option + digit can be a legitimate character in the search field.
            } else if self.model.isQuickPasteMode,
               modifiers.contains(self.settings.quickPasteModifier.flags),
               let index = self.quickPasteIndex(for: event.keyCode) {
                let plainText = modifiers.contains(self.settings.plainTextModifier.flags)
                Task {
                    await self.model.copyQuickPaste(at: index, plainText: plainText)
                }
                return nil
            }

            if modifiers.isEmpty,
               (event.keyCode == 123 || event.keyCode == 124),
               self.isTextInput(self.panel.firstResponder) {
                self.model.moveSelection(by: event.keyCode == 123 ? -1 : 1)
                self.model.focusListRequest += 1
                self.panel.makeFirstResponder(nil)
                return nil
            }

            if modifiers.isEmpty,
               event.keyCode == 51,
               self.isTextInput(self.panel.firstResponder),
               self.model.searchText.isEmpty,
               self.model.activeFilterCount > 0 {
                self.model.removeLastFilter()
                return nil
            }

            if modifiers.isEmpty, event.keyCode == 48 { // Tab
                if self.isTextInput(self.panel.firstResponder) {
                    self.model.focusListRequest += 1
                    self.panel.makeFirstResponder(nil)
                } else {
                    self.model.focusSearchRequest += 1
                }
                return nil
            }

            if let action = self.command(for: event.keyCode, modifiers: modifiers) {
                if self.isTextInput(self.panel.firstResponder) {
                    switch action {
                    case .pause, .settings, .quit, .search, .close:
                        self.handleCommand(action)
                        return nil
                    default:
                        return event
                    }
                }
                self.handleCommand(action)
                return nil
            }

            guard !self.isTextInput(self.panel.firstResponder) else {
                return event
            }

            guard modifiers.isEmpty else { return event }

            switch event.keyCode {
            case 123:
                self.model.moveSelection(by: -1)
                return nil
            case 124:
                self.model.moveSelection(by: 1)
                return nil
            default:
                return event
            }
        }
    }

    private func command(
        for keyCode: UInt16,
        modifiers: NSEvent.ModifierFlags
    ) -> CommandAction? {
        let raw = modifiers.rawValue
        let matches = CommandAction.allCases.filter { action in
            let binding = settings.binding(for: action)
            return binding.keyCode == UInt32(keyCode)
                && binding.modifierFlags == raw
        }
        let searchActive = !model.searchText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty || model.activeFilterCount > 0
        if matches.contains(.filters), searchActive {
            return .filters
        }
        return matches.first
    }

    private func handleCommand(_ action: CommandAction) {
        switch action {
        case .close:
            hide()
        case .selectFirst:
            model.moveSelectionToEdge(-1)
        case .selectLast:
            model.moveSelectionToEdge(1)
        case .selectAll:
            model.selectAll()
        case .paste:
            Task { await model.copySelectedOrFirst() }
        case .pastePlainText:
            Task { await model.copySelectedOrFirst(plainText: true) }
        case .copy:
            Task { await model.copyToClipboardSelectedOrFirst() }
        case .quickLook:
            quickLookSelection()
        case .open:
            Task { await model.openSelectedOrFirst() }
        case .rename:
            model.showRenameForSelection()
        case .edit:
            model.showEditForSelection()
        case .newText:
            model.activeSheet = .newText
        case .delete:
            Task { await model.deleteSelectedOrFirst() }
        case .undo:
            Task { await model.undoDelete() }
        case .search:
            model.focusSearchRequest += 1
        case .filters:
            model.filterPopoverRequest += 1
        case .newPinboard:
            model.requestCreatePinboard()
        case .nextPinboard:
            model.selectAdjacentPinboard(1)
        case .previousPinboard:
            model.selectAdjacentPinboard(-1)
        case .pause:
            PauseController.shared.toggleIndefinitePause()
        case .settings:
            model.openSettings?()
        case .quit:
            NSApp.terminate(nil)
        case .jumpHistory:
            model.jumpToHistory()
        case .stackPasteAll:
            break
        }
    }

    private func quickPasteIndex(for keyCode: UInt16) -> Int? {
        switch keyCode {
        case 18: 0 // 1
        case 19: 1 // 2
        case 20: 2 // 3
        case 21: 3 // 4
        case 23: 4 // 5
        case 22: 5 // 6
        case 26: 6 // 7
        case 28: 7 // 8
        case 25: 8 // 9
        default: nil
        }
    }

    private func isTextInput(_ responder: NSResponder?) -> Bool {
        guard let textView = responder as? NSTextView else { return false }
        return textView.isFieldEditor || textView.isEditable
    }

    private func removeEscapeMonitor() {
        if let escapeMonitor {
            NSEvent.removeMonitor(escapeMonitor)
            self.escapeMonitor = nil
        }
        model.isQuickPasteMode = false
    }
}

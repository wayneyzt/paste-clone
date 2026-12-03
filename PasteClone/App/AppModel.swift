import AppKit
import Combine
import UniformTypeIdentifiers
import Foundation
import PasteCloneCore

enum ActiveSheet: Identifiable {
    case preview(ClipboardItem)
    case edit(ClipboardItem)
    case rename(ClipboardItem)
    case createPinboard
    case editPinboard(Pinboard)
    case pinToBoard([ClipboardItem])
    case newText

    var id: String {
        switch self {
        case .preview(let item): "preview-\(item.id)-\(item.updatedAt.timeIntervalSince1970)"
        case .edit(let item): "edit-\(item.id)"
        case .rename(let item): "rename-\(item.id)"
        case .createPinboard: "create-pinboard"
        case .editPinboard(let pinboard): "edit-pinboard-\(pinboard.id)"
        case .pinToBoard(let items): "pin-to-board-\(items.map(\.id).joined(separator: ","))"
        case .newText: "new-text"
        }
    }
}

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var items: [ClipboardItem] = []
    @Published var isPanelVisible = false
    @Published var isLoading = false
    @Published var lastError: String?
    @Published var isCopying = false

    @Published var searchText = ""
    @Published var selectedKinds: Set<ClipboardKind> = []
    @Published var selectedAppBundleID: String?
    @Published var selectedPinboardIDs: Set<String> = []
    @Published var dateFilter: DateFilter = .all
    @Published var customDateStart: Date?
    @Published var customDateEnd: Date?
    @Published var sourceApps: [SourceAppOption] = []
    @Published var selectedItemID: String?
    @Published var selectedItemIDs: Set<String> = []
    @Published var activeSheet: ActiveSheet?
    @Published var focusSearchRequest = 0
    @Published var focusListRequest = 0
    @Published var filterPopoverRequest = 0
    @Published var isQuickPasteMode = false
    @Published var isPaused = PauseController.shared.isPaused
    @Published var accessibilityTrusted = AccessibilityService.isTrusted
    @Published private(set) var pinboards: [Pinboard] = []
    @Published var selectedPinboardID: String?
    @Published var isCompactMode = false

    private let store: HistoryStore
    private let pasteboard: PasteboardService
    private let contentBuilder: PasteboardContentBuilder
    private let settings: ShortcutSettings
    private let targetTracker: TargetAppTracker
    private var activeTarget: SourceApp?
    private var changeTask: Task<Void, Never>?
    private var errorTask: Task<Void, Never>?
    private var pauseTask: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?
    private var refreshGeneration = 0
    private var pendingPinItemIDs: [String] = []
    private var selectionAnchorID: String?
    private var deletedStack: [ClipboardItem] = []

    var closePanel: (() -> Void)?
    var focusList: (() -> Void)?
    var restorePanelFocus: (() -> Void)?
    var toggleCompactMode: (() -> Void)?
    var resizePanel: ((CGFloat) -> Void)?
    var openSettings: (() -> Void)?
    var openDataDirectory: (() -> Void)?
    var showToast: ((String) -> Void)?

    init(
        store: HistoryStore,
        pasteboard: PasteboardService,
        settings: ShortcutSettings,
        targetTracker: TargetAppTracker
    ) {
        self.store = store
        self.pasteboard = pasteboard
        self.settings = settings
        self.targetTracker = targetTracker
        contentBuilder = PasteboardContentBuilder(store: store)

        changeTask = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .clipboardHistoryDidChange) {
                guard let self else { return }
                await self.refreshIfVisible()
            }
        }

        errorTask = Task { [weak self] in
            for await notification in NotificationCenter.default.notifications(named: .clipboardStoreDidFail) {
                guard let self else { return }
                if let message = notification.object as? String {
                    self.lastError = message
                }
            }
        }

        pauseTask = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .pauseStateDidChange) {
                guard let self else { return }
                self.isPaused = PauseController.shared.isPaused
                if self.isPanelVisible {
                    await self.refresh()
                }
            }
        }
    }

    deinit {
        changeTask?.cancel()
        errorTask?.cancel()
        pauseTask?.cancel()
        searchTask?.cancel()
    }

    var pauseStatusText: String {
        PauseController.shared.statusText
    }

    var directsPaste: Bool {
        settings.directPasteEnabled
    }

    var quickLookKeyDisplay: String {
        settings.binding(for: .quickLook).displayString
    }

    var closeKeyDisplay: String {
        settings.binding(for: .close).displayString
    }

    var pasteKeyDisplay: String {
        settings.binding(for: .paste).displayString
    }

    var pastePlainKeyDisplay: String {
        settings.binding(for: .pastePlainText).displayString
    }

    var copyKeyDisplay: String {
        settings.binding(for: .copy).displayString
    }

    var openKeyDisplay: String {
        settings.binding(for: .open).displayString
    }

    func refreshAccessibilityStatus() {
        accessibilityTrusted = AccessibilityService.isTrusted
    }

    func resumePause() {
        PauseController.shared.resume()
    }

    var selectedItem: ClipboardItem? {
        if let selectedItemID,
           let item = items.first(where: { $0.id == selectedItemID }) {
            return item
        }
        return selectedItems.first
    }

    var selectedItems: [ClipboardItem] {
        items.filter { selectedItemIDs.contains($0.id) }
    }

    var selectionCount: Int {
        selectedItemIDs.count
    }

    var selectedAppName: String? {
        guard let selectedAppBundleID else { return nil }
        return sourceApps.first { $0.bundleID == selectedAppBundleID }?.name
    }

    var activeFilterCount: Int {
        selectedKinds.count
            + (selectedAppBundleID == nil ? 0 : 1)
            + selectedPinboardIDs.count
            + (dateFilter == .all ? 0 : 1)
    }

    var selectedPinboardFilters: [Pinboard] {
        pinboards.filter { selectedPinboardIDs.contains($0.id) }
    }

    var dateStart: Date? {
        if dateFilter == .custom {
            return customDateStart
        }
        return dateFilter.startDate()
    }

    var dateEnd: Date? {
        guard dateFilter == .custom, let customDateEnd else { return nil }
        return Calendar.current.date(
            byAdding: .day,
            value: 1,
            to: Calendar.current.startOfDay(for: customDateEnd)
        )
    }

    var isSearchActive: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || activeFilterCount > 0
    }

    func panelDidShow() {
        isPanelVisible = true
        isPaused = PauseController.shared.isPaused
        accessibilityTrusted = AccessibilityService.isTrusted
        if let frontmost = NSWorkspace.shared.frontmostApplication,
           frontmost.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            activeTarget = SourceApp(
                bundleID: frontmost.bundleIdentifier,
                name: frontmost.localizedName,
                processIdentifier: frontmost.processIdentifier
            )
        } else {
            activeTarget = targetTracker.source()
        }
        focusSearchRequest += 1
        Task {
            await loadPinboards()
            await refresh()
            await loadSourceApps()
        }
    }

    func panelDidHide() {
        isPanelVisible = false
        searchTask?.cancel()
        searchText = ""
        selectedKinds = []
        selectedAppBundleID = nil
        selectedPinboardIDs = []
        dateFilter = .all
        customDateStart = nil
        customDateEnd = nil
        selectedItemID = nil
        selectedItemIDs = []
        selectionAnchorID = nil
        activeSheet = nil
        activeTarget = nil
        isQuickPasteMode = false
        pendingPinItemIDs = []
    }

    func searchTextDidChange() {
        scheduleRefresh(immediate: false)
    }

    func toggleKind(_ kind: ClipboardKind) {
        if selectedKinds.contains(kind) {
            selectedKinds.remove(kind)
        } else {
            selectedKinds.insert(kind)
        }
        scheduleRefresh(immediate: true)
    }

    func selectApp(_ bundleID: String?) {
        selectedAppBundleID = bundleID
        scheduleRefresh(immediate: true)
    }

    func selectDateFilter(_ filter: DateFilter) {
        dateFilter = filter
        if filter == .custom {
            if customDateStart == nil {
                customDateStart = Calendar.current.date(byAdding: .day, value: -7, to: Date())
            }
            if customDateEnd == nil {
                customDateEnd = Date()
            }
        }
        scheduleRefresh(immediate: true)
    }

    func setCustomDateRange(start: Date, end: Date) {
        dateFilter = .custom
        customDateStart = Calendar.current.startOfDay(for: start)
        customDateEnd = Calendar.current.startOfDay(for: end)
        scheduleRefresh(immediate: true)
    }

    func togglePinboardFilter(_ pinboardID: String) {
        if selectedPinboardIDs.contains(pinboardID) {
            selectedPinboardIDs.remove(pinboardID)
        } else {
            selectedPinboardIDs.insert(pinboardID)
        }
        scheduleRefresh(immediate: true)
    }

    func removeLastFilter() {
        if !selectedKinds.isEmpty {
            selectedKinds.remove(selectedKinds.first!)
        } else if selectedAppBundleID != nil {
            selectedAppBundleID = nil
        } else if !selectedPinboardIDs.isEmpty {
            selectedPinboardIDs.remove(selectedPinboardIDs.first!)
        } else if dateFilter != .all {
            dateFilter = .all
            customDateStart = nil
            customDateEnd = nil
        }
        scheduleRefresh(immediate: true)
    }

    func clearFilters() {
        selectedKinds = []
        selectedAppBundleID = nil
        selectedPinboardIDs = []
        dateFilter = .all
        customDateStart = nil
        customDateEnd = nil
        scheduleRefresh(immediate: true)
    }

    func clearSearch() {
        searchText = ""
        scheduleRefresh(immediate: true)
    }

    func clearAllSearchState() {
        searchText = ""
        clearFilters()
    }

    func select(_ item: ClipboardItem, modifiers: NSEvent.ModifierFlags = []) {
        let command = modifiers.contains(.command)
        let shift = modifiers.contains(.shift)

        if command {
            if selectedItemIDs.contains(item.id) {
                selectedItemIDs.remove(item.id)
            } else {
                selectedItemIDs.insert(item.id)
            }
            selectedItemID = selectedItemIDs.contains(item.id) ? item.id : selectedItems.first?.id
            selectionAnchorID = item.id
        } else if shift, let anchorID = selectionAnchorID,
                  let anchorIndex = items.firstIndex(where: { $0.id == anchorID }),
                  let targetIndex = items.firstIndex(where: { $0.id == item.id }) {
            let range = min(anchorIndex, targetIndex)...max(anchorIndex, targetIndex)
            selectedItemIDs = Set(items[range].map(\.id))
            selectedItemID = item.id
        } else {
            selectedItemIDs = [item.id]
            selectedItemID = item.id
            selectionAnchorID = item.id
        }
        focusList?()
    }

    func moveSelection(by delta: Int) {
        guard !items.isEmpty else { return }
        let currentIndex = selectedItemID.flatMap { id in
            items.firstIndex { $0.id == id }
        } ?? 0
        let next = min(max(currentIndex + delta, 0), items.count - 1)
        selectedItemID = items[next].id
        selectedItemIDs = [items[next].id]
        selectionAnchorID = items[next].id
        focusList?()
    }

    func showPreview(_ item: ClipboardItem) {
        selectedItemID = item.id
        activeSheet = .preview(item)
    }

    func showPreviewForSelection() {
        guard let selectedItem else { return }
        showPreview(selectedItem)
    }

    func showEdit(_ item: ClipboardItem) {
        guard item.kind == .text else {
            lastError = "当前类型不支持文本编辑。"
            return
        }
        selectedItemID = item.id
        activeSheet = .edit(item)
    }

    func showEditForSelection() {
        guard let selectedItem else { return }
        showEdit(selectedItem)
    }

    func showRename(_ item: ClipboardItem) {
        selectedItemID = item.id
        activeSheet = .rename(item)
    }

    func showRenameForSelection() {
        guard let selectedItem else { return }
        showRename(selectedItem)
    }

    func beginEditFromPreview(_ item: ClipboardItem) {
        activeSheet = nil
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(220))
            self.activeSheet = .edit(item)
        }
    }

    func beginRenameFromPreview(_ item: ClipboardItem) {
        activeSheet = nil
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(220))
            self.activeSheet = .rename(item)
        }
    }

    func dismissSheet() {
        activeSheet = nil
        pendingPinItemIDs = []
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            self.restorePanelFocus?()
            await self.refresh()
        }
    }

    func saveEdit(_ text: String, for item: ClipboardItem) async {
        await saveEdit(
            NSAttributedString(string: text),
            for: item
        )
    }

    func saveEdit(_ attributed: NSAttributedString, for item: ClipboardItem) async {
        let text = attributed.string
        let range = NSRange(location: 0, length: attributed.length)
        let rtf = try? attributed.data(
            from: range,
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
        )
        let html = try? attributed.data(
            from: range,
            documentAttributes: [.documentType: NSAttributedString.DocumentType.html]
        )
        do {
            _ = try await store.updateText(
                item.id,
                text: text,
                rtfData: rtf,
                htmlData: html
            )
            activeSheet = nil
            await refresh()
            restorePanelFocus?()
        } catch {
            lastError = (error as? LocalizedError)?.errorDescription ?? "保存失败。"
        }
    }

    func saveRename(_ title: String, for item: ClipboardItem) async {
        do {
            _ = try await store.updateTitle(item.id, title: title)
            activeSheet = nil
            await refresh()
            restorePanelFocus?()
        } catch {
            lastError = "重命名失败。"
        }
    }

    func refresh() async {
        refreshGeneration += 1
        let generation = refreshGeneration
        isLoading = true

        let query = SearchQuery(
            text: searchText,
            kinds: selectedKinds,
            sourceBundleIDs: selectedAppBundleID.map { Set([$0]) } ?? [],
            pinboardIDs: selectedPinboardIDs,
            startDate: dateStart,
            endDate: dateEnd,
            limit: 200
        )

        do {
            let newItems: [ClipboardItem]
            if query.isActive {
                newItems = try await store.search(query)
            } else if let selectedPinboardID {
                newItems = try await store.items(inPinboard: selectedPinboardID)
            } else {
                newItems = try await store.recentItems(limit: query.limit)
            }

            guard generation == refreshGeneration else { return }
            items = newItems

            let validIDs = Set(newItems.map(\.id))
            selectedItemIDs = selectedItemIDs.intersection(validIDs)
            if let selectedItemID,
               !validIDs.contains(selectedItemID) {
                self.selectedItemID = selectedItems.first?.id ?? newItems.first?.id
            } else if selectedItemID == nil {
                self.selectedItemID = newItems.first?.id
            }
            if selectedItemIDs.isEmpty, let first = newItems.first {
                selectedItemIDs = [first.id]
                selectedItemID = first.id
            }

            isLoading = false
        } catch {
            guard generation == refreshGeneration else { return }
            lastError = "无法读取剪贴板历史。"
            isLoading = false
        }
    }

    func refreshIfVisible() async {
        guard isPanelVisible, activeSheet == nil else { return }
        await refresh()
    }

    func scheduleRefresh(immediate: Bool) {
        searchTask?.cancel()
        searchTask = Task { [weak self] in
            guard let self else { return }
            if !immediate {
                do {
                    try await Task.sleep(for: .milliseconds(100))
                } catch {
                    return
                }
            }
            guard !Task.isCancelled else { return }
            await self.refresh()
        }
    }

    func loadSourceApps() async {
        do {
            sourceApps = try await store.sourceApps()
            if let selectedAppBundleID,
               !sourceApps.contains(where: { $0.bundleID == selectedAppBundleID }) {
                self.selectedAppBundleID = nil
            }
        } catch {
            sourceApps = []
        }
    }

    var selectedPinboard: Pinboard? {
        guard let selectedPinboardID else { return nil }
        return pinboards.first { $0.id == selectedPinboardID }
    }

    func loadPinboards() async {
        do {
            pinboards = try await store.pinboards()
            if let selectedPinboardID,
               !pinboards.contains(where: { $0.id == selectedPinboardID }) {
                self.selectedPinboardID = nil
            }
        } catch {
            pinboards = []
        }
    }

    func selectPinboard(_ pinboardID: String?) {
        selectedPinboardID = pinboardID
        searchText = ""
        selectedKinds = []
        selectedAppBundleID = nil
        selectedPinboardIDs = []
        dateFilter = .all
        customDateStart = nil
        customDateEnd = nil
        searchTask?.cancel()
        scheduleRefresh(immediate: true)
    }

    func pinboardColor(for item: ClipboardItem) -> String? {
        guard let pinboardID = item.pinboardID else { return nil }
        return pinboards.first { $0.id == pinboardID }?.colorHex
    }

    func pinboardName(for item: ClipboardItem) -> String? {
        guard let pinboardID = item.pinboardID else { return nil }
        return pinboards.first { $0.id == pinboardID }?.name
    }

    func requestCreatePinboard(
        pendingItem: ClipboardItem? = nil,
        pendingItems: [ClipboardItem] = []
    ) {
        var items = pendingItems
        if let pendingItem {
            items.append(pendingItem)
        }
        pendingPinItemIDs = items.map(\.id)
        activeSheet = .createPinboard
    }

    func requestEditPinboard(_ pinboard: Pinboard) {
        activeSheet = .editPinboard(pinboard)
    }

    func requestPin(_ item: ClipboardItem) {
        let targets: [ClipboardItem]
        if selectedItemIDs.contains(item.id), selectedItems.count > 1 {
            targets = selectedItems
        } else {
            targets = [item]
        }

        if pinboards.isEmpty {
            requestCreatePinboard(pendingItems: targets)
        } else if pinboards.count == 1, let board = pinboards.first {
            Task { await pin(targets, to: board) }
        } else {
            activeSheet = .pinToBoard(targets)
        }
    }

    func pin(_ item: ClipboardItem, to pinboard: Pinboard) async {
        await pin([item], to: pinboard)
    }

    func pin(_ items: [ClipboardItem], to pinboard: Pinboard) async {
        do {
            for item in items {
                _ = try await store.pinItem(item.id, to: pinboard.id)
            }
            activeSheet = nil
            await loadPinboards()
            await refresh()
            showToast?(
                items.count == 1
                    ? "已固定到 \(pinboard.name)"
                    : "已固定 \(items.count) 条到 \(pinboard.name)"
            )
        } catch {
            lastError = "Pin 失败。"
        }
    }

    func unpin(_ item: ClipboardItem) async {
        do {
            _ = try await store.unpinItem(item.id)
            await loadPinboards()
            await refresh()
            showToast?("已从 Pinboard 移除")
        } catch {
            lastError = "移除 Pin 失败。"
        }
    }

    func savePinboard(name: String, colorHex: String, editing: Pinboard?) async {
        do {
            let board: Pinboard
            if let editing {
                board = try await store.updatePinboard(
                    editing.id,
                    name: name,
                    colorHex: colorHex
                )
            } else {
                board = try await store.createPinboard(name: name, colorHex: colorHex)
                for itemID in pendingPinItemIDs {
                    _ = try await store.pinItem(itemID, to: board.id)
                }
                pendingPinItemIDs = []
                selectedPinboardID = board.id
            }

            activeSheet = nil
            await loadPinboards()
            await refresh()
            showToast?("Pinboard「\(board.name)」已保存")
        } catch {
            lastError = (error as? LocalizedError)?.errorDescription ?? "保存 Pinboard 失败。"
        }
    }

    func deletePinboard(_ pinboard: Pinboard) async {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "删除 Pinboard「\(pinboard.name)」？"
        alert.informativeText = "其中的条目会从 Pinboard 移除；仍在剪贴板历史中的有效条目会保留。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "删除")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        do {
            _ = try await store.deletePinboard(pinboard.id)
            if selectedPinboardID == pinboard.id {
                selectedPinboardID = nil
            }
            if let interval = settings.retention.interval {
                _ = try? await store.cleanup(olderThan: interval)
            }
            await loadPinboards()
            await refresh()
            showToast?("Pinboard 已删除")
        } catch {
            lastError = "删除 Pinboard 失败。"
        }
    }

    func moveItem(_ itemID: String, before targetID: String) async {
        do {
            try await store.moveItem(itemID, before: targetID)
            await refresh()
        } catch {
            lastError = "调整条目顺序失败。"
        }
    }

    func movePinboard(_ pinboard: Pinboard, before target: Pinboard) async {
        do {
            try await store.movePinboard(pinboard.id, before: target.id)
            await loadPinboards()
        } catch {
            lastError = "调整 Pinboard 顺序失败。"
        }
    }

    func movePinboard(_ pinboard: Pinboard, direction: Int) async {
        do {
            try await store.movePinboard(pinboard.id, direction: direction)
            await loadPinboards()
        } catch {
            lastError = "调整 Pinboard 顺序失败。"
        }
    }

    func copy(_ item: ClipboardItem, plainText: Bool = false) async {
        await performCopy(item, plainText: plainText, directPaste: true)
    }

    func copyToClipboardOnly(_ item: ClipboardItem) async {
        await performCopy(item, plainText: false, directPaste: false)
    }

    func copyWithPlainText(_ item: ClipboardItem) async {
        await copy(item, plainText: true)
    }

    func copyQuickPaste(at index: Int, plainText: Bool) async {
        guard items.indices.contains(index) else { return }
        selectedItemID = items[index].id
        await copy(items[index], plainText: plainText)
    }

    func copySelectedOrFirst(plainText: Bool = false) async {
        let selection = selectedItems
        if selection.count > 1 {
            await copyMultiple(selection, plainText: plainText, directPaste: true)
        } else if let selectedItem {
            await copy(selectedItem, plainText: plainText)
        } else if let first = items.first {
            await copy(first, plainText: plainText)
        }
    }

    func copyToClipboardSelectedOrFirst() async {
        let selection = selectedItems
        if selection.count > 1 {
            await copyMultiple(selection, plainText: false, directPaste: false)
        } else if let selectedItem {
            await copyToClipboardOnly(selectedItem)
        } else if let first = items.first {
            await copyToClipboardOnly(first)
        }
    }

    private func copyMultiple(
        _ selection: [ClipboardItem],
        plainText: Bool,
        directPaste: Bool
    ) async {
        let allTextLike = selection.allSatisfy {
            [.text, .link, .color].contains($0.kind)
        }
        if !allTextLike {
            if directPaste {
                await pasteSequence(selection, plainText: plainText)
            } else {
                showToast?("混合类型仅支持直接粘贴，请使用 Return")
            }
            return
        }

        let text = selection.map { item -> String in
            switch item.kind {
            case .link: item.url ?? item.plainText ?? ""
            case .color: item.colorHex ?? item.plainText ?? ""
            default: item.plainText ?? ""
            }
        }.joined(separator: "\n")

        guard await pasteboard.write(.text(text, rtf: nil, html: nil)) else {
            lastError = "无法写入系统剪贴板。"
            return
        }
        for item in selection {
            try? await store.markUsed(item.id)
        }
        let target = activeTarget
        activeSheet = nil
        closePanel?()
        if !directPaste {
            showToast?("已复制 \(selection.count) 条内容到剪贴板")
            return
        }
        await finishDirectPaste(target: target)
    }

    func copyFromSheet(_ item: ClipboardItem) async {
        activeSheet = nil
        await copy(item)
    }


    private func pasteSequence(
        _ selection: [ClipboardItem],
        plainText: Bool
    ) async {
        guard settings.directPasteEnabled,
              AccessibilityService.isTrusted,
              !AccessibilityService.isSecureInputEnabled,
              let target = activeTarget else {
            showToast?("混合类型粘贴需要辅助功能权限和目标应用")
            return
        }

        var contents: [PasteboardContent] = []
        do {
            for item in selection {
                let usePlain = plainText || settings.alwaysPlainText
                contents.append(
                    try await contentBuilder.content(for: item, plainText: usePlain)
                )
            }
        } catch {
            lastError = "无法准备多选内容。"
            return
        }

        activeSheet = nil
        closePanel?()
        guard await PasteService.activate(target) else {
            showToast?("已复制，请按 ⌘V 粘贴")
            return
        }

        for (index, content) in contents.enumerated() {
            guard await pasteboard.write(content) else { break }
            if index < selection.count {
                try? await store.markUsed(selection[index].id)
            }
            _ = PasteService.sendPasteKey()
            try? await Task.sleep(for: .milliseconds(250))
        }
    }

    private func finishDirectPaste(target: SourceApp?) async {
        let wantsDirectPaste = settings.directPasteEnabled
        let trusted = AccessibilityService.isTrusted
        let secureInput = AccessibilityService.isSecureInputEnabled

        if wantsDirectPaste, trusted, !secureInput, let target {
            if await PasteService.sendPaste(to: target) {
                return
            }
            showToast?("已复制，请按 ⌘V 粘贴")
        } else if wantsDirectPaste, !trusted {
            AccessibilityService.requestAccess()
            showToast?("已复制；授权辅助功能后可直接粘贴")
        } else if secureInput {
            showToast?("当前应用处于安全输入状态，已复制")
        } else {
            showToast?("已复制，按 ⌘V 粘贴")
        }
    }
    func dragProvider(for item: ClipboardItem) -> NSItemProvider {
        let provider = NSItemProvider()
        provider.registerDataRepresentation(
            forTypeIdentifier: UTType.pasteCloneItemID.identifier,
            visibility: .all
        ) { completion in
            completion(Data(item.id.utf8), nil)
            return nil
        }

        switch item.kind {
        case .text:
            if let text = item.plainText {
                provider.registerObject(text as NSString, visibility: .all)
            }
        case .link:
            if let text = item.url ?? item.plainText,
               let url = URL(string: text) {
                provider.registerObject(url as NSURL, visibility: .all)
                provider.registerObject(text as NSString, visibility: .all)
            }
        case .color:
            if let text = item.colorHex ?? item.plainText {
                provider.registerObject(text as NSString, visibility: .all)
            }
        case .image:
            if let data = item.imageData, let image = NSImage(data: data) {
                provider.registerObject(image, visibility: .all)
            }
        case .file:
            provider.registerFileRepresentation(
                forTypeIdentifier: UTType.fileURL.identifier,
                fileOptions: [],
                visibility: .all
            ) { completion in
                Task {
                    do {
                        let attachments = try await self.store.fileAttachments(for: item.id)
                        let urls = try await Task.detached(priority: .userInitiated) {
                            try FileMaterializer.materialize(
                                itemID: item.id,
                                attachments: attachments
                            )
                        }.value
                        if let first = urls.first {
                            completion(first, true, nil)
                        } else {
                            completion(nil, false, CocoaError(.fileNoSuchFile))
                        }
                    } catch {
                        completion(nil, false, error)
                    }
                }
                return nil
            }
        }
        return provider
    }

    func pin(itemID: String, to pinboard: Pinboard) async {
        var item = items.first(where: { $0.id == itemID })
        if item == nil {
            item = try? await store.item(itemID)
        }
        guard let item else { return }
        await pin([item], to: pinboard)
    }

    func copyOCRText(_ text: String) async {
        guard await pasteboard.write(.text(text, rtf: nil, html: nil)) else {
            lastError = "无法写入剪贴板。"
            return
        }
        showToast?("识别文字已复制")
    }

    private func performCopy(
        _ item: ClipboardItem,
        plainText: Bool,
        directPaste: Bool
    ) async {
        guard !isCopying else { return }
        isCopying = true
        lastError = nil
        defer { isCopying = false }

        do {
            let usePlainText = plainText || settings.alwaysPlainText
            let content = try await contentBuilder.content(for: item, plainText: usePlainText)
            guard await pasteboard.write(content) else {
                lastError = "无法写入系统剪贴板。"
                return
            }

            try await store.markUsed(item.id)

            let target = activeTarget
            let wantsDirectPaste = directPaste && settings.directPasteEnabled
            let trusted = AccessibilityService.isTrusted
            let secureInput = AccessibilityService.isSecureInputEnabled
            let canDirectPaste = wantsDirectPaste && trusted && !secureInput && target != nil

            activeSheet = nil
            closePanel?()

            if !directPaste {
                showToast?("已复制到剪贴板")
                return
            }

            if canDirectPaste, let target {
                let didPaste = await PasteService.sendPaste(to: target)
                if !didPaste {
                    showToast?("已复制，请按 ⌘V 粘贴")
                }
            } else {
                if wantsDirectPaste && !trusted {
                    AccessibilityService.requestAccess()
                    showToast?("已复制；授权辅助功能后可直接粘贴")
                } else if secureInput {
                    showToast?("当前应用处于安全输入状态，已复制")
                } else {
                    showToast?("已复制，按 ⌘V 粘贴")
                }
            }
        } catch {
            lastError = (error as? LocalizedError)?.errorDescription ?? "复制失败。"
        }
    }

    func rotateImage(_ item: ClipboardItem) async {
        guard item.kind == .image, let data = item.imageData,
              let source = NSImage(data: data) else { return }

        let sourceSize = source.size
        let rotated = NSImage(
            size: NSSize(width: sourceSize.height, height: sourceSize.width)
        )
        rotated.lockFocus()
        if let context = NSGraphicsContext.current?.cgContext {
            context.translateBy(x: sourceSize.height / 2, y: sourceSize.width / 2)
            context.rotate(by: .pi / 2)
            source.draw(
                in: NSRect(
                    x: -sourceSize.width / 2,
                    y: -sourceSize.height / 2,
                    width: sourceSize.width,
                    height: sourceSize.height
                )
            )
        }
        rotated.unlockFocus()

        guard let tiff = rotated.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else {
            lastError = "图片旋转失败。"
            return
        }

        do {
            let updated = try await store.updateImage(
                item.id,
                imageData: png,
                thumbnailData: png
            )
            await refresh()
            activeSheet = .preview(updated)
            showToast?("图片已旋转")
        } catch {
            lastError = "图片旋转保存失败。"
        }
    }

    func updateColor(_ item: ClipboardItem, hex: String) async {
        do {
            let updated = try await store.updateColor(item.id, colorHex: hex)
            await refresh()
            activeSheet = .preview(updated)
        } catch {
            lastError = "颜色保存失败。"
        }
    }

    func createText(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            let item = try await store.insert(
                ClipboardCaptureDraft(
                    kind: .text,
                    plainText: text,
                    sourceBundleID: Bundle.main.bundleIdentifier,
                    sourceName: "Paste Clone"
                )
            )
            activeSheet = nil
            selectedItemID = item.id
            await refresh()
            restorePanelFocus?()
            showToast?("已新建文本条目")
        } catch {
            lastError = "新建文本失败。"
        }
    }

    func copyImageAsFile(_ item: ClipboardItem) async {
        guard item.kind == .image, let data = item.imageData else { return }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("PasteClone-\(item.id).png")
        do {
            try data.write(to: url, options: [.atomic])
            guard await pasteboard.write(.files([url])) else { return }
            try? await store.markUsed(item.id)
            activeSheet = nil
            closePanel?()
            showToast?("图片已作为文件复制")
        } catch {
            lastError = "无法把图片复制为文件。"
        }
    }

    func openWith(_ item: ClipboardItem) async {
        do {
            let urls: [URL]
            switch item.kind {
            case .link:
                guard let string = item.url ?? item.plainText,
                      let url = URL(string: string) else { return }
                urls = [url]
            case .image:
                guard let data = item.imageData else { return }
                let url = FileManager.default.temporaryDirectory
                    .appendingPathComponent("PasteClone-\(item.id).png")
                try data.write(to: url, options: [.atomic])
                urls = [url]
            case .file:
                let attachments = try await store.fileAttachments(for: item.id)
                urls = try await Task.detached(priority: .userInitiated) {
                    try FileMaterializer.materialize(
                        itemID: item.id,
                        attachments: attachments
                    )
                }.value
            case .text, .color:
                return
            }

            let panel = NSOpenPanel()
            panel.title = "选择打开方式"
            panel.allowedContentTypes = [.application]
            panel.allowsMultipleSelection = false
            panel.canChooseDirectories = false
            guard panel.runModal() == .OK,
                  let appURL = panel.url else {
                return
            }
            let configuration = NSWorkspace.OpenConfiguration()
            _ = try await NSWorkspace.shared.open(
                urls,
                withApplicationAt: appURL,
                configuration: configuration
            )
            activeSheet = nil
            closePanel?()
        } catch {
            lastError = "无法打开条目。"
        }
    }

    func openSelectedOrFirst() async {
        guard let item = selectedItem ?? items.first else { return }
        await open(item)
    }

    func open(_ item: ClipboardItem) async {
        do {
            switch item.kind {
            case .link:
                if let string = item.url ?? item.plainText,
                   let url = URL(string: string) {
                    NSWorkspace.shared.open(url)
                    activeSheet = nil
                    closePanel?()
                }
            case .file:
                let attachments = try await store.fileAttachments(for: item.id)
                let urls = try await Task.detached(priority: .userInitiated) {
                    try FileMaterializer.materialize(itemID: item.id, attachments: attachments)
                }.value
                if let first = urls.first {
                    NSWorkspace.shared.open(first)
                    activeSheet = nil
                    closePanel?()
                }
            case .image:
                guard let data = item.imageData else { return }
                let url = FileManager.default.temporaryDirectory
                    .appendingPathComponent("PasteClone-\(item.id).png")
                try data.write(to: url, options: [.atomic])
                NSWorkspace.shared.open(url)
                activeSheet = nil
                closePanel?()
            case .text, .color:
                showToast?("该类型没有可打开的默认应用")
            }
        } catch {
            lastError = "无法打开条目。"
        }
    }

    func jumpToHistory() {
        guard let selectedItemID else { return }
        selectedPinboardID = nil
        searchText = ""
        selectedKinds = []
        selectedAppBundleID = nil
        selectedPinboardIDs = []
        dateFilter = .all
        customDateStart = nil
        customDateEnd = nil
        scheduleRefresh(immediate: true)
        self.selectedItemID = selectedItemID
        self.selectedItemIDs = [selectedItemID]
        self.selectionAnchorID = selectedItemID
    }

    func selectAll() {
        guard !items.isEmpty else { return }
        selectedItemIDs = Set(items.map(\.id))
        selectedItemID = items.first?.id
        selectionAnchorID = items.first?.id
    }

    func moveSelectionToEdge(_ edge: Int) {
        guard !items.isEmpty else { return }
        let item = edge < 0 ? items.first : items.last
        selectedItemID = item?.id
        selectedItemIDs = item.map { Set([$0.id]) } ?? []
        selectionAnchorID = item?.id
        focusList?()
    }

    func selectAdjacentPinboard(_ delta: Int) {
        let boards = pinboards
        let current = selectedPinboardID.flatMap { id in
            boards.firstIndex { $0.id == id }
        }
        let positions: [String?] = [nil] + boards.map(\.id)
        let currentPosition = current.map { $0 + 1 } ?? 0
        let next = min(max(currentPosition + delta, 0), positions.count - 1)
        selectPinboard(positions[next])
    }

    func delete(_ item: ClipboardItem) async {
        if item.pinboardID != nil {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "删除已 Pin 的条目？"
            alert.informativeText = "条目会从历史中隐藏，可按 ⌘Z 撤销。"
            alert.alertStyle = .warning
            alert.addButton(withTitle: "删除")
            alert.addButton(withTitle: "取消")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }

        do {
            let deleted = try await store.softDelete(item.id)
            deletedStack.append(deleted)
            if deletedStack.count > 20 {
                deletedStack.removeFirst(deletedStack.count - 20)
            }
            await refresh()
            showToast?("已删除，按 ⌘Z 撤销")
        } catch {
            lastError = "删除失败。"
        }
    }

    func deleteSelectedOrFirst() async {
        if let selectedItem {
            await delete(selectedItem)
        } else if let first = items.first {
            await delete(first)
        }
    }

    func undoDelete() async {
        guard let last = deletedStack.last else { return }
        do {
            _ = try await store.restore(last.id)
            deletedStack.removeLast()
            await refresh()
            showToast?("已恢复条目")
        } catch {
            lastError = "撤销失败。"
        }
    }

    func clearHistory() async {
        do {
            _ = try await store.clearHistory()
            try? await store.vacuum()
            await refresh()
            await loadSourceApps()
        } catch {
            lastError = "清空历史失败。"
        }
    }

    func dismissError() {
        lastError = nil
    }
}

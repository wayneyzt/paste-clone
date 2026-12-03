import AppKit
import Combine
import UniformTypeIdentifiers
import Foundation
import PasteCloneCore

@MainActor
final class StackCoordinator: ObservableObject {
    @Published private(set) var items: [ClipboardItem] = []
    @Published private(set) var isActive = false
    @Published var isPlainText = false
    @Published private(set) var lastRemoved: ClipboardItem?
    @Published private(set) var insertNewAtTop = true

    private let store: HistoryStore
    private let pasteboard: PasteboardService
    private let settings: ShortcutSettings
    private let contentBuilder: PasteboardContentBuilder

    private var eventTap: StackEventTap?
    private var historyTask: Task<Void, Never>?
    private var lastKnownItemID: String?
    private var startedAt = Date()
    private var isConsuming = false
    private var targetApp: SourceApp?

    var showToast: ((String) -> Void)?
    var showPanel: (() -> Void)?
    var hidePanel: (() -> Void)?
    var hideMainPanel: (() -> Void)?

    init(
        store: HistoryStore,
        pasteboard: PasteboardService,
        settings: ShortcutSettings
    ) {
        self.store = store
        self.pasteboard = pasteboard
        self.settings = settings
        contentBuilder = PasteboardContentBuilder(store: store)
    }

    func activate(
        initialItem: ClipboardItem?,
        mainPanelWasVisible: Bool,
        target: SourceApp?
    ) async {
        guard AccessibilityService.isTrusted else {
            AccessibilityService.requestAccess()
            showToast?("Paste Stack 需要辅助功能权限")
            return
        }

        if isActive {
            showPanel?()
            return
        }

        if mainPanelWasVisible {
            hideMainPanel?()
        }

        targetApp = target ?? NSWorkspace.shared.frontmostApplication.map {
            SourceApp(
                bundleID: $0.bundleIdentifier,
                name: $0.localizedName,
                processIdentifier: $0.processIdentifier
            )
        }
        items = []
        lastRemoved = nil
        lastKnownItemID = nil
        startedAt = Date()

        if let initialItem {
            items = [initialItem]
            lastKnownItemID = initialItem.id
        } else if !mainPanelWasVisible {
            _ = PasteService.sendCopyToFrontmost()
            try? await Task.sleep(for: .milliseconds(700))
            if let latest = try? await store.recentItems(limit: 1).first,
               latest.capturedAt >= startedAt.addingTimeInterval(-3) {
                items = [latest]
                lastKnownItemID = latest.id
            } else {
                showToast?("没有可加入 Stack 的内容，之后复制的内容会自动加入")
            }
        } else {
            showToast?("Stack 已打开，之后复制的内容会自动加入")
        }

        isActive = true

        let tap = StackEventTap(
            pasteAllBinding: settings.binding(for: .stackPasteAll),
            onPaste: { [weak self] in
                self?.handlePasteKey()
            },
            onPasteAll: { [weak self] in
                self?.handlePasteAllKey()
            }
        )
        eventTap = tap
        guard tap.start() else {
            eventTap = nil
            isActive = false
            showToast?("无法安装 Paste Stack 事件监听，请检查辅助功能权限")
            return
        }

        startObservingHistory()
        showPanel?()
    }

    func close() {
        guard isActive else { return }
        isActive = false
        eventTap?.stop()
        eventTap = nil
        historyTask?.cancel()
        historyTask = nil
        items.removeAll()
        lastRemoved = nil
        lastKnownItemID = nil
        hidePanel?()
    }

    func move(itemID: String, before targetID: String) {
        guard itemID != targetID,
              let from = items.firstIndex(where: { $0.id == itemID }),
              let to = items.firstIndex(where: { $0.id == targetID }) else {
            return
        }
        let item = items.remove(at: from)
        let insertion = items.firstIndex(where: { $0.id == targetID }) ?? to
        items.insert(item, at: insertion)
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
        return provider
    }

    func paste(_ item: ClipboardItem) {
        guard isActive, let targetApp else {
            showToast?("没有可粘贴的目标应用")
            return
        }
        Task { [weak self] in
            guard let self else { return }
            do {
                let content = try await contentBuilder.content(
                    for: item,
                    plainText: isPlainText
                )
                guard await pasteboard.write(content) else { return }
                try? await store.markUsed(item.id)
                let index = items.firstIndex(where: { $0.id == item.id })
                if let index { items.remove(at: index) }
                lastRemoved = item
                if await PasteService.sendPaste(to: targetApp) {
                    if items.isEmpty { close() }
                } else {
                    showToast?("无法粘贴到目标应用")
                }
            } catch {
                showToast?("Stack 粘贴失败")
            }
        }
    }

    func add(itemID: String) async {
        guard isActive,
              let item = try? await store.item(itemID),
              !items.contains(where: { $0.id == itemID }) else {
            return
        }
        if insertNewAtTop {
            items.insert(item, at: 0)
        } else {
            items.append(item)
        }
        showToast?("已加入 Stack")
    }

    func reverse() {
        items.reverse()
        insertNewAtTop.toggle()
    }

    func remove(at index: Int) {
        guard items.indices.contains(index) else { return }
        lastRemoved = items.remove(at: index)
    }

    func undoRemove() {
        guard let lastRemoved else { return }
        items.insert(lastRemoved, at: 0)
        self.lastRemoved = nil
    }

    func togglePlainText() {
        isPlainText.toggle()
    }

    func handlePasteKey() {
        guard isActive,
              !isConsuming,
              !items.isEmpty,
              let frontmost = NSWorkspace.shared.frontmostApplication,
              frontmost.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            return
        }

        isConsuming = true
        let item = items[0]

        Task { [weak self] in
            guard let self else { return }
            defer { isConsuming = false }

            do {
                let content = try await contentBuilder.content(
                    for: item,
                    plainText: isPlainText
                )
                guard await pasteboard.write(content) else {
                    showToast?("无法写入剪贴板，Stack 未推进")
                    return
                }

                try? await store.markUsed(item.id)
                items.removeFirst()
                lastRemoved = item

                guard PasteService.sendPasteToFrontmost(marker: StackEventTap.marker) else {
                    items.insert(item, at: 0)
                    showToast?("无法发送粘贴事件，请检查辅助功能权限")
                    return
                }

                if items.isEmpty {
                    close()
                }
            } catch {
                showToast?("Stack 粘贴失败：\((error as? LocalizedError)?.errorDescription ?? "未知错误")")
            }
        }
    }

    func pasteAll() {
        guard !items.isEmpty else { return }
        let snapshot = items

        Task {
            if let targetApp,
               settings.directPasteEnabled,
               AccessibilityService.isTrusted {
                if let text = joinedText() {
                    guard await pasteboard.write(.text(text, rtf: nil, html: nil)) else {
                        showToast?("无法写入剪贴板")
                        return
                    }
                    for item in snapshot {
                        try? await store.markUsed(item.id)
                    }
                    if await PasteService.activate(targetApp) {
                        _ = PasteService.sendPasteKey()
                        close()
                    } else {
                        showToast?("Stack 内容已复制，按 ⌘V 粘贴")
                    }
                } else {
                    await pasteAllSequence(snapshot)
                }
                return
            }

            guard let text = joinedText(),
                  await pasteboard.write(.text(text, rtf: nil, html: nil)) else {
                showToast?("Stack 内容已复制，按 ⌘V 粘贴")
                return
            }
            for item in snapshot {
                try? await store.markUsed(item.id)
            }
            close()
            showToast?("Stack 内容已复制，按 ⌘V 粘贴")
        }
    }

    func handlePasteAllKey() {
        guard isActive,
              !items.isEmpty,
              let frontmost = NSWorkspace.shared.frontmostApplication,
              frontmost.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            return
        }
        guard let text = joinedText() else {
            let snapshot = items
            Task { await pasteAllSequence(snapshot) }
            return
        }

        Task {
            guard await pasteboard.write(.text(text, rtf: nil, html: nil)) else {
                showToast?("无法写入剪贴板")
                return
            }
            for item in items {
                try? await store.markUsed(item.id)
            }
            let didPaste = PasteService.sendPasteToFrontmost(marker: StackEventTap.marker)
            close()
            if !didPaste {
                showToast?("Stack 内容已复制，按 ⌘V 粘贴")
            }
        }
    }

    private func pasteAllSequence(_ snapshot: [ClipboardItem]) async {
        guard let targetApp else {
            showToast?("没有可粘贴的目标应用")
            return
        }

        var contents: [PasteboardContent] = []
        do {
            for item in snapshot {
                contents.append(
                    try await contentBuilder.content(for: item, plainText: isPlainText)
                )
            }
        } catch {
            showToast?("无法准备 Stack 内容")
            return
        }

        guard await PasteService.activate(targetApp) else {
            showToast?("无法激活目标应用")
            return
        }

        for (index, content) in contents.enumerated() {
            guard await pasteboard.write(content) else { break }
            try? await store.markUsed(snapshot[index].id)
            _ = PasteService.sendPasteKey()
            try? await Task.sleep(for: .milliseconds(250))
        }
        close()
    }

    private func joinedText() -> String? {
        let textItems = items.filter { [.text, .link, .color].contains($0.kind) }
        guard textItems.count == items.count else { return nil }
        return textItems.map { item -> String in
            switch item.kind {
            case .link: item.url ?? item.plainText ?? ""
            case .color: item.colorHex ?? item.plainText ?? ""
            default: item.plainText ?? ""
            }
        }.joined(separator: "\n")
    }

    private func startObservingHistory() {
        historyTask?.cancel()
        historyTask = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .clipboardHistoryDidChange) {
                guard let self, self.isActive else { return }
                await self.consumeLatestHistoryItem()
            }
        }
    }

    private func consumeLatestHistoryItem() async {
        guard let latest = try? await store.recentItems(limit: 1).first,
              latest.id != lastKnownItemID,
              latest.capturedAt >= startedAt.addingTimeInterval(-2) else {
            return
        }

        lastKnownItemID = latest.id
        if insertNewAtTop {
            items.insert(latest, at: 0)
        } else {
            items.append(latest)
        }
    }

    #if DEBUG
    func showDemo(items: [ClipboardItem]) {
        self.items = items
        isActive = true
        showPanel?()
    }
    #endif
}

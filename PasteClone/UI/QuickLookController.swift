import AppKit
import PasteCloneCore
import QuickLookUI

@MainActor
final class QuickLookController: NSObject, @preconcurrency QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    private let store: HistoryStore
    private let tempDirectory: URL
    private var urls: [URL] = []

    init(store: HistoryStore) {
        self.store = store
        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PasteCloneQuickLook", isDirectory: true)
        super.init()
        try? FileManager.default.createDirectory(
            at: tempDirectory,
            withIntermediateDirectories: true
        )
    }

    func present(_ item: ClipboardItem) async -> Bool {
        do {
            let newURLs = try await makeURLs(for: item)
            guard !newURLs.isEmpty else { return false }
            urls = newURLs
            guard let panel = QLPreviewPanel.shared() else { return false }
            panel.dataSource = self
            panel.delegate = self
            panel.reloadData()
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
            return true
        } catch {
            return false
        }
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        urls.count
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        urls[index] as NSURL
    }

    private func makeURLs(for item: ClipboardItem) async throws -> [URL] {
        try? FileManager.default.removeItem(at: tempDirectory)
        try FileManager.default.createDirectory(
            at: tempDirectory,
            withIntermediateDirectories: true
        )

        switch item.kind {
        case .text:
            let url = tempDirectory.appendingPathComponent("\(item.id).txt")
            try (item.plainText ?? "").write(to: url, atomically: true, encoding: .utf8)
            return [url]
        case .link:
            let url = tempDirectory.appendingPathComponent("\(item.id).txt")
            try (item.url ?? item.plainText ?? "").write(to: url, atomically: true, encoding: .utf8)
            return [url]
        case .color:
            let url = tempDirectory.appendingPathComponent("\(item.id).txt")
            try (item.colorHex ?? "").write(to: url, atomically: true, encoding: .utf8)
            return [url]
        case .image:
            guard let data = item.imageData else { return [] }
            let url = tempDirectory.appendingPathComponent("\(item.id).png")
            try data.write(to: url, options: [.atomic])
            return [url]
        case .file:
            let attachments = try await store.fileAttachments(for: item.id)
            let materialized = try await Task.detached(priority: .userInitiated) {
                try FileMaterializer.materialize(itemID: item.id, attachments: attachments)
            }.value
            return materialized
        }
    }
}

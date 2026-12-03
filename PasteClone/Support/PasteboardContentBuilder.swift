import Foundation
import PasteCloneCore

struct PasteboardContentBuilder {
    let store: HistoryStore

    func content(for item: ClipboardItem, plainText: Bool = false) async throws -> PasteboardContent {
        switch item.kind {
        case .text:
            guard let text = item.plainText, !text.isEmpty else {
                throw PasteboardContentError.emptyContent
            }
            if plainText {
                return .text(text, rtf: nil, html: nil)
            }
            return .text(text, rtf: item.rtfData, html: item.htmlData)
        case .link:
            guard let url = item.url ?? item.plainText, !url.isEmpty else {
                throw PasteboardContentError.emptyContent
            }
            return plainText ? .text(url, rtf: nil, html: nil) : .link(url)
        case .image:
            guard let data = item.imageData, !data.isEmpty else {
                throw PasteboardContentError.emptyContent
            }
            return .image(data)
        case .color:
            guard let hex = item.colorHex ?? item.plainText, !hex.isEmpty else {
                throw PasteboardContentError.emptyContent
            }
            return plainText ? .text(hex, rtf: nil, html: nil) : .color(hex)
        case .file:
            let attachments = try await store.fileAttachments(for: item.id)
            let urls = try await Task.detached(priority: .userInitiated) {
                try FileMaterializer.materialize(itemID: item.id, attachments: attachments)
            }.value
            return .files(urls)
        }
    }
}

enum PasteboardContentError: LocalizedError {
    case emptyContent

    var errorDescription: String? {
        "条目内容为空，无法复制。"
    }
}

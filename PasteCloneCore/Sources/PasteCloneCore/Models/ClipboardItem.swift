import Foundation
import GRDB

public struct ClipboardItem: Identifiable, Equatable, Sendable, FetchableRecord {
    public let id: String
    public let kind: ClipboardKind
    public let title: String?
    public let plainText: String?
    public let rtfData: Data?
    public let htmlData: Data?
    public let url: String?
    public let linkTitle: String?
    public let linkDescription: String?
    public let imageData: Data?
    public let thumbnailData: Data?
    public let colorHex: String?
    public let sourceBundleID: String?
    public let sourceName: String?
    public let fingerprint: Data
    public let capturedAt: Date
    public let lastUsedAt: Date
    public let pinboardID: String?
    public let pinboardPosition: Double?
    public let ocrStatus: String?
    public let ocrText: String?
    public let ocrBlocks: Data?
    public let deletedAt: Date?
    public let createdAt: Date
    public let updatedAt: Date
    public let fileCount: Int
    public let firstFileName: String?

    public init(row: Row) throws {
        id = row["id"]
        kind = ClipboardKind(rawValue: row["kind"]) ?? .text
        title = row["title"]
        plainText = row["plain_text"]
        rtfData = row["rtf_data"]
        htmlData = row["html_data"]
        url = row["url"]
        linkTitle = row["link_title"]
        linkDescription = row["link_description"]
        imageData = row["image_data"]
        thumbnailData = row["thumbnail_data"]
        colorHex = row["color_hex"]
        sourceBundleID = row["source_bundle_id"]
        sourceName = row["source_name"]
        fingerprint = row["fingerprint"] ?? Data()
        capturedAt = Date(timeIntervalSince1970: row["captured_at"])
        lastUsedAt = Date(timeIntervalSince1970: row["last_used_at"])
        pinboardID = row["pinboard_id"]
        pinboardPosition = row["pinboard_position"]
        ocrStatus = row["ocr_status"]
        ocrText = row["ocr_text"]
        ocrBlocks = row["ocr_blocks"]
        deletedAt = (row["deleted_at"] as Double?).map(Date.init(timeIntervalSince1970:))
        createdAt = Date(timeIntervalSince1970: row["created_at"])
        updatedAt = Date(timeIntervalSince1970: row["updated_at"])
        fileCount = row["file_count"] ?? 0
        firstFileName = row["first_file_name"]
    }

    public var displayTitle: String {
        if let title = title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            return title
        }

        switch kind {
        case .text:
            return firstLine(of: plainText) ?? "文本"
        case .link:
            if let linkTitle, !linkTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return linkTitle
            }
            if let url, let host = URL(string: url)?.host {
                return host
            }
            return url ?? "链接"
        case .image:
            return "图片"
        case .file:
            if let firstFileName, !firstFileName.isEmpty {
                return firstFileName
            }
            return fileCount == 1 ? "文件" : "\(fileCount) 个文件"
        case .color:
            return colorHex ?? "颜色"
        }
    }

    public var previewText: String {
        switch kind {
        case .text:
            return plainText ?? ""
        case .link:
            return url ?? ""
        case .image:
            return "图片"
        case .file:
            if let firstFileName, !firstFileName.isEmpty {
                return firstFileName
            }
            return fileCount == 1 ? "1 个文件" : "\(fileCount) 个文件"
        case .color:
            return colorHex ?? ""
        }
    }

    public var sourceDisplayName: String {
        if let sourceName = sourceName?.trimmingCharacters(in: .whitespacesAndNewlines), !sourceName.isEmpty {
            return sourceName
        }
        return "未知应用"
    }

    public var accessibilityDescription: String {
        "\(kind.displayName)，\(displayTitle)，来自 \(sourceDisplayName)"
    }

    private func firstLine(of text: String?) -> String? {
        guard let text else { return nil }
        let line = text
            .split(whereSeparator: \.isNewline)
            .first
            .map(String.init)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (line?.isEmpty == false) ? line : nil
    }
}

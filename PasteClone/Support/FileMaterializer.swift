import Foundation
import PasteCloneCore

enum FileMaterializerError: LocalizedError {
    case noAttachments
    case missingFileData(String)

    var errorDescription: String? {
        switch self {
        case .noAttachments:
            "文件条目没有可粘贴的文件。"
        case .missingFileData(let name):
            "文件 \(name) 的内容不可用。"
        }
    }
}

enum FileMaterializer {
    static func materialize(itemID: String, attachments: [FileAttachment]) throws -> [URL] {
        guard !attachments.isEmpty else {
            throw FileMaterializerError.noAttachments
        }

        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
            .appendingPathComponent("PasteClone/Exports", isDirectory: true)
            .appendingPathComponent(itemID, isDirectory: true)

        try FileManager.default.createDirectory(
            at: base,
            withIntermediateDirectories: true
        )

        var urls: [URL] = []
        for (index, attachment) in attachments.enumerated() {
            guard let data = attachment.data else {
                throw FileMaterializerError.missingFileData(attachment.filename)
            }

            let filename = sanitize(attachment.filename, fallback: "file-\(index + 1)")
            let url = base.appendingPathComponent(filename, isDirectory: false)
            try data.write(to: url, options: [.atomic])
            urls.append(url)
        }
        return urls
    }

    private static func sanitize(_ filename: String, fallback: String) -> String {
        let basename = URL(fileURLWithPath: filename).lastPathComponent
        let cleaned = basename
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? fallback : cleaned
    }
}

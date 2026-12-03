import Foundation
import GRDB

public struct FileDraft: Sendable, Equatable {
    public let filename: String
    public let uti: String?
    public let byteSize: Int
    public let data: Data?
    public let bookmark: Data?

    public init(
        filename: String,
        uti: String?,
        byteSize: Int,
        data: Data?,
        bookmark: Data?
    ) {
        self.filename = filename
        self.uti = uti
        self.byteSize = byteSize
        self.data = data
        self.bookmark = bookmark
    }
}

public struct FileAttachment: Identifiable, Sendable, Equatable, FetchableRecord {
    public let id: String
    public let itemID: String
    public let filename: String
    public let uti: String?
    public let byteSize: Int
    public let data: Data?
    public let bookmark: Data?

    public init(row: Row) throws {
        id = row["id"]
        itemID = row["item_id"]
        filename = row["filename"]
        uti = row["uti"]
        byteSize = row["byte_size"]
        data = row["data"]
        bookmark = row["bookmark"]
    }
}

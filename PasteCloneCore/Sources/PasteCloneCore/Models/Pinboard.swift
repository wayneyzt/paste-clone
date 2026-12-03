import Foundation
import GRDB

public struct Pinboard: Identifiable, Sendable, Equatable, FetchableRecord, TableRecord {
    public static let databaseTableName = "pinboards"

    public let id: String
    public let name: String
    public let colorHex: String
    public let sortOrder: Double
    public let createdAt: Date
    public let updatedAt: Date

    public init(row: Row) throws {
        id = row["id"]
        name = row["name"]
        colorHex = row["color_hex"]
        sortOrder = row["sort_order"]
        createdAt = Date(timeIntervalSince1970: row["created_at"])
        updatedAt = Date(timeIntervalSince1970: row["updated_at"])
    }
}

import Foundation
import GRDB

public enum HistoryStoreError: LocalizedError {
    case invalidDatabasePath
    case missingItem(String)
    case unsupportedEdit(ClipboardKind)
    case emptyContent
    case emptyPinboardName
    case missingPinboard(String)

    public var errorDescription: String? {
        switch self {
        case .invalidDatabasePath:
            "无法创建剪贴板数据库目录。"
        case .missingItem(let id):
            "找不到条目：\(id)"
        case .unsupportedEdit(let kind):
            "当前类型（\(kind.displayName)）不支持文本编辑。"
        case .emptyContent:
            "内容不能为空。"
        case .emptyPinboardName:
            "Pinboard 名称不能为空。"
        case .missingPinboard(let id):
            "找不到 Pinboard：\(id)"
        }
    }
}

public actor HistoryStore {
    private let dbPool: DatabasePool

    public init(path: String) throws {
        guard !path.isEmpty else { throw HistoryStoreError.invalidDatabasePath }

        var configuration = Configuration()
        configuration.busyMode = .timeout(5)
        configuration.prepareDatabase { db in
            try db.execute(sql: "PRAGMA foreign_keys = ON")
        }

        dbPool = try DatabasePool(path: path, configuration: configuration)

        try dbPool.writeWithoutTransaction { db in
            try db.execute(sql: "PRAGMA journal_mode = WAL")
            try db.execute(sql: "PRAGMA auto_vacuum = INCREMENTAL")
        }

        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1_initial") { db in
            try db.create(table: "pinboards") { table in
                table.column("id", .text).primaryKey()
                table.column("name", .text).notNull()
                table.column("color_hex", .text).notNull()
                table.column("sort_order", .double).notNull()
                table.column("created_at", .double).notNull()
                table.column("updated_at", .double).notNull()
            }

            try db.create(table: "items") { table in
                table.column("id", .text).primaryKey()
                table.column("kind", .text).notNull()
                table.column("title", .text)
                table.column("plain_text", .text)
                table.column("rtf_data", .blob)
                table.column("html_data", .blob)
                table.column("url", .text)
                table.column("link_title", .text)
                table.column("link_description", .text)
                table.column("link_thumbnail", .blob)
                table.column("link_status", .text)
                table.column("image_data", .blob)
                table.column("thumbnail_data", .blob)
                table.column("color_hex", .text)
                table.column("source_bundle_id", .text)
                table.column("source_name", .text)
                table.column("fingerprint", .blob).notNull()
                table.column("captured_at", .double).notNull()
                table.column("last_used_at", .double).notNull()
                table.column("pinboard_id", .text)
                    .references("pinboards", onDelete: .setNull)
                table.column("pinboard_position", .double)
                table.column("ocr_status", .text)
                table.column("ocr_text", .text)
                table.column("ocr_blocks", .blob)
                table.column("deleted_at", .double)
                table.column("created_at", .double).notNull()
                table.column("updated_at", .double).notNull()
            }

            try db.create(table: "item_files") { table in
                table.column("id", .text).primaryKey()
                table.column("item_id", .text).notNull()
                    .references("items", onDelete: .cascade)
                table.column("position", .integer).notNull()
                table.column("filename", .text).notNull()
                table.column("uti", .text)
                table.column("byte_size", .integer).notNull()
                table.column("data", .blob)
                table.column("bookmark", .blob)
                table.column("fingerprint", .blob)
            }

            try db.create(table: "settings") { table in
                table.column("key", .text).primaryKey()
                table.column("value", .blob).notNull()
                table.column("updated_at", .double).notNull()
            }

            try db.create(index: "idx_items_last_used",
                          on: "items",
                          columns: ["last_used_at"])
            try db.create(index: "idx_items_fingerprint",
                          on: "items",
                          columns: ["fingerprint"])
            try db.create(index: "idx_items_pinboard",
                          on: "items",
                          columns: ["pinboard_id", "pinboard_position"])
            try db.create(index: "idx_item_files_item",
                          on: "item_files",
                          columns: ["item_id", "position"])
            try db.create(index: "idx_pinboards_sort",
                          on: "pinboards",
                          columns: ["sort_order"])
        }

        migrator.registerMigration("v2_search") { db in
            try db.execute(sql: """
                CREATE VIRTUAL TABLE search_fts USING fts5(
                    item_id UNINDEXED,
                    title,
                    body,
                    ocr,
                    files,
                    tokenize = 'unicode61 remove_diacritics 2'
                )
                """)

            let itemIDs = try String.fetchAll(
                db,
                sql: "SELECT id FROM items WHERE deleted_at IS NULL"
            )
            for itemID in itemIDs {
                try Self.reindexSearchRow(db, itemID: itemID)
            }
        }

        try migrator.migrate(dbPool)
    }

    public func insert(_ draft: ClipboardCaptureDraft) throws -> ClipboardItem {
        let fingerprint = ClipboardFingerprint.make(for: draft)
        let now = Date()
        let nowTimestamp = now.timeIntervalSince1970

        return try dbPool.write { db in
            if let existing = try ClipboardItem.fetchOne(
                db,
                sql: """
                    SELECT items.*,
                           (SELECT COUNT(*) FROM item_files WHERE item_id = items.id) AS file_count,
                           (SELECT filename FROM item_files WHERE item_id = items.id ORDER BY position ASC LIMIT 1) AS first_file_name
                    FROM items
                    WHERE fingerprint = ? AND deleted_at IS NULL
                    ORDER BY last_used_at DESC
                    LIMIT 1
                    """,
                arguments: [fingerprint]
            ) {
                try db.execute(
                    sql: """
                        UPDATE items
                        SET captured_at = ?, last_used_at = ?, source_bundle_id = ?,
                            source_name = ?, updated_at = ?
                        WHERE id = ?
                        """,
                    arguments: [
                        draft.capturedAt.timeIntervalSince1970,
                        nowTimestamp,
                        draft.sourceBundleID,
                        draft.sourceName,
                        nowTimestamp,
                        existing.id
                    ]
                )
                try Self.reindexSearchRow(db, itemID: existing.id)
                return try Self.fetchItem(db, id: existing.id)
            }

            let itemID = UUID().uuidString
            try db.execute(
                sql: """
                    INSERT INTO items (
                        id, kind, title, plain_text, rtf_data, html_data, url,
                        link_title, link_description, link_thumbnail, link_status,
                        image_data, thumbnail_data, color_hex,
                        source_bundle_id, source_name, fingerprint,
                        captured_at, last_used_at, pinboard_id, pinboard_position,
                        ocr_status, ocr_text, ocr_blocks, deleted_at,
                        created_at, updated_at
                    ) VALUES (
                        ?, ?, NULL, ?, ?, ?, ?,
                        NULL, NULL, NULL, NULL,
                        ?, ?, ?,
                        ?, ?, ?,
                        ?, ?, NULL, NULL,
                        ?, NULL, NULL, NULL,
                        ?, ?
                    )
                    """,
                arguments: [
                    itemID,
                    draft.kind.rawValue,
                    draft.plainText,
                    draft.rtfData,
                    draft.htmlData,
                    draft.url,
                    draft.imageData,
                    draft.thumbnailData,
                    draft.colorHex,
                    draft.sourceBundleID,
                    draft.sourceName,
                    fingerprint,
                    draft.capturedAt.timeIntervalSince1970,
                    nowTimestamp,
                    draft.kind == .image ? "pending" : "skipped",
                    nowTimestamp,
                    nowTimestamp
                ]
            )

            for (index, file) in draft.files.enumerated() {
                try db.execute(
                    sql: """
                        INSERT INTO item_files (
                            id, item_id, position, filename, uti, byte_size, data, bookmark, fingerprint
                        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                    arguments: [
                        UUID().uuidString,
                        itemID,
                        index,
                        file.filename,
                        file.uti,
                        file.byteSize,
                        file.data,
                        file.bookmark,
                        nil
                    ]
                )
            }

            try Self.reindexSearchRow(db, itemID: itemID)
            return try Self.fetchItem(db, id: itemID)
        }
    }

    public func recentItems(limit: Int = 200) throws -> [ClipboardItem] {
        let safeLimit = max(1, min(limit, 1000))
        return try dbPool.read { db in
            try ClipboardItem.fetchAll(
                db,
                sql: """
                    SELECT items.*,
                           (SELECT COUNT(*) FROM item_files WHERE item_id = items.id) AS file_count,
                           (SELECT filename FROM item_files WHERE item_id = items.id ORDER BY position ASC LIMIT 1) AS first_file_name
                    FROM items
                    WHERE deleted_at IS NULL
                    ORDER BY last_used_at DESC
                    LIMIT ?
                    """,
                arguments: [safeLimit]
            )
        }
    }

    public func pendingOCRItems(limit: Int = 20) throws -> [ClipboardItem] {
        let safeLimit = max(1, min(limit, 100))
        return try dbPool.read { db in
            try ClipboardItem.fetchAll(
                db,
                sql: """
                    SELECT items.*,
                           (SELECT COUNT(*) FROM item_files WHERE item_id = items.id) AS file_count,
                           (SELECT filename FROM item_files WHERE item_id = items.id ORDER BY position ASC LIMIT 1) AS first_file_name
                    FROM items
                    WHERE kind = 'image'
                      AND ocr_status = 'pending'
                      AND deleted_at IS NULL
                    ORDER BY last_used_at DESC
                    LIMIT ?
                    """,
                arguments: [safeLimit]
            )
        }
    }

    public func fileAttachments(for itemID: String) throws -> [FileAttachment] {
        try dbPool.read { db in
            try FileAttachment.fetchAll(
                db,
                sql: """
                    SELECT * FROM item_files
                    WHERE item_id = ?
                    ORDER BY position ASC
                    """,
                arguments: [itemID]
            )
        }
    }

    public func search(_ query: SearchQuery) throws -> [ClipboardItem] {
        let expression = SearchTokenizer.queryExpression(for: query.text)
        if query.hasText && expression == nil {
            return []
        }
        guard expression != nil || query.hasFilters else {
            return try recentItems(limit: query.limit)
        }

        let safeLimit = max(1, min(query.limit, 1000))
        var clauses = ["items.deleted_at IS NULL"]
        var arguments: [DatabaseValueConvertible?] = []

        if let expression {
            clauses.append("search_fts MATCH ?")
            arguments.append(expression)
        }

        let sortedKinds = query.kinds.map(\.rawValue).sorted()
        if !sortedKinds.isEmpty {
            let placeholders = Array(repeating: "?", count: sortedKinds.count).joined(separator: ", ")
            clauses.append("items.kind IN (\(placeholders))")
            arguments.append(contentsOf: sortedKinds)
        }

        let sortedApps = query.sourceBundleIDs.sorted()
        if !sortedApps.isEmpty {
            let placeholders = Array(repeating: "?", count: sortedApps.count).joined(separator: ", ")
            clauses.append("items.source_bundle_id IN (\(placeholders))")
            arguments.append(contentsOf: sortedApps)
        }

        if !query.pinboardIDs.isEmpty {
            let sortedBoards = query.pinboardIDs.sorted()
            let placeholders = Array(repeating: "?", count: sortedBoards.count).joined(separator: ", ")
            clauses.append("items.pinboard_id IN (\(placeholders))")
            arguments.append(contentsOf: sortedBoards)
        }

        if let startDate = query.startDate {
            clauses.append("items.captured_at >= ?")
            arguments.append(startDate.timeIntervalSince1970)
        }

        if let endDate = query.endDate {
            clauses.append("items.captured_at < ?")
            arguments.append(endDate.timeIntervalSince1970)
        }

        arguments.append(safeLimit)

        let join = expression == nil
            ? ""
            : "JOIN search_fts ON search_fts.item_id = items.id"
        let order = expression == nil
            ? "items.last_used_at DESC"
            : "bm25(search_fts, 5.0, 2.0, 1.0, 3.0), items.last_used_at DESC"

        let sql = """
            SELECT items.*,
                   (SELECT COUNT(*) FROM item_files WHERE item_id = items.id) AS file_count
            FROM items
            \(join)
            WHERE \(clauses.joined(separator: " AND "))
            ORDER BY \(order)
            LIMIT ?
            """

        return try dbPool.read { db in
            try ClipboardItem.fetchAll(db, sql: sql, arguments: StatementArguments(arguments))
        }
    }

    public func sourceApps() throws -> [SourceAppOption] {
        try dbPool.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT source_bundle_id, source_name, COUNT(*) AS item_count
                    FROM items
                    WHERE deleted_at IS NULL
                      AND source_bundle_id IS NOT NULL
                      AND source_name IS NOT NULL
                    GROUP BY source_bundle_id, source_name
                    ORDER BY item_count DESC, source_name ASC
                    """
            )
            return rows.map { row in
                SourceAppOption(
                    bundleID: row["source_bundle_id"],
                    name: row["source_name"],
                    count: row["item_count"]
                )
            }
        }
    }

    public func pinboards() throws -> [Pinboard] {
        try dbPool.read { db in
            try Pinboard.fetchAll(
                db,
                sql: "SELECT * FROM pinboards ORDER BY sort_order ASC"
            )
        }
    }

    public func items(inPinboard pinboardID: String, limit: Int = 200) throws -> [ClipboardItem] {
        let safeLimit = max(1, min(limit, 1000))
        return try dbPool.read { db in
            try ClipboardItem.fetchAll(
                db,
                sql: """
                    SELECT items.*,
                           (SELECT COUNT(*) FROM item_files WHERE item_id = items.id) AS file_count,
                           (SELECT filename FROM item_files WHERE item_id = items.id ORDER BY position ASC LIMIT 1) AS first_file_name
                    FROM items
                    WHERE items.deleted_at IS NULL
                      AND items.pinboard_id = ?
                    ORDER BY items.pinboard_position ASC, items.last_used_at DESC
                    LIMIT ?
                    """,
                arguments: [pinboardID, safeLimit]
            )
        }
    }

    public func createPinboard(name: String, colorHex: String) throws -> Pinboard {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            throw HistoryStoreError.emptyPinboardName
        }

        let now = Date().timeIntervalSince1970
        let id = UUID().uuidString

        return try dbPool.write { db in
            let sortOrder = try Double.fetchOne(
                db,
                sql: "SELECT COALESCE(MAX(sort_order), 0) + 1 FROM pinboards"
            ) ?? 1
            try db.execute(
                sql: """
                    INSERT INTO pinboards (id, name, color_hex, sort_order, created_at, updated_at)
                    VALUES (?, ?, ?, ?, ?, ?)
                    """,
                arguments: [id, trimmedName, colorHex, sortOrder, now, now]
            )
            return try Pinboard.fetchOne(db, key: id) ?? {
                throw HistoryStoreError.missingPinboard(id)
            }()
        }
    }

    public func updatePinboard(_ pinboardID: String, name: String, colorHex: String) throws -> Pinboard {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            throw HistoryStoreError.emptyPinboardName
        }

        return try dbPool.write { db in
            try db.execute(
                sql: """
                    UPDATE pinboards
                    SET name = ?, color_hex = ?, updated_at = ?
                    WHERE id = ?
                    """,
                arguments: [trimmedName, colorHex, Date().timeIntervalSince1970, pinboardID]
            )
            guard let board = try Pinboard.fetchOne(db, key: pinboardID) else {
                throw HistoryStoreError.missingPinboard(pinboardID)
            }
            return board
        }
    }

    @discardableResult
    public func deletePinboard(_ pinboardID: String) throws -> Int {
        try dbPool.write { db in
            try db.execute(
                sql: """
                    UPDATE items
                    SET pinboard_id = NULL, pinboard_position = NULL, updated_at = ?
                    WHERE pinboard_id = ?
                    """,
                arguments: [Date().timeIntervalSince1970, pinboardID]
            )
            try db.execute(
                sql: "DELETE FROM pinboards WHERE id = ?",
                arguments: [pinboardID]
            )
            return db.changesCount
        }
    }

    public func pinItem(_ itemID: String, to pinboardID: String) throws -> ClipboardItem {
        try dbPool.write { db in
            guard try Pinboard.fetchOne(db, key: pinboardID) != nil else {
                throw HistoryStoreError.missingPinboard(pinboardID)
            }

            let position = try Double.fetchOne(
                db,
                sql: """
                    SELECT COALESCE(MAX(pinboard_position), 0) + 1
                    FROM items
                    WHERE pinboard_id = ?
                    """,
                arguments: [pinboardID]
            ) ?? 1

            try db.execute(
                sql: """
                    UPDATE items
                    SET pinboard_id = ?, pinboard_position = ?, updated_at = ?
                    WHERE id = ?
                    """,
                arguments: [
                    pinboardID,
                    position,
                    Date().timeIntervalSince1970,
                    itemID
                ]
            )
            return try Self.fetchItem(db, id: itemID)
        }
    }

    public func unpinItem(_ itemID: String) throws -> ClipboardItem {
        try dbPool.write { db in
            try db.execute(
                sql: """
                    UPDATE items
                    SET pinboard_id = NULL, pinboard_position = NULL, updated_at = ?
                    WHERE id = ?
                    """,
                arguments: [Date().timeIntervalSince1970, itemID]
            )
            return try Self.fetchItem(db, id: itemID)
        }
    }

    public func movePinboard(_ pinboardID: String, before targetID: String) throws {
        guard pinboardID != targetID else { return }
        try dbPool.write { db in
            var boards = try Pinboard.fetchAll(
                db,
                sql: "SELECT * FROM pinboards ORDER BY sort_order ASC"
            )
            guard let moving = boards.first(where: { $0.id == pinboardID }),
                  let target = boards.first(where: { $0.id == targetID }) else {
                throw HistoryStoreError.missingPinboard(pinboardID)
            }
            boards.removeAll { $0.id == pinboardID }
            guard let index = boards.firstIndex(where: { $0.id == target.id }) else {
                return
            }
            boards.insert(moving, at: index)
            let now = Date().timeIntervalSince1970
            for (offset, board) in boards.enumerated() {
                try db.execute(
                    sql: "UPDATE pinboards SET sort_order = ?, updated_at = ? WHERE id = ?",
                    arguments: [Double(offset + 1), now, board.id]
                )
            }
        }
    }

    public func movePinboard(_ pinboardID: String, direction: Int) throws {
        try dbPool.write { db in
            var boards = try Pinboard.fetchAll(
                db,
                sql: "SELECT * FROM pinboards ORDER BY sort_order ASC"
            )
            guard let index = boards.firstIndex(where: { $0.id == pinboardID }) else {
                throw HistoryStoreError.missingPinboard(pinboardID)
            }
            let target = index + (direction < 0 ? -1 : 1)
            guard boards.indices.contains(target) else { return }

            let now = Date().timeIntervalSince1970
            boards.swapAt(index, target)
            for (offset, board) in boards.enumerated() {
                try db.execute(
                    sql: "UPDATE pinboards SET sort_order = ?, updated_at = ? WHERE id = ?",
                    arguments: [Double(offset + 1), now, board.id]
                )
            }
        }
    }

    public func updateTitle(_ itemID: String, title: String?) throws -> ClipboardItem {
        let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedTitle = (trimmed?.isEmpty == false) ? trimmed : nil

        return try dbPool.write { db in
            try db.execute(
                sql: "UPDATE items SET title = ?, updated_at = ? WHERE id = ?",
                arguments: [normalizedTitle, Date().timeIntervalSince1970, itemID]
            )
            try Self.reindexSearchRow(db, itemID: itemID)
            return try Self.fetchItem(db, id: itemID)
        }
    }

    public func updateText(
        _ itemID: String,
        text: String,
        rtfData: Data? = nil,
        htmlData: Data? = nil
    ) throws -> ClipboardItem {
        let item = try dbPool.read { db in
            try Self.fetchItem(db, id: itemID)
        }
        guard item.kind == .text else {
            throw HistoryStoreError.unsupportedEdit(item.kind)
        }

        let normalizedText = text
        guard !normalizedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw HistoryStoreError.emptyContent
        }

        let fingerprint = ClipboardFingerprint.make(
            for: ClipboardCaptureDraft(kind: .text, plainText: normalizedText)
        )
        let now = Date().timeIntervalSince1970

        return try dbPool.write { db in
            try db.execute(
                sql: """
                    UPDATE items
                    SET plain_text = ?, rtf_data = ?, html_data = ?,
                        fingerprint = ?, updated_at = ?
                    WHERE id = ?
                    """,
                arguments: [
                    normalizedText,
                    rtfData,
                    htmlData,
                    fingerprint,
                    now,
                    itemID
                ]
            )
            try Self.reindexSearchRow(db, itemID: itemID)
            return try Self.fetchItem(db, id: itemID)
        }
    }

    public func updateImage(
        _ itemID: String,
        imageData: Data,
        thumbnailData: Data?
    ) throws -> ClipboardItem {
        let fingerprint = ClipboardFingerprint.make(
            for: ClipboardCaptureDraft(kind: .image, imageData: imageData)
        )
        return try dbPool.write { db in
            try db.execute(
                sql: """
                    UPDATE items
                    SET image_data = ?, thumbnail_data = ?, fingerprint = ?, updated_at = ?
                    WHERE id = ? AND kind = 'image'
                    """,
                arguments: [
                    imageData,
                    thumbnailData,
                    fingerprint,
                    Date().timeIntervalSince1970,
                    itemID
                ]
            )
            return try Self.fetchItem(db, id: itemID)
        }
    }

    public func updateColor(_ itemID: String, colorHex: String) throws -> ClipboardItem {
        let fingerprint = ClipboardFingerprint.make(
            for: ClipboardCaptureDraft(
                kind: .color,
                plainText: colorHex,
                colorHex: colorHex
            )
        )
        return try dbPool.write { db in
            try db.execute(
                sql: """
                    UPDATE items
                    SET color_hex = ?, plain_text = ?, fingerprint = ?, updated_at = ?
                    WHERE id = ? AND kind = 'color'
                    """,
                arguments: [
                    colorHex,
                    colorHex,
                    fingerprint,
                    Date().timeIntervalSince1970,
                    itemID
                ]
            )
            return try Self.fetchItem(db, id: itemID)
        }
    }

    public func updateOCR(
        _ itemID: String,
        text: String?,
        blocks: Data?,
        status: String
    ) throws {
        try dbPool.write { db in
            try db.execute(
                sql: """
                    UPDATE items
                    SET ocr_status = ?, ocr_text = ?, ocr_blocks = ?, updated_at = ?
                    WHERE id = ?
                    """,
                arguments: [
                    status,
                    text,
                    blocks,
                    Date().timeIntervalSince1970,
                    itemID
                ]
            )
            try Self.reindexSearchRow(db, itemID: itemID)
        }
    }

    public func moveItem(_ itemID: String, before targetID: String) throws {
        guard itemID != targetID else { return }
        try dbPool.write { db in
            let moving = try Self.fetchItem(db, id: itemID)
            let target = try Self.fetchItem(db, id: targetID)
            guard let boardID = moving.pinboardID,
                  target.pinboardID == boardID else {
                return
            }

            let items = try ClipboardItem.fetchAll(
                db,
                sql: """
                    SELECT items.*,
                           (SELECT COUNT(*) FROM item_files WHERE item_id = items.id) AS file_count,
                           (SELECT filename FROM item_files WHERE item_id = items.id ORDER BY position ASC LIMIT 1) AS first_file_name
                    FROM items
                    WHERE items.pinboard_id = ? AND items.deleted_at IS NULL
                    ORDER BY items.pinboard_position ASC
                    """,
                arguments: [boardID]
            )
            var ordered = items.filter { $0.id != itemID }
            guard let targetIndex = ordered.firstIndex(where: { $0.id == targetID }) else {
                return
            }
            ordered.insert(moving, at: targetIndex)
            for (offset, item) in ordered.enumerated() {
                try db.execute(
                    sql: "UPDATE items SET pinboard_position = ? WHERE id = ?",
                    arguments: [Double(offset + 1), item.id]
                )
            }
        }
    }

    public func softDelete(_ itemID: String) throws -> ClipboardItem {
        try dbPool.write { db in
            try db.execute(
                sql: "UPDATE items SET deleted_at = ?, updated_at = ? WHERE id = ?",
                arguments: [Date().timeIntervalSince1970, Date().timeIntervalSince1970, itemID]
            )
            return try Self.fetchItem(db, id: itemID)
        }
    }

    public func restore(_ itemID: String) throws -> ClipboardItem {
        try dbPool.write { db in
            try db.execute(
                sql: "UPDATE items SET deleted_at = NULL, updated_at = ? WHERE id = ?",
                arguments: [Date().timeIntervalSince1970, itemID]
            )
            return try Self.fetchItem(db, id: itemID)
        }
    }

    public func item(_ itemID: String) throws -> ClipboardItem? {
        try dbPool.read { db in
            try ClipboardItem.fetchOne(
                db,
                sql: """
                    SELECT items.*,
                           (SELECT COUNT(*) FROM item_files WHERE item_id = items.id) AS file_count,
                           (SELECT filename FROM item_files WHERE item_id = items.id ORDER BY position ASC LIMIT 1) AS first_file_name
                    FROM items
                    WHERE items.id = ? AND items.deleted_at IS NULL
                    """,
                arguments: [itemID]
            )
        }
    }

    public func markUsed(_ itemID: String, at date: Date = Date()) throws {
        try dbPool.write { db in
            try db.execute(
                sql: "UPDATE items SET last_used_at = ?, updated_at = ? WHERE id = ?",
                arguments: [date.timeIntervalSince1970, date.timeIntervalSince1970, itemID]
            )
        }
    }

    public func countExpired(
        olderThan interval: TimeInterval,
        now: Date = Date()
    ) throws -> Int {
        let cutoff = now.timeIntervalSince1970 - interval
        return try dbPool.read { db in
            try Int.fetchOne(
                db,
                sql: """
                    SELECT COUNT(*)
                    FROM items
                    WHERE pinboard_id IS NULL
                      AND deleted_at IS NULL
                      AND captured_at < ?
                    """,
                arguments: [cutoff]
            ) ?? 0
        }
    }

    public func itemCount() throws -> Int {
        try dbPool.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM items WHERE deleted_at IS NULL") ?? 0
        }
    }

    @discardableResult
    public func clearHistory() throws -> Int {
        try dbPool.write { db in
            try db.execute(
                sql: """
                    DELETE FROM items
                    WHERE pinboard_id IS NULL AND deleted_at IS NULL
                    """
            )
            let count = db.changesCount
            try Self.purgeOrphanSearchRows(db)
            return count
        }
    }

    @discardableResult
    public func cleanup(olderThan interval: TimeInterval, now: Date = Date()) throws -> Int {
        let cutoff = now.timeIntervalSince1970 - interval
        return try dbPool.write { db in
            try db.execute(
                sql: """
                    DELETE FROM items
                    WHERE pinboard_id IS NULL
                      AND deleted_at IS NULL
                      AND captured_at < ?
                    """,
                arguments: [cutoff]
            )
            let count = db.changesCount
            try db.execute(
                sql: """
                    DELETE FROM items
                    WHERE deleted_at IS NOT NULL AND deleted_at < ?
                    """,
                arguments: [now.timeIntervalSince1970 - 24 * 60 * 60]
            )
            try Self.purgeOrphanSearchRows(db)
            return count
        }
    }

    public func vacuum() throws {
        try dbPool.writeWithoutTransaction { db in
            try db.execute(sql: "VACUUM")
        }
    }

    public func databasePath() throws -> String {
        try dbPool.read { db in
            try String.fetchOne(
                db,
                sql: "SELECT file FROM pragma_database_list WHERE name = 'main'"
            ) ?? ""
        }
    }

    private static func fetchItem(_ db: Database, id: String) throws -> ClipboardItem {
        guard let item = try ClipboardItem.fetchOne(
            db,
            sql: """
                SELECT items.*,
                       (SELECT COUNT(*) FROM item_files WHERE item_id = items.id) AS file_count
                FROM items
                WHERE items.id = ?
                """,
            arguments: [id]
        ) else {
            throw HistoryStoreError.missingItem(id)
        }
        return item
    }

    private static func reindexSearchRow(_ db: Database, itemID: String) throws {
        guard let row = try Row.fetchOne(
            db,
            sql: """
                SELECT title, link_title, plain_text, url, ocr_text
                FROM items
                WHERE id = ?
                """,
            arguments: [itemID]
        ) else {
            try db.execute(
                sql: "DELETE FROM search_fts WHERE item_id = ?",
                arguments: [itemID]
            )
            return
        }

        let fileNames = try String.fetchAll(
            db,
            sql: "SELECT filename FROM item_files WHERE item_id = ? ORDER BY position",
            arguments: [itemID]
        ).joined(separator: " ")

        let title = nonEmpty(row["title"] as String?)
            ?? nonEmpty(row["link_title"] as String?)
            ?? ""
        let body = [
            nonEmpty(row["plain_text"] as String?),
            nonEmpty(row["url"] as String?)
        ]
        .compactMap { $0 }
        .joined(separator: " ")
        let ocr = nonEmpty(row["ocr_text"] as String?) ?? ""

        try db.execute(
            sql: "DELETE FROM search_fts WHERE item_id = ?",
            arguments: [itemID]
        )
        try db.execute(
            sql: """
                INSERT INTO search_fts (item_id, title, body, ocr, files)
                VALUES (?, ?, ?, ?, ?)
                """,
            arguments: [
                itemID,
                SearchTokenizer.indexTokens(for: title),
                SearchTokenizer.indexTokens(for: body),
                SearchTokenizer.indexTokens(for: ocr),
                SearchTokenizer.indexTokens(for: fileNames)
            ]
        )
    }

    private static func purgeOrphanSearchRows(_ db: Database) throws {
        try db.execute(
            sql: "DELETE FROM search_fts WHERE item_id NOT IN (SELECT id FROM items)"
        )
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else {
            return nil
        }
        return value
    }
}

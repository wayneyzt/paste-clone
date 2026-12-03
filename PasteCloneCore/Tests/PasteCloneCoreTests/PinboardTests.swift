import Foundation
import XCTest
@testable import PasteCloneCore

final class PinboardTests: XCTestCase {
    private var directory: URL!
    private var store: HistoryStore!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PasteClonePinboardTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        store = try HistoryStore(path: directory.appendingPathComponent("test.sqlite").path)
    }

    override func tearDownWithError() throws {
        store = nil
        try? FileManager.default.removeItem(at: directory)
    }

    func testCreatePinAndUnpin() async throws {
        let board = try await store.createPinboard(name: "项目", colorHex: "#4F8EF7")
        let item = try await store.insert(
            ClipboardCaptureDraft(kind: .text, plainText: "pinned note")
        )

        let pinned = try await store.pinItem(item.id, to: board.id)
        XCTAssertEqual(pinned.pinboardID, board.id)

        let boardItems = try await store.items(inPinboard: board.id)
        XCTAssertEqual(boardItems.first?.id, item.id)

        let unpinned = try await store.unpinItem(item.id)
        XCTAssertNil(unpinned.pinboardID)
        let remaining = try await store.items(inPinboard: board.id)
        XCTAssertTrue(remaining.isEmpty)
    }

    func testPinboardRetentionAndClearHistoryProtection() async throws {
        let board = try await store.createPinboard(name: "长期", colorHex: "#F59E0B")
        let oldPinned = try await store.insert(
            ClipboardCaptureDraft(
                kind: .text,
                plainText: "old pinned",
                capturedAt: Date(timeIntervalSinceNow: -60 * 24 * 60 * 60)
            )
        )
        _ = try await store.pinItem(oldPinned.id, to: board.id)

        _ = try await store.insert(
            ClipboardCaptureDraft(
                kind: .text,
                plainText: "old unpinned",
                capturedAt: Date(timeIntervalSinceNow: -60 * 24 * 60 * 60)
            )
        )

        _ = try await store.cleanup(olderThan: 30 * 24 * 60 * 60)
        let itemsAfterCleanup = try await store.recentItems()
        XCTAssertEqual(itemsAfterCleanup.count, 1)
        XCTAssertEqual(itemsAfterCleanup.first?.id, oldPinned.id)

        _ = try await store.clearHistory()
        let itemsAfterClear = try await store.recentItems()
        XCTAssertEqual(itemsAfterClear.count, 1)
        XCTAssertEqual(itemsAfterClear.first?.id, oldPinned.id)
    }

    func testDeletePinboardKeepsHistoryItem() async throws {
        let board = try await store.createPinboard(name: "临时", colorHex: "#10B981")
        let item = try await store.insert(
            ClipboardCaptureDraft(kind: .text, plainText: "keep me")
        )
        _ = try await store.pinItem(item.id, to: board.id)

        _ = try await store.deletePinboard(board.id)

        let boards = try await store.pinboards()
        XCTAssertTrue(boards.isEmpty)
        let items = try await store.recentItems()
        XCTAssertEqual(items.first?.id, item.id)
        XCTAssertNil(items.first?.pinboardID)
    }

    func testSearchByPinboard() async throws {
        let board = try await store.createPinboard(name: "设计", colorHex: "#EC4899")
        let pinned = try await store.insert(
            ClipboardCaptureDraft(kind: .text, plainText: "design token")
        )
        _ = try await store.pinItem(pinned.id, to: board.id)
        _ = try await store.insert(
            ClipboardCaptureDraft(kind: .text, plainText: "design other")
        )

        let allDesign = try await store.search(SearchQuery(text: "design"))
        XCTAssertEqual(allDesign.count, 2)

        let boardOnly = try await store.search(
            SearchQuery(text: "design", pinboardID: board.id)
        )
        XCTAssertEqual(boardOnly.count, 1)
        XCTAssertEqual(boardOnly.first?.id, pinned.id)
    }

    func testDedupePreservesPinboard() async throws {
        let board = try await store.createPinboard(name: "保留", colorHex: "#8B5CF6")
        let first = try await store.insert(
            ClipboardCaptureDraft(kind: .text, plainText: "same content")
        )
        _ = try await store.pinItem(first.id, to: board.id)

        let second = try await store.insert(
            ClipboardCaptureDraft(kind: .text, plainText: "same content")
        )
        XCTAssertEqual(first.id, second.id)
        XCTAssertEqual(second.pinboardID, board.id)
    }

    func testMultiPinboardFilterAndDateRange() async throws {
        let a = try await store.createPinboard(name: "A", colorHex: "#111111")
        let b = try await store.createPinboard(name: "B", colorHex: "#222222")

        let old = try await store.insert(
            ClipboardCaptureDraft(
                kind: .text,
                plainText: "range old",
                capturedAt: Date(timeIntervalSinceNow: -3 * 24 * 60 * 60)
            )
        )
        _ = try await store.pinItem(old.id, to: a.id)

        let recent = try await store.insert(
            ClipboardCaptureDraft(kind: .text, plainText: "range recent")
        )
        _ = try await store.pinItem(recent.id, to: b.id)

        let both = try await store.search(
            SearchQuery(pinboardIDs: [a.id, b.id])
        )
        XCTAssertEqual(both.count, 2)

        let recentOnly = try await store.search(
            SearchQuery(
                startDate: Date(timeIntervalSinceNow: -24 * 60 * 60),
                endDate: Date(timeIntervalSinceNow: 60)
            )
        )
        XCTAssertEqual(recentOnly.map(\.id), [recent.id])
    }

    func testMovePinboardBeforeTargetAndMoveItemWithinBoard() async throws {
        let a = try await store.createPinboard(name: "A", colorHex: "#111111")
        let b = try await store.createPinboard(name: "B", colorHex: "#222222")

        try await store.movePinboard(b.id, before: a.id)
        let reordered = try await store.pinboards()
        XCTAssertEqual(reordered.map(\.id), [b.id, a.id])

        let first = try await store.insert(
            ClipboardCaptureDraft(kind: .text, plainText: "first")
        )
        let second = try await store.insert(
            ClipboardCaptureDraft(kind: .text, plainText: "second")
        )
        _ = try await store.pinItem(first.id, to: a.id)
        _ = try await store.pinItem(second.id, to: a.id)

        try await store.moveItem(second.id, before: first.id)
        let ordered = try await store.items(inPinboard: a.id)
        XCTAssertEqual(ordered.map(\.id), [second.id, first.id])
    }

    func testMovePinboard() async throws {
        let a = try await store.createPinboard(name: "A", colorHex: "#111111")
        let b = try await store.createPinboard(name: "B", colorHex: "#222222")

        try await store.movePinboard(b.id, direction: -1)
        let boards = try await store.pinboards()
        XCTAssertEqual(boards.map(\.id), [b.id, a.id])
    }
}

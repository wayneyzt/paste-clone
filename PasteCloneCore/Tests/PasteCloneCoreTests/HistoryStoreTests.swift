import Foundation
import XCTest
@testable import PasteCloneCore

final class HistoryStoreTests: XCTestCase {
    private var directory: URL!
    private var store: HistoryStore!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PasteCloneTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        store = try HistoryStore(path: directory.appendingPathComponent("test.sqlite").path)
    }

    override func tearDownWithError() throws {
        store = nil
        try? FileManager.default.removeItem(at: directory)
    }

    func testInsertTextAndReadTimeline() async throws {
        let item = try await store.insert(
            ClipboardCaptureDraft(
                kind: .text,
                plainText: "hello",
                sourceBundleID: "com.apple.Safari",
                sourceName: "Safari"
            )
        )

        XCTAssertEqual(item.kind, .text)
        XCTAssertEqual(item.plainText, "hello")
        XCTAssertEqual(item.sourceName, "Safari")

        let items = try await store.recentItems()
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.id, item.id)
    }

    func testDedupeUpdatesExistingItem() async throws {
        let first = try await store.insert(
            ClipboardCaptureDraft(kind: .text, plainText: "same")
        )
        let second = try await store.insert(
            ClipboardCaptureDraft(kind: .text, plainText: "same")
        )

        XCTAssertEqual(first.id, second.id)
        let items = try await store.recentItems()
        XCTAssertEqual(items.count, 1)
    }

    func testFilesAreStoredAsOneItem() async throws {
        let item = try await store.insert(
            ClipboardCaptureDraft(
                kind: .file,
                files: [
                    FileDraft(filename: "a.txt", uti: "public.text", byteSize: 3, data: Data("abc".utf8), bookmark: nil),
                    FileDraft(filename: "b.txt", uti: "public.text", byteSize: 3, data: Data("def".utf8), bookmark: nil)
                ]
            )
        )

        XCTAssertEqual(item.kind, .file)
        XCTAssertEqual(item.fileCount, 2)

        let attachments = try await store.fileAttachments(for: item.id)
        XCTAssertEqual(attachments.map(\.filename), ["a.txt", "b.txt"])
        XCTAssertEqual(attachments.first?.data, Data("abc".utf8))
    }

    func testUpdateImageAndColor() async throws {
        let image = try await store.insert(
            ClipboardCaptureDraft(kind: .image, imageData: Data([1, 2, 3]))
        )
        let updatedImage = try await store.updateImage(
            image.id,
            imageData: Data([4, 5, 6]),
            thumbnailData: Data([7])
        )
        XCTAssertEqual(updatedImage.imageData, Data([4, 5, 6]))

        let color = try await store.insert(
            ClipboardCaptureDraft(
                kind: .color,
                plainText: "#1a2b3c",
                colorHex: "#1a2b3c"
            )
        )
        let updatedColor = try await store.updateColor(color.id, colorHex: "#ffffff")
        XCTAssertEqual(updatedColor.colorHex, "#ffffff")
        XCTAssertEqual(updatedColor.plainText, "#ffffff")
    }

    func testSoftDeleteAndRestore() async throws {
        let item = try await store.insert(
            ClipboardCaptureDraft(kind: .text, plainText: "delete me")
        )
        _ = try await store.softDelete(item.id)
        let afterDelete = try await store.recentItems()
        XCTAssertTrue(afterDelete.isEmpty)

        _ = try await store.restore(item.id)
        let afterRestore = try await store.recentItems()
        XCTAssertEqual(afterRestore.first?.id, item.id)
    }

    func testCleanupRemovesOnlyExpiredUnpinnedItems() async throws {
        let expired = try await store.insert(
            ClipboardCaptureDraft(
                kind: .text,
                plainText: "old",
                capturedAt: Date(timeIntervalSinceNow: -40 * 24 * 60 * 60)
            )
        )
        _ = try await store.insert(
            ClipboardCaptureDraft(kind: .text, plainText: "new")
        )

        let removed = try await store.cleanup(olderThan: 30 * 24 * 60 * 60)
        XCTAssertEqual(removed, 1)

        let items = try await store.recentItems()
        XCTAssertEqual(items.count, 1)
        XCTAssertNotEqual(items.first?.id, expired.id)
    }

    func testClearHistoryRemovesAllItems() async throws {
        _ = try await store.insert(ClipboardCaptureDraft(kind: .text, plainText: "one"))
        _ = try await store.insert(ClipboardCaptureDraft(kind: .color, plainText: "#1a2b3c", colorHex: "#1a2b3c"))

        let removed = try await store.clearHistory()
        XCTAssertEqual(removed, 2)
        let count = try await store.itemCount()
        XCTAssertEqual(count, 0)
    }

    func testMarkUsedUpdatesTimelineOrder() async throws {
        let older = try await store.insert(ClipboardCaptureDraft(kind: .text, plainText: "first"))
        _ = try await store.insert(ClipboardCaptureDraft(kind: .text, plainText: "second"))

        try await store.markUsed(older.id, at: Date(timeIntervalSinceNow: 5))
        let items = try await store.recentItems()
        XCTAssertEqual(items.first?.id, older.id)
    }
}

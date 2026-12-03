import Foundation
import XCTest
@testable import PasteCloneCore

final class SearchTests: XCTestCase {
    private var directory: URL!
    private var store: HistoryStore!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PasteCloneSearchTests-\(UUID().uuidString)", isDirectory: true)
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

    func testTokenizerChineseAndLatin() {
        let index = SearchTokenizer.indexTokens(for: "季度报告 reporting")
        XCTAssertTrue(index.contains("报告"))
        XCTAssertTrue(index.contains("por"))

        XCTAssertEqual(SearchTokenizer.queryExpression(for: "报告"), "(报告)")
        XCTAssertEqual(SearchTokenizer.queryExpression(for: "report"), "(rep AND epo AND por AND ort)")
        XCTAssertEqual(SearchTokenizer.queryExpression(for: "季"), "(季)")
        XCTAssertEqual(SearchTokenizer.queryExpression(for: "po"), "(po*)")
    }

    func testChineseTextSearch() async throws {
        _ = try await store.insert(
            ClipboardCaptureDraft(kind: .text, plainText: "季度报告 2026")
        )
        _ = try await store.insert(
            ClipboardCaptureDraft(kind: .text, plainText: "会议记录")
        )

        let results = try await store.search(SearchQuery(text: "报告"))
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results.first?.plainText, "季度报告 2026")
    }

    func testLatinInfixSearch() async throws {
        _ = try await store.insert(
            ClipboardCaptureDraft(kind: .text, plainText: "reporting results")
        )

        let results = try await store.search(SearchQuery(text: "port"))
        XCTAssertEqual(results.count, 1)
    }

    func testOCRSearchAfterUpdate() async throws {
        let image = try await store.insert(
            ClipboardCaptureDraft(kind: .image, imageData: Data([0x89, 0x50, 0x4E, 0x47]))
        )

        let before = try await store.search(SearchQuery(text: "invoice"))
        XCTAssertTrue(before.isEmpty)

        try await store.updateOCR(
            image.id,
            text: "Invoice 12345",
            blocks: Data("[]".utf8),
            status: "ready"
        )

        let after = try await store.search(SearchQuery(text: "invoice"))
        XCTAssertEqual(after.count, 1)
        XCTAssertEqual(after.first?.id, image.id)
    }

    func testSearchFilters() async throws {
        _ = try await store.insert(
            ClipboardCaptureDraft(
                kind: .text,
                plainText: "match text",
                sourceBundleID: "com.example.safari",
                sourceName: "Safari",
                capturedAt: Date()
            )
        )
        _ = try await store.insert(
            ClipboardCaptureDraft(
                kind: .link,
                plainText: "https://example.com",
                url: "https://example.com",
                sourceBundleID: "com.example.notes",
                sourceName: "Notes",
                capturedAt: Date(timeIntervalSinceNow: -10 * 24 * 60 * 60)
            )
        )

        let textOnly = try await store.search(
            SearchQuery(text: "match", kinds: [.text])
        )
        XCTAssertEqual(textOnly.count, 1)

        let wrongKind = try await store.search(
            SearchQuery(text: "match", kinds: [.image])
        )
        XCTAssertTrue(wrongKind.isEmpty)

        let appFiltered = try await store.search(
            SearchQuery(sourceBundleIDs: ["com.example.notes"])
        )
        XCTAssertEqual(appFiltered.count, 1)

        let recent = try await store.search(
            SearchQuery(startDate: Date(timeIntervalSinceNow: -7 * 24 * 60 * 60))
        )
        XCTAssertEqual(recent.count, 1)
        XCTAssertEqual(recent.first?.kind, .text)
    }

    func testRenameAndEditRefreshSearchIndex() async throws {
        let item = try await store.insert(
            ClipboardCaptureDraft(kind: .text, plainText: "original content")
        )

        _ = try await store.updateTitle(item.id, title: "项目笔记")
        let byTitle = try await store.search(SearchQuery(text: "项目"))
        XCTAssertEqual(byTitle.first?.id, item.id)

        _ = try await store.updateText(item.id, text: "replacement content")
        let old = try await store.search(SearchQuery(text: "original"))
        let new = try await store.search(SearchQuery(text: "replacement"))
        XCTAssertTrue(old.isEmpty)
        XCTAssertEqual(new.first?.id, item.id)
    }

    func testSourceApps() async throws {
        _ = try await store.insert(
            ClipboardCaptureDraft(
                kind: .text,
                plainText: "one",
                sourceBundleID: "com.example.a",
                sourceName: "App A"
            )
        )
        _ = try await store.insert(
            ClipboardCaptureDraft(
                kind: .text,
                plainText: "two",
                sourceBundleID: "com.example.a",
                sourceName: "App A"
            )
        )
        _ = try await store.insert(
            ClipboardCaptureDraft(
                kind: .text,
                plainText: "three",
                sourceBundleID: "com.example.b",
                sourceName: "App B"
            )
        )

        let apps = try await store.sourceApps()
        XCTAssertEqual(apps.first?.bundleID, "com.example.a")
        XCTAssertEqual(apps.first?.count, 2)
    }

    func testClearHistoryRemovesSearchRows() async throws {
        _ = try await store.insert(
            ClipboardCaptureDraft(kind: .text, plainText: "will be removed")
        )
        _ = try await store.clearHistory()
        let results = try await store.search(SearchQuery(text: "removed"))
        XCTAssertTrue(results.isEmpty)
    }
}

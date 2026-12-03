import Foundation
import XCTest
@testable import PasteCloneCore

final class PerformanceTests: XCTestCase {
    private var directory: URL!
    private var store: HistoryStore!

    override func setUpWithError() throws {
        try super.setUpWithError()
        guard ProcessInfo.processInfo.environment["PASTECLONE_PERF"] == "1" else {
            throw XCTSkip("Set PASTECLONE_PERF=1 to run the 10k acceptance benchmark")
        }
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PasteClonePerf-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        store = try HistoryStore(path: directory.appendingPathComponent("perf.sqlite").path)
    }

    override func tearDownWithError() throws {
        store = nil
        if let directory {
            try? FileManager.default.removeItem(at: directory)
        }
    }

    func testTenThousandItemsOneGigabyte() async throws {
        guard ProcessInfo.processInfo.environment["PASTECLONE_PERF_1GB"] == "1" else {
            throw XCTSkip("Set PASTECLONE_PERF_1GB=1 to run the 1GB acceptance benchmark")
        }
        let start = Date()
        for index in 0..<10_000 {
            var data = Data(repeating: UInt8(index % 251), count: 100_000)
            withUnsafeBytes(of: UInt32(index)) { bytes in
                data.replaceSubrange(0..<4, with: bytes)
            }
            _ = try await store.insert(
                ClipboardCaptureDraft(
                    kind: .image,
                    imageData: data,
                    capturedAt: Date()
                )
            )
        }
        let insertElapsed = Date().timeIntervalSince(start)
        let queryStart = Date()
        _ = try await store.search(SearchQuery(text: "", limit: 200))
        let queryElapsed = Date().timeIntervalSince(queryStart)
        print("PERF-1GB insert=\(insertElapsed)s query=\(queryElapsed)s")
        let count = try await store.itemCount()
        XCTAssertGreaterThan(count, 9_000)
    }

    func testTenThousandSearchP95() async throws {
        let start = Date()
        for index in 0..<10_000 {
            _ = try await store.insert(
                ClipboardCaptureDraft(
                    kind: .text,
                    plainText: "record \(index) report invoice 报告 item \(index % 97)"
                )
            )
        }
        let insertElapsed = Date().timeIntervalSince(start)

        var durations: [Double] = []
        for index in 0..<100 {
            let query = ["报告", "invoice", "record 5000", "item 42"][index % 4]
            let queryStart = Date()
            _ = try await store.search(SearchQuery(text: query, limit: 200))
            durations.append(Date().timeIntervalSince(queryStart))
        }
        durations.sort()
        let p95 = durations[Int(Double(durations.count - 1) * 0.95)]
        print("PERF insert=\(insertElapsed)s searchP95=\(p95)s")
        XCTAssertLessThan(p95, 0.150, "10k search P95 should be under 150ms")
    }
}

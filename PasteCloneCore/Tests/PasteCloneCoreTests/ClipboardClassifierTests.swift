import XCTest
@testable import PasteCloneCore

final class ClipboardClassifierTests: XCTestCase {
    func testColorRecognition() {
        XCTAssertEqual(ClipboardClassifier.colorHex(from: "#1A2B3C"), "#1a2b3c")
        XCTAssertEqual(ClipboardClassifier.colorHex(from: "1a2b3c"), "#1a2b3c")
        XCTAssertNil(ClipboardClassifier.colorHex(from: "235442"))
        XCTAssertNil(ClipboardClassifier.colorHex(from: "#FFF"))
        XCTAssertNil(ClipboardClassifier.colorHex(from: "rgb(1, 2, 3)"))
    }

    func testLinkRecognition() {
        XCTAssertEqual(
            ClipboardClassifier.linkURL(from: "https://example.com/path?q=1"),
            "https://example.com/path?q=1"
        )
        XCTAssertNotNil(ClipboardClassifier.linkURL(from: "http://localhost:8080"))
        XCTAssertNil(ClipboardClassifier.linkURL(from: "example.com"))
        XCTAssertNil(ClipboardClassifier.linkURL(from: "https://example.com extra"))
        XCTAssertNil(ClipboardClassifier.linkURL(from: "file:///tmp/test"))
    }

    func testClassification() {
        XCTAssertEqual(ClipboardClassifier.classify("#1A2B3C"), .color)
        XCTAssertEqual(ClipboardClassifier.classify("https://example.com"), .link)
        XCTAssertEqual(ClipboardClassifier.classify("普通文本"), .text)
        XCTAssertNil(ClipboardClassifier.classify("   "))
        XCTAssertNil(ClipboardClassifier.classify(nil))
    }
}

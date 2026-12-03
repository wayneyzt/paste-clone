import Foundation
import XCTest
@testable import PasteCloneCore

final class ClipboardFingerprintTests: XCTestCase {
    func testTextFingerprintIgnoresFormatting() {
        let base = ClipboardCaptureDraft(kind: .text, plainText: "same text")
        let richDraft = ClipboardCaptureDraft(
            kind: .text,
            plainText: "same text",
            rtfData: Data("rtf".utf8),
            htmlData: Data("<b>same text</b>".utf8)
        )

        XCTAssertEqual(
            ClipboardFingerprint.make(for: base),
            ClipboardFingerprint.make(for: richDraft)
        )
    }

    func testDifferentKindsHaveDifferentFingerprints() {
        let text = ClipboardCaptureDraft(kind: .text, plainText: "hello")
        let link = ClipboardCaptureDraft(kind: .link, url: "hello")
        XCTAssertNotEqual(
            ClipboardFingerprint.make(for: text),
            ClipboardFingerprint.make(for: link)
        )
    }

    func testFileFingerprintIncludesNamesAndData() {
        let first = ClipboardCaptureDraft(
            kind: .file,
            files: [FileDraft(filename: "a.txt", uti: "public.text", byteSize: 3, data: Data("abc".utf8), bookmark: nil)]
        )
        let second = ClipboardCaptureDraft(
            kind: .file,
            files: [FileDraft(filename: "b.txt", uti: "public.text", byteSize: 3, data: Data("abc".utf8), bookmark: nil)]
        )
        XCTAssertNotEqual(
            ClipboardFingerprint.make(for: first),
            ClipboardFingerprint.make(for: second)
        )
    }
}

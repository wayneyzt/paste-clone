import Foundation

public struct ClipboardCaptureDraft: Sendable, Equatable {
    public let kind: ClipboardKind
    public let plainText: String?
    public let rtfData: Data?
    public let htmlData: Data?
    public let url: String?
    public let imageData: Data?
    public let thumbnailData: Data?
    public let colorHex: String?
    public let sourceBundleID: String?
    public let sourceName: String?
    public let capturedAt: Date
    public let files: [FileDraft]

    public init(
        kind: ClipboardKind,
        plainText: String? = nil,
        rtfData: Data? = nil,
        htmlData: Data? = nil,
        url: String? = nil,
        imageData: Data? = nil,
        thumbnailData: Data? = nil,
        colorHex: String? = nil,
        sourceBundleID: String? = nil,
        sourceName: String? = nil,
        capturedAt: Date = Date(),
        files: [FileDraft] = []
    ) {
        self.kind = kind
        self.plainText = plainText
        self.rtfData = rtfData
        self.htmlData = htmlData
        self.url = url
        self.imageData = imageData
        self.thumbnailData = thumbnailData
        self.colorHex = colorHex
        self.sourceBundleID = sourceBundleID
        self.sourceName = sourceName
        self.capturedAt = capturedAt
        self.files = files
    }
}

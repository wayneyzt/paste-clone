import Foundation

public struct SourceAppOption: Identifiable, Sendable, Equatable {
    public let bundleID: String?
    public let name: String
    public let count: Int

    public var id: String {
        bundleID ?? "unknown:\(name)"
    }

    public init(bundleID: String?, name: String, count: Int) {
        self.bundleID = bundleID
        self.name = name
        self.count = count
    }
}

public struct SearchQuery: Sendable, Equatable {
    public var text: String
    public var kinds: Set<ClipboardKind>
    public var sourceBundleIDs: Set<String>
    public var pinboardIDs: Set<String>
    public var startDate: Date?
    public var endDate: Date?
    public var limit: Int

    public var pinboardID: String? {
        pinboardIDs.first
    }

    public init(
        text: String = "",
        kinds: Set<ClipboardKind> = [],
        sourceBundleIDs: Set<String> = [],
        pinboardID: String? = nil,
        pinboardIDs: Set<String> = [],
        startDate: Date? = nil,
        endDate: Date? = nil,
        limit: Int = 200
    ) {
        self.text = text
        self.kinds = kinds
        self.sourceBundleIDs = sourceBundleIDs
        var boards = pinboardIDs
        if let pinboardID {
            boards.insert(pinboardID)
        }
        self.pinboardIDs = boards
        self.startDate = startDate
        self.endDate = endDate
        self.limit = limit
    }

    public var hasText: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var hasFilters: Bool {
        !kinds.isEmpty || !sourceBundleIDs.isEmpty || !pinboardIDs.isEmpty
            || startDate != nil || endDate != nil
    }

    public var isActive: Bool {
        hasText || hasFilters
    }
}

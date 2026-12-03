import AppKit
import Foundation
import UniformTypeIdentifiers

struct PasteboardSnapshot: Sendable, Equatable {
    let changeCount: Int
    let fileURLs: [URL]
    let imageData: Data?
    let string: String?
    let rtfData: Data?
    let htmlData: Data?
}

enum PasteboardContent: Sendable, Equatable {
    case text(String, rtf: Data?, html: Data?)
    case link(String)
    case image(Data)
    case color(String)
    case files([URL])
}

actor PasteboardService {
    private let pasteboard = NSPasteboard.general
    private let internalType = NSPasteboard.PasteboardType("com.pasteclone.internal-write")
    private let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
    private let concealedType = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")

    private var lastSeenChangeCount: Int
    private var suppressedChangeCounts: Set<Int> = []

    init() {
        lastSeenChangeCount = NSPasteboard.general.changeCount
    }

    func readNewSnapshot() -> PasteboardSnapshot? {
        let changeCount = pasteboard.changeCount

        if suppressedChangeCounts.contains(changeCount) {
            suppressedChangeCounts.remove(changeCount)
            suppressedChangeCounts = suppressedChangeCounts.filter { $0 >= changeCount }
            lastSeenChangeCount = changeCount
            return nil
        }

        suppressedChangeCounts = suppressedChangeCounts.filter { $0 >= changeCount }

        guard changeCount != lastSeenChangeCount else { return nil }
        lastSeenChangeCount = changeCount

        let types = Set(pasteboard.types ?? [])
        guard !types.contains(transientType), !types.contains(concealedType) else {
            return nil
        }

        let fileURLs = readFileURLs()
        let imageData = readImageData()
        let string = pasteboard.string(forType: .string)
        let rtfData = pasteboard.data(forType: .rtf)
        let htmlData = pasteboard.data(forType: .html)

        guard !fileURLs.isEmpty
                || imageData != nil
                || string != nil
                || rtfData != nil
                || htmlData != nil else {
            return nil
        }

        return PasteboardSnapshot(
            changeCount: changeCount,
            fileURLs: fileURLs,
            imageData: imageData,
            string: string,
            rtfData: rtfData,
            htmlData: htmlData
        )
    }

    private func readImageData() -> Data? {
        let imageTypes = (pasteboard.types ?? []).filter { type in
            guard let uti = UTType(type.rawValue) else { return false }
            return uti.conforms(to: .image)
        }

        for type in imageTypes {
            if let data = pasteboard.data(forType: type), !data.isEmpty {
                return data
            }
        }

        for type in [NSPasteboard.PasteboardType.png, .tiff] {
            if let data = pasteboard.data(forType: type), !data.isEmpty {
                return data
            }
        }

        // Some apps (notably chat clients) publish image data under a private
        // pasteboard type. Ask AppKit to decode the pasteboard as a fallback.
        if let image = NSImage(pasteboard: pasteboard),
           let tiff = image.tiffRepresentation,
           !tiff.isEmpty {
            return tiff
        }
        return nil
    }

    @discardableResult
    func write(_ content: PasteboardContent) -> Bool {
        pasteboard.clearContents()

        var didWrite = false
        switch content {
        case .text(let string, let rtfData, let htmlData):
            guard !string.isEmpty else { return false }
            didWrite = pasteboard.setString(string, forType: .string)
            if let rtfData {
                _ = pasteboard.setData(rtfData, forType: .rtf)
            }
            if let htmlData {
                _ = pasteboard.setData(htmlData, forType: .html)
            }
        case .link(let url):
            guard !url.isEmpty else { return false }
            _ = pasteboard.setString(url, forType: .string)
            didWrite = pasteboard.setString(url, forType: .URL)
        case .image(let data):
            guard !data.isEmpty else { return false }
            didWrite = pasteboard.setData(data, forType: .png)
            if let image = NSImage(data: data), let tiff = image.tiffRepresentation {
                _ = pasteboard.setData(tiff, forType: .tiff)
            }
        case .color(let hex):
            guard !hex.isEmpty else { return false }
            didWrite = pasteboard.setString(hex, forType: .string)
        case .files(let urls):
            guard !urls.isEmpty else { return false }
            didWrite = pasteboard.writeObjects(urls.map { $0 as NSURL })
            if didWrite {
                _ = pasteboard.setString(urls.map(\.path).joined(separator: "\n"), forType: .string)
            }
        }

        guard didWrite else {
            return false
        }

        _ = pasteboard.setString(UUID().uuidString, forType: internalType)

        let after = pasteboard.changeCount
        suppressedChangeCounts.insert(after)
        return true
    }

    private func readFileURLs() -> [URL] {
        guard let objects = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [NSURL] else {
            return []
        }
        return objects.map { $0 as URL }.filter(\.isFileURL)
    }
}

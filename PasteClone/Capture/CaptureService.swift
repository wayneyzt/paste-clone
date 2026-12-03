import Foundation
import ImageIO
import PasteCloneCore
import UniformTypeIdentifiers

actor CaptureService {
    private let store: HistoryStore
    private let targetTracker: TargetAppTracker
    private let ocrService: OCRService
    private let settings: ShortcutSettings

    init(
        store: HistoryStore,
        targetTracker: TargetAppTracker,
        ocrService: OCRService,
        settings: ShortcutSettings
    ) {
        self.store = store
        self.targetTracker = targetTracker
        self.ocrService = ocrService
        self.settings = settings
    }

    func handle(_ snapshot: PasteboardSnapshot) async {
        let paused = await MainActor.run { PauseController.shared.isPaused }
        guard !paused else { return }

        let source = await targetTracker.source()
            ?? SourceApp(bundleID: nil, name: nil, processIdentifier: nil)

        if let bundleID = source.bundleID,
           await MainActor.run(body: {
               settings.ignoredApps.contains(where: { $0.bundleID == bundleID })
           }) {
            return
        }

        var draft: ClipboardCaptureDraft?
        var isFileCapture = false

        if !snapshot.fileURLs.isEmpty {
            let files = loadFiles(from: snapshot.fileURLs)
            if !files.isEmpty {
                isFileCapture = true
                draft = ClipboardCaptureDraft(
                    kind: .file,
                    sourceBundleID: source.bundleID,
                    sourceName: source.name,
                    capturedAt: Date(),
                    files: files
                )
            }
        }

        if draft == nil, let imageData = snapshot.imageData {
            let normalized = normalizePNG(imageData)
            draft = ClipboardCaptureDraft(
                kind: .image,
                imageData: normalized,
                thumbnailData: makeThumbnail(from: normalized),
                sourceBundleID: source.bundleID,
                sourceName: source.name,
                capturedAt: Date()
            )
        }

        if draft == nil, let string = snapshot.string,
           let kind = ClipboardClassifier.classify(string) {
            let color = ClipboardClassifier.colorHex(from: string)
            let link = ClipboardClassifier.linkURL(from: string)
            draft = ClipboardCaptureDraft(
                kind: kind,
                plainText: kind == .text ? string : string,
                rtfData: kind == .text ? snapshot.rtfData : nil,
                htmlData: kind == .text ? snapshot.htmlData : nil,
                url: link,
                colorHex: color,
                sourceBundleID: source.bundleID,
                sourceName: source.name,
                capturedAt: Date()
            )
        }

        guard let draft else { return }

        do {
            let item = try await store.insert(draft)
            await MainActor.run {
                NotificationCenter.default.post(name: .clipboardHistoryDidChange, object: nil)
            }

            if item.kind == .image,
               item.ocrStatus != "ready",
               let imageData = draft.imageData {
                Task {
                    await self.enrichImage(itemID: item.id, imageData: imageData)
                }
            }
        } catch {
            if isFileCapture {
                NSLog("PasteClone: file capture failed (\(type(of: error)))")
            } else {
                NSLog("PasteClone: capture failed (\(type(of: error)))")
            }
            await MainActor.run {
                NotificationCenter.default.post(
                    name: .clipboardStoreDidFail,
                    object: "无法保存新内容，请检查数据目录和磁盘空间。"
                )
            }
        }
    }

    private func enrichImage(itemID: String, imageData: Data) async {
        let result = await ocrService.recognize(imageData)

        do {
            try await store.updateOCR(
                itemID,
                text: result?.text,
                blocks: result?.blocks,
                status: result == nil ? "failed" : "ready"
            )
            await MainActor.run {
                NotificationCenter.default.post(name: .clipboardHistoryDidChange, object: nil)
            }
        } catch {
            NSLog("PasteClone: OCR index update failed (\(type(of: error)))")
        }
    }

    func resumePendingOCR() async {
        guard let pending = try? await store.pendingOCRItems() else { return }
        for item in pending {
            guard let data = item.imageData else { continue }
            await enrichImage(itemID: item.id, imageData: data)
        }
    }

    private func loadFiles(from urls: [URL]) -> [FileDraft] {
        urls.compactMap { url in
            guard url.isFileURL else { return nil }
            let values = try? url.resourceValues(forKeys: [
                .isRegularFileKey,
                .fileSizeKey,
                .contentTypeKey
            ])
            guard values?.isRegularFile == true else { return nil }

            guard let data = try? Data(contentsOf: url, options: [.mappedIfSafe]) else {
                return nil
            }

            let filename = url.lastPathComponent.isEmpty ? "file" : url.lastPathComponent
            let uti = values?.contentType?.identifier
                ?? UTType(filenameExtension: url.pathExtension)?.identifier
            let bookmark = try? url.bookmarkData(
                options: [.withSecurityScope],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )

            return FileDraft(
                filename: filename,
                uti: uti,
                byteSize: data.count,
                data: data,
                bookmark: bookmark
            )
        }
    }

    private func normalizePNG(_ data: Data) -> Data {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source) else {
            return data
        }
        if type as String == UTType.png.identifier {
            return data
        }
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return data
        }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            return data
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            return data
        }
        return output as Data
    }

    private func makeThumbnail(from data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 512
        ]

        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }

        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }

        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            return nil
        }
        return output as Data
    }
}

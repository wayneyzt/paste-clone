import AppKit
import SwiftUI
import PasteCloneCore

struct ItemPreviewSheet: View {
    let item: ClipboardItem
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            header

            Divider().opacity(0.4)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    content

                    if let ocrText = item.ocrText,
                       !ocrText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Label("图片识别文字", systemImage: "text.viewfinder")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button("复制识别文字") {
                                    Task { await model.copyOCRText(ocrText) }
                                }
                                Button("另存为文本") {
                                    Task { await model.createText(ocrText) }
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 10, weight: .medium))
                            }
                            Text(highlightedOCR(ocrText))
                                .font(.system(size: 12))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .fill(Color.primary.opacity(0.04))
                        )
                    }
                }
                .padding(20)
            }

            Divider().opacity(0.4)

            footer
        }
        .frame(width: 660, height: 540)
        .background(.regularMaterial)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: item.kind.systemImageName)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.displayTitle)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                Text("\(item.sourceDisplayName) · \(RelativeTimeText.string(for: item.capturedAt))")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                model.dismissSheet()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.secondary)
                    .padding(6)
                    .background(Circle().fill(Color.primary.opacity(0.07)))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    @ViewBuilder
    private var content: some View {
        switch item.kind {
        case .text:
            Text(item.plainText ?? "")
                .font(.system(size: 13))
                .lineSpacing(3)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .link:
            VStack(alignment: .leading, spacing: 10) {
                if let title = item.linkTitle, !title.isEmpty {
                    Text(title)
                        .font(.system(size: 16, weight: .semibold))
                }
                Text(item.url ?? item.plainText ?? "")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        case .image:
            VStack(alignment: .leading, spacing: 10) {
                if let data = item.imageData, let image = NSImage(data: data) {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(
                            image.size.width / max(image.size.height, 1),
                            contentMode: .fit
                        )
                        .frame(maxWidth: .infinity)
                        .overlay {
                            GeometryReader { geometry in
                                ZStack(alignment: .topLeading) {
                                    ForEach(matchedOCRBlocks, id: \.text) { block in
                                        Rectangle()
                                            .fill(Color.yellow.opacity(0.35))
                                            .overlay(
                                                Rectangle()
                                                    .strokeBorder(
                                                        Color.orange.opacity(0.85),
                                                        lineWidth: 1.5
                                                    )
                                            )
                                            .frame(
                                                width: block.width * geometry.size.width,
                                                height: block.height * geometry.size.height
                                            )
                                            .position(
                                                x: (block.x + block.width / 2) * geometry.size.width,
                                                y: (1 - block.y - block.height / 2) * geometry.size.height
                                            )
                                    }
                                }
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                } else {
                    Text("图片数据不可用")
                        .foregroundStyle(.secondary)
                }
                Button {
                    Task { await model.rotateImage(item) }
                } label: {
                    Label("顺时针旋转 90°", systemImage: "rotate.right")
                }
                .font(.system(size: 11, weight: .medium))
            }
        case .color:
            VStack(alignment: .leading, spacing: 12) {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(hex: item.colorHex ?? "") ?? .gray)
                    .frame(height: 160)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
                    )
                HStack {
                    Text(item.colorHex ?? "")
                        .font(.system(size: 16, weight: .semibold, design: .monospaced))
                        .textSelection(.enabled)
                    Spacer()
                    ColorPicker(
                        "调整颜色",
                        selection: Binding(
                            get: { Color(hex: item.colorHex ?? "") ?? .black },
                            set: { color in
                                let nsColor = NSColor(color)
                                guard let hex = nsColor.hexString else { return }
                                Task { await model.updateColor(item, hex: hex) }
                            }
                        ),
                        supportsOpacity: false
                    )
                    .font(.system(size: 11))
                }
            }
        case .file:
            VStack(alignment: .leading, spacing: 8) {
                Label(
                    item.fileCount == 1 ? "1 个文件" : "\(item.fileCount) 个文件",
                    systemImage: "doc.fill"
                )
                .font(.system(size: 14, weight: .semibold))
                Text("复制时会从本地历史副本还原文件。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var matchedOCRBlocks: [OCRBlock] {
        let query = model.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty,
              let data = item.ocrBlocks,
              let blocks = try? JSONDecoder().decode([OCRBlock].self, from: data) else {
            return []
        }
        return blocks.filter {
            $0.text.range(of: query, options: [.caseInsensitive]) != nil
        }
    }

    private func highlightedOCR(_ text: String) -> AttributedString {
        let query = model.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return AttributedString(text) }

        let source = text as NSString
        var result = AttributedString()
        var location = 0
        while location < source.length {
            let range = source.range(
                of: query,
                options: [.caseInsensitive],
                range: NSRange(location: location, length: source.length - location)
            )
            if range.location == NSNotFound {
                result += AttributedString(source.substring(from: location))
                break
            }
            if range.location > location {
                result += AttributedString(
                    source.substring(
                        with: NSRange(
                            location: location,
                            length: range.location - location
                        )
                    )
                )
            }
            var match = AttributedString(source.substring(with: range))
            match.backgroundColor = .yellow.opacity(0.55)
            match.foregroundColor = .black
            result += match
            location = range.location + range.length
        }
        return result
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Button {
                Task { await model.copyFromSheet(item) }
            } label: {
                Label("粘贴", systemImage: "arrow.down.doc")
            }
            .keyboardShortcut(.defaultAction)

            if item.kind == .text {
                Button {
                    model.beginEditFromPreview(item)
                } label: {
                    Label("编辑", systemImage: "pencil")
                }
            }

            Button {
                model.beginRenameFromPreview(item)
            } label: {
                Label("重命名", systemImage: "tag")
            }

            if item.pinboardID != nil {
                Button {
                    Task { await model.unpin(item) }
                } label: {
                    Label("Unpin", systemImage: "pin.slash")
                }
            } else {
                Button {
                    model.requestPin(item)
                } label: {
                    Label("Pin", systemImage: "pin")
                }
            }

            if [.file, .link, .image].contains(item.kind) {
                Button {
                    Task { await model.open(item) }
                } label: {
                    Label("打开", systemImage: "arrow.up.forward.app")
                }
                Button {
                    Task { await model.openWith(item) }
                } label: {
                    Label("打开方式…", systemImage: "ellipsis.circle")
                }
            }

            if item.kind == .image {
                Button {
                    Task { await model.copyImageAsFile(item) }
                } label: {
                    Label("复制为文件", systemImage: "doc.badge.plus")
                }
            }

            Button {
                Task { await model.copyToClipboardOnly(item) }
            } label: {
                Label("仅复制", systemImage: "doc.on.doc")
            }

            Spacer()

            Button("关闭") {
                model.dismissSheet()
            }
            .keyboardShortcut(.cancelAction)
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }
}

enum RelativeTimeText {
    static func string(for date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        formatter.locale = Locale(identifier: "zh_Hans_CN")
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}

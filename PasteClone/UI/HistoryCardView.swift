import AppKit
import SwiftUI
import PasteCloneCore

struct HistoryCardView: View {
    let item: ClipboardItem
    let isSelected: Bool
    let isPrimary: Bool
    let onSelect: () -> Void
    let onCopy: () -> Void
    let onPreview: () -> Void
    let onEdit: () -> Void
    let onRename: () -> Void
    let isCompact: Bool
    let isPinned: Bool
    let pinColorHex: String?
    let dragProvider: () -> NSItemProvider
    let onPin: () -> Void
    let onUnpin: () -> Void
    let onDelete: () -> Void
    let onPaste: () -> Void
    let onPastePlainText: () -> Void
    let onOpen: () -> Void
    let onOpenWith: () -> Void
    let onCopyAsFile: () -> Void
    let pasteShortcut: String
    let pastePlainShortcut: String
    let copyShortcut: String
    let openShortcut: String
    let quickPasteNumber: Int?

    @State private var isHovering = false

    private var kindAccent: Color {
        switch item.kind {
        case .text: Color(hex: "#3B82F6") ?? .blue
        case .link: Color(hex: "#14B8A6") ?? .teal
        case .image: Color(hex: "#8B5CF6") ?? .purple
        case .file: Color(hex: "#F59E0B") ?? .orange
        case .color: Color(hex: "#EC4899") ?? .pink
        }
    }

    private var cardWidth: CGFloat { isCompact ? 184 : 214 }
    private var cardHeight: CGFloat { isCompact ? 138 : 190 }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                Image(systemName: item.kind.systemImageName)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(kindAccent)
                Text(item.kind.displayName)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(kindAccent.opacity(0.9))
                if isPinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Color(hex: pinColorHex ?? "") ?? Color.accentColor)
                }
                Spacer()
                if !isCompact {
                    Text(RelativeTimeText.string(for: item.lastUsedAt))
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.tertiary)
                }
            }
            .foregroundStyle(.secondary)

            cardContent
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            if !isCompact {
                HStack(spacing: 5) {
                    Image(systemName: "app")
                        .font(.system(size: 8))
                    Text(item.sourceDisplayName)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if item.kind == .image, item.ocrStatus == "pending" {
                        Image(systemName: "text.viewfinder")
                            .font(.system(size: 8))
                            .help("正在识别图片文字")
                    }
                }
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.tertiary)
            }
        }
        .padding(12)
        .frame(width: cardWidth, height: cardHeight, alignment: .topLeading)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(.regularMaterial)
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                kindAccent.opacity(isSelected ? 0.30 : (isHovering ? 0.24 : 0.15)),
                                kindAccent.opacity(isSelected ? 0.16 : (isHovering ? 0.12 : 0.06))
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    isSelected
                        ? Color.accentColor.opacity(0.80)
                        : kindAccent.opacity(isHovering ? 0.38 : 0.20),
                    lineWidth: isSelected ? 1.5 : 1
                )
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onDrag(dragProvider)
        .overlay(alignment: .topTrailing) {
            if let quickPasteNumber {
                Text("\(quickPasteNumber)")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(Color.accentColor))
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.55), lineWidth: 1))
                    .offset(x: 5, y: -5)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .onHover { isHovering = $0 }
        .onTapGesture(count: 2) {
            onCopy()
        }
        .simultaneousGesture(TapGesture(count: 1).onEnded {
            onSelect()
        })
        .contextMenu {
            Button("预览", action: onPreview)
            if item.kind == .text {
                Button("编辑", action: onEdit)
            }
            Button("重命名", action: onRename)
            Divider()
            if isPinned {
                Button("从 Pinboard 移除", action: onUnpin)
            } else {
                Button("Pin 到 Pinboard…", action: onPin)
            }
            Divider()
            Button("复制  \(copyShortcut)", action: onCopy)
            Button("粘贴  \(pasteShortcut)", action: onPaste)
            Button("粘贴为纯文本  \(pastePlainShortcut)", action: onPastePlainText)
            if [.file, .link, .image].contains(item.kind) {
                Button("打开  \(openShortcut)", action: onOpen)
                Button("用其他应用打开…", action: onOpenWith)
            }
            if item.kind == .image {
                Button("复制为文件", action: onCopyAsFile)
            }
            Divider()
            Button("删除", action: onDelete)
        }
        .help("单击选择，双击复制；右键可预览、编辑或重命名")
        .accessibilityElement(children: .combine)
        .accessibilityLabel(item.accessibilityDescription)
        .accessibilityHint("单击选择，双击复制")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: "复制", onCopy)
        .accessibilityAction(named: "预览", onPreview)
    }

    @ViewBuilder
    private var cardContent: some View {
        switch item.kind {
        case .image:
            imagePreview
        case .color:
            colorPreview
        case .file:
            filePreview
        case .link:
            textPreview(text: item.url ?? item.previewText, mono: false)
        case .text:
            textPreview(text: item.previewText, mono: true)
        }
    }

    @ViewBuilder
    private var imagePreview: some View {
        if let data = item.thumbnailData, let image = NSImage(data: data) {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        } else {
            placeholder(icon: "photo", title: "图片")
        }
    }

    @ViewBuilder
    private var colorPreview: some View {
        VStack(alignment: .leading, spacing: 8) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(hex: item.colorHex ?? "") ?? .gray)
                .frame(height: 82)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
                )
            Text(item.colorHex ?? "")
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
        }
    }

    @ViewBuilder
    private var filePreview: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "doc.fill")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.fileCount == 1 ? "1 个文件" : "\(item.fileCount) 个文件")
                        .font(.system(size: 13, weight: .semibold))
                    Text("在 Finder 中复制")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if let ocr = item.ocrText, !ocr.isEmpty {
                Text(ocr)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
    }

    private func textPreview(text: String, mono: Bool) -> some View {
        Text(text)
            .font(.system(size: mono ? 11 : 12, weight: .regular, design: mono ? .monospaced : .default))
            .lineSpacing(2)
            .lineLimit(isCompact ? 3 : (mono ? 6 : 5))
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func placeholder(icon: String, title: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 28, weight: .light))
            Text(title)
                .font(.system(size: 12, weight: .medium))
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension NSColor {
    var hexString: String? {
        guard let color = usingColorSpace(.sRGB) else { return nil }
        let red = Int(round(color.redComponent * 255))
        let green = Int(round(color.greenComponent * 255))
        let blue = Int(round(color.blueComponent * 255))
        return String(format: "#%02x%02x%02x", red, green, blue)
    }
}

extension Color {
    init?(hex: String) {
        var value = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") {
            value.removeFirst()
        }
        guard value.count == 6,
              let number = UInt64(value, radix: 16) else {
            return nil
        }
        self.init(
            .sRGB,
            red: Double((number >> 16) & 0xFF) / 255.0,
            green: Double((number >> 8) & 0xFF) / 255.0,
            blue: Double(number & 0xFF) / 255.0,
            opacity: 1.0
        )
    }
}

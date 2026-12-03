import AppKit
import SwiftUI
import PasteCloneCore

struct ItemEditSheet: View {
    let item: ClipboardItem
    @ObservedObject var model: AppModel

    @State private var attributedText: NSAttributedString

    init(item: ClipboardItem, model: AppModel) {
        self.item = item
        self.model = model
        _attributedText = State(
            initialValue: Self.attributedString(for: item)
        )
    }

    private static func attributedString(for item: ClipboardItem) -> NSAttributedString {
        if let rtf = item.rtfData,
           let value = try? NSAttributedString(
            data: rtf,
            options: [.documentType: NSAttributedString.DocumentType.rtf],
            documentAttributes: nil
           ) {
            return value
        }
        if let html = item.htmlData,
           let value = try? NSAttributedString(
            data: html,
            options: [.documentType: NSAttributedString.DocumentType.html],
            documentAttributes: nil
           ) {
            return value
        }
        return NSAttributedString(
            string: item.plainText ?? "",
            attributes: [.font: NSFont.systemFont(ofSize: 13)]
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("编辑文本")
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                Text("\(attributedText.string.count) 字符")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider().opacity(0.4)

            RichTextEditor(attributedText: $attributedText)
                .background(Color.primary.opacity(0.03))

            Divider().opacity(0.4)

            HStack {
                Button("取消") {
                    model.dismissSheet()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button("保存") {
                    Task {
                        await model.saveEdit(attributedText, for: item)
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(
                    attributedText.string
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .isEmpty
                )
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .frame(width: 680, height: 520)
        .background(.regularMaterial)
    }
}

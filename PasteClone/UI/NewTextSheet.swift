import SwiftUI

struct NewTextSheet: View {
    @ObservedObject var model: AppModel
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("新建文本")
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                Text("\(text.count) 字符")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider().opacity(0.4)

            TextEditor(text: $text)
                .font(.system(size: 13))
                .scrollContentBackground(.hidden)
                .padding(10)
                .background(Color.primary.opacity(0.03))
                .focused($isFocused)

            Divider().opacity(0.4)

            HStack {
                Button("取消") {
                    model.dismissSheet()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button("保存") {
                    Task { await model.createText(text) }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .frame(width: 680, height: 520)
        .background(.regularMaterial)
        .onAppear {
            isFocused = true
        }
    }
}

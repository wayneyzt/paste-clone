import SwiftUI
import PasteCloneCore

struct ItemRenameSheet: View {
    let item: ClipboardItem
    @ObservedObject var model: AppModel

    @State private var title: String

    init(item: ClipboardItem, model: AppModel) {
        self.item = item
        self.model = model
        _title = State(initialValue: item.title ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("重命名")
                .font(.system(size: 14, weight: .semibold))

            TextField("输入便于识别的名称", text: $title)
                .textFieldStyle(.roundedBorder)

            Text("名称会参与搜索；清空名称将恢复内容预览。")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)

            HStack {
                Button("取消") {
                    model.dismissSheet()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button("保存") {
                    Task {
                        await model.saveRename(title, for: item)
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}

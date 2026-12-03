import SwiftUI
import PasteCloneCore

enum PinboardPalette {
    static let colors: [String] = [
        "#4F8EF7",
        "#F59E0B",
        "#10B981",
        "#EF4444",
        "#8B5CF6",
        "#EC4899",
        "#06B6D4",
        "#64748B"
    ]
}

struct PinboardEditorSheet: View {
    let editing: Pinboard?
    @ObservedObject var model: AppModel

    @State private var name: String
    @State private var colorHex: String

    init(editing: Pinboard?, model: AppModel) {
        self.editing = editing
        self.model = model
        _name = State(initialValue: editing?.name ?? "")
        _colorHex = State(initialValue: editing?.colorHex ?? PinboardPalette.colors[0])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(editing == nil ? "新建 Pinboard" : "编辑 Pinboard")
                .font(.system(size: 15, weight: .semibold))

            TextField("Pinboard 名称", text: $name)
                .textFieldStyle(.roundedBorder)

            Text("颜色")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)

            LazyVGrid(
                columns: Array(repeating: GridItem(.fixed(34), spacing: 8), count: 8),
                spacing: 8
            ) {
                ForEach(PinboardPalette.colors, id: \.self) { hex in
                    Button {
                        colorHex = hex
                    } label: {
                        Circle()
                            .fill(Color(hex: hex) ?? .gray)
                            .frame(width: 26, height: 26)
                            .overlay(
                                Circle()
                                    .strokeBorder(
                                        colorHex == hex ? Color.primary : Color.clear,
                                        lineWidth: 2
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack {
                Button("取消") {
                    model.dismissSheet()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button("保存") {
                    Task {
                        await model.savePinboard(
                            name: name,
                            colorHex: colorHex,
                            editing: editing
                        )
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 430)
    }
}

struct PinboardPickerSheet: View {
    let items: [ClipboardItem]
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(items.count == 1 ? "Pin 到 Pinboard" : "Pin \(items.count) 条到 Pinboard")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Button("取消") {
                    model.dismissSheet()
                }
                .keyboardShortcut(.cancelAction)
            }

            if model.pinboards.isEmpty {
                Text("还没有 Pinboard")
                    .font(.system(size: 12, weight: .medium))
                Text("创建一个 Pinboard 来长期保存这条内容。")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(model.pinboards) { board in
                            Button {
                                Task { await model.pin(items, to: board) }
                            } label: {
                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(Color(hex: board.colorHex) ?? .gray)
                                        .frame(width: 10, height: 10)
                                    Text(board.name)
                                        .font(.system(size: 12, weight: .medium))
                                    Spacer()
                                    if items.allSatisfy({ $0.pinboardID == board.id }) {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(Color.primary.opacity(0.04))
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 230)
            }

            Button {
                model.requestCreatePinboard(pendingItems: items)
            } label: {
                Label("新建 Pinboard…", systemImage: "plus")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.plain)
        }
        .padding(20)
        .frame(width: 360)
    }
}

import SwiftUI
import UniformTypeIdentifiers
import PasteCloneCore

struct PinboardBarView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 5) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    tabButton(
                        title: "剪贴板",
                        color: nil,
                        selected: model.selectedPinboardID == nil
                    ) {
                        model.selectPinboard(nil)
                    }

                    ForEach(model.pinboards) { board in
                        tabButton(
                            title: board.name,
                            color: board.colorHex,
                            selected: model.selectedPinboardID == board.id
                        ) {
                            model.selectPinboard(board.id)
                        }
                        .onDrag {
                            dragProvider(for: board)
                        }
                        .onDrop(
                            of: [
                                UTType.pasteCloneItemID,
                                UTType.pasteCloneBoardID
                            ],
                            isTargeted: nil
                        ) { providers in
                            handleDrop(providers, board: board)
                        }
                        .contextMenu {
                            Button("重命名…") {
                                model.requestEditPinboard(board)
                            }
                            Button("上移") {
                                Task { await model.movePinboard(board, direction: -1) }
                            }
                            Button("下移") {
                                Task { await model.movePinboard(board, direction: 1) }
                            }
                            Divider()
                            Button("删除 Pinboard…") {
                                Task { await model.deletePinboard(board) }
                            }
                        }
                    }
                }
            }

            Button {
                model.requestCreatePinboard()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Color.primary.opacity(0.06)))
            }
            .buttonStyle(.plain)
            .help("新建 Pinboard")
        }
        .padding(.bottom, 8)
    }

    private func dragProvider(for board: Pinboard) -> NSItemProvider {
        let provider = NSItemProvider()
        provider.registerDataRepresentation(
            forTypeIdentifier: UTType.pasteCloneBoardID.identifier,
            visibility: .all
        ) { completion in
            completion(Data(board.id.utf8), nil)
            return nil
        }
        return provider
    }

    private func handleDrop(
        _ providers: [NSItemProvider],
        board: Pinboard
    ) -> Bool {
        guard let provider = providers.first else { return false }

        if provider.hasItemConformingToTypeIdentifier(
            UTType.pasteCloneBoardID.identifier
        ) {
            provider.loadDataRepresentation(
                forTypeIdentifier: UTType.pasteCloneBoardID.identifier
            ) { data, _ in
                guard let data,
                      let boardID = String(data: data, encoding: .utf8),
                      boardID != board.id else {
                    return
                }
                DispatchQueue.main.async {
                    guard let moving = model.pinboards.first(where: { $0.id == boardID }) else {
                        return
                    }
                    Task { await model.movePinboard(moving, before: board) }
                }
            }
            return true
        }

        provider.loadDataRepresentation(
            forTypeIdentifier: UTType.pasteCloneItemID.identifier
        ) { data, _ in
            guard let data,
                  let itemID = String(data: data, encoding: .utf8) else {
                return
            }
            DispatchQueue.main.async {
                Task { await model.pin(itemID: itemID, to: board) }
            }
        }
        return true
    }

    private func tabButton(
        title: String,
        color: String?,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let color {
                    Circle()
                        .fill(Color(hex: color) ?? .gray)
                        .frame(width: 7, height: 7)
                }
                Text(title)
                    .lineLimit(1)
            }
            .font(.system(size: 10, weight: selected ? .semibold : .medium))
            .foregroundStyle(selected ? Color.primary : Color.secondary)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(
                        selected
                            ? Color.accentColor.opacity(0.16)
                            : Color.primary.opacity(0.04)
                    )
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        selected ? Color.accentColor.opacity(0.35) : Color.clear,
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
    }
}

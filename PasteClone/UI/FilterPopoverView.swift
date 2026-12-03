import SwiftUI
import PasteCloneCore

struct FilterPopoverView: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("筛选")
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                if model.activeFilterCount > 0 {
                    Button("清除") {
                        model.clearFilters()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("类型")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 70), spacing: 6)],
                    alignment: .leading,
                    spacing: 6
                ) {
                    ForEach(ClipboardKind.allCases, id: \.self) { kind in
                        filterButton(
                            title: kind.displayName,
                            selected: model.selectedKinds.contains(kind)
                        ) {
                            model.toggleKind(kind)
                        }
                    }
                }
            }

            Divider().opacity(0.4)

            VStack(alignment: .leading, spacing: 8) {
                Text("来源应用")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)

                Button {
                    model.selectApp(nil)
                } label: {
                    sourceRow(name: "全部应用", count: nil, selected: model.selectedAppBundleID == nil)
                }
                .buttonStyle(.plain)

                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(model.sourceApps) { app in
                            Button {
                                model.selectApp(app.bundleID)
                            } label: {
                                sourceRow(
                                    name: app.name,
                                    count: app.count,
                                    selected: model.selectedAppBundleID == app.bundleID
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 120)
            }

            Divider().opacity(0.4)

            VStack(alignment: .leading, spacing: 8) {
                Text("Pinboard")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)

                if model.pinboards.isEmpty {
                    Text("还没有 Pinboard")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(model.pinboards) { board in
                                Button {
                                    model.togglePinboardFilter(board.id)
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(
                                            systemName: model.selectedPinboardIDs.contains(board.id)
                                                ? "checkmark.circle.fill"
                                                : "circle"
                                        )
                                        .font(.system(size: 11))
                                        .foregroundStyle(
                                            model.selectedPinboardIDs.contains(board.id)
                                                ? Color.accentColor
                                                : Color.secondary
                                        )
                                        Circle()
                                            .fill(Color(hex: board.colorHex) ?? .gray)
                                            .frame(width: 7, height: 7)
                                        Text(board.name)
                                            .font(.system(size: 11))
                                            .lineLimit(1)
                                        Spacer()
                                    }
                                    .padding(.vertical, 3)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(maxHeight: 110)
                }
            }

            Divider().opacity(0.4)

            VStack(alignment: .leading, spacing: 8) {
                Text("时间")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                LazyVGrid(
                    columns: [GridItem(.flexible()), GridItem(.flexible())],
                    spacing: 6
                ) {
                    ForEach(DateFilter.allCases) { filter in
                        filterButton(
                            title: filter.title,
                            selected: model.dateFilter == filter
                        ) {
                            model.selectDateFilter(filter)
                        }
                    }
                }

                if model.dateFilter == .custom {
                    VStack(spacing: 6) {
                        DatePicker(
                            "开始",
                            selection: Binding(
                                get: { model.customDateStart ?? Date() },
                                set: {
                                    model.setCustomDateRange(
                                        start: $0,
                                        end: model.customDateEnd ?? Date()
                                    )
                                }
                            ),
                            displayedComponents: .date
                        )
                        DatePicker(
                            "结束",
                            selection: Binding(
                                get: { model.customDateEnd ?? Date() },
                                set: {
                                    model.setCustomDateRange(
                                        start: model.customDateStart ?? Date(),
                                        end: $0
                                    )
                                }
                            ),
                            displayedComponents: .date
                        )
                    }
                    .font(.system(size: 10))
                }
            }

            HStack {
                Spacer()
                Button("完成") {
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 330)
    }

    private func filterButton(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                }
                Text(title)
                    .lineLimit(1)
            }
            .font(.system(size: 11, weight: .medium))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .padding(.horizontal, 8)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(selected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(
                        selected ? Color.accentColor.opacity(0.45) : Color.clear,
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private func sourceRow(name: String, count: Int?, selected: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 11))
                .foregroundStyle(selected ? Color.accentColor : Color.secondary)
            Text(name)
                .font(.system(size: 11))
                .lineLimit(1)
            Spacer()
            if let count {
                Text("\(count)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

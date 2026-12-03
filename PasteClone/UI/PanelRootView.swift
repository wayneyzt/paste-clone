import AppKit
import SwiftUI
import UniformTypeIdentifiers
import PasteCloneCore

struct PanelRootView: View {
    @ObservedObject var model: AppModel
    let onClose: () -> Void

    @FocusState private var searchFocused: Bool
    @State private var showFilters = false
    @State private var resizeTranslation: CGFloat = 0

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(.regularMaterial)
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)

            VStack(alignment: .leading, spacing: 0) {
                header
                PinboardBarView(model: model)

                if model.isPaused {
                    pauseBanner
                }

                if model.directsPaste, !model.accessibilityTrusted {
                    accessibilityBanner
                }

                if model.activeFilterCount > 0 {
                    activeFilters
                } else if !model.searchText.isEmpty {
                    filterSuggestions
                }

                if let error = model.lastError {
                    errorBanner(error)
                }

                Divider()
                    .opacity(0.35)

                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider()
                    .opacity(0.35)

                footer
            }
            .padding(16)
        }
        .padding(8)
        .overlay(alignment: .top) {
            Capsule()
                .fill(Color.primary.opacity(0.10))
                .frame(width: 58, height: 4)
                .padding(.top, 2)
                .frame(maxWidth: .infinity)
                .frame(height: 12)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 1)
                        .onChanged { value in
                            let delta = value.translation.height - resizeTranslation
                            resizeTranslation = value.translation.height
                            model.resizePanel?(delta)
                        }
                        .onEnded { _ in
                            resizeTranslation = 0
                        }
                )
                .onHover { hovering in
                    if hovering {
                        NSCursor.resizeUpDown.push()
                    } else {
                        NSCursor.pop()
                    }
                }
        }
        .onExitCommand(perform: onClose)
        .onAppear {
            searchFocused = true
        }
        .onChange(of: model.focusSearchRequest) { _, _ in
            searchFocused = true
        }
        .onChange(of: model.focusListRequest) { _, _ in
            searchFocused = false
        }
        .onChange(of: model.filterPopoverRequest) { _, _ in
            showFilters = true
        }
        .sheet(item: $model.activeSheet, onDismiss: {
            model.restorePanelFocus?()
            Task { await model.refresh() }
        }) { sheet in
            switch sheet {
            case .preview(let item):
                ItemPreviewSheet(item: item, model: model)
            case .edit(let item):
                ItemEditSheet(item: item, model: model)
            case .rename(let item):
                ItemRenameSheet(item: item, model: model)
            case .createPinboard:
                PinboardEditorSheet(editing: nil, model: model)
            case .editPinboard(let pinboard):
                PinboardEditorSheet(editing: pinboard, model: model)
            case .pinToBoard(let items):
                PinboardPickerSheet(items: items, model: model)
            case .newText:
                NewTextSheet(model: model)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "doc.on.clipboard")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.secondary)

            Text("Paste Clone")
                .font(.system(size: 14, weight: .semibold))
                .fixedSize()

            Text(model.selectionCount > 1 ? "\(model.selectionCount) 选中" : "\(model.items.count) 条")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.primary.opacity(0.07)))

            searchField

            filterButton

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.secondary)
                    .padding(6)
                    .background(Circle().fill(Color.primary.opacity(0.07)))
            }
            .buttonStyle(.plain)
            .help("关闭")
        }
        .padding(.bottom, 10)
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)

            TextField("搜索文本、链接、文件名或图片文字", text: $model.searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .focused($searchFocused)
                .onChange(of: model.searchText) { _, _ in
                    model.searchTextDidChange()
                }
                .onSubmit {
                    searchFocused = false
                    Task { await model.copySelectedOrFirst() }
                }

            if !model.searchText.isEmpty {
                Button {
                    model.clearSearch()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .help("清除搜索")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(
            Capsule()
                .fill(Color.primary.opacity(0.055))
        )
        .overlay(
            Capsule()
                .strokeBorder(
                    searchFocused ? Color.accentColor.opacity(0.35) : Color.primary.opacity(0.06),
                    lineWidth: 1
                )
        )
        .frame(maxWidth: 430)
    }

    private var filterButton: some View {
        Button {
            showFilters.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .font(.system(size: 13, weight: .medium))
                if model.activeFilterCount > 0 {
                    Text("\(model.activeFilterCount)")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.accentColor))
                }
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .frame(height: 30)
            .background(Capsule().fill(Color.primary.opacity(0.055)))
        }
        .buttonStyle(.plain)
        .help("筛选")
        .popover(isPresented: $showFilters, arrowEdge: .bottom) {
            FilterPopoverView(model: model)
        }
    }

    private var activeFilters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(ClipboardKind.allCases, id: \.self) { kind in
                    if model.selectedKinds.contains(kind) {
                        filterChip(kind.displayName) {
                            model.toggleKind(kind)
                        }
                    }
                }

                if let app = model.selectedAppName {
                    filterChip(app) {
                        model.selectApp(nil)
                    }
                }

                ForEach(model.selectedPinboardFilters) { board in
                    filterChip(board.name) {
                        model.togglePinboardFilter(board.id)
                    }
                }

                if model.dateFilter != .all {
                    filterChip(model.dateFilter.title) {
                        model.selectDateFilter(.all)
                    }
                }

                Button("清除筛选") {
                    model.clearFilters()
                }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.leading, 2)
            }
            .padding(.vertical, 3)
        }
        .padding(.bottom, 7)
    }

    private var accessibilityBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.shield")
                .foregroundStyle(.orange)
            Text("辅助功能未开启，Return 将复制到剪贴板")
                .font(.system(size: 11, weight: .medium))
            Spacer()
            Button("请求权限") {
                AccessibilityService.requestAccess()
                model.refreshAccessibilityStatus()
            }
            .font(.system(size: 10, weight: .medium))
            Button("设置") {
                model.openSettings?()
            }
            .font(.system(size: 10, weight: .medium))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.orange.opacity(0.08))
        )
        .padding(.bottom, 8)
    }

    private var filterSuggestions: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Text("筛选建议")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.tertiary)
                ForEach(ClipboardKind.allCases, id: \.self) { kind in
                    Button {
                        model.toggleKind(kind)
                    } label: {
                        Text(kind.displayName)
                            .font(.system(size: 9, weight: .medium))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.primary.opacity(0.05)))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
        .padding(.bottom, 6)
    }

    private var pauseBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "pause.circle.fill")
                .foregroundStyle(.orange)
            Text(model.pauseStatusText)
                .font(.system(size: 11, weight: .medium))
            Spacer()
            Button("恢复捕获") {
                model.resumePause()
            }
            .font(.system(size: 10, weight: .medium))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.orange.opacity(0.10))
        )
        .padding(.bottom, 8)
    }

    private func filterChip(_ title: String, onRemove: @escaping () -> Void) -> some View {
        Button(action: onRemove) {
            HStack(spacing: 4) {
                Text(title)
                Image(systemName: "xmark")
                    .font(.system(size: 7, weight: .bold))
            }
            .font(.system(size: 10, weight: .medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                Capsule()
                    .fill(Color.accentColor.opacity(0.12))
            )
            .foregroundStyle(Color.accentColor)
        }
        .buttonStyle(.plain)
        .help("移除筛选")
    }

    @ViewBuilder
    private var content: some View {
        if model.isLoading && model.items.isEmpty {
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.items.isEmpty {
            emptyState
        } else {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
                            HistoryCardView(
                                item: item,
                                isSelected: model.selectedItemIDs.contains(item.id),
                                isPrimary: model.selectedItemID == item.id,
                                onSelect: {
                                    searchFocused = false
                                    model.select(item, modifiers: NSEvent.modifierFlags)
                                },
                                onCopy: {
                                    Task { await model.copy(item) }
                                },
                                onPreview: {
                                    model.showPreview(item)
                                },
                                onEdit: {
                                    model.showEdit(item)
                                },
                                onRename: {
                                    model.showRename(item)
                                },
                                isCompact: model.isCompactMode,
                                isPinned: item.pinboardID != nil,
                                pinColorHex: model.pinboardColor(for: item),
                                dragProvider: {
                                    model.dragProvider(for: item)
                                },
                                onPin: {
                                    model.requestPin(item)
                                },
                                onUnpin: {
                                    Task { await model.unpin(item) }
                                },
                                onDelete: {
                                    Task { await model.delete(item) }
                                },
                                onPaste: {
                                    Task { await model.copy(item) }
                                },
                                onPastePlainText: {
                                    Task { await model.copy(item, plainText: true) }
                                },
                                onOpen: {
                                    Task { await model.open(item) }
                                },
                                onOpenWith: {
                                    Task { await model.openWith(item) }
                                },
                                onCopyAsFile: {
                                    Task { await model.copyImageAsFile(item) }
                                },
                                pasteShortcut: model.pasteKeyDisplay,
                                pastePlainShortcut: model.pastePlainKeyDisplay,
                                copyShortcut: model.copyKeyDisplay,
                                openShortcut: model.openKeyDisplay,
                                quickPasteNumber: model.isQuickPasteMode && index < 9 ? index + 1 : nil
                            )
                            .id(item.id)
                            .onDrop(
                                of: [UTType.pasteCloneItemID],
                                isTargeted: nil
                            ) { providers in
                                guard let provider = providers.first else { return false }
                                provider.loadDataRepresentation(
                                    forTypeIdentifier: UTType.pasteCloneItemID.identifier
                                ) { data, _ in
                                    guard let data,
                                          let droppedID = String(
                                            data: data,
                                            encoding: .utf8
                                          ) else {
                                        return
                                    }
                                    DispatchQueue.main.async {
                                        Task {
                                            await model.moveItem(droppedID, before: item.id)
                                        }
                                    }
                                }
                                return true
                            }
                        }
                    }
                    .padding(.vertical, 12)
                    .padding(.horizontal, 2)
                }
                .onChange(of: model.selectedItemID) { _, id in
                    guard let id else { return }
                    withAnimation(.easeOut(duration: 0.16)) {
                        proxy.scrollTo(id, anchor: .center)
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: model.isSearchActive ? "magnifyingglass" : "clipboard")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(.tertiary)
            Text(
                model.isSearchActive
                    ? "没有找到匹配内容"
                    : (model.selectedPinboard != nil ? "这个 Pinboard 还是空的" : "复制任意内容开始记录")
            )
                .font(.system(size: 14, weight: .medium))
            Text(
                model.isSearchActive
                    ? "试试更短的关键词，或清除筛选条件"
                    : (model.selectedPinboard != nil
                        ? "把历史条目拖到这里，或从条目右键菜单选择 Pin"
                        : "文本、链接、图片、文件和颜色都会出现在这里")
            )
            .font(.system(size: 11))
            .foregroundStyle(.secondary)

            if model.isSearchActive {
                Button("清除搜索与筛选") {
                    model.clearAllSearchState()
                }
                .buttonStyle(.link)
                .font(.system(size: 11))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if let selected = model.selectedItem {
                Button {
                    model.showPreview(selected)
                } label: {
                    Label("预览", systemImage: "eye")
                }
                .buttonStyle(.plain)

                if selected.kind == .text {
                    Button {
                        model.showEdit(selected)
                    } label: {
                        Label("编辑", systemImage: "pencil")
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    model.showRename(selected)
                } label: {
                    Label("重命名", systemImage: "tag")
                }
                .buttonStyle(.plain)
            } else {
                Label("单击选择，双击复制", systemImage: "cursorarrow.click")
            }

            Spacer()

            Button {
                model.toggleCompactMode?()
            } label: {
                Image(systemName: model.isCompactMode ? "rectangle.expand.vertical" : "rectangle.compress.vertical")
            }
            .buttonStyle(.plain)
            .help(model.isCompactMode ? "展开面板" : "紧凑模式")

            Text("右键更多 · \(model.quickLookKeyDisplay) 预览 · \(model.closeKeyDisplay) 关闭")
        }
        .font(.system(size: 10))
        .foregroundStyle(.tertiary)
        .padding(.top, 9)
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .font(.system(size: 11))
                .lineLimit(2)
            Spacer()
            Button("重试") {
                Task { await model.refresh() }
            }
            .buttonStyle(.plain)
            .font(.system(size: 10, weight: .medium))
            Button("数据目录") {
                model.openDataDirectory?()
            }
            .buttonStyle(.plain)
            .font(.system(size: 10, weight: .medium))
            Button("关闭") {
                model.dismissError()
            }
            .buttonStyle(.plain)
            .font(.system(size: 10, weight: .medium))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.orange.opacity(0.10))
        )
        .padding(.bottom, 8)
    }
}

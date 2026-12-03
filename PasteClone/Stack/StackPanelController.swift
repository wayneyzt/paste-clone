import AppKit
import SwiftUI
import UniformTypeIdentifiers
import PasteCloneCore

@MainActor
final class StackPanelController {
    private let coordinator: StackCoordinator
    private let settings: ShortcutSettings
    private let panel: KeyablePanel

    init(coordinator: StackCoordinator, settings: ShortcutSettings) {
        self.coordinator = coordinator
        self.settings = settings
        panel = KeyablePanel(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 450),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = true
        panel.animationBehavior = .utilityWindow
        panel.contentView = NSHostingView(
            rootView: StackPanelView(coordinator: coordinator)
        )
        applyPrivacySettings()
    }

    func applyPrivacySettings() {
        panel.sharingType = settings.hideDuringScreenSharing ? .none : .readOnly
    }

    func show() {
        applyPrivacySettings()
        positionPanel()
        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
    }

    private func positionPanel() {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) })
                ?? NSScreen.main
                ?? NSScreen.screens.first else { return }
        let visible = screen.visibleFrame
        let frame = NSRect(
            x: visible.maxX - 400,
            y: visible.minY + 90,
            width: 380,
            height: 450
        )
        panel.setFrame(frame, display: false)
    }

    #if DEBUG
    func writeSnapshot(to url: URL) throws {
        guard let view = panel.contentView,
              let representation = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            return
        }
        view.cacheDisplay(in: view.bounds, to: representation)
        guard let data = representation.representation(using: .png, properties: [:]) else {
            return
        }
        try data.write(to: url, options: [.atomic])
    }
    #endif
}

struct StackPanelView: View {
    @ObservedObject var coordinator: StackCoordinator

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(.regularMaterial)
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)

            VStack(spacing: 0) {
                header
                Divider().opacity(0.4)
                list
                Divider().opacity(0.4)
                footer
            }
            .padding(14)
        }
        .padding(8)
        .onDrop(of: [UTType.pasteCloneItemID], isTargeted: nil) { providers in
            guard let provider = providers.first else { return false }
            provider.loadDataRepresentation(
                forTypeIdentifier: UTType.pasteCloneItemID.identifier
            ) { data, _ in
                guard let data,
                      let itemID = String(data: data, encoding: .utf8) else {
                    return
                }
                DispatchQueue.main.async {
                    Task { await coordinator.add(itemID: itemID) }
                }
            }
            return true
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "square.stack.3d.up.fill")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            Text("Paste Stack")
                .font(.system(size: 13, weight: .semibold))
            Text("\(coordinator.items.count)")
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.primary.opacity(0.07)))

            Spacer()

            Button {
                coordinator.togglePlainText()
            } label: {
                Text(coordinator.isPlainText ? "Aa✓" : "Aa")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(coordinator.isPlainText ? Color.accentColor : Color.secondary)
                    .frame(width: 24)
            }
            .buttonStyle(.plain)
            .help(coordinator.isPlainText ? "纯文本模式已开启" : "切换纯文本模式")

            Button {
                coordinator.reverse()
            } label: {
                Image(systemName: "arrow.up.arrow.down")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("反转顺序")
            .disabled(coordinator.items.count < 2)

            Button {
                coordinator.close()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .padding(5)
                    .background(Circle().fill(Color.primary.opacity(0.07)))
            }
            .buttonStyle(.plain)
            .help("关闭并清空 Stack")
        }
        .padding(.bottom, 10)
    }

    @ViewBuilder
    private var list: some View {
        if coordinator.items.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "square.stack.3d.up")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(.tertiary)
                Text("复制内容会自动加入 Stack")
                    .font(.system(size: 12, weight: .medium))
                Text("在目标应用按 ⌘V 逐条粘贴")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(Array(coordinator.items.enumerated()), id: \.element.id) { index, item in
                        stackRow(item, index: index)
                    }
                }
                .padding(.vertical, 8)
            }
        }
    }

    private func stackRow(_ item: ClipboardItem, index: Int) -> some View {
        HStack(spacing: 8) {
            Text(index == 0 ? "▶" : "\(index + 1)")
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(index == 0 ? Color.accentColor : Color.secondary)
                .frame(width: 20)

            Image(systemName: item.kind.systemImageName)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 16)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.displayTitle)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                Text(item.sourceDisplayName)
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }

            Spacer()

            Button {
                coordinator.remove(at: index)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.secondary)
                    .padding(4)
            }
            .buttonStyle(.plain)
            .help("从 Stack 移除")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(index == 0 ? Color.accentColor.opacity(0.10) : Color.primary.opacity(0.035))
        )
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            coordinator.paste(item)
        }
        .onDrag {
            coordinator.dragProvider(for: item)
        }
        .onDrop(of: [UTType.pasteCloneItemID], isTargeted: nil) { providers in
            guard let provider = providers.first else { return false }
            provider.loadDataRepresentation(
                forTypeIdentifier: UTType.pasteCloneItemID.identifier
            ) { data, _ in
                guard let data,
                      let droppedID = String(data: data, encoding: .utf8) else {
                    return
                }
                DispatchQueue.main.async {
                    coordinator.move(itemID: droppedID, before: item.id)
                }
            }
            return true
        }
    }

    private var footer: some View {
        VStack(spacing: 8) {
            Text(coordinator.isPlainText ? "纯文本模式 · 在目标应用按 ⌘V 逐条粘贴" : "在目标应用按 ⌘V 逐条粘贴")
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 8) {
                Button {
                    coordinator.undoRemove()
                } label: {
                    Label("撤销", systemImage: "arrow.uturn.backward")
                }
                .buttonStyle(.plain)
                .disabled(coordinator.lastRemoved == nil)

                Spacer()

                Button {
                    coordinator.pasteAll()
                } label: {
                    Label("粘贴全部", systemImage: "square.stack.3d.down.right")
                }
                .buttonStyle(.plain)
                .disabled(coordinator.items.isEmpty)
            }
            .font(.system(size: 10, weight: .medium))
        }
        .padding(.top, 9)
    }
}

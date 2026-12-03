import AppKit
import PasteCloneCore
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class SettingsWindowController {
    private let settings: ShortcutSettings
    private let store: HistoryStore
    private var window: NSWindow?

    init(settings: ShortcutSettings, store: HistoryStore) {
        self.settings = settings
        self.store = store
    }

    func show() {
        if window == nil {
            let view = SettingsView(settings: settings, store: store)
            let hosting = NSHostingController(rootView: view)
            let window = NSWindow(contentViewController: hosting)
            window.title = "Paste Clone 设置"
            window.styleMask = [.titled, .closable]
            window.setContentSize(NSSize(width: 580, height: 620))
            window.center()
            window.isReleasedWhenClosed = false
            self.window = window
        }

        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    #if DEBUG
    func writeSnapshot(to url: URL) throws {
        guard let view = window?.contentView,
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

struct SettingsView: View {
    @ObservedObject var settings: ShortcutSettings
    let store: HistoryStore?
    @State private var accessibilityTrusted = AccessibilityService.isTrusted
    @State private var launchAtLogin = false
    @State private var conflictMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                sectionTitle("通用")

                Toggle("登录时启动", isOn: launchAtLoginBinding)
                    .toggleStyle(.switch)
                Toggle("显示菜单栏图标", isOn: $settings.showMenuBarIcon)
                    .toggleStyle(.switch)
                Text("隐藏菜单栏图标后，仍可用全局快捷键呼出面板，再按 ⌘, 打开设置。")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)

                Divider()

                sectionTitle("粘贴")

                Toggle("直接粘贴到当前应用", isOn: $settings.directPasteEnabled)
                    .toggleStyle(.switch)
                Text("关闭后，选择条目只写入系统剪贴板。直接粘贴需要辅助功能权限。")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)

                Toggle("始终以纯文本粘贴", isOn: $settings.alwaysPlainText)
                    .toggleStyle(.switch)
                Text("开启后，粘贴和直贴都优先写入纯文本；富文本原格式仍保留在历史中。")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)

                HStack(spacing: 8) {
                    Image(systemName: accessibilityTrusted ? "checkmark.shield.fill" : "exclamationmark.shield")
                        .foregroundStyle(accessibilityTrusted ? .green : .orange)
                    Text(accessibilityTrusted ? "辅助功能权限已开启" : "辅助功能权限未开启")
                        .font(.system(size: 11, weight: .medium))
                    Spacer()
                    Button("刷新") {
                        accessibilityTrusted = AccessibilityService.isTrusted
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10))
                    if !accessibilityTrusted {
                        Button("请求权限") {
                            AccessibilityService.requestAccess()
                            accessibilityTrusted = AccessibilityService.isTrusted
                        }
                        .font(.system(size: 10))
                        Button("系统设置") {
                            AccessibilityService.openAccessibilitySettings()
                        }
                        .font(.system(size: 10))
                    }
                }

                Divider()

                sectionTitle("全局快捷键")

                shortcutRow(
                    title: "呼出 / 隐藏 Paste Clone",
                    binding: $settings.activation,
                    defaultValue: .defaultActivation
                )
                shortcutRow(
                    title: "启动 Paste Stack",
                    binding: $settings.stack,
                    defaultValue: .defaultStack
                )

                Text("快捷键修改后立即生效；如果与系统或其他应用冲突，会提示注册失败。")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)

                Divider()

                sectionTitle("命令快捷键")

                ForEach(CommandAction.allCases) { action in
                    HStack {
                        Text(action.title)
                            .font(.system(size: 11))
                        Spacer()
                        ShortcutRecorderView(
                            binding: Binding(
                                get: { settings.binding(for: action) },
                                set: { newValue in
                                    if let error = settings.updateCommandBinding(
                                        action,
                                        to: newValue
                                    ) {
                                        conflictMessage = "\(action.title)：\(error)"
                                        settings.objectWillChange.send()
                                    } else {
                                        conflictMessage = nil
                                    }
                                }
                            )
                        )
                        Button {
                            settings.resetCommand(action)
                            conflictMessage = nil
                        } label: {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.system(size: 9))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help("恢复该项默认快捷键")
                    }
                }

                if let conflictMessage {
                    Text(conflictMessage)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.red)
                }

                Text("方向键、Tab 和 Quick Paste 数字键保持固定；重复绑定会被阻止。")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)

                Divider()

                sectionTitle("模式修饰键")

                Picker("Quick Paste", selection: $settings.quickPasteModifier) {
                    ForEach(ModifierKey.allCases) { modifier in
                        Text(modifier.title).tag(modifier)
                    }
                }
                Picker("纯文本粘贴", selection: $settings.plainTextModifier) {
                    ForEach(ModifierKey.allCases) { modifier in
                        Text(modifier.title).tag(modifier)
                    }
                }

                Divider()

                sectionTitle("历史")

                Picker("保留期限", selection: retentionBinding) {
                    ForEach(RetentionPeriod.allCases) { period in
                        Text(period.title).tag(period)
                    }
                }
                Text("固定到 Pinboard 的内容不受保留期限影响。修改后会立即清理过期历史。")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)

                Divider()

                sectionTitle("隐私")

                Toggle("共享屏幕时隐藏面板", isOn: $settings.hideDuringScreenSharing)
                    .toggleStyle(.switch)
                Text("开启后，主面板和 Stack 不会出现在屏幕共享或录制画面中。")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)

                HStack {
                    Text("忽略应用")
                        .font(.system(size: 12))
                    Spacer()
                    Button("添加应用…") {
                        addIgnoredApp()
                    }
                    .font(.system(size: 10))
                }

                if settings.ignoredApps.isEmpty {
                    Text("所有应用都可被记录。")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(settings.ignoredApps) { app in
                            HStack(spacing: 6) {
                                Image(systemName: "app.dashed")
                                    .foregroundStyle(.secondary)
                                Text(app.name)
                                    .font(.system(size: 11))
                                Text(app.bundleID)
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(1)
                                Spacer()
                                Button {
                                    settings.ignoredApps.removeAll { $0.bundleID == app.bundleID }
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 8, weight: .bold))
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Text("临时内容和可识别的机密内容始终跳过。忽略应用只影响之后复制的内容。")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)

                Divider()

                HStack {
                    Text("更完整的命令级快捷键自定义将在后续里程碑补齐。")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("恢复默认") {
                        settings.resetToDefaults()
                    }
                    .font(.system(size: 10))
                }
            }
            .padding(22)
        }
        .frame(width: 580, height: 620)
        .background(.regularMaterial)
        .onAppear {
            accessibilityTrusted = AccessibilityService.isTrusted
            launchAtLogin = LaunchAtLogin.isEnabled
        }
    }

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { launchAtLogin },
            set: { newValue in
                do {
                    try LaunchAtLogin.setEnabled(newValue)
                    launchAtLogin = LaunchAtLogin.isEnabled
                } catch {
                    launchAtLogin = LaunchAtLogin.isEnabled
                    NSApp.activate(ignoringOtherApps: true)
                    let alert = NSAlert()
                    alert.messageText = "无法更新登录项"
                    alert.informativeText = error.localizedDescription
                    alert.alertStyle = .warning
                    alert.addButton(withTitle: "好")
                    alert.runModal()
                }
            }
        )
    }

    private var retentionBinding: Binding<RetentionPeriod> {
        Binding(
            get: { settings.retention },
            set: { newValue in
                guard newValue != settings.retention else { return }
                if shortensRetention(newValue) {
                    Task { await confirmRetentionChange(newValue) }
                } else {
                    settings.retention = newValue
                }
            }
        )
    }

    @MainActor
    private func confirmRetentionChange(_ newValue: RetentionPeriod) async {
        var count = 0
        if let interval = newValue.interval {
            count = (try? await store?.countExpired(olderThan: interval)) ?? 0
        }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "缩短历史保留期限？"
        alert.informativeText = "保存后会立即永久删除约 \(count) 条未固定历史。Pinboard 中的内容不受影响。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "缩短并清理")
        alert.addButton(withTitle: "取消")
        if alert.runModal() == .alertFirstButtonReturn {
            settings.retention = newValue
        } else {
            settings.objectWillChange.send()
        }
    }

    private func shortensRetention(_ newValue: RetentionPeriod) -> Bool {
        let current = settings.retention.interval
        guard let next = newValue.interval else { return false }
        guard let current else { return true }
        return next < current
    }

    private func addIgnoredApp() {
        let panel = NSOpenPanel()
        panel.title = "选择要忽略的应用"
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")

        guard panel.runModal() == .OK,
              let url = panel.url,
              let bundle = Bundle(url: url),
              let bundleID = bundle.bundleIdentifier else {
            return
        }

        let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? url.deletingPathExtension().lastPathComponent

        guard !settings.ignoredApps.contains(where: { $0.bundleID == bundleID }) else {
            return
        }
        settings.ignoredApps.append(IgnoredApp(bundleID: bundleID, name: name))
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 13, weight: .semibold))
    }

    private func shortcutRow(
        title: String,
        binding: Binding<ShortcutBinding>,
        defaultValue: ShortcutBinding
    ) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 12))
            Spacer()
            ShortcutRecorderView(binding: binding)
            Button {
                binding.wrappedValue = defaultValue
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 9))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("恢复默认")
        }
    }
}

private struct ShortcutRecorderView: View {
    @Binding var binding: ShortcutBinding
    @State private var isRecording = false
    @State private var monitor: Any?

    var body: some View {
        Button {
            toggleRecording()
        } label: {
            Text(isRecording ? "请按下组合键…" : binding.displayString)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .frame(minWidth: 110)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 7)
                        .fill(isRecording ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.06))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .strokeBorder(
                            isRecording ? Color.accentColor.opacity(0.55) : Color.primary.opacity(0.08),
                            lineWidth: 1
                        )
                )
        }
        .buttonStyle(.plain)
        .onDisappear {
            stopRecording()
        }
    }

    private func toggleRecording() {
        if isRecording {
            stopRecording()
        } else {
            isRecording = true
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                if event.keyCode == 53 {
                    stopRecording()
                    return nil
                }

                let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
                guard !modifiers.isEmpty else {
                    NSSound.beep()
                    return nil
                }

                let label = keyLabel(
                    for: event.keyCode,
                    characters: event.charactersIgnoringModifiers
                )
                binding = ShortcutBinding(
                    keyCode: UInt32(event.keyCode),
                    modifierFlags: modifiers.rawValue,
                    keyLabel: label
                )
                stopRecording()
                return nil
            }
        }
    }

    private func stopRecording() {
        isRecording = false
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    private func keyLabel(for keyCode: UInt16, characters: String?) -> String {
        if let characters, !characters.isEmpty {
            let upper = characters.uppercased()
            if upper.count <= 3 {
                return upper
            }
        }

        let names: [UInt16: String] = [
            36: "Return",
            48: "Tab",
            49: "Space",
            51: "Delete",
            53: "Esc",
            123: "←",
            124: "→",
            125: "↓",
            126: "↑"
        ]
        return names[keyCode] ?? "Key\(keyCode)"
    }
}

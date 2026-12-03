import AppKit
import SwiftUI

@MainActor
final class OnboardingWindowController {
    private let settings: ShortcutSettings
    private var window: NSWindow?

    private static let completedKey = "onboarding.completed"

    init(settings: ShortcutSettings) {
        self.settings = settings
    }

    func showIfNeeded() {
        guard !UserDefaults.standard.bool(forKey: Self.completedKey) else { return }
        show()
    }

    func show() {
        if window == nil {
            let view = OnboardingView(
                settings: settings,
                onFinish: { [weak self] in
                    UserDefaults.standard.set(true, forKey: Self.completedKey)
                    self?.window?.close()
                    self?.window = nil
                }
            )
            let hosting = NSHostingController(rootView: view)
            let window = NSWindow(contentViewController: hosting)
            window.title = "欢迎使用 Paste Clone"
            window.styleMask = [.titled, .closable]
            window.setContentSize(NSSize(width: 620, height: 520))
            window.center()
            window.isReleasedWhenClosed = false
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

private struct OnboardingView: View {
    @ObservedObject var settings: ShortcutSettings
    let onFinish: () -> Void

    @State private var accessibilityTrusted = AccessibilityService.isTrusted
    @State private var launchAtLogin = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(systemName: "doc.on.clipboard.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 3) {
                    Text("欢迎使用 Paste Clone")
                        .font(.system(size: 22, weight: .semibold))
                    Text("macOS 单机剪贴板历史，数据只保存在本机。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("历史保留期限")
                    .font(.system(size: 12, weight: .semibold))
                Picker("保留期限", selection: $settings.retention) {
                    ForEach(RetentionPeriod.allCases) { period in
                        Text(period.title).tag(period)
                    }
                }
                .pickerStyle(.segmented)
            }

            Toggle("直接粘贴到当前应用", isOn: $settings.directPasteEnabled)
                .toggleStyle(.switch)
            Toggle("登录时启动", isOn: $launchAtLogin)
                .toggleStyle(.switch)

            HStack(spacing: 8) {
                Image(systemName: accessibilityTrusted ? "checkmark.shield.fill" : "exclamationmark.shield")
                    .foregroundStyle(accessibilityTrusted ? .green : .orange)
                Text(accessibilityTrusted ? "辅助功能权限已开启" : "辅助功能权限未开启")
                    .font(.system(size: 11, weight: .medium))
                Spacer()
                Button("刷新") {
                    accessibilityTrusted = AccessibilityService.isTrusted
                }
                .font(.system(size: 10))
                if !accessibilityTrusted {
                    Button("请求权限") {
                        AccessibilityService.requestAccess()
                        accessibilityTrusted = AccessibilityService.isTrusted
                    }
                    .font(.system(size: 10))
                }
            }

            Text("开启辅助功能后，Return 可以直接粘贴到原来的应用；不开启时仍可复制到剪贴板。")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)

            Spacer()

            HStack {
                Button("稍后设置") {
                    onFinish()
                }
                Spacer()
                Button("开始使用") {
                    applyLoginSetting()
                    onFinish()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(26)
        .frame(width: 620, height: 520)
        .background(.regularMaterial)
        .onAppear {
            launchAtLogin = LaunchAtLogin.isEnabled
            accessibilityTrusted = AccessibilityService.isTrusted
        }
    }

    private func applyLoginSetting() {
        do {
            try LaunchAtLogin.setEnabled(launchAtLogin)
        } catch {
            let alert = NSAlert()
            alert.messageText = "无法更新登录项"
            alert.informativeText = error.localizedDescription
            alert.addButton(withTitle: "好")
            alert.runModal()
        }
    }
}

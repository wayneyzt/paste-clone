import AppKit
import Carbon
import Foundation

struct ShortcutBinding: Codable, Equatable, Sendable {
    var keyCode: UInt32
    var modifierFlags: UInt
    var keyLabel: String

    var flags: NSEvent.ModifierFlags {
        NSEvent.ModifierFlags(rawValue: modifierFlags)
    }

    var carbonModifiers: UInt32 {
        var value: UInt32 = 0
        if flags.contains(.command) { value |= UInt32(cmdKey) }
        if flags.contains(.option) { value |= UInt32(optionKey) }
        if flags.contains(.control) { value |= UInt32(controlKey) }
        if flags.contains(.shift) { value |= UInt32(shiftKey) }
        return value
    }

    var displayString: String {
        var result = ""
        if flags.contains(.control) { result += "⌃" }
        if flags.contains(.option) { result += "⌥" }
        if flags.contains(.shift) { result += "⇧" }
        if flags.contains(.command) { result += "⌘" }
        return result + keyLabel
    }

    var isValid: Bool {
        !flags.isEmpty && !keyLabel.isEmpty
    }

    static let defaultActivation = ShortcutBinding(
        keyCode: UInt32(kVK_ANSI_V),
        modifierFlags: NSEvent.ModifierFlags([.command, .shift]).rawValue,
        keyLabel: "V"
    )

    static let defaultStack = ShortcutBinding(
        keyCode: UInt32(kVK_ANSI_C),
        modifierFlags: NSEvent.ModifierFlags([.command, .shift]).rawValue,
        keyLabel: "C"
    )
}

enum ModifierKey: String, Codable, CaseIterable, Identifiable {
    case command
    case shift
    case control
    case option

    var id: String { rawValue }

    var title: String {
        switch self {
        case .command: "⌘ Command"
        case .shift: "⇧ Shift"
        case .control: "⌃ Control"
        case .option: "⌥ Option"
        }
    }

    var flags: NSEvent.ModifierFlags {
        switch self {
        case .command: .command
        case .shift: .shift
        case .control: .control
        case .option: .option
        }
    }
}

enum RetentionPeriod: String, Codable, CaseIterable, Identifiable {
    case oneDay
    case oneWeek
    case oneMonth
    case oneYear
    case forever

    var id: String { rawValue }

    var title: String {
        switch self {
        case .oneDay: "1 天"
        case .oneWeek: "1 周"
        case .oneMonth: "1 个月"
        case .oneYear: "1 年"
        case .forever: "永久"
        }
    }

    var interval: TimeInterval? {
        switch self {
        case .oneDay: 24 * 60 * 60
        case .oneWeek: 7 * 24 * 60 * 60
        case .oneMonth: 30 * 24 * 60 * 60
        case .oneYear: 365 * 24 * 60 * 60
        case .forever: nil
        }
    }
}

struct IgnoredApp: Codable, Equatable, Identifiable, Sendable {
    let bundleID: String
    let name: String

    var id: String { bundleID }

    static let defaultApps: [IgnoredApp] = [
        IgnoredApp(bundleID: "com.apple.Passwords", name: "Passwords")
    ]
}

@MainActor
final class ShortcutSettings: ObservableObject {
    static let shared = ShortcutSettings()

    @Published var activation: ShortcutBinding {
        didSet { persist() }
    }
    @Published var stack: ShortcutBinding {
        didSet { persist() }
    }
    @Published var quickPasteModifier: ModifierKey {
        didSet { persist() }
    }
    @Published var plainTextModifier: ModifierKey {
        didSet { persist() }
    }
    @Published var directPasteEnabled: Bool {
        didSet { persist() }
    }
    @Published var alwaysPlainText: Bool {
        didSet { persist() }
    }
    @Published var showMenuBarIcon: Bool {
        didSet { persist() }
    }
    @Published var retention: RetentionPeriod {
        didSet { persist() }
    }
    @Published var ignoredApps: [IgnoredApp] {
        didSet { persist() }
    }
    @Published var hideDuringScreenSharing: Bool {
        didSet { persist() }
    }
    @Published var commandBindings: [String: ShortcutBinding] {
        didSet { persist() }
    }

    var onChange: (() -> Void)?

    private let defaults: UserDefaults
    private var isLoading = true

    private enum Keys {
        static let activation = "shortcut.activation"
        static let stack = "shortcut.stack"
        static let quickPasteModifier = "shortcut.quickPasteModifier"
        static let plainTextModifier = "shortcut.plainTextModifier"
        static let directPaste = "paste.direct"
        static let alwaysPlainText = "paste.alwaysPlainText"
        static let showMenuBarIcon = "general.showMenuBarIcon"
        static let retention = "history.retention"
        static let ignoredApps = "privacy.ignoredApps"
        static let hideDuringScreenSharing = "privacy.hideDuringScreenSharing"
        static let commandBindings = "shortcut.commands"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        activation = Self.loadBinding(
            from: defaults,
            key: Keys.activation
        ) ?? .defaultActivation
        stack = Self.loadBinding(
            from: defaults,
            key: Keys.stack
        ) ?? .defaultStack
        quickPasteModifier = Self.loadModifier(
            from: defaults,
            key: Keys.quickPasteModifier
        ) ?? .command
        plainTextModifier = Self.loadModifier(
            from: defaults,
            key: Keys.plainTextModifier
        ) ?? .shift
        directPasteEnabled = defaults.object(forKey: Keys.directPaste) as? Bool ?? true
        alwaysPlainText = defaults.object(forKey: Keys.alwaysPlainText) as? Bool ?? false
        showMenuBarIcon = defaults.object(forKey: Keys.showMenuBarIcon) as? Bool ?? true
        retention = Self.loadRetention(from: defaults) ?? .oneMonth
        ignoredApps = Self.loadIgnoredApps(from: defaults) ?? IgnoredApp.defaultApps
        hideDuringScreenSharing = defaults.object(
            forKey: Keys.hideDuringScreenSharing
        ) as? Bool ?? false
        commandBindings = Self.loadCommandBindings(from: defaults)

        isLoading = false
    }

    func resetToDefaults() {
        isLoading = true
        activation = .defaultActivation
        stack = .defaultStack
        quickPasteModifier = .command
        plainTextModifier = .shift
        directPasteEnabled = true
        alwaysPlainText = false
        showMenuBarIcon = true
        retention = .oneMonth
        ignoredApps = IgnoredApp.defaultApps
        hideDuringScreenSharing = false
        commandBindings = Self.defaultCommandBindings
        isLoading = false
        persist()
    }

    private func persist() {
        guard !isLoading else { return }
        if let data = try? JSONEncoder().encode(activation) {
            defaults.set(data, forKey: Keys.activation)
        }
        if let data = try? JSONEncoder().encode(stack) {
            defaults.set(data, forKey: Keys.stack)
        }
        defaults.set(quickPasteModifier.rawValue, forKey: Keys.quickPasteModifier)
        defaults.set(plainTextModifier.rawValue, forKey: Keys.plainTextModifier)
        defaults.set(directPasteEnabled, forKey: Keys.directPaste)
        defaults.set(alwaysPlainText, forKey: Keys.alwaysPlainText)
        defaults.set(showMenuBarIcon, forKey: Keys.showMenuBarIcon)
        defaults.set(retention.rawValue, forKey: Keys.retention)
        if let data = try? JSONEncoder().encode(ignoredApps) {
            defaults.set(data, forKey: Keys.ignoredApps)
        }
        defaults.set(hideDuringScreenSharing, forKey: Keys.hideDuringScreenSharing)
        if let data = try? JSONEncoder().encode(commandBindings) {
            defaults.set(data, forKey: Keys.commandBindings)
        }
        onChange?()
    }

    private static func loadBinding(from defaults: UserDefaults, key: String) -> ShortcutBinding? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(ShortcutBinding.self, from: data)
    }

    private static func loadModifier(from defaults: UserDefaults, key: String) -> ModifierKey? {
        guard let raw = defaults.string(forKey: key) else { return nil }
        return ModifierKey(rawValue: raw)
    }

    private static func loadRetention(from defaults: UserDefaults) -> RetentionPeriod? {
        guard let raw = defaults.string(forKey: Keys.retention) else { return nil }
        return RetentionPeriod(rawValue: raw)
    }

    private static func loadIgnoredApps(from defaults: UserDefaults) -> [IgnoredApp]? {
        guard let data = defaults.data(forKey: Keys.ignoredApps) else { return nil }
        return try? JSONDecoder().decode([IgnoredApp].self, from: data)
    }

    static var defaultCommandBindings: [String: ShortcutBinding] {
        Dictionary(
            uniqueKeysWithValues: CommandAction.allCases.map {
                ($0.rawValue, $0.defaultBinding)
            }
        )
    }

    private static func loadCommandBindings(from defaults: UserDefaults) -> [String: ShortcutBinding] {
        var result = defaultCommandBindings
        if let data = defaults.data(forKey: Keys.commandBindings),
           let stored = try? JSONDecoder().decode([String: ShortcutBinding].self, from: data) {
            for (key, value) in stored where CommandAction(rawValue: key) != nil {
                result[key] = value
            }
        }
        return result
    }

    func binding(for action: CommandAction) -> ShortcutBinding {
        commandBindings[action.rawValue] ?? action.defaultBinding
    }

    @discardableResult
    func updateCommandBinding(
        _ action: CommandAction,
        to binding: ShortcutBinding
    ) -> String? {
        if activation.keyCode == binding.keyCode,
           activation.modifierFlags == binding.modifierFlags {
            return "与全局呼出快捷键冲突"
        }
        if stack.keyCode == binding.keyCode,
           stack.modifierFlags == binding.modifierFlags {
            return "与 Paste Stack 快捷键冲突"
        }
        if let reserved = Self.reservedWarning(for: binding) {
            return reserved
        }
        let contextualPair: Set<CommandAction> = [.search, .filters]
        if let conflict = CommandAction.allCases.first(where: {
            $0 != action
                && !(contextualPair.contains($0) && contextualPair.contains(action))
                && self.binding(for: $0).keyCode == binding.keyCode
                && self.binding(for: $0).modifierFlags == binding.modifierFlags
        }) {
            return "已绑定到「\(conflict.title)」"
        }
        commandBindings[action.rawValue] = binding
        return nil
    }

    func resetCommand(_ action: CommandAction) {
        commandBindings[action.rawValue] = action.defaultBinding
    }

    private static func reservedWarning(for binding: ShortcutBinding) -> String? {
        let flags = binding.flags
        let command = flags.contains(.command)
        let shift = flags.contains(.shift)
        let control = flags.contains(.control)
        let option = flags.contains(.option)

        if command, !shift, !control, !option, binding.keyCode == 49 {
            return "与 Spotlight 冲突"
        }
        if command, !shift, !control, !option, binding.keyCode == 48 {
            return "与 App 切换器冲突"
        }
        if command, shift, !control, !option, [20, 21, 23].contains(binding.keyCode) {
            return "与系统截图快捷键冲突"
        }
        if command, control, !shift, !option, binding.keyCode == 12 {
            return "与系统锁屏快捷键冲突"
        }
        if control, !command, !shift, !option, [126, 125].contains(binding.keyCode) {
            return "与 Mission Control 快捷键冲突"
        }
        return nil
    }
}

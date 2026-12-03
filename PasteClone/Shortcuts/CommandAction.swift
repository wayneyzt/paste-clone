import Foundation

enum CommandAction: String, CaseIterable, Codable, Hashable, Identifiable {
    case close
    case selectFirst
    case selectLast
    case selectAll
    case paste
    case pastePlainText
    case copy
    case quickLook
    case open
    case rename
    case edit
    case newText
    case delete
    case undo
    case search
    case filters
    case newPinboard
    case nextPinboard
    case previousPinboard
    case pause
    case settings
    case quit
    case jumpHistory
    case stackPasteAll

    var id: String { rawValue }

    var title: String {
        switch self {
        case .close: "关闭面板"
        case .selectFirst: "选择第一条"
        case .selectLast: "选择最后一条"
        case .selectAll: "全选"
        case .paste: "粘贴选中条目"
        case .pastePlainText: "粘贴为纯文本"
        case .copy: "复制到剪贴板"
        case .quickLook: "Quick Look"
        case .open: "打开链接或文件"
        case .rename: "重命名"
        case .edit: "编辑文本"
        case .newText: "新建文本"
        case .delete: "删除条目"
        case .undo: "撤销删除"
        case .search: "搜索"
        case .filters: "展开全部筛选"
        case .newPinboard: "新建 Pinboard"
        case .nextPinboard: "下一个 Pinboard"
        case .previousPinboard: "上一个 Pinboard"
        case .pause: "暂停 / 恢复捕获"
        case .settings: "打开设置"
        case .quit: "退出 Paste Clone"
        case .jumpHistory: "跳回历史位置"
        case .stackPasteAll: "Paste Stack 全部粘贴"
        }
    }

    var defaultBinding: ShortcutBinding {
        switch self {
        case .close:
            ShortcutBinding(keyCode: 53, modifierFlags: 0, keyLabel: "Esc")
        case .selectFirst:
            ShortcutBinding(keyCode: 126, modifierFlags: 1 << 20, keyLabel: "↑")
        case .selectLast:
            ShortcutBinding(keyCode: 125, modifierFlags: 1 << 20, keyLabel: "↓")
        case .selectAll:
            ShortcutBinding(keyCode: 0, modifierFlags: 1 << 20, keyLabel: "A")
        case .paste:
            ShortcutBinding(keyCode: 36, modifierFlags: 0, keyLabel: "Return")
        case .pastePlainText:
            ShortcutBinding(keyCode: 36, modifierFlags: 1 << 17, keyLabel: "Return")
        case .copy:
            ShortcutBinding(keyCode: 8, modifierFlags: 1 << 20, keyLabel: "C")
        case .quickLook:
            ShortcutBinding(keyCode: 49, modifierFlags: 0, keyLabel: "Space")
        case .open:
            ShortcutBinding(keyCode: 31, modifierFlags: 1 << 20, keyLabel: "O")
        case .rename:
            ShortcutBinding(keyCode: 15, modifierFlags: 1 << 20, keyLabel: "R")
        case .edit:
            ShortcutBinding(keyCode: 14, modifierFlags: 1 << 20, keyLabel: "E")
        case .newText:
            ShortcutBinding(keyCode: 45, modifierFlags: 1 << 20, keyLabel: "N")
        case .delete:
            ShortcutBinding(keyCode: 51, modifierFlags: 0, keyLabel: "Delete")
        case .undo:
            ShortcutBinding(keyCode: 6, modifierFlags: 1 << 20, keyLabel: "Z")
        case .search:
            ShortcutBinding(keyCode: 3, modifierFlags: 1 << 20, keyLabel: "F")
        case .filters:
            ShortcutBinding(keyCode: 3, modifierFlags: 1 << 20, keyLabel: "F")
        case .newPinboard:
            ShortcutBinding(keyCode: 45, modifierFlags: (1 << 20) | (1 << 17), keyLabel: "N")
        case .nextPinboard:
            ShortcutBinding(keyCode: 124, modifierFlags: 1 << 20, keyLabel: "→")
        case .previousPinboard:
            ShortcutBinding(keyCode: 123, modifierFlags: 1 << 20, keyLabel: "←")
        case .pause:
            ShortcutBinding(keyCode: 17, modifierFlags: 1 << 20, keyLabel: "T")
        case .settings:
            ShortcutBinding(keyCode: 43, modifierFlags: 1 << 20, keyLabel: ",")
        case .quit:
            ShortcutBinding(keyCode: 12, modifierFlags: 1 << 20, keyLabel: "Q")
        case .jumpHistory:
            ShortcutBinding(keyCode: 5, modifierFlags: 1 << 20, keyLabel: "G")
        case .stackPasteAll:
            ShortcutBinding(
                keyCode: 9,
                modifierFlags: (1 << 20) | (1 << 19) | (1 << 18),
                keyLabel: "V"
            )
        }
    }
}

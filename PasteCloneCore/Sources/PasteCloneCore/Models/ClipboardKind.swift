import Foundation

public enum ClipboardKind: String, Codable, CaseIterable, Sendable {
    case text
    case link
    case image
    case file
    case color

    public var displayName: String {
        switch self {
        case .text: "文本"
        case .link: "链接"
        case .image: "图片"
        case .file: "文件"
        case .color: "颜色"
        }
    }

    public var systemImageName: String {
        switch self {
        case .text: "text.alignleft"
        case .link: "link"
        case .image: "photo"
        case .file: "doc"
        case .color: "paintpalette"
        }
    }
}

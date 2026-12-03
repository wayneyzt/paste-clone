import Foundation

public enum ClipboardClassifier {
    public static func classify(_ raw: String?) -> ClipboardKind? {
        guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        if colorHex(from: raw) != nil {
            return .color
        }
        if linkURL(from: raw) != nil {
            return .link
        }
        return .text
    }

    public static func colorHex(from raw: String) -> String? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits: String
        if value.hasPrefix("#") {
            guard value.count == 7 else { return nil }
            digits = String(value.dropFirst())
        } else {
            guard value.count == 6 else { return nil }
            // A bare six-digit number is intentionally kept as text.
            guard value.rangeOfCharacter(from: CharacterSet(charactersIn: "abcdefABCDEF")) != nil else {
                return nil
            }
            digits = value
        }

        guard digits.count == 6,
              digits.allSatisfy({ $0.isHexDigit }) else {
            return nil
        }
        return "#" + digits.lowercased()
    }

    public static func linkURL(from raw: String) -> String? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty,
              !value.contains(where: \.isWhitespace),
              let components = URLComponents(string: value),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host,
              !host.isEmpty else {
            return nil
        }
        return value
    }
}

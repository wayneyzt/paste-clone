import Foundation

public enum SearchTokenizer {
    public static func indexTokens(for text: String) -> String {
        var tokens: [String] = []
        var latinBuffer = ""
        var cjkBuffer = ""

        func flushLatin() {
            guard !latinBuffer.isEmpty else { return }
            let word = latinBuffer
            tokens.append(word)
            let characters = Array(word)
            if characters.count >= 3 {
                for index in 0...(characters.count - 3) {
                    tokens.append(String(characters[index...index + 2]))
                }
            }
            latinBuffer = ""
        }

        func flushCJK() {
            guard !cjkBuffer.isEmpty else { return }
            let characters = Array(cjkBuffer)
            tokens.append(contentsOf: characters.map(String.init))
            if characters.count >= 2 {
                for index in 0...(characters.count - 2) {
                    tokens.append(String(characters[index...index + 1]))
                }
            }
            cjkBuffer = ""
        }

        for character in normalize(text) {
            if isCJK(character) {
                flushLatin()
                cjkBuffer.append(character)
            } else if isWordCharacter(character) {
                flushCJK()
                latinBuffer.append(character)
            } else {
                flushLatin()
                flushCJK()
            }
        }
        flushLatin()
        flushCJK()

        return tokens.joined(separator: " ")
    }

    public static func queryExpression(for text: String) -> String? {
        var groups: [[String]] = []
        var latinBuffer = ""
        var cjkBuffer = ""

        func flushLatin() {
            guard !latinBuffer.isEmpty else { return }
            let characters = Array(latinBuffer)
            if characters.count <= 2 {
                groups.append([latinBuffer + "*"])
            } else {
                var trigrams: [String] = []
                for index in 0...(characters.count - 3) {
                    trigrams.append(String(characters[index...index + 2]))
                }
                if !trigrams.isEmpty {
                    groups.append(unique(trigrams))
                }
            }
            latinBuffer = ""
        }

        func flushCJK() {
            guard !cjkBuffer.isEmpty else { return }
            let characters = Array(cjkBuffer)
            if characters.count == 1 {
                groups.append([String(characters[0])])
            } else {
                var bigrams: [String] = []
                for index in 0...(characters.count - 2) {
                    bigrams.append(String(characters[index...index + 1]))
                }
                groups.append(unique(bigrams))
            }
            cjkBuffer = ""
        }

        for character in normalize(text) {
            if isCJK(character) {
                flushLatin()
                cjkBuffer.append(character)
            } else if isWordCharacter(character) {
                flushCJK()
                latinBuffer.append(character)
            } else {
                flushLatin()
                flushCJK()
            }
        }
        flushLatin()
        flushCJK()

        let clauses = groups
            .filter { !$0.isEmpty }
            .map { "(" + $0.joined(separator: " AND ") + ")" }
        guard !clauses.isEmpty else { return nil }
        return clauses.joined(separator: " AND ")
    }

    private static func normalize(_ text: String) -> [Character] {
        let normalized = text
            .precomposedStringWithCompatibilityMapping
            .folding(
                options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                locale: Locale(identifier: "en_US_POSIX")
            )
        return Array(normalized)
    }

    private static func unique(_ values: [String]) -> [String] {
        var seen: Set<String> = []
        return values.filter { seen.insert($0).inserted }
    }

    private static func isCJK(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first else { return false }
        switch scalar.value {
        case 0x2E80...0x2EFF, // CJK radicals
             0x3040...0x30FF, // Hiragana/Katakana
             0x3400...0x4DBF, // CJK Extension A
             0x4E00...0x9FFF, // CJK Unified Ideographs
             0xAC00...0xD7AF, // Hangul syllables
             0xF900...0xFAFF, // CJK compatibility ideographs
             0x20000...0x2FA1F: // CJK extensions
            return true
        default:
            return false
        }
    }

    private static func isWordCharacter(_ character: Character) -> Bool {
        character.unicodeScalars.allSatisfy { scalar in
            CharacterSet.alphanumerics.contains(scalar) || scalar == "_"
        }
    }
}

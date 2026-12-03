import CryptoKit
import Foundation

public enum ClipboardFingerprint {
    public static func make(for draft: ClipboardCaptureDraft) -> Data {
        var hasher = SHA256()
        update(&hasher, with: draft.kind.rawValue)

        switch draft.kind {
        case .text:
            update(&hasher, with: draft.plainText ?? "")
        case .link:
            update(&hasher, with: draft.url ?? "")
        case .image:
            hasher.update(data: draft.imageData ?? Data())
        case .file:
            update(&hasher, with: String(draft.files.count))
            for file in draft.files {
                update(&hasher, with: file.filename)
                update(&hasher, with: String(file.byteSize))
                hasher.update(data: file.data ?? Data())
            }
        case .color:
            update(&hasher, with: draft.colorHex?.lowercased() ?? "")
        }

        return Data(hasher.finalize())
    }

    private static func update(_ hasher: inout SHA256, with string: String) {
        let data = Data(string.utf8)
        var length = UInt64(data.count)
        withUnsafeBytes(of: &length) { hasher.update(bufferPointer: $0) }
        hasher.update(data: data)
    }
}

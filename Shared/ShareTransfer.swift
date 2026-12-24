import Foundation

enum ShareTransfer {
    static let urlScheme = "smbuploader"
    static let importHost = "import-share"
    static let openPhotosHost = "open-photos"

    static let importURL = URL(string: "\(urlScheme)://\(importHost)")!
    static let openPhotosURL = URL(string: "\(urlScheme)://\(openPhotosHost)")!

    // App Group不要で受け渡すためのカスタムUTI（Universal Clipboard同期対象外）
    static let manifestUTI = "io.github.ari20260322.smbuploader.share-manifest"
    static let fileDataUTI = "io.github.ari20260322.smbuploader.share-file-data"

    // Share Extensionのメモリ上限(~120MB)およびPasteboard転送上限への安全ガード
    static let maxSingleFileBytes: Int64 = 50 * 1024 * 1024
    static let maxTotalBytes: Int64 = 80 * 1024 * 1024
    static let pasteboardExpirationSeconds: TimeInterval = 600

    static let lastImportedShareIdKey = "smb_last_imported_share_id"

    private static let invalidCharSet: CharacterSet = {
        var set = CharacterSet(charactersIn: "\\/:*?\"<>|")
        set.formUnion(.controlCharacters)
        return set
    }()

    static func sanitizeFileName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let scalars = trimmed.unicodeScalars.map { scalar -> String in
            invalidCharSet.contains(scalar) ? "_" : String(scalar)
        }
        let cleaned = scalars.joined()
        if cleaned.isEmpty || cleaned == "." || cleaned == ".." {
            return "item_\(Int(Date().timeIntervalSince1970 * 1000))"
        }
        return cleaned
    }

    static func formatBytes(_ bytes: Int64) -> String {
        if bytes < 1024 { return "\(bytes) B" }
        let kb = Double(bytes) / 1024.0
        if kb < 1024.0 { return String(format: "%.1f KB", kb) }
        let mb = kb / 1024.0
        return String(format: "%.1f MB", mb)
    }
}

struct ShareManifestFile: Codable, Equatable {
    let name: String
    let sizeBytes: Int64
}

struct ShareManifest: Codable, Equatable {
    let version: Int
    let id: String
    let createdAtMillis: Int64
    let files: [ShareManifestFile]
}

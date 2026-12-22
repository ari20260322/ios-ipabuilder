import Foundation

enum FileHelpers {
    private static let invalidCharSet: CharacterSet = {
        var set = CharacterSet(charactersIn: "\\/:*?\"<>|")
        set.formUnion(.controlCharacters)
        return set
    }()

    private static let hiddenExactNames: Set<String> = [
        "thumbs.db",
        "ehthumbs.db",
        "ehthumbs_vista.db",
        "desktop.ini",
        "$recycle.bin",
        "system volume information"
    ]

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ja_JP")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy/MM/dd HH:mm"
        return f
    }()

    static func isHiddenOrSystemName(_ name: String) -> Bool {
        if name.isEmpty || name == "." || name == ".." { return true }
        if name.hasPrefix(".") || name.hasPrefix("~$") || name.hasPrefix("$") || name.hasSuffix("$") {
            return true
        }
        return hiddenExactNames.contains(name.lowercased())
    }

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

    static func validateFolderName(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "." || trimmed == ".." {
            return nil
        }
        if trimmed.unicodeScalars.contains(where: { invalidCharSet.contains($0) }) {
            return nil
        }
        return trimmed
    }

    static func splitFileName(_ fileName: String) -> (stem: String, ext: String) {
        if let dotIndex = fileName.lastIndex(of: "."),
           dotIndex > fileName.startIndex,
           dotIndex < fileName.index(before: fileName.endIndex) {
            return (String(fileName[..<dotIndex]), String(fileName[dotIndex...]))
        }
        return (fileName, "")
    }

    static func resolveUniqueName(existingNames: Set<String>, baseName: String) -> String {
        let lowerExisting = Set(existingNames.map { $0.lowercased() })
        if !lowerExisting.contains(baseName.lowercased()) {
            return baseName
        }
        let parts = splitFileName(baseName)
        var counter = 1
        while counter <= 999 {
            let candidate = "\(parts.stem)_\(counter)\(parts.ext)"
            if !lowerExisting.contains(candidate.lowercased()) {
                return candidate
            }
            counter += 1
        }
        return "\(parts.stem)_\(Int(Date().timeIntervalSince1970 * 1000))\(parts.ext)"
    }

    static func formatDateTime(_ millis: Int64) -> String {
        if millis <= 0 { return "--/--/-- --:--" }
        let date = Date(timeIntervalSince1970: TimeInterval(millis) / 1000.0)
        return dateFormatter.string(from: date)
    }

    static func formatFileSize(_ bytes: Int64) -> String {
        if bytes < 0 { return "不明" }
        if bytes < 1024 { return "\(bytes) B" }
        let kb = Double(bytes) / 1024.0
        if kb < 1024.0 { return String(format: "%.1f KB", kb) }
        let mb = kb / 1024.0
        if mb < 1024.0 { return String(format: "%.1f MB", mb) }
        let gb = mb / 1024.0
        return String(format: "%.2f GB", gb)
    }

    static func normalizePath(_ path: String) -> String {
        path
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\", with: "/")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }
}

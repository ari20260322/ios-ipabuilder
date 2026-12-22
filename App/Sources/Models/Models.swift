import Foundation

struct SmbConnectionConfig: Equatable {
    var host: String
    var share: String
    var initialPath: String
    var username: String
    var password: String
    var domain: String
    var isGuest: Bool
    var allowSmb1: Bool

    var normalizedInitialPath: String {
        initialPath
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\", with: "/")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    func fullDisplayPath(relativePath: String? = nil) -> String {
        let rel = (relativePath ?? normalizedInitialPath)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if share.isEmpty {
            return host
        }
        if rel.isEmpty {
            return "\(host) / \(share)"
        }
        return "\(host) / \(share) / \(rel.replacingOccurrences(of: "/", with: " / "))"
    }
}

struct SmbEntry: Identifiable, Equatable {
    var id: String { "\(share)|\(relativePath)|\(isDirectory)|\(name)" }
    let name: String
    let share: String
    let relativePath: String
    let isDirectory: Bool
    let lastModifiedMillis: Int64
    let sizeBytes: Int64
    var parentDisplayPath: String = ""
    var isShareRoot: Bool = false
}

struct DiscoveredServer: Identifiable, Equatable {
    var id: String { host }
    let host: String
    let displayName: String
    let source: String
}

struct BreadcrumbItem: Identifiable, Equatable {
    var id: String { "\(share)|\(relativePath)|\(label)" }
    let label: String
    let share: String
    let relativePath: String
}

enum SortField: String, Codable {
    case date = "DATE"
    case name = "NAME"
}

enum SearchScope: String {
    case current
    case all
}

struct SortOption: Equatable {
    var field: SortField = .date
    var ascending: Bool = false
}

struct UploadProgress: Equatable {
    let currentIndex: Int
    let totalCount: Int
    let currentFileName: String

    var fraction: Double {
        guard totalCount > 0 else { return 0 }
        return min(1.0, Double(currentIndex) / Double(totalCount))
    }
}

struct PendingLocalFile: Identifiable, Equatable {
    let id = UUID()
    let fileURL: URL
    let displayName: String
    let sizeBytes: Int64
    let cleanupURL: URL?
}

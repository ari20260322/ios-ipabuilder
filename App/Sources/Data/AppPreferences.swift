import Foundation
import Security

final class AppPreferences {
    static let shared = AppPreferences()

    private let defaults = UserDefaults.standard
    private let keychainService = "io.github.ari20260322.smbuploader.creds"
    private let keychainAccount = "smb_password"

    private let keyHost = "smb_host"
    private let keyShare = "smb_share"
    private let keyInitialPath = "smb_initial_path"
    private let keyUsername = "smb_username"
    private let keyDomain = "smb_domain"
    private let keyIsGuest = "smb_is_guest"
    private let keyAllowSmb1 = "smb_allow_smb1"
    private let keySortField = "smb_sort_field"
    private let keySortAsc = "smb_sort_asc"
    private let keyFolderTimestamps = "smb_folder_timestamps"

    func hasConnection() -> Bool {
        guard let host = defaults.string(forKey: keyHost) else { return false }
        return !host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func saveConnection(_ config: SmbConnectionConfig) {
        defaults.set(config.host.trimmingCharacters(in: .whitespacesAndNewlines), forKey: keyHost)
        defaults.set(config.share.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/")), forKey: keyShare)
        defaults.set(config.normalizedInitialPath, forKey: keyInitialPath)
        defaults.set(config.username.trimmingCharacters(in: .whitespacesAndNewlines), forKey: keyUsername)
        defaults.set(config.domain.trimmingCharacters(in: .whitespacesAndNewlines), forKey: keyDomain)
        defaults.set(config.isGuest, forKey: keyIsGuest)
        defaults.set(config.allowSmb1, forKey: keyAllowSmb1)
        savePassword(config.password)
    }

    func loadConnection() -> SmbConnectionConfig? {
        let host = (defaults.string(forKey: keyHost) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if host.isEmpty { return nil }
        return SmbConnectionConfig(
            host: host,
            share: defaults.string(forKey: keyShare) ?? "",
            initialPath: defaults.string(forKey: keyInitialPath) ?? "",
            username: defaults.string(forKey: keyUsername) ?? "",
            password: loadPassword(),
            domain: defaults.string(forKey: keyDomain) ?? "",
            isGuest: defaults.bool(forKey: keyIsGuest),
            allowSmb1: defaults.bool(forKey: keyAllowSmb1)
        )
    }

    func saveSortOption(_ option: SortOption) {
        defaults.set(option.field.rawValue, forKey: keySortField)
        defaults.set(option.ascending, forKey: keySortAsc)
    }

    func loadSortOption() -> SortOption {
        let rawField = defaults.string(forKey: keySortField) ?? SortField.date.rawValue
        let field = SortField(rawValue: rawField) ?? .date
        let asc = defaults.bool(forKey: keySortAsc)
        return SortOption(field: field, ascending: asc)
    }

    func recordFolderTimestamp(host: String, share: String, relativePath: String, millis: Int64) {
        var map = (defaults.dictionary(forKey: keyFolderTimestamps) as? [String: Int64]) ?? [:]
        let key = "\(host)/\(share)/\(FileHelpers.normalizePath(relativePath))"
        map[key] = millis
        defaults.set(map, forKey: keyFolderTimestamps)
    }

    func getFolderTimestamp(host: String, share: String, relativePath: String) -> Int64 {
        let map = defaults.dictionary(forKey: keyFolderTimestamps) as? [String: Int64]
        let key = "\(host)/\(share)/\(FileHelpers.normalizePath(relativePath))"
        return map?[key] ?? 0
    }

    private func savePassword(_ password: String) {
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount
        ]
        SecItemDelete(baseQuery as CFDictionary)
        guard !password.isEmpty, let data = password.data(using: .utf8) else { return }
        var addQuery = baseQuery
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(addQuery as CFDictionary, nil)
    }

    private func loadPassword() -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let str = String(data: data, encoding: .utf8) else {
            return ""
        }
        return str
    }
}

import Foundation

actor SmbRepository {
    private var compatHosts: Set<String> = []

    private static func hostKey(for config: SmbConnectionConfig) -> String {
        config.host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func options(for config: SmbConnectionConfig) -> SmbTransportOptions {
        compatHosts.contains(Self.hostKey(for: config)) ? .compatibility : .standard
    }

    private static func withClient<T>(
        config: SmbConnectionConfig,
        options: SmbTransportOptions,
        operation: (SmbClient) throws -> T
    ) throws -> T {
        let primary = SmbClient(options: options)
        defer { primary.disconnect() }
        do {
            try primary.connectAndAuthenticate(config: config, forceGuest: config.isGuest)
            return try operation(primary)
        } catch SmbError.authFailed {
            if !config.isGuest {
                let guest = SmbClient(options: options)
                defer { guest.disconnect() }
                // ゲストでも入れない場合は、元のログイン失敗を表示する
                do {
                    try guest.connectAndAuthenticate(config: config, forceGuest: true)
                    return try operation(guest)
                } catch {
                    throw SmbError.authFailed
                }
            }
            throw SmbError.authFailed
        }
    }

    private static func withClientAsync<T>(
        config: SmbConnectionConfig,
        options: SmbTransportOptions,
        operation: (SmbClient) async throws -> T
    ) async throws -> T {
        let primary = SmbClient(options: options)
        defer { primary.disconnect() }
        do {
            try primary.connectAndAuthenticate(config: config, forceGuest: config.isGuest)
            return try await operation(primary)
        } catch SmbError.authFailed {
            if !config.isGuest {
                let guest = SmbClient(options: options)
                defer { guest.disconnect() }
                // ゲストでも入れない場合は、元のログイン失敗を表示する
                do {
                    try guest.connectAndAuthenticate(config: config, forceGuest: true)
                    return try await operation(guest)
                } catch {
                    throw SmbError.authFailed
                }
            }
            throw SmbError.authFailed
        }
    }

    func listShares(config: SmbConnectionConfig) async throws -> [SmbEntry] {
        let opts = options(for: config)
        return try await Task.detached(priority: .userInitiated) {
            try SmbRepository.withClient(config: config, options: opts) { client in
                try client.listShares()
            }
        }.value
    }

    func listDirectory(
        config: SmbConnectionConfig,
        share: String,
        relativePath: String
    ) async throws -> [SmbEntry] {
        if share.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return try await listShares(config: config)
        }
        let key = Self.hostKey(for: config)
        let startedInCompat = compatHosts.contains(key)
        let initialOptions: SmbTransportOptions = startedInCompat ? .compatibility : .standard

        do {
            return try await Task.detached(priority: .userInitiated) {
                try SmbRepository.withClient(config: config, options: initialOptions) { client in
                    try client.listDirectory(share: share, relativePath: relativePath)
                }
            }.value
        } catch {
            if Task.isCancelled || error is CancellationError {
                throw error
            }
            guard let smbError = error as? SmbError, smbError.isRetryableTransportError else {
                if startedInCompat {
                    compatHosts.remove(key)
                }
                throw error
            }

            // 既に互換モードキャッシュで実行して失敗した場合はキャッシュを破棄してそのままエラーを返す
            if startedInCompat {
                compatHosts.remove(key)
                throw smbError
            }

            // 通信・応答読み取り系エラー時のみ、互換モード(SMB2.0.2 / 任意署名なし / 小バッファ / 延長タイムアウト)で1回リトライ
            do {
                let entries = try await Task.detached(priority: .userInitiated) {
                    try SmbRepository.withClient(config: config, options: .compatibility) { client in
                        try client.listDirectory(share: share, relativePath: relativePath)
                    }
                }.value
                compatHosts.insert(key)
                return entries
            } catch {
                compatHosts.remove(key)
                if Task.isCancelled || error is CancellationError {
                    throw error
                }
                if let retrySmbError = error as? SmbError {
                    throw retrySmbError.withCompatRetryNote(initialError: smbError)
                }
                throw error
            }
        }
    }

    func searchEntries(
        config: SmbConnectionConfig,
        share: String,
        startPath: String,
        query: String,
        recursive: Bool,
        maxResults: Int = 200,
        maxDepth: Int = 6
    ) async throws -> [SmbEntry] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if needle.isEmpty { return [] }
        if !recursive {
            let items = try await listDirectory(config: config, share: share, relativePath: startPath)
            return items.filter { $0.name.lowercased().contains(needle) }
        }

        let opts = options(for: config)
        return try await Task.detached(priority: .userInitiated) {
            try SmbRepository.withClient(config: config, options: opts) { client in
                let targetShares: [String]
                if share.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    targetShares = try client.listShares().map { $0.name }
                } else {
                    targetShares = [share]
                }

                var results: [SmbEntry] = []
                for s in targetShares {
                    if Task.isCancelled || results.count >= maxResults { break }
                    try client.treeConnect(share: s)
                    defer { try? client.treeDisconnect() }
                    let rootRel = share.isEmpty ? "" : FileHelpers.normalizePath(startPath)
                    SmbRepository.searchRecursive(
                        client: client,
                        share: s,
                        currentPath: rootRel,
                        needle: needle,
                        depth: 0,
                        maxDepth: maxDepth,
                        maxResults: maxResults,
                        out: &results
                    )
                }
                return results
            }
        }.value
    }

    private static func searchRecursive(
        client: SmbClient,
        share: String,
        currentPath: String,
        needle: String,
        depth: Int,
        maxDepth: Int,
        maxResults: Int,
        out: inout [SmbEntry]
    ) {
        if Task.isCancelled || depth > maxDepth || out.count >= maxResults { return }
        let children: [SmbEntry]
        do {
            children = try client.listDirectoryConnected(share: share, relativePath: currentPath)
        } catch {
            return
        }

        let parentDisplay = currentPath.isEmpty
            ? share
            : "\(share) / \(currentPath.replacingOccurrences(of: "/", with: " / "))"

        for child in children {
            if Task.isCancelled || out.count >= maxResults { break }
            if child.name.lowercased().contains(needle) {
                var matched = child
                matched.parentDisplayPath = parentDisplay
                out.append(matched)
            }
            if child.isDirectory && depth < maxDepth && out.count < maxResults {
                searchRecursive(
                    client: client,
                    share: share,
                    currentPath: child.relativePath,
                    needle: needle,
                    depth: depth + 1,
                    maxDepth: maxDepth,
                    maxResults: maxResults,
                    out: &out
                )
            }
        }
    }

    func createFolder(
        config: SmbConnectionConfig,
        share: String,
        parentRelativePath: String,
        folderName: String
    ) async throws -> String {
        let opts = options(for: config)
        return try await Task.detached(priority: .userInitiated) {
            try SmbRepository.withClient(config: config, options: opts) { client in
                try client.createFolder(share: share, parentRelativePath: parentRelativePath, folderName: folderName)
            }
        }.value
    }

    func uploadFiles(
        config: SmbConnectionConfig,
        share: String,
        relativePath: String,
        files: [PendingLocalFile],
        onProgress: @MainActor @escaping (UploadProgress) -> Void
    ) async throws -> Int {
        guard !share.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw SmbError.noShareSelected
        }
        let opts = options(for: config)
        return try await Task.detached(priority: .userInitiated) {
            try await SmbRepository.withClientAsync(config: config, options: opts) { client in
                try client.treeConnect(share: share)
                defer { try? client.treeDisconnect() }

                var uploaded = 0
                let total = files.count
                for (index, item) in files.enumerated() {
                    if Task.isCancelled { break }
                    let uniqueName = try client.resolveUniqueNameConnected(
                        parentRelativePath: relativePath,
                        baseName: item.displayName
                    )
                    let progress = UploadProgress(
                        currentIndex: index + 1,
                        totalCount: total,
                        currentFileName: uniqueName
                    )
                    await MainActor.run { onProgress(progress) }

                    try client.uploadFileConnected(
                        localURL: item.fileURL,
                        parentRelativePath: relativePath,
                        targetName: uniqueName
                    )
                    uploaded += 1
                }
                return uploaded
            }
        }.value
    }
}

import Foundation
import SwiftUI
import Combine
import UIKit

@MainActor
final class AppViewModel: ObservableObject {
    @Published var config: SmbConnectionConfig?
    @Published var currentShare: String = ""
    @Published var currentPath: String = ""
    @Published var rawEntries: [SmbEntry] = []
    @Published var displayedEntries: [SmbEntry] = []
    @Published var sortOption: SortOption
    @Published var searchInput: String = ""
    @Published var activeQuery: String = ""
    @Published var searchScope: SearchScope = .current
    @Published var isLoading: Bool = false
    @Published var errorMessage: String = ""
    @Published var uploadProgress: UploadProgress? = nil
    @Published var isUploading: Bool = false
    @Published var pendingShareFiles: [PendingLocalFile] = []
    @Published var toastMessage: String? = nil
    @Published var showSetup: Bool = false

    // Dialog states
    @Published var showFabMenu: Bool = false
    @Published var showNewFolderDialog: Bool = false
    @Published var selectedFileInfo: SmbEntry? = nil
    @Published var showDocumentPicker: Bool = false
    @Published var showPhotoPicker: Bool = false

    private let prefs = AppPreferences.shared
    private let repo = SmbRepository()
    private var loadTask: Task<Void, Never>?
    private var searchDebounceTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var incomingBatchToastTask: Task<Void, Never>?
    private var incomingBatchAddedCount: Int = 0
    private var incomingBatchFailedCount: Int = 0
    private var incomingBatchLastName: String = ""
    private var recentlyHandledURLs: [String: Date] = [:]

    var isConfigured: Bool {
        config != nil && !(config?.host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    var breadcrumbs: [BreadcrumbItem] {
        guard let cfg = config else { return [] }
        var list: [BreadcrumbItem] = [
            BreadcrumbItem(label: cfg.host, share: "", relativePath: "")
        ]
        if !currentShare.isEmpty {
            list.append(BreadcrumbItem(label: currentShare, share: currentShare, relativePath: ""))
            let parts = FileHelpers.normalizePath(currentPath)
                .split(separator: "/")
                .map(String.init)
            var acc = ""
            for p in parts {
                acc = acc.isEmpty ? p : "\(acc)/\(p)"
                list.append(BreadcrumbItem(label: p, share: currentShare, relativePath: acc))
            }
        }
        return list
    }

    var emptyStateMessage: String {
        if !isConfigured {
            return "SMBサーバーの接続設定を行ってください。"
        }
        if !activeQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "一致するファイル・フォルダがありません。"
        }
        return "アイテムがありません"
    }

    init() {
        sortOption = AppPreferences.shared.loadSortOption()
        applyConfigAndReload()
    }

    func applyConfigAndReload() {
        config = prefs.loadConnection()
        if let cfg = config {
            currentShare = cfg.share.trimmingCharacters(in: .whitespacesAndNewlines)
            currentPath = cfg.normalizedInitialPath
            errorMessage = ""
            reloadCurrent()
        } else {
            currentShare = ""
            currentPath = ""
            rawEntries = []
            displayedEntries = []
            errorMessage = ""
        }
    }

    func saveConfigAndReload(_ newConfig: SmbConnectionConfig) {
        prefs.saveConnection(newConfig)
        showSetup = false
        clearSearchSilent()
        applyConfigAndReload()
    }

    func navigateToBreadcrumb(_ crumb: BreadcrumbItem) {
        clearSearchSilent()
        currentShare = crumb.share
        currentPath = crumb.relativePath
        errorMessage = ""
        reloadCurrent()
    }

    func onEntryTapped(_ entry: SmbEntry) {
        if entry.isDirectory {
            clearSearchSilent()
            if entry.isShareRoot {
                currentShare = entry.name
                currentPath = ""
            } else {
                currentShare = entry.share
                currentPath = entry.relativePath
            }
            errorMessage = ""
            reloadCurrent()
        } else {
            selectedFileInfo = entry
        }
    }

    func onSortFieldTapped(_ field: SortField) {
        if sortOption.field == field {
            sortOption.ascending.toggle()
        } else {
            sortOption = SortOption(field: field, ascending: field == .name)
        }
        prefs.saveSortOption(sortOption)
        applySorting()
    }

    func onSearchInputChanged(_ newValue: String) {
        searchDebounceTask?.cancel()
        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            activeQuery = ""
            reloadCurrent()
            return
        }
        searchDebounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled, let self = self else { return }
            self.activeQuery = trimmed
            self.executeSearch()
        }
    }

    func triggerImmediateSearch() {
        searchDebounceTask?.cancel()
        let trimmed = searchInput.trimmingCharacters(in: .whitespacesAndNewlines)
        activeQuery = trimmed
        if trimmed.isEmpty {
            reloadCurrent()
        } else {
            executeSearch()
        }
    }

    func clearSearch() {
        searchDebounceTask?.cancel()
        searchInput = ""
        activeQuery = ""
        reloadCurrent()
    }

    private func clearSearchSilent() {
        searchDebounceTask?.cancel()
        searchInput = ""
        activeQuery = ""
    }

    func onScopeChanged(_ scope: SearchScope) {
        searchScope = scope
        if !activeQuery.isEmpty {
            executeSearch()
        }
    }

    func reloadCurrent() {
        guard let cfg = config else { return }
        if !activeQuery.isEmpty {
            executeSearch()
            return
        }
        loadTask?.cancel()
        isLoading = true
        errorMessage = ""

        let targetShare = currentShare
        let targetPath = currentPath

        loadTask = Task { [weak self] in
            guard let self = self else { return }
            do {
                var items = try await self.repo.listDirectory(
                    config: cfg,
                    share: targetShare,
                    relativePath: targetPath
                )
                guard !Task.isCancelled else { return }
                // Apply recorded local folder creation timestamps when server returns 0
                items = items.map { item in
                    if item.isDirectory && item.lastModifiedMillis <= 0 && !item.isShareRoot {
                        let ts = self.prefs.getFolderTimestamp(host: cfg.host, share: item.share, relativePath: item.relativePath)
                        if ts > 0 {
                            return SmbEntry(
                                name: item.name,
                                share: item.share,
                                relativePath: item.relativePath,
                                isDirectory: true,
                                lastModifiedMillis: ts,
                                sizeBytes: 0,
                                parentDisplayPath: item.parentDisplayPath,
                                isShareRoot: item.isShareRoot
                            )
                        }
                    }
                    return item
                }
                self.rawEntries = items
                self.applySorting()
                self.isLoading = false
            } catch is CancellationError {
                self.isLoading = false
            } catch {
                guard !Task.isCancelled else { return }
                self.rawEntries = []
                self.displayedEntries = []
                self.errorMessage = "一覧の取得に失敗しました：\(error.localizedDescription)"
                self.isLoading = false
            }
        }
    }

    func refreshAsync() async {
        reloadCurrent()
        while isLoading {
            try? await Task.sleep(nanoseconds: 80_000_000)
        }
    }

    private func executeSearch() {
        guard let cfg = config else { return }
        let query = activeQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            reloadCurrent()
            return
        }

        loadTask?.cancel()
        isLoading = true
        errorMessage = ""
        let recursive = (searchScope == .all)
        let targetShare = currentShare
        let targetPath = currentPath

        loadTask = Task { [weak self] in
            guard let self = self else { return }
            do {
                let items = try await self.repo.searchEntries(
                    config: cfg,
                    share: targetShare,
                    startPath: targetPath,
                    query: query,
                    recursive: recursive
                )
                guard !Task.isCancelled else { return }
                self.rawEntries = items
                self.applySorting()
                self.isLoading = false
            } catch is CancellationError {
                self.isLoading = false
            } catch {
                guard !Task.isCancelled else { return }
                self.rawEntries = []
                self.displayedEntries = []
                self.errorMessage = "検索に失敗しました：\(error.localizedDescription)"
                self.isLoading = false
            }
        }
    }

    private func applySorting() {
        let field = sortOption.field
        let asc = sortOption.ascending
        displayedEntries = rawEntries.sorted { a, b in
            if a.isDirectory != b.isDirectory {
                return a.isDirectory
            }
            if field == .date && a.lastModifiedMillis != b.lastModifiedMillis {
                return asc ? (a.lastModifiedMillis < b.lastModifiedMillis) : (a.lastModifiedMillis > b.lastModifiedMillis)
            }
            let cmp = a.name.localizedStandardCompare(b.name)
            if cmp != .orderedSame {
                return asc ? (cmp == .orderedAscending) : (cmp == .orderedDescending)
            }
            return a.name < b.name
        }
    }

    func onFabTapped() {
        if currentShare.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            showToast("先に共有フォルダを開いてください。")
            return
        }
        showFabMenu = true
    }

    func createFolder(name: String) {
        guard let cfg = config else { return }
        guard let validated = FileHelpers.validateFolderName(name) else {
            showToast("使用できないフォルダ名です。")
            return
        }
        guard !currentShare.isEmpty else {
            showToast("先に共有フォルダを開いてください。")
            return
        }

        showNewFolderDialog = false
        isLoading = true
        let share = currentShare
        let parent = currentPath

        Task { [weak self] in
            guard let self = self else { return }
            do {
                let newRel = try await self.repo.createFolder(
                    config: cfg,
                    share: share,
                    parentRelativePath: parent,
                    folderName: validated
                )
                let nowMillis = Int64(Date().timeIntervalSince1970 * 1000)
                self.prefs.recordFolderTimestamp(host: cfg.host, share: share, relativePath: newRel, millis: nowMillis)
                self.showToast("フォルダを作成しました。")
                self.reloadCurrent()
            } catch {
                self.isLoading = false
                self.errorMessage = "フォルダの作成に失敗しました：\(error.localizedDescription)"
            }
        }
    }

    func uploadPendingSharedFiles() {
        let files = pendingShareFiles
        guard !files.isEmpty else { return }
        uploadFiles(files, fromShare: true)
    }

    func uploadFiles(_ files: [PendingLocalFile], fromShare: Bool) {
        guard let cfg = config else { return }
        guard !currentShare.isEmpty else {
            showToast("先に共有フォルダを開いてください。")
            return
        }
        guard !isUploading, !files.isEmpty else { return }

        isUploading = true
        errorMessage = ""
        uploadProgress = UploadProgress(currentIndex: 1, totalCount: files.count, currentFileName: files[0].displayName)
        let targetShare = currentShare
        let targetPath = currentPath

        Task { [weak self] in
            guard let self = self else { return }
            do {
                let count = try await self.repo.uploadFiles(
                    config: cfg,
                    share: targetShare,
                    relativePath: targetPath,
                    files: files
                ) { progress in
                    self.uploadProgress = progress
                }
                self.cleanupTempFiles(files)
                self.isUploading = false
                self.uploadProgress = nil
                if fromShare {
                    let uploadedIds = Set(files.map { $0.id })
                    self.pendingShareFiles.removeAll { uploadedIds.contains($0.id) }
                }
                self.showToast("\(count)件をアップロードしました。")
                self.reloadCurrent()
            } catch {
                if !fromShare {
                    self.cleanupTempFiles(files)
                }
                self.isUploading = false
                self.uploadProgress = nil
                self.errorMessage = "アップロードに失敗しました：\(error.localizedDescription)"
            }
        }
    }

    func cancelPendingShare() {
        cleanupTempFiles(pendingShareFiles)
        pendingShareFiles = []
    }

    func handleAppDidBecomeActive() {
        drainDocumentsInboxIfNeeded()
        importFromPasteboardIfAvailable(explicitTrigger: false)
    }

    func handleIncomingURL(_ url: URL) {
        if url.isFileURL {
            guard !wasRecentlyHandled(url) else { return }
            if let staged = stageIncomingFile(url: url) {
                pendingShareFiles.append(staged)
                recordIncomingBatch(added: 1, failed: 0, lastName: staged.displayName)
            } else {
                recordIncomingBatch(added: 0, failed: 1, lastName: "")
            }
            // 一度に複数ファイルがDocuments/Inboxへ落ちた場合もまとめて回収
            drainDocumentsInboxIfNeeded()
            return
        }

        guard url.scheme?.lowercased() == ShareTransfer.urlScheme else { return }
        let host = url.host?.lowercased() ?? ""
        if host == ShareTransfer.importHost {
            importFromPasteboardIfAvailable(explicitTrigger: true)
        } else if host == ShareTransfer.openPhotosHost {
            if !isConfigured {
                showSetup = true
                showToast("先にSMBサーバーの接続設定を行ってください。")
            } else if currentShare.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                showToast("先に共有フォルダを開いてから写真・ビデオを選択してください。")
            } else {
                showPhotoPicker = true
            }
        } else if !isConfigured {
            showSetup = true
        }
    }

    private func wasRecentlyHandled(_ url: URL) -> Bool {
        let now = Date()
        recentlyHandledURLs = recentlyHandledURLs.filter { now.timeIntervalSince($0.value) < 3.0 }
        let key = url.standardizedFileURL.path
        if recentlyHandledURLs[key] != nil {
            return true
        }
        recentlyHandledURLs[key] = now
        return false
    }

    private func drainDocumentsInboxIfNeeded() {
        let fm = FileManager.default
        guard let docsURL = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let inboxURL = docsURL.appendingPathComponent("Inbox", isDirectory: true)
        guard let items = try? fm.contentsOfDirectory(
            at: inboxURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ), !items.isEmpty else {
            return
        }

        let sorted = items.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
        var added = 0
        var failed = 0
        var lastName = ""
        for itemURL in sorted {
            let isDir = (try? itemURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            guard !isDir else { continue }
            guard !wasRecentlyHandled(itemURL) else { continue }
            if let staged = stageIncomingFile(url: itemURL) {
                pendingShareFiles.append(staged)
                added += 1
                lastName = staged.displayName
            } else {
                failed += 1
            }
        }
        if added > 0 || failed > 0 {
            recordIncomingBatch(added: added, failed: failed, lastName: lastName)
        }
    }

    private func importFromPasteboardIfAvailable(explicitTrigger: Bool) {
        let pasteboard = UIPasteboard.general
        // contains(pasteboardTypes:) はペースト許可バナーを出さずに存在確認できる
        guard pasteboard.contains(pasteboardTypes: [ShareTransfer.manifestUTI]) else {
            if explicitTrigger {
                showToast("共有ファイルが見つかりませんでした。")
            }
            return
        }

        let initialChangeCount = pasteboard.changeCount
        guard let manifestData = pasteboard.data(
            forPasteboardType: ShareTransfer.manifestUTI,
            inItemSet: IndexSet(integer: 0)
        )?.first,
              let manifest = try? JSONDecoder().decode(ShareManifest.self, from: manifestData) else {
            if explicitTrigger {
                showToast("共有データの読み込みに失敗しました。")
            }
            return
        }

        let defaults = UserDefaults.standard
        if defaults.string(forKey: ShareTransfer.lastImportedShareIdKey) == manifest.id {
            return
        }

        let fm = FileManager.default
        var addedFiles: [PendingLocalFile] = []
        var failedCount = 0

        for (idx, meta) in manifest.files.enumerated() {
            let itemIndex = idx + 1
            guard itemIndex < pasteboard.numberOfItems else {
                failedCount += 1
                continue
            }
            var staged: PendingLocalFile?
            autoreleasepool {
                guard let data = pasteboard.data(
                    forPasteboardType: ShareTransfer.fileDataUTI,
                    inItemSet: IndexSet(integer: itemIndex)
                )?.first else {
                    return
                }
                let stagingDir = fm.temporaryDirectory.appendingPathComponent("smb_share_\(UUID().uuidString)", isDirectory: true)
                let sanitized = FileHelpers.sanitizeFileName(meta.name)
                let dst = stagingDir.appendingPathComponent(sanitized)
                do {
                    try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
                    try data.write(to: dst, options: .atomic)
                    staged = PendingLocalFile(
                        fileURL: dst,
                        displayName: sanitized,
                        sizeBytes: Int64(data.count),
                        cleanupURL: stagingDir
                    )
                } catch {
                    try? fm.removeItem(at: stagingDir)
                }
            }
            if let staged = staged {
                addedFiles.append(staged)
            } else {
                failedCount += 1
            }
        }

        defaults.set(manifest.id, forKey: ShareTransfer.lastImportedShareIdKey)
        if pasteboard.changeCount == initialChangeCount {
            pasteboard.items = []
        }

        if !addedFiles.isEmpty {
            pendingShareFiles.append(contentsOf: addedFiles)
        }
        recordIncomingBatch(
            added: addedFiles.count,
            failed: failedCount,
            lastName: addedFiles.last?.displayName ?? ""
        )
    }

    private func recordIncomingBatch(added: Int, failed: Int, lastName: String) {
        incomingBatchAddedCount += added
        incomingBatchFailedCount += failed
        if !lastName.isEmpty {
            incomingBatchLastName = lastName
        }
        incomingBatchToastTask?.cancel()
        incomingBatchToastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 180_000_000)
            guard !Task.isCancelled, let self = self else { return }
            let okCount = self.incomingBatchAddedCount
            let ngCount = self.incomingBatchFailedCount
            let last = self.incomingBatchLastName
            self.incomingBatchAddedCount = 0
            self.incomingBatchFailedCount = 0
            self.incomingBatchLastName = ""

            if okCount == 1 && ngCount == 0 {
                self.showToast("\(last) を受信しました。")
            } else if okCount > 0 && ngCount == 0 {
                self.showToast("\(okCount)件を受信しました。")
            } else if okCount > 0 && ngCount > 0 {
                self.showToast("\(okCount)件を受信しました（\(ngCount)件失敗）。")
            } else if ngCount > 0 {
                self.showToast("共有ファイルの読み込みに失敗しました。")
            }
        }
    }

    private func isInsideDocumentsInbox(_ url: URL) -> Bool {
        let parent = url.deletingLastPathComponent()
        let grandParent = parent.deletingLastPathComponent()
        return parent.lastPathComponent == "Inbox" && grandParent.lastPathComponent == "Documents"
    }

    private func stageIncomingFile(url: URL) -> PendingLocalFile? {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
        }
        let fm = FileManager.default
        let stagingDir = fm.temporaryDirectory.appendingPathComponent("smb_share_\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
            let originalName = url.lastPathComponent.isEmpty ? "file_\(Int(Date().timeIntervalSince1970))" : url.lastPathComponent
            let sanitized = FileHelpers.sanitizeFileName(originalName)
            let dst = stagingDir.appendingPathComponent(sanitized)

            var copied = false
            var coordError: NSError?
            let coordinator = NSFileCoordinator()
            coordinator.coordinate(readingItemAt: url, options: [], error: &coordError) { readURL in
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: readURL.path, isDirectory: &isDir), !isDir.boolValue else {
                    return
                }
                if (try? fm.copyItem(at: readURL, to: dst)) != nil {
                    copied = true
                }
            }
            if !copied && coordError == nil {
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue {
                    copied = (try? fm.copyItem(at: url, to: dst)) != nil
                }
            }
            guard copied else {
                try? fm.removeItem(at: stagingDir)
                return nil
            }

            if isInsideDocumentsInbox(url) {
                try? fm.removeItem(at: url)
            }
            let attrs = try? fm.attributesOfItem(atPath: dst.path)
            let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
            return PendingLocalFile(fileURL: dst, displayName: sanitized, sizeBytes: size, cleanupURL: stagingDir)
        } catch {
            try? fm.removeItem(at: stagingDir)
            return nil
        }
    }

    private func cleanupTempFiles(_ files: [PendingLocalFile]) {
        let fm = FileManager.default
        for f in files {
            if let dir = f.cleanupURL {
                try? fm.removeItem(at: dir)
            }
        }
    }

    func showToast(_ message: String) {
        toastTask?.cancel()
        withAnimation(.easeInOut(duration: 0.18)) {
            toastMessage = message
        }
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled, let self = self else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                self.toastMessage = nil
            }
        }
    }
}

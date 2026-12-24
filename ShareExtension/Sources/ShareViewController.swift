import UIKit
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
    private struct StagedAttachment {
        let url: URL
        let displayName: String
        let sizeBytes: Int64
    }

    private enum ProcessingResult {
        case success(count: Int)
        case tooLarge(totalBytes: Int64, maxSingleExceeded: Bool)
        case failed(message: String)
    }

    private let cardView = UIView()
    private let titleLabel = UILabel()
    private let messageLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let buttonStack = UIStackView()
    private let primaryButton = UIButton(type: .system)
    private let secondaryButton = UIButton(type: .system)

    private var didStartProcessing = false
    private var primaryAction: (() -> Void)?

    private let brownPrimary = UIColor(red: 0x5D / 255.0, green: 0x40 / 255.0, blue: 0x37 / 255.0, alpha: 1.0)
    private let textPrimary = UIColor(red: 0x2E / 255.0, green: 0x23 / 255.0, blue: 0x1F / 255.0, alpha: 1.0)
    private let textSecondary = UIColor(red: 0x6D / 255.0, green: 0x5B / 255.0, blue: 0x53 / 255.0, alpha: 1.0)
    private let backdropColor = UIColor(red: 0x3E / 255.0, green: 0x27 / 255.0, blue: 0x23 / 255.0, alpha: 0.45)

    override func viewDidLoad() {
        super.viewDidLoad()
        setupUI()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !didStartProcessing else { return }
        didStartProcessing = true
        processIncomingItems()
    }

    private func setupUI() {
        view.backgroundColor = backdropColor

        cardView.backgroundColor = .white
        cardView.layer.cornerRadius = 16
        cardView.layer.masksToBounds = false
        cardView.layer.shadowColor = UIColor.black.cgColor
        cardView.layer.shadowOpacity = 0.24
        cardView.layer.shadowRadius = 20
        cardView.layer.shadowOffset = CGSize(width: 0, height: 10)
        cardView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(cardView)

        titleLabel.text = "SMBアップローダー"
        titleLabel.font = .systemFont(ofSize: 17, weight: .bold)
        titleLabel.textColor = textPrimary
        titleLabel.textAlignment = .center
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        spinner.color = brownPrimary
        spinner.startAnimating()
        spinner.translatesAutoresizingMaskIntoConstraints = false

        messageLabel.text = "共有アイテムを準備しています..."
        messageLabel.font = .systemFont(ofSize: 14)
        messageLabel.textColor = textSecondary
        messageLabel.textAlignment = .center
        messageLabel.numberOfLines = 0
        messageLabel.translatesAutoresizingMaskIntoConstraints = false

        primaryButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        primaryButton.setTitleColor(.white, for: .normal)
        primaryButton.backgroundColor = brownPrimary
        primaryButton.layer.cornerRadius = 8
        primaryButton.contentEdgeInsets = UIEdgeInsets(top: 10, left: 16, bottom: 10, right: 16)
        primaryButton.addTarget(self, action: #selector(onPrimaryTapped), for: .touchUpInside)

        secondaryButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        secondaryButton.setTitleColor(brownPrimary, for: .normal)
        secondaryButton.setTitle("閉じる", for: .normal)
        secondaryButton.contentEdgeInsets = UIEdgeInsets(top: 8, left: 16, bottom: 8, right: 16)
        secondaryButton.addTarget(self, action: #selector(onCloseTapped), for: .touchUpInside)

        buttonStack.axis = .vertical
        buttonStack.spacing = 6
        buttonStack.alignment = .fill
        buttonStack.isHidden = true
        buttonStack.translatesAutoresizingMaskIntoConstraints = false
        buttonStack.addArrangedSubview(primaryButton)
        buttonStack.addArrangedSubview(secondaryButton)

        cardView.addSubview(titleLabel)
        cardView.addSubview(spinner)
        cardView.addSubview(messageLabel)
        cardView.addSubview(buttonStack)

        NSLayoutConstraint.activate([
            cardView.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            cardView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            cardView.widthAnchor.constraint(lessThanOrEqualToConstant: 320),
            cardView.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
            cardView.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -24),
            cardView.widthAnchor.constraint(greaterThanOrEqualToConstant: 260),

            titleLabel.topAnchor.constraint(equalTo: cardView.topAnchor, constant: 20),
            titleLabel.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 20),
            titleLabel.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -20),

            spinner.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 14),
            spinner.centerXAnchor.constraint(equalTo: cardView.centerXAnchor),

            messageLabel.topAnchor.constraint(equalTo: spinner.bottomAnchor, constant: 12),
            messageLabel.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 20),
            messageLabel.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -20),

            buttonStack.topAnchor.constraint(equalTo: messageLabel.bottomAnchor, constant: 16),
            buttonStack.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 20),
            buttonStack.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -20),
            buttonStack.bottomAnchor.constraint(equalTo: cardView.bottomAnchor, constant: -18)
        ])
    }

    @objc private func onPrimaryTapped() {
        primaryAction?()
    }

    @objc private func onCloseTapped() {
        completeExtension()
    }

    private func completeExtension() {
        extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
    }

    private func showState(message: String, primaryTitle: String?, primaryHandler: (() -> Void)?, closeTitle: String = "閉じる") {
        spinner.stopAnimating()
        spinner.isHidden = true
        messageLabel.text = message
        secondaryButton.setTitle(closeTitle, for: .normal)
        if let primaryTitle = primaryTitle, let primaryHandler = primaryHandler {
            primaryButton.setTitle(primaryTitle, for: .normal)
            primaryButton.isHidden = false
            self.primaryAction = primaryHandler
        } else {
            primaryButton.isHidden = true
            self.primaryAction = nil
        }
        buttonStack.isHidden = false
    }

    private func processIncomingItems() {
        let providers = collectProviders()
        guard !providers.isEmpty else {
            showState(
                message: "共有可能なファイルが見つかりませんでした。",
                primaryTitle: nil,
                primaryHandler: nil
            )
            return
        }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let result = self.stageAndTransfer(providers: providers)
            DispatchQueue.main.async {
                self.handleResult(result)
            }
        }
    }

    private func collectProviders() -> [NSItemProvider] {
        guard let items = extensionContext?.inputItems as? [NSExtensionItem] else {
            return []
        }
        var providers: [NSItemProvider] = []
        for item in items {
            if let attachments = item.attachments {
                providers.append(contentsOf: attachments)
            }
        }
        return providers
    }

    private func stageAndTransfer(providers: [NSItemProvider]) -> ProcessingResult {
        let fm = FileManager.default
        let stagingDir = fm.temporaryDirectory.appendingPathComponent("smb_ext_\(UUID().uuidString)", isDirectory: true)
        defer {
            try? fm.removeItem(at: stagingDir)
        }

        do {
            try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        } catch {
            return .failed(message: "一時フォルダの作成に失敗しました。")
        }

        var staged: [StagedAttachment] = []
        var totalBytes: Int64 = 0
        var maxSingleExceeded = false
        let totalCount = providers.count

        for (index, provider) in providers.enumerated() {
            DispatchQueue.main.async { [weak self] in
                self?.messageLabel.text = "共有アイテムを準備中 (\(index + 1)/\(totalCount))..."
            }
            if let item = loadAttachmentSync(provider: provider, index: index, stagingDir: stagingDir) {
                if item.sizeBytes > ShareTransfer.maxSingleFileBytes {
                    maxSingleExceeded = true
                }
                totalBytes += item.sizeBytes
                staged.append(item)
                if maxSingleExceeded || totalBytes > ShareTransfer.maxTotalBytes {
                    return .tooLarge(totalBytes: totalBytes, maxSingleExceeded: maxSingleExceeded)
                }
            }
        }

        guard !staged.isEmpty else {
            return .failed(message: "共有ファイルの読み込みに失敗しました。")
        }

        let manifest = ShareManifest(
            version: 1,
            id: UUID().uuidString,
            createdAtMillis: Int64(Date().timeIntervalSince1970 * 1000),
            files: staged.map { ShareManifestFile(name: $0.displayName, sizeBytes: $0.sizeBytes) }
        )

        guard let manifestData = try? JSONEncoder().encode(manifest) else {
            return .failed(message: "共有データの作成に失敗しました。")
        }

        let pasteboard = UIPasteboard.general
        let expiration = Date().addingTimeInterval(ShareTransfer.pasteboardExpirationSeconds)
        pasteboard.setItems(
            [[ShareTransfer.manifestUTI: manifestData]],
            options: [
                .localOnly: true,
                .expirationDate: expiration
            ]
        )

        for item in staged {
            var written = false
            autoreleasepool {
                if let data = try? Data(contentsOf: item.url, options: .mappedIfSafe) {
                    pasteboard.addItems([[ShareTransfer.fileDataUTI: data]])
                    written = true
                }
            }
            if !written {
                return .failed(message: "共有データの受け渡しに失敗しました。")
            }
        }

        guard pasteboard.numberOfItems == 1 + staged.count else {
            return .failed(message: "一部ファイルの受け渡しに失敗しました。もう一度お試しください。")
        }

        return .success(count: staged.count)
    }

    private func handleResult(_ result: ProcessingResult) {
        switch result {
        case .success(let count):
            openHostApp(url: ShareTransfer.importURL) { [weak self] opened in
                guard let self = self else { return }
                if opened {
                    self.completeExtension()
                } else {
                    self.showState(
                        message: "\(count)件を準備しました。\n下のボタンまたはホーム画面から「SMBアップローダー」を開いて保存先を選んでください。",
                        primaryTitle: "アプリを開く",
                        primaryHandler: { [weak self] in
                            self?.openHostApp(url: ShareTransfer.importURL) { ok in
                                if ok { self?.completeExtension() }
                            }
                        },
                        closeTitle: "完了"
                    )
                }
            }

        case .tooLarge(let totalBytes, let maxSingleExceeded):
            let reason = maxSingleExceeded
                ? "1ファイルあたり上限（50.0 MB）を超えるファイルが含まれています。"
                : "合計サイズ（\(ShareTransfer.formatBytes(totalBytes))）が上限（80.0 MB）を超えています。"
            showState(
                message: "App Group未使用のため、\(reason)\nアプリ内の「＋」→「写真・ビデオから選択」または「ファイルを選択」をご利用ください。",
                primaryTitle: "アプリを開いて選択",
                primaryHandler: { [weak self] in
                    self?.openHostApp(url: ShareTransfer.openPhotosURL) { ok in
                        if ok { self?.completeExtension() }
                    }
                }
            )

        case .failed(let message):
            showState(message: message, primaryTitle: nil, primaryHandler: nil)
        }
    }

    private func loadAttachmentSync(
        provider: NSItemProvider,
        index: Int,
        stagingDir: URL
    ) -> StagedAttachment? {
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            if let staged = loadFileURLItem(provider: provider, index: index, stagingDir: stagingDir) {
                return staged
            }
        }

        guard let typeId = preferredTypeIdentifier(for: provider) else {
            return nil
        }

        if let staged = loadViaFileRepresentation(provider: provider, typeId: typeId, index: index, stagingDir: stagingDir) {
            return staged
        }

        return loadViaDataRepresentation(provider: provider, typeId: typeId, index: index, stagingDir: stagingDir)
    }

    private func preferredTypeIdentifier(for provider: NSItemProvider) -> String? {
        let excluded: Set<String> = [
            UTType.fileURL.identifier,
            "com.apple.live-photo-bundle",
            "public.property-list"
        ]
        let candidates = provider.registeredTypeIdentifiers.filter { !excluded.contains($0) }
        guard !candidates.isEmpty else {
            return provider.registeredTypeIdentifiers.first
        }

        let abstractImages: Set<String> = [UTType.image.identifier, "public.image"]
        if let concreteImage = candidates.first(where: { id in
            guard !abstractImages.contains(id), let ut = UTType(id) else { return false }
            return ut.conforms(to: .image)
        }) {
            return concreteImage
        }

        let abstractMovies: Set<String> = [UTType.movie.identifier, UTType.video.identifier, UTType.audiovisualContent.identifier]
        if let concreteMovie = candidates.first(where: { id in
            guard !abstractMovies.contains(id), let ut = UTType(id) else { return false }
            return ut.conforms(to: .movie) || ut.conforms(to: .video)
        }) {
            return concreteMovie
        }

        if let concreteAudio = candidates.first(where: { id in
            guard id != UTType.audio.identifier, let ut = UTType(id) else { return false }
            return ut.conforms(to: .audio)
        }) {
            return concreteAudio
        }

        if let pdf = candidates.first(where: { $0 == UTType.pdf.identifier }) {
            return pdf
        }

        return candidates.first
    }

    private func loadFileURLItem(
        provider: NSItemProvider,
        index: Int,
        stagingDir: URL
    ) -> StagedAttachment? {
        let sem = DispatchSemaphore(value: 0)
        var result: StagedAttachment?
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { [weak self] item, _ in
            defer { sem.signal() }
            guard let self = self else { return }
            let url: URL?
            if let u = item as? URL {
                url = u
            } else if let ns = item as? NSURL {
                url = ns as URL
            } else if let data = item as? Data,
                      let str = String(data: data, encoding: .utf8) {
                url = URL(string: str.trimmingCharacters(in: .whitespacesAndNewlines))
            } else {
                url = nil
            }
            guard let fileURL = url, fileURL.isFileURL else { return }
            result = self.copyFileSafely(
                sourceURL: fileURL,
                provider: provider,
                typeId: nil,
                index: index,
                stagingDir: stagingDir,
                needsCoordination: true
            )
        }
        sem.wait()
        return result
    }

    private func loadViaFileRepresentation(
        provider: NSItemProvider,
        typeId: String,
        index: Int,
        stagingDir: URL
    ) -> StagedAttachment? {
        let sem = DispatchSemaphore(value: 0)
        var result: StagedAttachment?
        provider.loadFileRepresentation(forTypeIdentifier: typeId) { [weak self] url, _ in
            defer { sem.signal() }
            guard let self = self, let url = url else { return }
            result = self.copyFileSafely(
                sourceURL: url,
                provider: provider,
                typeId: typeId,
                index: index,
                stagingDir: stagingDir,
                needsCoordination: false
            )
        }
        sem.wait()
        return result
    }

    private func loadViaDataRepresentation(
        provider: NSItemProvider,
        typeId: String,
        index: Int,
        stagingDir: URL
    ) -> StagedAttachment? {
        let sem = DispatchSemaphore(value: 0)
        var result: StagedAttachment?
        provider.loadDataRepresentation(forTypeIdentifier: typeId) { [weak self] data, _ in
            defer { sem.signal() }
            guard let self = self, let data = data else { return }
            let ext = UTType(typeId)?.preferredFilenameExtension
            let baseName = self.resolveDisplayName(
                suggestedName: provider.suggestedName,
                urlLastComponent: nil,
                fallbackExt: ext,
                index: index
            )
            let sanitized = ShareTransfer.sanitizeFileName(baseName)
            let dst = stagingDir.appendingPathComponent("\(index)_\(sanitized)")
            do {
                try data.write(to: dst, options: .atomic)
                result = StagedAttachment(url: dst, displayName: sanitized, sizeBytes: Int64(data.count))
            } catch {
                result = nil
            }
        }
        sem.wait()
        return result
    }

    private func copyFileSafely(
        sourceURL: URL,
        provider: NSItemProvider,
        typeId: String?,
        index: Int,
        stagingDir: URL,
        needsCoordination: Bool
    ) -> StagedAttachment? {
        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { sourceURL.stopAccessingSecurityScopedResource() }
        }

        let fm = FileManager.default
        let fallbackExt = typeId.flatMap { UTType($0)?.preferredFilenameExtension }
        let rawName = resolveDisplayName(
            suggestedName: provider.suggestedName,
            urlLastComponent: sourceURL.lastPathComponent,
            fallbackExt: fallbackExt,
            index: index
        )
        let sanitized = ShareTransfer.sanitizeFileName(rawName)
        let dst = stagingDir.appendingPathComponent("\(index)_\(sanitized)")

        var copied = false
        if needsCoordination {
            var coordError: NSError?
            let coordinator = NSFileCoordinator()
            coordinator.coordinate(readingItemAt: sourceURL, options: [], error: &coordError) { readURL in
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: readURL.path, isDirectory: &isDir), !isDir.boolValue else {
                    return
                }
                if fm.fileExists(atPath: dst.path) {
                    try? fm.removeItem(at: dst)
                }
                if (try? fm.copyItem(at: readURL, to: dst)) != nil {
                    copied = true
                }
            }
            if !copied && coordError == nil {
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: sourceURL.path, isDirectory: &isDir), !isDir.boolValue {
                    if fm.fileExists(atPath: dst.path) {
                        try? fm.removeItem(at: dst)
                    }
                    copied = (try? fm.copyItem(at: sourceURL, to: dst)) != nil
                }
            }
        } else {
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: sourceURL.path, isDirectory: &isDir), !isDir.boolValue {
                if fm.fileExists(atPath: dst.path) {
                    try? fm.removeItem(at: dst)
                }
                copied = (try? fm.copyItem(at: sourceURL, to: dst)) != nil
            }
        }

        guard copied else { return nil }
        let attrs = try? fm.attributesOfItem(atPath: dst.path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        return StagedAttachment(url: dst, displayName: sanitized, sizeBytes: size)
    }

    private func resolveDisplayName(
        suggestedName: String?,
        urlLastComponent: String?,
        fallbackExt: String?,
        index: Int
    ) -> String {
        let urlName = (urlLastComponent ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let urlExt = (urlName as NSString).pathExtension

        if let suggested = suggestedName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !suggested.isEmpty {
            let suggestedExt = (suggested as NSString).pathExtension
            if !suggestedExt.isEmpty {
                return suggested
            }
            if !urlExt.isEmpty {
                return "\(suggested).\(urlExt)"
            }
            if let fallbackExt = fallbackExt, !fallbackExt.isEmpty {
                return "\(suggested).\(fallbackExt)"
            }
            return suggested
        }

        if !urlName.isEmpty {
            if !urlExt.isEmpty {
                return urlName
            }
            if let fallbackExt = fallbackExt, !fallbackExt.isEmpty {
                return "\(urlName).\(fallbackExt)"
            }
            return urlName
        }

        if let fallbackExt = fallbackExt, !fallbackExt.isEmpty {
            return "media_\(index + 1).\(fallbackExt)"
        }
        return "media_\(index + 1)"
    }

    private func openHostApp(url: URL, completion: @escaping (Bool) -> Void) {
        let selector = NSSelectorFromString("openURL:options:completionHandler:")
        var responder: UIResponder? = self
        let uiAppClass: AnyClass? = NSClassFromString("UIApplication")
        while let current = responder {
            if let uiAppClass = uiAppClass,
               current.isKind(of: uiAppClass),
               current.responds(to: selector),
               let imp = current.method(for: selector) {
                typealias OpenURLFunc = @convention(c) (
                    AnyObject,
                    Selector,
                    NSURL,
                    NSDictionary,
                    @convention(block) (ObjCBool) -> Void
                ) -> Void
                let function = unsafeBitCast(imp, to: OpenURLFunc.self)
                let block: @convention(block) (ObjCBool) -> Void = { success in
                    DispatchQueue.main.async {
                        completion(success.boolValue)
                    }
                }
                function(current, selector, url as NSURL, NSDictionary(), block)
                return
            }
            responder = current.next
        }
        completion(false)
    }
}

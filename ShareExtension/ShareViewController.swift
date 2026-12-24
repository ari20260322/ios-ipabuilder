import UIKit
import UniformTypeIdentifiers
import Security

final class ShareViewController: UIViewController {
    private let hostField = UITextField()
    private let shareField = UITextField()
    private let pathField = UITextField()
    private let usernameField = UITextField()
    private let passwordField = UITextField()
    private let domainField = UITextField()
    private let guestSwitch = UISwitch()
    private let statusLabel = UILabel()
    private let uploadButton = UIButton(type: .system)
    private let settingsStack = UIStackView()

    private var stagedFiles: [(url: URL, name: String)] = []
    private var isReceiving = true
    private let defaults = UserDefaults.standard

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        buildInterface()
        restoreSettings()
        receiveAllAttachments()
    }

    private func buildInterface() {
        let title = UILabel()
        title.text = "SMBアップローダー"
        title.font = .boldSystemFont(ofSize: 20)
        title.textColor = UIColor(red: 0.24, green: 0.15, blue: 0.13, alpha: 1)

        statusLabel.text = "共有ファイルを受信しています…"
        statusLabel.font = .systemFont(ofSize: 13)
        statusLabel.numberOfLines = 0
        statusLabel.textColor = .secondaryLabel

        configure(hostField, placeholder: "NASのホスト名 / IPアドレス")
        configure(shareField, placeholder: "共有フォルダ名")
        configure(pathField, placeholder: "保存先フォルダパス（任意・共有内）")
        configure(usernameField, placeholder: "ユーザー名（ゲスト接続なら空欄）")
        configure(passwordField, placeholder: "パスワード")
        passwordField.isSecureTextEntry = true
        configure(domainField, placeholder: "ドメイン（任意）")

        let guestRow = UIStackView()
        guestRow.axis = .horizontal
        guestRow.alignment = .center
        guestRow.spacing = 10
        let guestLabel = UILabel()
        guestLabel.text = "ゲスト接続"
        guestLabel.font = .systemFont(ofSize: 14)
        guestRow.addArrangedSubview(guestLabel)
        guestRow.addArrangedSubview(guestSwitch)
        guestSwitch.addTarget(self, action: #selector(guestChanged), for: .valueChanged)

        settingsStack.axis = .vertical
        settingsStack.spacing = 9
        [hostField, shareField, pathField, usernameField, passwordField, domainField, guestRow].forEach {
            settingsStack.addArrangedSubview($0)
        }

        uploadButton.setTitle("SMBへアップロード", for: .normal)
        uploadButton.titleLabel?.font = .boldSystemFont(ofSize: 16)
        uploadButton.setTitleColor(.white, for: .normal)
        uploadButton.backgroundColor = UIColor(red: 0.36, green: 0.25, blue: 0.22, alpha: 1)
        uploadButton.layer.cornerRadius = 10
        uploadButton.heightAnchor.constraint(equalToConstant: 48).isActive = true
        uploadButton.addTarget(self, action: #selector(uploadTapped), for: .touchUpInside)
        uploadButton.isEnabled = false
        uploadButton.alpha = 0.5

        let stack = UIStackView(arrangedSubviews: [title, statusLabel, settingsStack, uploadButton])
        stack.axis = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false

        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        view.addSubview(scroll)

        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -22),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 22),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -22),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -44)
        ])
    }

    private func configure(_ field: UITextField, placeholder: String) {
        field.placeholder = placeholder
        field.borderStyle = .roundedRect
        field.font = .systemFont(ofSize: 14)
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.clearButtonMode = .whileEditing
        field.heightAnchor.constraint(equalToConstant: 42).isActive = true
    }

    private func restoreSettings() {
        hostField.text = defaults.string(forKey: "share_host") ?? ""
        shareField.text = defaults.string(forKey: "share_share") ?? ""
        pathField.text = defaults.string(forKey: "share_path") ?? ""
        usernameField.text = defaults.string(forKey: "share_username") ?? ""
        passwordField.text = ExtensionKeychain.getPassword() ?? ""
        domainField.text = defaults.string(forKey: "share_domain") ?? ""
        guestSwitch.isOn = defaults.bool(forKey: "share_guest")
        updateAuthFields()
    }

    @objc private func guestChanged() { updateAuthFields() }

    private func updateAuthFields() {
        let hidden = guestSwitch.isOn
        usernameField.isHidden = hidden
        passwordField.isHidden = hidden
        domainField.isHidden = hidden
    }

    private func receiveAllAttachments() {
        let items = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        let allProviders = items.flatMap { $0.attachments ?? [] }
        let providers: [(NSItemProvider, String)] = allProviders.compactMap { provider in
            guard let id = preferredTypeIdentifier(for: provider) else { return nil }
            return (provider, id)
        }

        guard !providers.isEmpty else {
            statusLabel.text = "受信できるファイルがありません。"
            return
        }

        let staging = FileManager.default.temporaryDirectory
            .appendingPathComponent("SMBShare_\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        } catch {
            statusLabel.text = "一時保存フォルダを作成できませんでした。"
            return
        }

        let group = DispatchGroup()
        let lock = NSLock()
        var received: [(Int, URL, String)] = []
        var completed = 0
        let total = providers.count

        let finishOne: () -> Void = { [weak self] in
            lock.lock()
            completed += 1
            let current = completed
            lock.unlock()
            DispatchQueue.main.async {
                self?.statusLabel.text = "ファイル受信中… \(current) / \(total)"
            }
            group.leave()
        }

        for (index, pair) in providers.enumerated() {
            let provider = pair.0
            let typeID = pair.1
            group.enter()
            provider.loadFileRepresentation(forTypeIdentifier: typeID) { [weak self] source, _ in
                if let source {
                    let original = source.lastPathComponent.isEmpty
                        ? (provider.suggestedName ?? "shared_\(index + 1)")
                        : source.lastPathComponent
                    let name = self?.sanitize(original) ?? "shared_\(index + 1)"
                    let destination = staging.appendingPathComponent(String(format: "%03d_%@", index, name))
                    do {
                        try FileManager.default.copyItem(at: source, to: destination)
                        lock.lock()
                        received.append((index, destination, name))
                        lock.unlock()
                    } catch { }
                    finishOne()
                } else {
                    provider.loadDataRepresentation(forTypeIdentifier: typeID) { data, _ in
                        if let data {
                            let name = self?.sanitize(provider.suggestedName ?? "shared_\(index + 1)") ?? "shared_\(index + 1)"
                            let destination = staging.appendingPathComponent(String(format: "%03d_%@", index, name))
                            do {
                                try data.write(to: destination, options: .atomic)
                                lock.lock()
                                received.append((index, destination, name))
                                lock.unlock()
                            } catch { }
                        }
                        finishOne()
                    }
                }
            }
        }

        group.notify(queue: .main) { [weak self] in
            guard let self else { return }
            let ordered = received.sorted { $0.0 < $1.0 }
            self.stagedFiles = ordered.map { ($0.1, $0.2) }
            self.isReceiving = false
            if self.stagedFiles.isEmpty {
                try? FileManager.default.removeItem(at: staging)
                self.statusLabel.text = "ファイルを受信できませんでした。"
                return
            }
            self.statusLabel.text = "\(self.stagedFiles.count)個のファイルを受信しました。接続先を確認してアップロードしてください。"
            self.uploadButton.isEnabled = true
            self.uploadButton.alpha = 1
        }
    }

    private func preferredTypeIdentifier(for provider: NSItemProvider) -> String? {
        let ids = provider.registeredTypeIdentifiers
        return ids.first {
            guard let type = UTType($0) else { return false }
            return type.conforms(to: .image) || type.conforms(to: .movie) ||
                   type.conforms(to: .audio) || type.conforms(to: .pdf)
        } ?? ids.first
    }

    @objc private func uploadTapped() {
        guard !isReceiving, !stagedFiles.isEmpty else { return }
        let host = hostField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let share = shareField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !host.isEmpty, !share.isEmpty else {
            statusLabel.text = "ホスト / IPアドレスと共有フォルダ名を入力してください。"
            return
        }

        defaults.set(host, forKey: "share_host")
        defaults.set(share, forKey: "share_share")
        let remotePath = FileHelpers.normalizePath(pathField.text ?? "")
        defaults.set(remotePath, forKey: "share_path")
        defaults.set(usernameField.text ?? "", forKey: "share_username")
        ExtensionKeychain.setPassword(passwordField.text ?? "")
        defaults.set(domainField.text ?? "", forKey: "share_domain")
        defaults.set(guestSwitch.isOn, forKey: "share_guest")

        uploadButton.isEnabled = false
        uploadButton.alpha = 0.5
        statusLabel.text = "SMBサーバーに接続しています…"

        let config = SmbConnectionConfig(
            host: host,
            share: share,
            initialPath: remotePath,
            username: usernameField.text ?? "",
            password: passwordField.text ?? "",
            domain: domainField.text ?? "",
            isGuest: guestSwitch.isOn,
            allowSmb1: false
        )
        // メインアプリと同じSmbRepositoryを使い、既存のSMBアップロード処理を再利用する。
        let files = stagedFiles.map { item in
            let attributes = try? FileManager.default.attributesOfItem(atPath: item.url.path)
            let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
            return PendingLocalFile(
                fileURL: item.url,
                displayName: item.name,
                sizeBytes: size,
                cleanupURL: nil
            )
        }

        Task { @MainActor in
            do {
                let repository = SmbRepository()
                let uploaded = try await repository.uploadFiles(
                    config: config,
                    share: share,
                    relativePath: remotePath,
                    files: files
                ) { progress in
                    self.statusLabel.text = "アップロード中… \(progress.currentIndex) / \(progress.totalCount)\n\(progress.currentFileName)"
                }
                self.statusLabel.text = "\(uploaded)個のファイルをアップロードしました。"
                self.finishedSuccessfully()
            } catch {
                self.statusLabel.text = "アップロードに失敗しました：\(error.localizedDescription)"
                self.uploadButton.isEnabled = true
                self.uploadButton.alpha = 1
            }
        }
    }

    private func finishedSuccessfully() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            self.extensionContext?.completeRequest(returningItems: nil)
        }
    }

    private func sanitize(_ name: String) -> String {
        let invalid = CharacterSet(charactersIn: "\\/:*?\"<>|").union(.controlCharacters)
        let cleaned = name.unicodeScalars.map { invalid.contains($0) ? "_" : String($0) }.joined()
        return cleaned.isEmpty ? "shared_file" : cleaned
    }
}


private enum ExtensionKeychain {
    private static let service = "io.github.ari20260322.smbuploader.share"

    static func setPassword(_ password: String) {
        let data = Data(password.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "smb-password"
        ]
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = data
        SecItemAdd(add as CFDictionary, nil)
    }

    static func getPassword() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "smb-password",
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

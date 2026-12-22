import SwiftUI

struct SetupView: View {
    @ObservedObject var viewModel: AppViewModel

    @State private var host = ""
    @State private var share = ""
    @State private var initialPath = ""
    @State private var isGuest = false
    @State private var username = ""
    @State private var password = ""
    @State private var domain = ""
    @State private var allowSmb1 = false

    @State private var scanner = NetworkScanner()
    @State private var isScanning = false
    @State private var scanStatusText = "自動検索を押すか、下へ直接入力してください。"
    @State private var discoveredServers: [DiscoveredServer] = []

    @State private var isTesting = false
    @State private var connStatusText = ""
    @State private var connStatusIsError = false
    @State private var connStatusIsSuccess = false

    @State private var pickedShares: [SmbEntry] = []
    @State private var showSharePicker = false

    private let repo = SmbRepository()

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                // Top toolbar (#5D4037, status bar safe area #4E342E)
                HStack(spacing: 12) {
                    Button {
                        scanner.stop()
                        viewModel.showSetup = false
                    } label: {
                        Image(systemName: "arrow.backward")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(width: 40, height: 40)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)

                    Text("SMB接続設定")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(.white)

                    Spacer()
                }
                .padding(.horizontal, 8)
                .frame(height: 56)
                .background(Theme.brownPrimary)
                .background(Theme.brownDark.ignoresSafeArea(edges: .top))

                ScrollView {
                    VStack(spacing: 12) {
                        // Card 1: LAN Discovery
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("LAN上のSMBサーバー")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundColor(Theme.textPrimary)
                                Spacer()
                                Button {
                                    startScan()
                                } label: {
                                    Text(isScanning ? "検索中..." : "自動検索")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(Theme.brownPrimary)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(Theme.surfaceWhite)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .stroke(Theme.brownPrimary, lineWidth: 1)
                                        )
                                }
                                .disabled(isScanning)
                                .opacity(isScanning ? 0.6 : 1)
                            }

                            Text(scanStatusText)
                                .font(.system(size: 12))
                                .foregroundColor(Theme.textSecondary)

                            if !discoveredServers.isEmpty {
                                VStack(spacing: 0) {
                                    ForEach(Array(discoveredServers.enumerated()), id: \.element.id) { idx, srv in
                                        if idx > 0 {
                                            Divider().background(Theme.divider)
                                        }
                                        Button {
                                            host = srv.host
                                            viewModel.showToast("\(srv.host) を選択しました。")
                                        } label: {
                                            HStack(spacing: 10) {
                                                ZStack {
                                                    Circle()
                                                        .fill(Theme.bgChipInactive)
                                                        .frame(width: 34, height: 34)
                                                    Image(systemName: "externaldrive.connected.to.line.below")
                                                        .font(.system(size: 15))
                                                        .foregroundColor(Theme.brownPrimary)
                                                }
                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text(srv.host)
                                                        .font(.system(size: 14, weight: .bold))
                                                        .foregroundColor(Theme.textPrimary)
                                                    Text("\(srv.displayName) · \(srv.source)")
                                                        .font(.system(size: 11.5))
                                                        .foregroundColor(Theme.textSecondary)
                                                }
                                                Spacer()
                                                Image(systemName: "chevron.right")
                                                    .font(.system(size: 13, weight: .semibold))
                                                    .foregroundColor(Theme.textSecondary)
                                            }
                                            .padding(.vertical, 10)
                                            .padding(.horizontal, 4)
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                        .padding(14)
                        .background(Theme.surfaceWhite)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Theme.borderSoft, lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                        // Card 2: Connection Info
                        VStack(alignment: .leading, spacing: 10) {
                            Text("接続情報")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(Theme.textPrimary)

                            OutlinedInputField(
                                label: "ホスト / IPアドレス（例: 192.168.1.10）",
                                text: $host,
                                keyboardType: .numbersAndPunctuation
                            )
                            OutlinedInputField(
                                label: "共有フォルダ名（空欄なら一覧から選択）",
                                text: $share
                            )
                            OutlinedInputField(
                                label: "初期フォルダパス（任意）",
                                text: $initialPath
                            )

                            Toggle(isOn: $isGuest) {
                                Text("ゲスト（匿名）で接続する")
                                    .font(.system(size: 14))
                                    .foregroundColor(Theme.textPrimary)
                            }
                            .tint(Theme.brownPrimary)
                            .padding(.vertical, 4)

                            if !isGuest {
                                VStack(spacing: 10) {
                                    OutlinedInputField(label: "ユーザー名", text: $username)
                                    OutlinedInputField(
                                        label: "パスワード",
                                        text: $password,
                                        isSecure: true,
                                        showPasswordToggle: true
                                    )
                                    OutlinedInputField(label: "ドメイン（任意）", text: $domain)
                                }
                            }

                            Toggle(isOn: $allowSmb1) {
                                Text("SMB1フォールバックを許可（古いNAS向け）")
                                    .font(.system(size: 14))
                                    .foregroundColor(Theme.textPrimary)
                            }
                            .tint(Theme.brownPrimary)
                            .padding(.vertical, 4)

                            if !connStatusText.isEmpty {
                                Text(connStatusText)
                                    .font(.system(size: 12.5))
                                    .foregroundColor(
                                        connStatusIsError
                                            ? Theme.errorRed
                                            : (connStatusIsSuccess ? Theme.successGreen : Theme.textSecondary)
                                    )
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            HStack(spacing: 10) {
                                Button {
                                    testAndPickShare()
                                } label: {
                                    Text(isTesting ? "接続中..." : "接続テスト・共有取得")
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundColor(Theme.brownPrimary)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 44)
                                        .background(Theme.surfaceWhite)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .stroke(Theme.brownPrimary, lineWidth: 1)
                                        )
                                }
                                .disabled(isTesting)
                                .opacity(isTesting ? 0.6 : 1)

                                Button {
                                    saveAndStart()
                                } label: {
                                    Text("保存して開始")
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundColor(.white)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 44)
                                        .background(Theme.brownPrimary)
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                            }
                            .padding(.top, 4)
                        }
                        .padding(14)
                        .background(Theme.surfaceWhite)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Theme.borderSoft, lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .padding(14)
                }
                .background(Theme.bgCream)
            }

            if showSharePicker {
                SharePickerDialog(
                    shares: pickedShares,
                    onSelect: { name in
                        share = name
                        showSharePicker = false
                    },
                    onClose: {
                        showSharePicker = false
                    }
                )
            }
        }
        .onAppear(perform: loadExisting)
        .onDisappear { scanner.stop() }
    }

    private func loadExisting() {
        guard let existing = AppPreferences.shared.loadConnection() else { return }
        host = existing.host
        share = existing.share
        initialPath = existing.initialPath
        isGuest = existing.isGuest
        username = existing.username
        password = existing.password
        domain = existing.domain
        allowSmb1 = existing.allowSmb1
    }

    private func buildConfig() -> SmbConnectionConfig? {
        let trimmedHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedHost.isEmpty {
            connStatusText = "ホスト / IPアドレスを入力してください。"
            connStatusIsError = true
            connStatusIsSuccess = false
            return nil
        }
        return SmbConnectionConfig(
            host: trimmedHost,
            share: share.trimmingCharacters(in: .whitespacesAndNewlines),
            initialPath: initialPath.trimmingCharacters(in: .whitespacesAndNewlines),
            username: username.trimmingCharacters(in: .whitespacesAndNewlines),
            password: password,
            domain: domain.trimmingCharacters(in: .whitespacesAndNewlines),
            isGuest: isGuest,
            allowSmb1: allowSmb1
        )
    }

    private func startScan() {
        isScanning = true
        scanStatusText = "LAN上のSMBサーバーを検索中..."
        discoveredServers = []

        Task {
            let results = await scanner.scan { partial in
                discoveredServers = partial
                scanStatusText = "検出中: \(partial.count)件"
            }
            discoveredServers = results
            if results.isEmpty {
                scanStatusText = "見つかりませんでした。IPアドレスを直接入力してください。"
            } else {
                scanStatusText = "\(results.count)件のサーバーが見つかりました。"
            }
            isScanning = false
        }
    }

    private func testAndPickShare() {
        guard let cfg = buildConfig() else { return }
        isTesting = true
        connStatusText = "接続テスト中..."
        connStatusIsError = false
        connStatusIsSuccess = false

        Task {
            do {
                let shares = try await repo.listShares(config: cfg)
                isTesting = false
                if shares.isEmpty {
                    connStatusText = "接続できましたが、選択可能な共有フォルダが見つかりませんでした。"
                    connStatusIsError = false
                    connStatusIsSuccess = true
                } else {
                    connStatusText = "接続成功：\(shares.count)件の共有フォルダを取得しました。"
                    connStatusIsError = false
                    connStatusIsSuccess = true
                    pickedShares = shares
                    showSharePicker = true
                }
            } catch {
                isTesting = false
                connStatusText = "接続失敗: \(error.localizedDescription)"
                connStatusIsError = true
                connStatusIsSuccess = false
            }
        }
    }

    private func saveAndStart() {
        guard let cfg = buildConfig() else { return }
        scanner.stop()
        connStatusText = ""
        viewModel.saveConfigAndReload(cfg)
    }
}

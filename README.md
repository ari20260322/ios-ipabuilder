# SMBアップローダー (iOS版)

`SMBアップローダー iOS版モック.html` のデザインと機能を SwiftUI + ゼロ外部依存の純Swift SMB2/3 クライアントで実装した iOS/iPadOS アプリです。
GitHub Actions (`macos-26` / Xcode 26) で **未署名 IPA (`SMBUploader.ipa`)** を自動ビルドし、AltStore Classic / Sideloadly でインストールできます。

## 主な機能

- **ブラウン基調 UI（モック完全準拠）**
  - `#5D4037` / `#4E342E` / `#8D6E63` / `#FAF6F2` カラーパレット、検索ボックス、スコープ切替チップ（現在のフォルダ／すべて）、パンくずリスト、右端ドラッグ対応 FastScroller、プル更新、エラーバー、進捗バー、トースト、白背景ブラウンフォルダアイコン。
- **純Swift SMB2 / SMB3 クライアント（外部ライブラリ不要）**
  - SMB 2.0.2 / 2.1 / 3.0 / 3.0.2 / 3.1.1 対応
  - NTLMv2 認証（ドメイン対応・ゲスト匿名・認証失敗時のゲスト自動フォールバック）
  - SMB2 HMAC-SHA256 署名 / SMB3 AES-128-CMAC 署名（macOS ファイル共有・Windows 11・NAS 互換）
  - DCE/RPC `srvsvc` (`NetShareEnumAll`) による共有フォルダ自動取得（`$`, `.` などの管理共有を除外）
  - フォルダ一覧（隠しファイル・システムファイル自動除外）、フォルダ優先＋日本語自然順ソート（日／名・昇順／降順）
  - 再帰検索（最大深さ6・最大200件、デバウンス350ms、親パス表示）
  - 新規フォルダ作成（禁則文字チェック）、64KB ストリーミングアップロード、同名自動リネーム（`_1`, `_2`...）
- **LAN 自動検索**
  - Bonjour/mDNS (`_smb._tcp.`) + ローカル IPv4 `/24` の TCP 445 ポートスキャン
- **セキュリティ**
  - メインアプリのパスワードは iOS Keychain に保存。Share Extension側のパスワードもExtension専用Keychainに保存。その他の設定とフォルダ作成タイムスタンプは UserDefaults に保存。
- **外部ファイル受信・アップロード**
  - アプリ内の `+` ボタンから「ファイルから選択」と「写真・ビデオから選択」に対応。
  - 写真アプリなどの共有シートには `SMBUploaderShare` Share Extensionを表示し、選択された複数画像・動画・ファイルをExtension内からSMBへ直接アップロード。

## 注意事項

- 「SMB1フォールバックを許可（古いNAS向け）」トグルは設定画面・保存項目として保持していますが、iOS版 SMB クライアントは **SMB2 / SMB3 専用**です。SMB1 のみ対応の古いサーバーに接続した場合はエラーメッセージを表示します。
- 暗号化必須（SMB3 Encryption Required）の共有は非対応です。一般的な家庭内 NAS・Mac mini・Windows 共有の標準設定で利用できます。
- 外部からの初回スキャン時、iOS の「ローカルネットワーク」許可ダイアログが表示されます。許可してください。
- GitHub Actions 成果物: Artifact 名 `SMBUploader-ipa`（中身: `SMBUploader.ipa`）
- Bundle ID: `io.github.ari20260322.smbuploader`（iOS 16.0+ / iPhone・iPad 対応）


## v4 修正：共有シートと複数ファイル選択

- `SMBUploaderShare` Share Extensionを追加しました。Photosの写真・動画、およびFilesなどから共有されたファイルを受け取るActivation Ruleを設定しています。
- Share Extensionは受け取った複数項目を一時保存し、SMB2/SMB3でそのままNASへ順番にアップロードします。同名ファイルは既存の `SmbClient.resolveUniqueNameConnected` で別名にします。
- Share Extensionはメインアプリとは別プロセスです。無料Apple ID / AltStore Classicでの利用を優先してApp Groups entitlementを使用せず、Extension内でSMB接続・アップロードを完結させます。そのため、共有シート側の接続先設定（ホスト・共有名・保存先フォルダ・認証情報）はメインアプリの設定とは別に初回入力し、Extension専用Keychain / UserDefaultsに保存します。
- Filesアプリの複数選択は `UIDocumentPickerViewController.allowsMultipleSelection = true` のまま、選択された全URLをSecurity-Scoped Access + `NSFileCoordinator` で個別コピーしてから一括アップロードへ渡すように修正しました。File Providerが調停に対応しない場合は直接コピーへフォールバックします。
- ファイル選択シートと写真選択シートは同一の `.sheet` に統合し、SwiftUIの複数sheet競合を避けています。

## 共有シートの使い方
1. 写真アプリで写真または動画を複数選択し、共有を開きます。
2. アプリ一覧から「SMBアップローダー」を選択します（見当たらない場合は共有シートの「その他」から有効にします）。
3. 初回は共有シート内でNASのホスト/IP、共有フォルダ、必要ならユーザー名・パスワードを入力します。次回以降はExtension側に保存した値が使われます。
4. 「SMBへアップロード」を押すと選択した全項目を順番に送信します。
5. Filesアプリからは、アプリ内の＋→ファイル選択で複数項目を選びます。

※ Share Extensionはメインアプリと別プロセスのため、メインアプリの保存済み接続設定・現在のフォルダは共有しません。Extension側で接続先を一度設定してください。Share Extensionを追加したため、AltStore Classicでは本体に加えてExtension用のApp IDも必要になります。

## v4.1 仕様上の注意
- Share Extensionは選択した写真・動画・ファイルを受信後、Extension画面内で直接SMBアップロードします。メインアプリを自動起動してファイルを渡す方式ではありません。
- 無料Apple IDのPersonal TeamでApp Groupsを使う構成は避けています。Appleの対応capabilities一覧ではApp Groupsは無料のApple Developer列に含まれず、AltStore Classicも利用可能なentitlementに制限があります。
- Share Extension側の接続設定はメインアプリとは独立しています。ホスト/IP、共有フォルダ、保存先フォルダ、認証情報をExtensionで初回設定してください。

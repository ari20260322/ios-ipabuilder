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
  - パスワードは iOS Keychain に保存、その他の設定とフォルダ作成タイムスタンプは UserDefaults に保存。
- **外部ファイル受信・アップロード（App Group 非依存）**
  - **Share Extension（`ShareExtension`）** を同梱し、「写真」アプリ・「ファイル」アプリ・他アプリの共有メニューから複数ファイル・写真・ビデオをまとめて受信可能。
  - 無料 Apple ID + AltStore Classic 環境で App Group が利用できない前提で、**App Group / Entitlements なし**のまま `UIPasteboard` + `smbuploader://import-share` 経由で本体アプリへ受け渡し（単一ファイル 50MB / 合計 80MB まで）。
  - 50MB超の動画や合計80MB超の大量共有時は、Share Extension 内のボタンから本体アプリの写真・ビデオ選択（`PHPicker`）へ誘導。
  - 従来の `CFBundleDocumentTypes`（「ファイル」アプリの「このアプリで開く」）も併用し、複数同時オープンおよび `Documents/Inbox` 残存ファイルの一括回収に対応。

## 注意事項

- 「SMB1フォールバックを許可（古いNAS向け）」トグルは設定画面・保存項目として保持していますが、iOS版 SMB クライアントは **SMB2 / SMB3 専用**です。SMB1 のみ対応の古いサーバーに接続した場合はエラーメッセージを表示します。
- 暗号化必須（SMB3 Encryption Required）の共有は非対応です。一般的な家庭内 NAS・Mac mini・Windows 共有の標準設定で利用できます。
- 外部からの初回スキャン時、iOS の「ローカルネットワーク」許可ダイアログが表示されます。許可してください。
- GitHub Actions 成果物: Artifact 名 `SMBUploader-ipa`（中身: `SMBUploader.ipa`）
- Bundle ID: `io.github.ari20260322.smbuploader`（iOS 16.0+ / iPhone・iPad 対応）

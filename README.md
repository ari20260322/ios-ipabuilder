# IPATest (最小構成 SwiftUI 疎通テスト用)

GitHub Actions (`macos-26` / Xcode 26) で **未署名 IPA** を生成し、Sideloadly などで実機検証するまでの疎通確認用プロジェクトです。

## 構成

- `project.yml` — XcodeGen プロジェクト定義 (`io.github.ari20260322.ipatest`, iOS 16.0+, iPhone/iPad 対応)
- `.github/workflows/build.yml` — `main` への push / 手動実行で未署名 IPA (`IPATest.ipa`) をビルド・Artifact 出力
- `App/Sources/IPATestApp.swift` — SwiftUI エントリポイント
- `App/Sources/ContentView.swift` — 端末情報表示 & タップカウントのみの最小画面
- `App/Resources/Assets.xcassets/` — 1024x1024 RGB アプリアイコン

## 成果物

- GitHub Actions Artifact 名: `IPATest-ipa`
- 中身のファイル: `IPATest.ipa` (`Payload/IPATest.app/...`)

## 注意

- 無料 Apple ID でのサイドロードは **7日間有効 / 最大3アプリ / 週10 App ID まで** の制限があります。
- 疎通確認が終わったら端末から削除しておくと枠を節約できます。

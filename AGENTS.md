# AGENTS.md

iPad 上で、アプリの Documents の中に作ったフォルダだけを git 管理する自分用アプリ。App Store には出さない。仕様は `docs/spec.md`。

実装担当は Linux で動く。Xcode、iOS シミュレータ、実機の iPad はこの環境にない。git とファイルまわりのロジックは `Packages/IOSGitCore` に置き、Linux でテストする。

## 構成

- `docs/spec.md` — 決めたことと、MVP の外。
- `docs/verification.md` — Linux での確認方法と、iPad で手で確認する項目。
- `NOTICE` — libgit2 (GPLv2 + linking exception) と GitKit (MIT) の表記。
- `Packages/IOSGitCore/` — [Cocoanetics/GitKit](https://github.com/Cocoanetics/GitKit) 2.21.0 に依存する Swift パッケージの雛形。テストは init → add → commit → log を一時ディレクトリで 1 本だけ通す。
- アプリ本体 (SwiftUI)、リモート、認証、Git LFS の実装はまだない。別 issue。

## ビルドとテスト

Linux で、パッケージのディレクトリに入って実行する。

```sh
cd Packages/IOSGitCore
swift build
swift test
```

確認に使ったツールチェーンは Swift 6.4.2（GitKit 2.21.0 の CI と同じ）。パッケージの `swift-tools-version` は 6.2。iPadOS 26 は SwiftPM では `.iOS(.v26)` と書き、これを書けるのは tools version 6.2 以降だから。GitKit 自身の tools version は 6.1 のまま。

### システムパッケージ

GitKit は Linux で OpenSSL を動的ロードする (`GIT_OPENSSL_DYNAMIC`)。zlib はリンクする。Ubuntu 24.04 では、Swift.org が求めるパッケージに加えて次を入れる。

```sh
sudo apt-get install -y zlib1g-dev libssl-dev pkg-config ca-certificates
```

Swift 本体の導入は [Swift.org の Ubuntu 24.04 手順](https://www.swift.org/install/linux/ubuntu/24_04/) に従う。このリポジトリで通したのは `swift-6.4.2-RELEASE-ubuntu24.04`。

## PR に未検証として書くこと

Linux で確認できるのは `Packages/IOSGitCore` の `swift build` と `swift test` だけ。次は未検証として PR に書く。iPad で動いたとは書かない。

- Xcode でのビルド
- SwiftUI の UI
- iPad / iPadOS 上での起動と操作
- リモート (clone / fetch / pull / push)
- 認証 (fine-grained PAT とキーチェーン)
- Git LFS
- `BGContinuedProcessingTask` の進捗
- ファイルアプリからの Documents 共有 (`UIFileSharingEnabled` と `LSSupportsOpeningDocumentsInPlace`)

`swift test` の結果は、実行したコマンドと出力の要約を PR に貼る。

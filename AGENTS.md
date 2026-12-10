# AGENTS.md

iPad 上で、アプリの Documents の中に作ったフォルダだけを git 管理する自分用アプリ。App Store には出さない。仕様は `docs/spec.md`。

実装担当は Linux で動く。Xcode、iOS シミュレータ、実機の iPad はこの環境にない。git とファイルまわりのロジックは `Packages/IOSGitCore` に置き、Linux でテストする。

## 構成

- `docs/spec.md` — 決めたことと、MVP の外。
- `docs/verification.md` — Linux での確認方法と、iPad で上から順に行う手確認。実施日、iPadOS の版、合否、メモの欄がある。実施はオーナー。
- `NOTICE` — libgit2 (GPLv2 + linking exception) と GitKit (MIT) の表記。
- `Packages/IOSGitCore/` — [Cocoanetics/GitKit](https://github.com/Cocoanetics/GitKit) 2.20.1 に依存する Swift パッケージ。2.21.0 は `PrivateIndex.swift` が Xcode 26.3 の Swift 6.2.3 でコンパイルできないため下げた。この Intel Mac が動かせる Xcode は 26.3 まで。Documents のフォルダ一覧と git init、`LocalRepository`（status、add、unstage、commit、log、diff、ブランチ、壊れたリポジトリの `RepositoryError`、clone / fetch / pull / push、Git LFS のポインタと転送）、PAT の保存プロトコルとメモリ実装、保存した PAT から作る `CredentialProvider` を公開する。Git LFS のオフラインは `GitLFS`。テストは Linux の `swift test`。キーチェーン実装はパッケージに置かない。
- `.github/workflows/iosgitcore.yml` — `ubuntu-24.04` 上の公式イメージ `swift:6.4.3-noble` で、lfs-test-server を立ててから、このパッケージの `swift build` と `swift test` を実行する。
- `project.yml` — アプリの Xcode プロジェクトの正本。[XcodeGen](https://github.com/yonaskolb/XcodeGen) 2.49.0 で `ios-git.xcodeproj` を生成する。
- `App/` — SwiftUI。Documents のフォルダ一覧、新規フォルダの git init、開いたリポジトリのローカル操作（状態、履歴、差分、ブランチ）、GitHub の HTTPS clone と既存リポジトリの fetch / pull / push、PAT の設定、Git LFS の拡張子追跡と「LFS(未取得)」の表示。長い clone、pull、push（LFS の転送を含む）は `BGContinuedProcessingTask` に載せる。fetch は載せない。キーチェーンへの保存は `App/KeychainPersonalAccessTokenStore.swift`。キーチェーンへの実保存、GitHub 認証、これらの画面の操作、バックグラウンド進捗、ファイルアプリからの共有は未検証。手順は `docs/verification.md`。

## ビルドとテスト

Linux で、パッケージのディレクトリに入って実行する。

```sh
cd Packages/IOSGitCore
swift build
swift test
```

iPad シミュレータの画面操作は `e2e/`。Node はリポジトリ直下の `mise.toml`（`node = "24"`）。手順は `docs/verification.md` の「iPad シミュレータの E2E」。モデルは使わない。CI には入れない。実機の iPad はこのテストでは見ない。PAT の保存と削除は手確認のままで、この E2E には入れない。

確認に使ったツールチェーンは Swift 6.4.2 と、CI イメージと同じ Swift 6.4.3。パッケージの `swift-tools-version` は 6.2。iPadOS 26 は SwiftPM では `.iOS(.v26)` と書き、これを書けるのは tools version 6.2 以降だから。GitKit 自身の tools version は 6.1 のまま。ピンは 2.20.1。2.21.0 の `PrivateIndex.refresh` は Xcode 26.3（Swift 6.2.3）が型推論できず、Intel Mac では 26.4 以降の Xcode を入れられない（macOS 26.2 以上が要る）。

### システムパッケージ

GitKit は Linux で OpenSSL を動的ロードする (`GIT_OPENSSL_DYNAMIC`)。zlib はリンクする。Ubuntu 24.04 では、Swift.org が求めるパッケージに加えて次を入れる。

```sh
sudo apt-get install -y zlib1g-dev libssl-dev pkg-config ca-certificates
```

Swift 本体の導入は [Swift.org の Ubuntu 24.04 手順](https://www.swift.org/install/linux/ubuntu/24_04/) に従う。このリポジトリで通したのは `swift-6.4.2-RELEASE-ubuntu24.04` と `swift-6.4.3-RELEASE-ubuntu24.04`。

### CI

GitHub Actions の [`.github/workflows/iosgitcore.yml`](.github/workflows/iosgitcore.yml) が、`main` への push とすべての pull request で、上と同じ `swift build` と `swift test` を実行する。

- ランナーは `ubuntu-24.04` に固定する。`ubuntu-latest` は将来別の Ubuntu へ移ることがある。
- Swift は[公式 Docker イメージ](https://hub.docker.com/_/swift)の `swift:6.4.3-noble`（Ubuntu 24.04、Swift 6.4.3）を `container:` で使う。手元の土台で通した Swift 6.4.2 と同じ 6.4 系。
- [`swift-actions/setup-swift`](https://github.com/swift-actions/setup-swift) は使わない。最新安定版が Swift 6.4 系を入れられるかは未確認。
- イメージのデフォルトユーザーは root。`sudo` は付けない。`apt-get update` のあと `zlib1g-dev`、`libssl-dev`、`pkg-config`、`ca-certificates`、`golang-go` を入れる。イメージには git が入っているので、そのままでチェックアウトできる。
- `CGO_ENABLED=0 go install github.com/git-lfs/lfs-test-server@v0.4.1-0.20251217053250-d27ad23fddc1` でバイナリを `/usr/local/bin` に置く。
- 作業ディレクトリは `Packages/IOSGitCore`。
- `swift test` の前に lfs-test-server を `127.0.0.1:8080` で起動する。管理ユーザーは `x-access-token`、パスワードは CI 用の固定文字列。テストは `IOSGIT_LFS_TEST_URL` / `IOSGIT_LFS_TEST_USER` / `IOSGIT_LFS_TEST_PASSWORD` を見て、そのサーバーを使う。環境変数が無いときは、テスト自身が PATH 上の `lfs-test-server` を一時ポートで起動する。

## アプリプロジェクトの再生成 (XcodeGen)

正本はリポジトリ直下の `project.yml`。生成物は `ios-git.xcodeproj` と `App/Info.plist`。どちらもコミットする。手元の Xcode で開くときに XcodeGen のインストールを必須にしないため。`.xcodeproj` と `App/Info.plist` は手で編集しない。変えるときは `project.yml` か `App/` の Swift ソースを直し、XcodeGen 2.49.0 で再生成してからコミットする。

Linux では 2.49.0 のソースを `swift build` する。公式リリースの macOS 用バイナリは使わない。2.19.0 以降、Linux でビルドして実行できる。Swift は上と同じ 6.2 以上。

```sh
git clone --depth 1 --branch 2.49.0 https://github.com/yonaskolb/XcodeGen.git
cd XcodeGen
swift build
.build/debug/xcodegen --version
```

`--version` は `Version: 2.49.0` になる。ios-git のリポジトリ直下で再生成する。

```sh
/path/to/XcodeGen/.build/debug/xcodegen generate --spec project.yml
```

`project.yml` があるディレクトリがカレントなら `xcodegen generate` でも同じ。このコマンドはプロジェクトファイルを書き出すだけで、アプリのコンパイルはしない。アプリのビルドは Xcode が必要で、Linux では未検証。

## PR に未検証として書くこと

Linux で確認できるのは `Packages/IOSGitCore` の `swift build` と `swift test`、それに XcodeGen 2.49.0 の `xcodegen generate` だけ。次は未検証として PR に書く。実機の iPad で動いたとは書かない。項目の手順と実施欄は `docs/verification.md` の「iPad で上から順に確認する」。結果が未実施のままなら、動いたとは書かない。iPad シミュレータの E2E を手元で走らせたときは、`docs/verification.md` の「iPad シミュレータの E2E」に書いた操作だけを、シミュレータで確認したと書いてよい。

- Xcode での実機向けビルドと、実機へのインストール
- SwiftUI の、E2E が触らない画面（clone、fetch / pull / push、LFS、壊れたリポジトリ）
- 実機の iPad / iPadOS 上での起動と操作
- リモートの GitHub 上での clone / fetch / pull / push（`file://` の bare は Linux の `swift test`）
- 認証のキーチェーンへの実保存、設定画面、GitHub への認証（メモリ上の保存と `CredentialProvider` は Linux の `swift test`）
- GitHub の LFS が、git と同じ fine-grained PAT で通るか。必要な権限も未検証。Linux で見るのは lfs-test-server への Batch API と basic 転送
- 「LFS(未取得)」の画面表示（ポインタのまま残ることと、結果の `displayMessage` は Linux の `swift test`）
- `BGContinuedProcessingTask` の進捗
- ファイルアプリからの Documents 共有 (`UIFileSharingEnabled` と `LSSupportsOpeningDocumentsInPlace`)

`swift test` の結果は、実行したコマンドと出力の要約を PR に貼る。

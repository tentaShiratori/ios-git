# 確認方法

Linux で自動確認できるのは `Packages/IOSGitCore` の `swift build` / `swift test` と、XcodeGen によるプロジェクトファイルの生成だけ。UI、実機、リモート、認証、LFS は iPad で手で確認する。アプリの殻のソースはある。Xcode と iPad ではまだ見ていない。

## Linux

### 必要なもの

- Swift 6.2 以上。iOS 26 (`.iOS(.v26)`) を `Package.swift` に書くため。土台の確認は Swift 6.4.2（`swift-6.4.2-RELEASE-ubuntu24.04`、GitKit 2.21.0 の CI と同じ版）。アプリの殻の `swift test` と XcodeGen 2.49.0 の `swift build` は Swift 6.4.3（`swift-6.4.3-RELEASE-ubuntu24.04`）。
- Ubuntu 24.04 のパッケージ: `zlib1g-dev`、`libssl-dev`、`pkg-config`、`ca-certificates`。Swift.org が Ubuntu 24.04 に求めるコンパイラ周辺のパッケージも入れる。手順は `AGENTS.md`。
- GitKit は Linux で OpenSSL を `dlopen` する。HTTPS を使わないローカルテストでも、ビルドと実行のために `libssl` を入れておく。

### コマンド

```sh
cd Packages/IOSGitCore
swift build
swift test
```

`swift test` が通ること。一時ディレクトリに対して次を確認する。

init → add → commit → log の 1 本:

- `Repository.initialize` でリポジトリを作る
- ファイルを書き、add する前は status 上で未追跡である
- add して commit する
- `log` の件名がそのコミットメッセージである
- そのパスで絞った `log` に同じコミットが出る（ファイルが履歴に入っている）
- commit のあと status はクリーンで、そのパスは未追跡ではない

Documents のフォルダと公開した git init:

- `IOSGitCore.initializeRepository`（中で `Repository.initialize`）が `.git` を作り、`HEAD` が指定した初期ブランチを指す。既定は `main`。同じパスでもう一度呼ぶと失敗する
- フォルダ一覧はファイルと隠しディレクトリを含めず、名前順になる。`.git` があるフォルダはリポジトリとして示す
- 新規フォルダの作成とその場での git init。空の名前、`/` を含む名前、既存の名前は失敗し、親の外にはディレクトリを作らない

アサーションは log と status と、作業ツリーおよび `.git/HEAD` のファイル内容に対して行う。パッケージ内部の私的な状態は見ない。

アプリターゲットのコンパイルはこのコマンドでは行わない。SwiftUI のソースは Linux の `swift test` に含まれない。Xcode プロジェクトの再生成は `AGENTS.md` の XcodeGen 2.49.0 の手順で、`xcodegen generate` がプロジェクトファイルを書き出すことまでを見る。

リモート、認証、LFS はこのコマンドでは確認しない。LFS を Linux で自動確認するときは、公式の lfs-test-server を使う。そのテストはまだない。

### CI

上のコマンドを、pull request と `main` への push のたびに GitHub Actions で実行する。ワークフローは [`.github/workflows/iosgitcore.yml`](../.github/workflows/iosgitcore.yml)。

使う環境:

- ランナーは `ubuntu-24.04`。
- コンテナは公式イメージ `swift:6.4.3-noble`（Ubuntu 24.04 上の Swift 6.4.3）。`swift-actions/setup-swift` は使わない。

手順:

1. `apt-get update` を実行し、`zlib1g-dev`、`libssl-dev`、`pkg-config`、`ca-certificates` を入れる。コンテナは root で動くので `sudo` は付けない。公式イメージには git、`pkg-config`、`zlib1g-dev` が既に入っている。`libssl-dev` は GitKit が OpenSSL を `dlopen` するためにここで入れる。
2. リポジトリをチェックアウトする。
3. `Packages/IOSGitCore` で `swift build` を実行する。
4. 同じディレクトリで `swift test` を実行する。

通るのは「コマンド」にある init → add → commit → log と、Documents のフォルダと git init。lfs-test-server は起動しない。`xcodegen` はこのワークフローでは走らない。

## iPad で手で確認する項目

Xcode でアプリをビルドし、iPadOS 26 の実機で見る。シミュレータだけではファイルアプリ連携とバックグラウンド転送は足りない。

このアプリの殻について、次は未実施。issue の実装では iPad も Xcode も動かしていない。

- Xcode で `ios-git.xcodeproj` を開き、iPad 向けにビルドできる。ターゲットは iPad 専用（`TARGETED_DEVICE_FAMILY` は iPad）。deployment target は iPadOS 26。
- 起動すると、アプリの Documents にあるフォルダが一覧される。ファイルと隠しディレクトリは出ない。
- 「新規」からフォルダを作ると、その場で git init され、一覧に git として出る。空の名前や既存の名前では作れない。
- 未初期化のフォルダで「git init」すると、そのフォルダがリポジトリになる。
- ファイルアプリからその Documents が見える (`UIFileSharingEnabled` と `LSSupportsOpeningDocumentsInPlace`)。

製品全体として、あとから手で確認するもの:

- アプリが iPadOS 26 で起動する。UI は SwiftUI。
- 扱えるのはアプリの Documents の中に作ったフォルダだけである。
- ファイルアプリからその Documents が見える (`UIFileSharingEnabled` と `LSSupportsOpeningDocumentsInPlace`)。
- `.git` を壊すと「リポジトリが壊れている」と表示される。
- ローカル操作: init、status、add、commit、log、diff、ブランチの作成と切り替え。
- GitHub への clone、fetch、pull、push。pull は fast-forward のときだけ成功し、できないときはエラーで止まる。コンフリクト解決とマージはできない。
- HTTPS の fine-grained PAT をキーチェーンに保存し、その PAT で GitHub への clone と push ができる。SSH と OAuth はない。
- 拡張子を LFS 管理に足すと `.gitattributes` に追記される。
- clone で LFS の実体を全部取り、`.git/lfs/objects/` に置かれる。push の前に LFS アップロードが通る。
- GitHub の LFS が、git と同じ fine-grained PAT で通る。clone で実体が取れ、push で実体が届く。
- LFS のダウンロードに失敗したファイルはポインタのまま残り、「LFS(未取得)」と表示される。
- ファイルロックはできない。
- 長い clone、push、LFS 転送で `BGContinuedProcessingTask` の進捗が出る。

## 未検証のもの

上の「iPad で手で確認する項目」はすべて未検証。Xcode でのビルドも、iPad での起動も、ファイルアプリからの Documents 表示も未検証。Linux で見るのは `Packages/IOSGitCore` の `swift build` と `swift test`、それに XcodeGen 2.49.0 の `xcodegen generate` がプロジェクトファイルを書き出すこと。CI は `swift build` と `swift test` を `swift:6.4.3-noble` で実行する。`xcodegen` は CI では走らない。

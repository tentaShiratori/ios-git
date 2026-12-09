# 確認方法

Linux で自動確認できるのは `Packages/IOSGitCore` だけ。UI、実機、リモート、認証、LFS は iPad で手で確認する。この土台の時点ではアプリ本体がないので、iPad の項目は未実施。

## Linux

### 必要なもの

- Swift 6.2 以上。iOS 26 (`.iOS(.v26)`) を `Package.swift` に書くため。このリポジトリで実行したのは Swift 6.4.2（`swift-6.4.2-RELEASE-ubuntu24.04`）。GitKit 2.21.0 の CI と同じ版。
- Ubuntu 24.04 のパッケージ: `zlib1g-dev`、`libssl-dev`、`pkg-config`、`ca-certificates`。Swift.org が Ubuntu 24.04 に求めるコンパイラ周辺のパッケージも入れる。手順は `AGENTS.md`。
- GitKit は Linux で OpenSSL を `dlopen` する。HTTPS を使わないローカルテストでも、ビルドと実行のために `libssl` を入れておく。

### コマンド

```sh
cd Packages/IOSGitCore
swift build
swift test
```

`swift test` が通ること。テストは一時ディレクトリに対して行う。アサーションは公開した操作の結果（status、log、diff のテキスト、作業ツリー上のファイル内容、commit の成否）に対して行う。パッケージ内部の私的な状態は見ない。

### GitKit を直接使う土台の確認

1 本。土台と同じ範囲で、GitKit の API をテストから直接呼ぶ。

- `Repository.initialize` でリポジトリを作る
- ファイルを書き、add する前は status 上で未追跡である
- add して commit する
- `log` の件名がそのコミットメッセージである
- そのパスで絞った `log` に同じコミットが出る（ファイルが履歴に入っている）
- commit のあと status はクリーンで、そのパスは未追跡ではない

### アプリが呼ぶローカル操作

`LocalRepository` 経由。著者はリポジトリの `user.name` と `user.email` をテストが明示的に書く。ホストの git 設定（グローバルな `user.name` / `user.email`）や `GIT_AUTHOR_*` / `GIT_COMMITTER_*` には依存しない。

- 未追跡ファイルが status に出る。add するとステージされ、unstage すると再びステージされていない。unstage はインデックスだけを戻し、作業ツリーの内容は残る。追跡済みファイルのステージ済み変更を unstage したときも、作業ツリーは HEAD の内容に戻らない。
- `user.name` / `user.email` を設定して commit すると、log にメッセージとその著者が出る。どちらかが無い、または空白だけだと commit は失敗し、log は増えない。
- 変更を commit したあと、前のコミットへの diff にその変更が出る。作業ツリーとインデックスの差分も取れ、ステージするとその差分からは消える。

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

`swift test` は「GitKit を直接使う土台の確認」と「アプリが呼ぶローカル操作」の両方を実行する。lfs-test-server は起動しない。

## iPad で手で確認する項目

Xcode でアプリをビルドし、iPadOS 26 の実機で見る。シミュレータだけではファイルアプリ連携とバックグラウンド転送は足りない。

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

## この土台で未検証のもの

上の「iPad で手で確認する項目」はすべて未検証。Xcode でのビルドも未検証。Linux で見るのは `Packages/IOSGitCore` の `swift build` と `swift test` だけ。ローカル操作のロジックはそのテストで見る。CI も同じ 2 コマンドを `swift:6.4.3-noble` で実行する。iPad 上での init、status、add、unstage、commit、log、diff は未検証。

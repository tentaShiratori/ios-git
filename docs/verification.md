# 確認方法

Linux で自動確認できるのは `Packages/IOSGitCore` の `swift build` / `swift test` と、XcodeGen によるプロジェクトファイルの生成だけ。`swift test` には Git LFS のオフライン（ポインタ、`.git/lfs/objects/`、`lfs` フィルタ、`.gitattributes`）を含む。UI、実機、リモート、認証、LFS の転送は iPad と lfs-test-server で手で確認する。アプリの殻のソースはある。Xcode と iPad ではまだ見ていない。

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

`swift test` が通ること。テストは一時ディレクトリに対して行う。アサーションは公開した操作の結果（status、log、diff のテキスト、作業ツリー上のファイル内容、commit の成否、ブランチ一覧、現在ブランチ、ブランチ作成と切り替えの成否、`open` の成否、壊れたリポジトリのエラーとその表示用文言、フォルダ一覧、git init の成否）に対して行う。パッケージ内部の私的な状態は見ない。修復していないことは、壊した `.git` が開いたあともそのまま残っていることで見る。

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
- コミットがあるリポジトリでブランチを作ると、一覧にその名前が出て、現在ブランチになる。同名のローカルブランチがあるときは作成は失敗し、現在ブランチは変わらない。
- 別ブランチでコミットしたあと元のブランチへ切り替えると、作業ツリーのファイルと log がそのブランチの内容に戻る。ローカルブランチではない名前へは切り替えない。作業ツリーの変更で安全にチェックアウトできないときは失敗し、作業ツリーと現在ブランチは残る。強制はしない。

### 壊れたリポジトリ

`LocalRepository.open(at:)` 経由。表示用の文言は、投げられた `RepositoryError.broken` の `displayMessage` を見る。

- コミットが無いリポジトリも、コミットがあるリポジトリも開ける。開いたあとの log、現在ブランチ、status は、そのリポジトリの内容と一致する。
- `.git` が無いディレクトリを開くと `RepositoryError.broken` になる。`.git` は作られない。
- `.git` を消したディレクトリ、空の `.git`、ファイルに置き換えた `.git`、`HEAD` を消したか壊したディレクトリ、`objects` を消したか空にしたディレクトリ、HEAD が指すオブジェクトを消したディレクトリを開くと `RepositoryError.broken` になる。もう一度開いても同じで、壊した届け物は残る。修復、再初期化、隔離はしない。
- そのエラーの `displayMessage` は「リポジトリが壊れている」。
- 親リポジトリの中にある、`.git` が無いか空のフォルダは、親を開かない。
- 著者未設定の commit は `LocalGitError` のままで、壊れたリポジトリにはしない。そのフォルダは開ける。

### Documents のフォルダと公開した git init

- `IOSGitCore.initializeRepository`（中で `Repository.initialize`）が `.git` を作り、`HEAD` が指定した初期ブランチを指す。既定は `main`。同じパスでもう一度呼ぶと失敗する
- フォルダ一覧はファイルと隠しディレクトリを含めず、名前順になる。`.git` があるフォルダはリポジトリとして示す
- 新規フォルダの作成とその場での git init。空の名前、`/` を含む名前、既存の名前は失敗し、親の外にはディレクトリを作らない

### Git LFS（オフライン）

`GitLFS` と `LFSPointer`、`LFSObjectStore` 経由。ネットワークには出ない。lfs-test-server は使わない。

- ポインタの生成と解析が公式形式に合う。`version https://git-lfs.github.com/spec/v1`、`oid sha256:` と小文字 64 桁、`size`。空ファイルや、形式に合わないバイト列はポインタにしない。
- 実体を `.git/lfs/objects/OID[0:2]/OID[2:4]/OID`（ファイル名は oid 全体）に書き、読める。既にある oid は上書きしない。
- 拡張子を LFS 管理にすると `.gitattributes` に `*.ext filter=lfs diff=lfs merge=lfs -text` が足され、同じパターンが既にあれば足さない。
- その拡張子を add すると、インデックスに入るのはポインタである。作業ツリーには実体が残る。実体は所定のパスにあり、中身は作業ツリーと一致する。空ファイルはポインタにならない。既にポインタのファイルを add しても、ポインタのテキストを実体として格納しない。
- ポインタだけ checkout し、格納に実体がないとき、作業ツリーはポインタのままである。格納にあれば実体になる。
- ローカルな clone の `preparation` で `GitLFS.installFilter()` を呼ぶと、最初の checkout でも同じになる。オブジェクトをコピーしてから checkout すれば実体、無ければポインタ。

アプリターゲットのコンパイルはこのコマンドでは行わない。SwiftUI のソースは Linux の `swift test` に含まれない。Xcode プロジェクトの再生成は `AGENTS.md` の XcodeGen 2.49.0 の手順で、`xcodegen generate` がプロジェクトファイルを書き出すことまでを見る。

リモートと認証はこのコマンドでは確認しない。Git LFS の転送（Batch API、GitHub、lfs-test-server）も確認しない。そのテストはまだない。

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

通るのは「コマンド」にある init → add → commit → log、`LocalRepository` のローカル操作、ブランチ、壊れたリポジトリ、Documents のフォルダと git init、それに Git LFS のオフライン（ポインタ、オブジェクト格納、フィルタ、`.gitattributes`）。lfs-test-server は起動しない。`xcodegen` はこのワークフローでは走らない。

## iPad で手で確認する項目

Xcode でアプリをビルドし、iPadOS 26 の実機で見る。シミュレータだけではファイルアプリ連携とバックグラウンド転送は足りない。

このアプリの殻について、次は未実施。issue の実装では iPad も Xcode も動かしていない。

- Xcode で `ios-git.xcodeproj` を開き、iPad 向けにビルドできる。ターゲットは iPad 専用（`TARGETED_DEVICE_FAMILY` は iPad）。deployment target は iPadOS 26。
- 起動すると、アプリの Documents にあるフォルダが一覧される。ファイルと隠しディレクトリは出ない。
- 「新規」からフォルダを作ると、その場で git init され、一覧に git として出る。空の名前や既存の名前では作れない。
- 未初期化のフォルダで「git init」すると、そのフォルダがリポジトリになる。
- ファイルアプリからその Documents が見える (`UIFileSharingEnabled` と `LSSupportsOpeningDocumentsInPlace`)。

### ローカル操作と壊れたリポジトリの表示

開いたリポジトリの画面について、次は未実施。この issue の実装では iPad も Xcode も動かしていない。

- `.git` があるフォルダを開くと、状態、履歴、差分、ブランチの画面が出る。操作は `LocalRepository` の status、add、unstage、commit、log、diff、`localBranches`、`currentBranch`、`createBranch`、`switchBranch` を呼ぶ。
- 状態の画面で、未追跡と未ステージの変更は add でき、ステージ済みは unstage できる。unstage のあと、作業ツリーのファイルは残る。
- 著者の欄に `user.name` と `user.email` を入力して保存すると、そのリポジトリの設定になる。入力してコミットすると、その著者で commit され、履歴にメッセージと著者が出る。
- `user.name` または `user.email` が空、または空白だけのままコミットすると、「著者を設定してください」と出て、コミットは増えない。
- 履歴に commit の件名、著者、SHA の先頭が出る。差分は作業ツリーとインデックス、または履歴から選んだ 2 つのコミットを比べる。
- ブランチの一覧に現在のブランチが分かる。新しい名前で作成すると、そのブランチへ切り替わる。同名のときは「既にあります」と出て、現在のブランチは変わらない。一覧にある別のブランチへ切り替えられる。作業ツリーの変更で切り替えられないときは、強制せずにエラーが出て、現在のブランチと作業ツリーは残る。
- `.git` が空、ファイル、`HEAD` や objects が欠けているフォルダを開くと、画面に「リポジトリが壊れている」だけが出る。修復、再初期化、`.git` を隔離する操作は出ない。この文言は `RepositoryError.broken` の `displayMessage`。
- `.git` が無いフォルダは、この画面を開かず「git init」のままである。
- この画面にリモート、認証、PAT の設定、Git LFS、バックグラウンド進捗は無い。

製品全体として、あとから手で確認するもの:

- アプリが iPadOS 26 で起動する。UI は SwiftUI。
- 扱えるのはアプリの Documents の中に作ったフォルダだけである。
- ファイルアプリからその Documents が見える (`UIFileSharingEnabled` と `LSSupportsOpeningDocumentsInPlace`)。
- `.git` を壊すと、開いた画面には「リポジトリが壊れている」だけが出る。修復の操作は出ない。
- ローカル操作: init、status、add、unstage、commit、log、diff、ブランチの一覧・作成・切り替え。commit の前に、そのリポジトリの `user.name` と `user.email` を設定できる。未設定のままでは commit できない。
- GitHub への clone、fetch、pull、push。pull は fast-forward のときだけ成功し、できないときはエラーで止まる。コンフリクト解決とマージはできない。
- HTTPS の fine-grained PAT をキーチェーンに保存し、その PAT で GitHub への clone と push ができる。SSH と OAuth はない。
- 拡張子を LFS 管理に足すと `.gitattributes` に追記される。ポインタ化と、実体が無いときの作業ツリーは Linux の `swift test` で見る。この画面の操作は未実施。
- clone で LFS の実体を全部取り、`.git/lfs/objects/` に置かれる。push の前に LFS アップロードが通る。
- GitHub の LFS が、git と同じ fine-grained PAT で通る。clone で実体が取れ、push で実体が届く。
- LFS のダウンロードに失敗したファイルはポインタのまま残り、「LFS(未取得)」と表示される。ポインタのまま残ることは Linux で見る。表示は未実施。
- ファイルロックはできない。
- 長い clone、push、LFS 転送で `BGContinuedProcessingTask` の進捗が出る。

## 未検証のもの

上の「iPad で手で確認する項目」はすべて未検証。Xcode でのビルドも、iPad での起動も、ファイルアプリからの Documents 表示も未検証。Linux で見るのは `Packages/IOSGitCore` の `swift build` と `swift test`、それに XcodeGen 2.49.0 の `xcodegen generate` がプロジェクトファイルを書き出すこと。CI は `swift build` と `swift test` を `swift:6.4.3-noble` で実行する。`xcodegen` は CI では走らない。SwiftUI のソースは `swift test` に含まれない。ローカル操作のロジックと、壊れたリポジトリの型と表示用文言、Git LFS のオフライン（ポインタ、`.git/lfs/objects/`、clean / smudge、`.gitattributes`）は、そのテストで見る。画面に「リポジトリが壊れている」と出るか、著者未設定の commit を画面が止めるか、status、add、unstage、commit、log、diff、ブランチの作成と切り替えが iPad でできるかは未検証。GitHub の LFS、Batch API、lfs-test-server、「LFS(未取得)」の表示も未検証。

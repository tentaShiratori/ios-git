# 確認方法

Linux で自動確認できるのは `Packages/IOSGitCore` の `swift build` / `swift test` と、XcodeGen によるプロジェクトファイルの生成だけ。`swift test` には、ローカル操作、壊れたリポジトリ、メモリ上の PAT 保存と、保存した PAT から作った `CredentialProvider` が `Credentials.token` を返すこと、`file://` の bare に対する clone / fetch / pull / push、Git LFS のオフライン、lfs-test-server への Batch API と basic 転送を含む。設定画面、キーチェーンへの実保存、GitHub への認証、本物の GitHub の git と LFS、実機は iPad で手で確認する。アプリの殻のソースはある。Xcode と iPad ではまだ見ていない。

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

`swift test` が通ること。テストは一時ディレクトリに対して行う。アサーションは公開した操作の結果（status、log、diff のテキスト、作業ツリー上のファイル内容、commit の成否、ブランチ一覧、現在ブランチ、ブランチ作成と切り替えの成否、`open` の成否、壊れたリポジトリのエラーとその表示用文言、フォルダ一覧、git init の成否、clone / fetch / pull / push の成否、pull の結果、進捗コールバックに渡った行、LFS の実体と `unfetchedLFSFiles`）と、作業ツリー、`.git/HEAD`、`.git/lfs/objects/`、remote-tracking の ref、`.git/MERGE_HEAD` の有無に対して行う。パッケージ内部の私的な状態は見ない。修復していないことは、壊した `.git` が開いたあともそのまま残っていることで見る。PAT のテストは公開した保存プロトコルと、返った `Credentials` を見る。リモートのテストは本物の GitHub に繋がない。LFS の転送テストは lfs-test-server にだけ繋ぐ。

### GitKit を直接使う土台の確認

1 本。土台と同じ範囲で、GitKit の API をテストから直接呼ぶ。

init → add → commit → log の 1 本:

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

`GitLFS` と `LFSPointer`、`LFSObjectStore` 経由。この節のテストはネットワークに出ない。

- ポインタの生成と解析が公式形式に合う。`version https://git-lfs.github.com/spec/v1`、`oid sha256:` と小文字 64 桁、`size`。空ファイルや、形式に合わないバイト列はポインタにしない。
- 実体を `.git/lfs/objects/OID[0:2]/OID[2:4]/OID`（ファイル名は oid 全体）に書き、読める。既にある oid は上書きしない。
- 拡張子を LFS 管理にすると `.gitattributes` に `*.ext filter=lfs diff=lfs merge=lfs -text` が足され、同じパターンが既にあれば足さない。
- その拡張子を add すると、インデックスに入るのはポインタである。作業ツリーには実体が残る。実体は所定のパスにあり、中身は作業ツリーと一致する。空ファイルはポインタにならない。既にポインタのファイルを add しても、ポインタのテキストを実体として格納しない。
- ポインタだけ checkout し、格納に実体がないとき、作業ツリーはポインタのままである。格納にあれば実体になる。
- ローカルな clone の `preparation` で `GitLFS.installFilter()` を呼ぶと、最初の checkout でも同じになる。オブジェクトをコピーしてから checkout すれば実体、無ければポインタ。

### PAT の保存（メモリ実装）と `CredentialProvider`

公開した保存プロトコルと、返った `Credentials` を見る。キーチェーン実装はこのコマンドでは動かさない。Linux では Security フレームワークを呼ばない。

- 未保存の読み出しは nil。保存した文字列を読み出せる。前後の空白は除く。別の値で保存し直すと、読み出しは新しい値になる
- 空白だけを保存しようとすると失敗し、既にあるトークンは残る。エラーの説明にトークン文字列は含まれない
- 削除すると再び nil。未保存のまま削除しても失敗しない
- 保存した PAT から作った `CredentialProvider` は、`CredentialKind.userPassword` のとき `Credentials.token` を返す。ユーザー名の既定は GitKit と同じ `x-access-token`。URL に別のユーザー名があっても同じ。呼び出した時点の保存内容を読む
- 未保存のとき、読み出しに失敗したとき、user/password 以外（SSH 鍵やユーザー名だけ）を求められたときは nil
- メモリ実装の `description` にトークン文字列は出ない

### リモート（clone / fetch / pull / push）

`LocalRepository` 経由。相手は一時ディレクトリの bare リポジトリで、URL は `file://`。CI からも、このコマンドからも、本物の GitHub には繋げない。pull は fetch のあと、GitKit の `Repository.merge(ref:fastForward:)` を `FastForwardMode.onlyFastForward` で呼ぶ。マージコミットは作らない。

- bare を `file://` で clone すると、作業ツリーにファイルが来て、log にそのコミットが出る。もう一度 pull しても HEAD は動かない。
- 別の clone がコミットを push したあと fetch すると、remote-tracking の ref がその SHA になる。HEAD と作業ツリーのファイルは fetch だけでは動かない。push したコミットは、新しい clone の log と作業ツリーから見える。
- リモートだけが進んでいるとき、pull は fast-forward で HEAD をそのコミットに進め、作業ツリーのファイルが更新される。log にマージコミットは無い。もう一度 pull しても HEAD は動かない。
- ローカルとリモートが分岐しているとき、pull は `RemoteGitError.notFastForward` で止まる。HEAD、現在ブランチ、作業ツリーは pull の前のまま。log に相手のコミットもマージコミットも増えない。`.git/MERGE_HEAD` は残らない。
- fetch、push、fast-forward の pull では、進捗コールバックに空でない行が渡る。clone も同じコールバックを GitKit に渡す。`file://` の clone は、GitKit がローカル転送の進捗行を出さないので、行が空でも失敗にしない。`BGContinuedProcessingTask` への接続はここでは見ない。
- 資格情報は `InMemoryPersonalAccessTokenStore` の `credentialProvider` を渡す。127.0.0.1 の HTTP が Basic 認証の 401 を返し続けるとき、clone / fetch / pull / push は `RemoteGitError.authenticationFailed` で止まる。プロバイダが呼ばれ、保存した PAT がユーザー名 `x-access-token` の Basic 認証に載る。エラーの説明にトークンは出ない。この HTTP は git の中身を返さない。本物の GitHub への認証と、HTTPS での clone / push は未検証。

### Git LFS（転送）

`LocalRepository` の clone と push。git の相手は `file://` の bare。LFS の相手は公式の [lfs-test-server](https://github.com/git-lfs/lfs-test-server)。コミットした `.lfsconfig` の `lfs.url` がサーバーを指す。認証はメモリ上の PAT から作った `CredentialProvider` で、ユーザー名は `x-access-token`。サーバーの Basic 認証のパスワードに同じ文字列を載せる。本物の GitHub LFS には繋げない。

ピンは `github.com/git-lfs/lfs-test-server@v0.4.1-0.20251217053250-d27ad23fddc1`。Go 1.20 以上。`CGO_ENABLED=0` でビルドできる。

`IOSGIT_LFS_TEST_URL` が無いとき、テストが PATH 上の `lfs-test-server` を一時ポートで起動する。管理ユーザーは `x-access-token`、パスワードはテスト内の文字列。手元では次で足りる。

```sh
GOBIN="$HOME/.local/bin" CGO_ENABLED=0 go install github.com/git-lfs/lfs-test-server@v0.4.1-0.20251217053250-d27ad23fddc1
export PATH="$HOME/.local/bin:$PATH"
cd Packages/IOSGitCore
swift test
```

CI は先にサーバーを立て、環境変数を渡してから `swift test` する。自分で同じ形にするときは、別の端末でサーバーを起動し、テストの前に環境変数を出す。

```sh
export LFS_LISTEN=tcp://127.0.0.1:8080
export LFS_HOST=127.0.0.1:8080
export LFS_SCHEME=http
export LFS_CONTENTPATH=/tmp/lfs-content
export LFS_METADB=/tmp/lfs.db
export LFS_ADMINUSER=x-access-token
export LFS_ADMINPASS=lfs-test-token
mkdir -p "$LFS_CONTENTPATH"
lfs-test-server
```

```sh
export IOSGIT_LFS_TEST_URL=http://127.0.0.1:8080
export IOSGIT_LFS_TEST_USER=x-access-token
export IOSGIT_LFS_TEST_PASSWORD=lfs-test-token
cd Packages/IOSGitCore
swift test
```

`LFS_ADMINUSER` と `LFS_ADMINPASS` を両方置くと、その組が Batch API とオブジェクトの GET / PUT の Basic 認証になる。どちらかが空だと管理画面が無く、既定では API も認証必須のままなので、テストは両方置く。

確認すること:

- LFS 管理のファイルを含むリポジトリを clone すると、実体が `.git/lfs/objects/OID[0:2]/OID[2:4]/OID` にあり、作業ツリーは実体、status はクリーンである。git オブジェクトはポインタのまま。別の clone でも同じ実体が取れる。相手だけが進んだあと pull すると、増えた LFS も実体になる。
- 一度アップロードしたオブジェクトを含む次の push も通る。サーバーが upload アクションを省いても、git の push は続く。
- ダウンロードに失敗すると、作業ツリーはポインタのまま残る。`unfetchedLFSFiles` にその path と oid と size が入り、`displayMessage` は「LFS(未取得)」。一部だけ失敗したときは、取れたファイルだけ実体になる。開いたあとに `reloadUnfetchedLFSFiles()` を呼ぶと、同じ一覧になる。
- LFS の取得と送信は、clone / pull / push の `progress` に「LFS を取得しています: N%」「LFS を送信しています: N%」を渡す。画面の `BGContinuedProcessingTask` はこの行を同じコールバックで受ける。タスク自体はこのコマンドでは動かさない。
- 資格情報が違う、またはサーバーに届かないときは `LFSTransferError` で止まる。bare の `refs/heads/main` は増えない。エラーの説明にトークンは出ない。
- ローカルの `lfs.url` は `.lfsconfig` より優先される。どちらも無い `file://` への push は `LFSTransferError.endpointNotFound` で、git は送らない。
- GitHub の LFS が同じ fine-grained PAT で通るか、Contents の読み書き以外にどの権限が要るかは未検証。iPad で手確認する。公式ドキュメントに「LFS に fine-grained PAT を使える」と明記した一文は見つかっていない。

アプリターゲットのコンパイルはこのコマンドでは行わない。SwiftUI のソースは Linux の `swift test` に含まれない。Xcode プロジェクトの再生成は `AGENTS.md` の XcodeGen 2.49.0 の手順で、`xcodegen generate` がプロジェクトファイルを書き出すことまでを見る。

メモリ上の PAT 保存と `CredentialProvider`、`file://` の clone / fetch / pull / push、Git LFS のオフラインと lfs-test-server への転送はこのコマンドで確認する。キーチェーンへの実保存、設定画面、本物の GitHub への認証、GitHub への clone / fetch / pull / push、GitHub の LFS は確認しない。

### CI

上のコマンドを、pull request と `main` への push のたびに GitHub Actions で実行する。ワークフローは [`.github/workflows/iosgitcore.yml`](../.github/workflows/iosgitcore.yml)。

使う環境:

- ランナーは `ubuntu-24.04`。
- コンテナは公式イメージ `swift:6.4.3-noble`（Ubuntu 24.04 上の Swift 6.4.3）。`swift-actions/setup-swift` は使わない。

手順:

1. `apt-get update` を実行し、`zlib1g-dev`、`libssl-dev`、`pkg-config`、`ca-certificates`、`golang-go` を入れる。コンテナは root で動くので `sudo` は付けない。公式イメージには git、`pkg-config`、`zlib1g-dev` が既に入っている。`libssl-dev` は GitKit が OpenSSL を `dlopen` するためにここで入れる。
2. リポジトリをチェックアウトする。
3. `CGO_ENABLED=0 GOBIN=/usr/local/bin go install github.com/git-lfs/lfs-test-server@v0.4.1-0.20251217053250-d27ad23fddc1` で lfs-test-server を入れる。
4. `Packages/IOSGitCore` で `swift build` を実行する。
5. lfs-test-server を `127.0.0.1:8080` で起動する。`LFS_ADMINUSER` は `x-access-token`、`LFS_ADMINPASS` は CI 用の固定文字列。コンテンツとメタデータはランナーの一時ディレクトリに置く。待受の確認は bash の `/dev/tcp` で行う。コンテナジョブの既定シェルは `sh` なので、この step は `shell: bash` にする。
6. `IOSGIT_LFS_TEST_URL`、`IOSGIT_LFS_TEST_USER`、`IOSGIT_LFS_TEST_PASSWORD` をそのサーバーに合わせ、同じディレクトリで `swift test` を実行する。

通るのは init → add → commit → log、Documents のフォルダと git init、ローカル操作、ブランチ、壊れたリポジトリ、メモリ上の PAT 保存と `CredentialProvider`、`file://` の clone / fetch / pull / push、Git LFS のオフライン、lfs-test-server への Batch API と basic 転送。資格情報の git 側の確認は、テスト自身が 127.0.0.1 で返す 401 だけを見る。本物の GitHub には繋げない。`xcodegen` はこのワークフローでは走らない。キーチェーンと GitHub 認証、GitHub の LFS はここでは見ない。

## iPad で手で確認する項目

Xcode でアプリをビルドし、iPadOS 26 の実機で見る。シミュレータだけではファイルアプリ連携とバックグラウンド転送は足りない。

このアプリの殻について、次は未実施。issue の実装では iPad も Xcode も動かしていない。

- Xcode で `ios-git.xcodeproj` を開き、iPad 向けにビルドできる。ターゲットは iPad 専用（`TARGETED_DEVICE_FAMILY` は iPad）。deployment target は iPadOS 26。
- 起動すると、アプリの Documents にあるフォルダが一覧される。ファイルと隠しディレクトリは出ない。
- 「新規」からフォルダを作ると、その場で git init され、一覧に git として出る。空の名前や既存の名前では作れない。
- 未初期化のフォルダで「git init」すると、そのフォルダがリポジトリになる。
- ファイルアプリからその Documents が見える (`UIFileSharingEnabled` と `LSSupportsOpeningDocumentsInPlace`)。
- 設定を開くと、fine-grained PAT を入力して保存できる。保存後は「保存済み」とだけ出て、トークン本体は再表示されない。削除すると未保存に戻る。画面とログに PAT は出ない。

### ローカル操作と壊れたリポジトリの表示

開いたリポジトリの画面について、次は未実施。この issue の実装では iPad も Xcode も動かしていない。

- `.git` があるフォルダを開くと、状態、履歴、差分、ブランチ、リモート、LFS の画面が出る。ローカル操作は `LocalRepository` の status、add、unstage、commit、log、diff、`localBranches`、`currentBranch`、`createBranch`、`switchBranch` を呼ぶ。リモートと LFS は次の節。
- 状態の画面で、未追跡と未ステージの変更は add でき、ステージ済みは unstage できる。unstage のあと、作業ツリーのファイルは残る。
- 著者の欄に `user.name` と `user.email` を入力して保存すると、そのリポジトリの設定になる。入力してコミットすると、その著者で commit され、履歴にメッセージと著者が出る。
- `user.name` または `user.email` が空、または空白だけのままコミットすると、「著者を設定してください」と出て、コミットは増えない。
- 履歴に commit の件名、著者、SHA の先頭が出る。差分は作業ツリーとインデックス、または履歴から選んだ 2 つのコミットを比べる。
- ブランチの一覧に現在のブランチが分かる。新しい名前で作成すると、そのブランチへ切り替わる。同名のときは「既にあります」と出て、現在のブランチは変わらない。一覧にある別のブランチへ切り替えられる。作業ツリーの変更で切り替えられないときは、強制せずにエラーが出て、現在のブランチと作業ツリーは残る。
- `.git` が空、ファイル、`HEAD` や objects が欠けているフォルダを開くと、画面に「リポジトリが壊れている」だけが出る。修復、再初期化、`.git` を隔離する操作は出ない。この文言は `RepositoryError.broken` の `displayMessage`。
- `.git` が無いフォルダは、この画面を開かず「git init」のままである。
- 状態、履歴、差分、ブランチの画面に拡張子の追跡は無い。リモートは「リモート」、LFS は「LFS」。状態の一覧では、未取得のパスに `LFSUnfetchedFile.displayMessage` を足す。

### リモート操作とバックグラウンド進捗

clone、fetch、pull、push の画面について、次は未実施。この issue の実装では iPad も Xcode も動かしていない。Linux の `swift test` は SwiftUI と `BGContinuedProcessingTask` を実行しない。

- Documents の「clone」から、GitHub の HTTPS URL（`https://github.com/owner/repo` または末尾 `.git`）とフォルダ名を入れて clone できる。`http`、SSH、GitHub 以外のホスト、トークンを含む URL は「GitHub の HTTPS URL を入力してください」と出て、clone しない。
- PAT が未保存のときは clone、fetch、pull、push を始めず、設定を開く導線が出る。保存後は「保存済み」とだけ出て、トークンは出ない。呼び出しは #9 のキーチェーン保存と `credentialProvider`。
- 開いたリポジトリの「リモート」で、リモート名（既定 `origin`）に対して fetch、pull、push ができる。呼び出しは `LocalRepository` の fetch、pull、push。
- pull が fast-forward できたときは HEAD が進む。既に最新なら「最新です」と出る。`RemoteGitError.notFastForward` のときは「fast-forward できないので止めました」と出て止まり、マージやコンフリクト解決の操作は出ない。
- clone、pull、push は、ボタンを押したあとフォアグラウンドで `BGContinuedProcessingTask` を登録して提出する。識別子は `jp.tentashiratori.ios-git.transfer.` に一意な接尾辞を足したもので、Info.plist の `BGTaskSchedulerPermittedIdentifiers` は `jp.tentashiratori.ios-git.transfer.*`。進捗行は `ProgressReporting` の `progress` と画面の進捗に載る。システムの表示からキャンセルすると expiration handler が立ち、戻ったところで `setTaskCompleted(success: false)` になり、画面は「キャンセルしました」になる。
- アプリを切り替えても clone、pull、push の進捗がシステムに残り、キャンセルできる。fetch は LFS を取得しないので、この継続処理には載せない。pull は LFS の取得を含むので載せる。LFS の行は「LFS を取得しています: N%」と「LFS を送信しています: N%」で、git の進捗と同じ `progress` に渡る。
- git の転送に GPU は使わない。Background GPU Access の capability は付けていない。`UIBackgroundModes` も付けていない。公式の手順記事と WWDC25 session 227 は、この API に `UIBackgroundModes` が要るとは書いていない。実機が無ければ、plist の識別子が無いと提出が失敗するか、`UIBackgroundModes` が別途要るかは未検証。
- GitKit の進捗コールバックは転送を中断しない。キャンセルのあと、進行中の clone や push がすぐ止まるかは未検証。呼び出しが戻ってから失敗として完了する。

製品全体として、あとから手で確認するもの:

- アプリが iPadOS 26 で起動する。UI は SwiftUI。
- 扱えるのはアプリの Documents の中に作ったフォルダだけである。
- ファイルアプリからその Documents が見える (`UIFileSharingEnabled` と `LSSupportsOpeningDocumentsInPlace`)。
- `.git` を壊すと、開いた画面には「リポジトリが壊れている」だけが出る。修復の操作は出ない。
- ローカル操作: init、status、add、unstage、commit、log、diff、ブランチの一覧・作成・切り替え。commit の前に、そのリポジトリの `user.name` と `user.email` を設定できる。未設定のままでは commit できない。
- GitHub への clone、fetch、pull、push。pull は fast-forward のときだけ成功し、できないときはエラーで止まる。コンフリクト解決とマージはできない。Linux の `file://` では同じ成否を確認済み。GitHub 上での手確認は未実施。
- HTTPS の fine-grained PAT をキーチェーンに保存し、アプリを起動し直しても「保存済み」のままである。その PAT で GitHub への clone と push ができる。SSH と OAuth はない。git 操作用の出発点は Contents の読み取り（clone / fetch）と書き込み（push）。公式ドキュメントに「LFS に fine-grained PAT を使える」と明記した一文は見つかっていない。LFS に追加の権限が要るかは未検証。この手確認は未実施。
- 拡張子を LFS 管理に足すと `.gitattributes` に追記される。ポインタ化と、実体が無いときの作業ツリーは Linux の `swift test` で見る。画面の操作は下の「Git LFS の画面」。未実施。
- clone で LFS の実体を全部取り、`.git/lfs/objects/` に置かれる。push の前に LFS アップロードが通る。lfs-test-server では Linux の `swift test` で確認済み。GitHub の LFS では未実施。
- GitHub の LFS が、git と同じ fine-grained PAT で通る。clone で実体が取れ、push で実体が届く。どの権限が要るかも未検証。
- LFS のダウンロードに失敗したファイルはポインタのまま残り、「LFS(未取得)」と表示される。ポインタのまま残ること、`LFSUnfetchedFile.displayMessage` が「LFS(未取得)」であること、開いたあとの `reloadUnfetchedLFSFiles()` が同じ一覧を返すことは Linux で見る。画面の表示は未実施。
- ファイルロックはできない。画面にも出さない。
- 長い clone、pull、push で `BGContinuedProcessingTask` の進捗が出て、アプリを切り替えても残り、キャンセルできる。LFS の取得と送信の行は、同じ `ContinuedGitTransfer` の `progress` に渡る。行がコールバックへ出ることは Linux の `swift test` で見る。システムの進捗表示は未実施。

### Git LFS の画面

拡張子の追跡と「LFS(未取得)」について、次は未実施。この issue の実装では iPad も Xcode も動かしていない。

- 開いたリポジトリの「LFS」で拡張子を入れ、「この拡張子を LFS で管理する」を押すと `GitLFS.track(fileExtension:in:)` が呼ばれ、`.gitattributes` に `*.ext filter=lfs diff=lfs merge=lfs -text` が足される。`bin`、`.bin`、`*.bin` は同じ行になる。同じパターンが既に `filter=lfs` なら足さない。空や `/` を含む拡張子は「拡張子として使えません」と出て、ファイルは増えない。
- 作業ツリーがポインタのままのファイルは、「LFS」の未取得一覧にパスと「LFS(未取得)」が出る。文言は `LFSUnfetchedFile.displayMessage`。開くときに `reloadUnfetchedLFSFiles()` を呼ぶ。状態の一覧に同じパスがあれば、キャプションにも同じ文言を足す。
- pull の完了メッセージに、取れなかったパスと「LFS(未取得)」が出る。clone のあとフォルダを開いても、同じ一覧が出る。
- ファイルロックのボタンや説明は出ない。
- clone と push に含まれる LFS、および pull の LFS 取得は `ContinuedGitTransfer`（`BGContinuedProcessingTask`）の進捗になる。行は「LFS を取得しています: N%」「LFS を送信しています: N%」。fetch はこの継続処理に載せない。

## 未検証のもの

上の「iPad で手で確認する項目」はすべて未検証。Xcode でのビルドも、iPad での起動も、ファイルアプリからの Documents 表示も未検証。設定画面、キーチェーンへの実保存、本物の GitHub への認証も未検証。画面に「リポジトリが壊れている」と出るか、著者未設定の commit を画面が止めるか、status、add、unstage、commit、log、diff、ブランチの作成と切り替えが iPad でできるかは未検証。本物の GitHub への clone / fetch / pull / push と、iPad でのそれらの操作と、PAT 未保存のときの設定への誘導と、fast-forward できない pull の画面上の停止と、`BGContinuedProcessingTask` の登録、進捗、キャンセルは未検証。Info.plist の `BGTaskSchedulerPermittedIdentifiers` は WWDC25 session 227 に従って入れた。手順記事の本文にはこのキーが無く、実機での必須性は未検証。`UIBackgroundModes` と Background GPU Access は入れていない。GitHub の LFS が同じ fine-grained PAT で通るか、必要な権限も未検証。拡張子を足す画面と「LFS(未取得)」の表示は未検証。

Linux で見るのは `Packages/IOSGitCore` の `swift build` と `swift test`（メモリ上の PAT 保存と、`CredentialProvider` が `Credentials.token` を返すこと、ローカル操作、壊れたリポジトリの型と表示用文言、`file://` の bare に対する clone / fetch / pull / push、127.0.0.1 の 401 に PAT が渡ること、Git LFS のオフライン、lfs-test-server への Batch API と basic 転送、ダウンロード失敗時にポインタが残り `displayMessage` が「LFS(未取得)」であること、開いたあとの `reloadUnfetchedLFSFiles()`、LFS の進捗行が `progress` に渡ること）、それに XcodeGen 2.49.0 の `xcodegen generate` がプロジェクトファイルを書き出すこと。CI は lfs-test-server を立ててから `swift build` と `swift test` を `swift:6.4.3-noble` で実行する。`xcodegen` は CI では走らない。CI は GitHub の git ホストにも GitHub の LFS にも繋げない。SwiftUI のソースは `swift test` に含まれない。

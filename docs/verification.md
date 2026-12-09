# 確認方法

Linux で自動確認できるのは `Packages/IOSGitCore` の `swift build` / `swift test` と、XcodeGen によるプロジェクトファイルの生成だけ。`swift test` には、メモリ上の PAT 保存と、保存した PAT から作った `CredentialProvider` が `Credentials.token` を返すこと、Git LFS のオフライン（ポインタ、`.git/lfs/objects/`、`lfs` フィルタ、`.gitattributes`）、それに `file://` の bare リポジトリに対する clone / fetch / pull / push を含む。設定画面、キーチェーンへの実保存、GitHub への認証、実機、LFS の転送は iPad と lfs-test-server で手で確認する。本物の GitHub への clone / fetch / pull / push も iPad で手で確認する。アプリの殻のソースはある。Xcode と iPad ではまだ見ていない。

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

`swift test` が通ること。テストは一時ディレクトリに対して行う。アサーションは公開した操作の結果（status、log、diff のテキスト、作業ツリー上のファイル内容、commit の成否、ブランチ一覧、現在ブランチ、ブランチ作成と切り替えの成否、`open` の成否、壊れたリポジトリのエラーとその表示用文言、フォルダ一覧、git init の成否、clone / fetch / pull / push の成否、pull の結果、進捗コールバックに渡った行）と、作業ツリー、`.git/HEAD`、remote-tracking の ref、`.git/MERGE_HEAD` の有無に対して行う。パッケージ内部の私的な状態は見ない。修復していないことは、壊した `.git` が開いたあともそのまま残っていることで見る。PAT のテストは公開した保存プロトコルと、返った `Credentials` を見る。リモートのテストは本物の GitHub に繋がない。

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

### Git LFS（オフライン）

`GitLFS` と `LFSPointer`、`LFSObjectStore` 経由。ネットワークには出ない。lfs-test-server は使わない。

- ポインタの生成と解析が公式形式に合う。`version https://git-lfs.github.com/spec/v1`、`oid sha256:` と小文字 64 桁、`size`。空ファイルや、形式に合わないバイト列はポインタにしない。
- 実体を `.git/lfs/objects/OID[0:2]/OID[2:4]/OID`（ファイル名は oid 全体）に書き、読める。既にある oid は上書きしない。
- 拡張子を LFS 管理にすると `.gitattributes` に `*.ext filter=lfs diff=lfs merge=lfs -text` が足され、同じパターンが既にあれば足さない。
- その拡張子を add すると、インデックスに入るのはポインタである。作業ツリーには実体が残る。実体は所定のパスにあり、中身は作業ツリーと一致する。空ファイルはポインタにならない。既にポインタのファイルを add しても、ポインタのテキストを実体として格納しない。
- ポインタだけ checkout し、格納に実体がないとき、作業ツリーはポインタのままである。格納にあれば実体になる。
- ローカルな clone の `preparation` で `GitLFS.installFilter()` を呼ぶと、最初の checkout でも同じになる。オブジェクトをコピーしてから checkout すれば実体、無ければポインタ。

アプリターゲットのコンパイルはこのコマンドでは行わない。SwiftUI のソースは Linux の `swift test` に含まれない。Xcode プロジェクトの再生成は `AGENTS.md` の XcodeGen 2.49.0 の手順で、`xcodegen generate` がプロジェクトファイルを書き出すことまでを見る。

メモリ上の PAT 保存と `CredentialProvider` の組み立て、Git LFS のオフライン、`file://` の clone / fetch / pull / push はこのコマンドで確認する。キーチェーンへの実保存、設定画面、本物の GitHub への認証、GitHub への clone / fetch / pull / push、Git LFS の転送（Batch API、GitHub、lfs-test-server）は確認しない。転送のテストはまだない。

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

通るのは「コマンド」にある init → add → commit → log、`LocalRepository` のローカル操作、ブランチ、壊れたリポジトリ、Documents のフォルダと git init、メモリ上の PAT 保存と `CredentialProvider`、Git LFS のオフライン（ポインタ、オブジェクト格納、フィルタ、`.gitattributes`）、それに `file://` の clone / fetch / pull / push。資格情報の確認はテスト自身が 127.0.0.1 で返す 401 だけを見る。本物の GitHub には繋げない。lfs-test-server は起動しない。`xcodegen` はこのワークフローでは走らない。キーチェーンと GitHub 認証はここでは見ない。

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

- `.git` があるフォルダを開くと、状態、履歴、差分、ブランチ、リモートの画面が出る。ローカル操作は `LocalRepository` の status、add、unstage、commit、log、diff、`localBranches`、`currentBranch`、`createBranch`、`switchBranch` を呼ぶ。リモートは次の節。
- 状態の画面で、未追跡と未ステージの変更は add でき、ステージ済みは unstage できる。unstage のあと、作業ツリーのファイルは残る。
- 著者の欄に `user.name` と `user.email` を入力して保存すると、そのリポジトリの設定になる。入力してコミットすると、その著者で commit され、履歴にメッセージと著者が出る。
- `user.name` または `user.email` が空、または空白だけのままコミットすると、「著者を設定してください」と出て、コミットは増えない。
- 履歴に commit の件名、著者、SHA の先頭が出る。差分は作業ツリーとインデックス、または履歴から選んだ 2 つのコミットを比べる。
- ブランチの一覧に現在のブランチが分かる。新しい名前で作成すると、そのブランチへ切り替わる。同名のときは「既にあります」と出て、現在のブランチは変わらない。一覧にある別のブランチへ切り替えられる。作業ツリーの変更で切り替えられないときは、強制せずにエラーが出て、現在のブランチと作業ツリーは残る。
- `.git` が空、ファイル、`HEAD` や objects が欠けているフォルダを開くと、画面に「リポジトリが壊れている」だけが出る。修復、再初期化、`.git` を隔離する操作は出ない。この文言は `RepositoryError.broken` の `displayMessage`。
- `.git` が無いフォルダは、この画面を開かず「git init」のままである。
- 状態、履歴、差分、ブランチの画面に Git LFS は無い。リモートは別の「リモート」画面。

### リモート操作とバックグラウンド進捗

clone、fetch、pull、push の画面について、次は未実施。この issue の実装では iPad も Xcode も動かしていない。Linux の `swift test` は SwiftUI と `BGContinuedProcessingTask` を実行しない。

- Documents の「clone」から、GitHub の HTTPS URL（`https://github.com/owner/repo` または末尾 `.git`）とフォルダ名を入れて clone できる。`http`、SSH、GitHub 以外のホスト、トークンを含む URL は「GitHub の HTTPS URL を入力してください」と出て、clone しない。
- PAT が未保存のときは clone、fetch、pull、push を始めず、設定を開く導線が出る。保存後は「保存済み」とだけ出て、トークンは出ない。呼び出しは #9 のキーチェーン保存と `credentialProvider`。
- 開いたリポジトリの「リモート」で、リモート名（既定 `origin`）に対して fetch、pull、push ができる。呼び出しは `LocalRepository` の fetch、pull、push。
- pull が fast-forward できたときは HEAD が進む。既に最新なら「最新です」と出る。`RemoteGitError.notFastForward` のときは「fast-forward できないので止めました」と出て止まり、マージやコンフリクト解決の操作は出ない。
- clone と push は、ボタンを押したあとフォアグラウンドで `BGContinuedProcessingTask` を登録して提出する。識別子は `jp.tentashiratori.ios-git.transfer.` に一意な接尾辞を足したもので、Info.plist の `BGTaskSchedulerPermittedIdentifiers` は `jp.tentashiratori.ios-git.transfer.*`。進捗行は `ProgressReporting` の `progress` と画面の進捗に載る。システムの表示からキャンセルすると expiration handler が立ち、戻ったところで `setTaskCompleted(success: false)` になり、画面は「キャンセルしました」になる。
- アプリを切り替えても clone と push の進捗がシステムに残り、キャンセルできる。fetch と pull はこの継続処理には載せない。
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
- 拡張子を LFS 管理に足すと `.gitattributes` に追記される。ポインタ化と、実体が無いときの作業ツリーは Linux の `swift test` で見る。この画面の操作は未実施。
- clone で LFS の実体を全部取り、`.git/lfs/objects/` に置かれる。push の前に LFS アップロードが通る。
- GitHub の LFS が、git と同じ fine-grained PAT で通る。clone で実体が取れ、push で実体が届く。
- LFS のダウンロードに失敗したファイルはポインタのまま残り、「LFS(未取得)」と表示される。ポインタのまま残ることは Linux で見る。表示は未実施。
- ファイルロックはできない。
- 長い clone と push で `BGContinuedProcessingTask` の進捗が出て、アプリを切り替えても残り、キャンセルできる。LFS 転送はまだこの進捗に載っていない。同じ `ContinuedGitTransfer` を後から使える。

## 未検証のもの

上の「iPad で手で確認する項目」はすべて未検証。Xcode でのビルドも、iPad での起動も、ファイルアプリからの Documents 表示も未検証。設定画面、キーチェーンへの実保存、本物の GitHub への認証も未検証。画面に「リポジトリが壊れている」と出るか、著者未設定の commit を画面が止めるか、status、add、unstage、commit、log、diff、ブランチの作成と切り替えが iPad でできるかは未検証。本物の GitHub への clone / fetch / pull / push と、iPad でのそれらの操作と、PAT 未保存のときの設定への誘導と、fast-forward できない pull の画面上の停止と、`BGContinuedProcessingTask` の登録、進捗、キャンセルは未検証。Info.plist の `BGTaskSchedulerPermittedIdentifiers` は WWDC25 session 227 に従って入れた。手順記事の本文にはこのキーが無く、実機での必須性は未検証。`UIBackgroundModes` と Background GPU Access は入れていない。GitHub の LFS、Batch API、lfs-test-server、「LFS(未取得)」の表示も未検証。Linux で見るのは `Packages/IOSGitCore` の `swift build` と `swift test`（メモリ上の PAT 保存と、`CredentialProvider` が `Credentials.token` を返すこと、ローカル操作、壊れたリポジトリ、Git LFS のオフライン、`file://` の bare リポジトリに対する clone / fetch / pull / push、127.0.0.1 の 401 に PAT が渡ることを含む）、それに XcodeGen 2.49.0 の `xcodegen generate` がプロジェクトファイルを書き出すこと。CI は `swift build` と `swift test` を `swift:6.4.3-noble` で実行する。`xcodegen` は CI では走らない。CI は GitHub の git ホストには繋げない。SwiftUI のソースは `swift test` に含まれない。

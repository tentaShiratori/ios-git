# 確認方法

Linux で自動確認できるのは `Packages/IOSGitCore` の `swift build` / `swift test` と、XcodeGen によるプロジェクトファイルの生成だけ。`swift test` には、ローカル操作、壊れたリポジトリ、メモリ上の PAT 保存と、保存した PAT から作った `CredentialProvider` が `Credentials.token` を返すこと、`file://` の bare に対する clone / fetch / pull / push、Git LFS のオフライン、lfs-test-server への Batch API と basic 転送を含む。設定画面、キーチェーンへの実保存、GitHub への認証、本物の GitHub の git と LFS、実機の操作は、下の「iPad で上から順に確認する」で手で見る。実施日、iPadOS の版、合否、メモの欄がある。実施するのはオーナー。

iPad シミュレータ上の画面操作は、下の「iPad シミュレータの E2E」で `e2e/` が自動確認する。対象は節 3 のローカル操作（フォルダ作成と git init、status、add / unstage、commit、log、diff、ブランチの作成と切り替え）だけ。PAT の保存と削除は手確認のまま。理由は同じ節に書く。clone / push と LFS は含まない。実機の iPad は見ない。手確認の表の「結果」は、この E2E が通っても書き換えない。

## Linux

### 必要なもの

- Swift 6.2 以上。iOS 26 (`.iOS(.v26)`) を `Package.swift` に書くため。土台の確認は Swift 6.4.2（`swift-6.4.2-RELEASE-ubuntu24.04`）。アプリの殻の `swift test` と XcodeGen 2.49.0 の `swift build` は Swift 6.4.3（`swift-6.4.3-RELEASE-ubuntu24.04`）。GitKit のピンは 2.20.1。2.21.0 は `PrivateIndex.swift` が Xcode 26.3 の Swift 6.2.3 でコンパイルできない。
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

通るのは init → add → commit → log、Documents のフォルダと git init、ローカル操作、ブランチ、壊れたリポジトリ、メモリ上の PAT 保存と `CredentialProvider`、`file://` の clone / fetch / pull / push、Git LFS のオフライン、lfs-test-server への Batch API と basic 転送。資格情報の git 側の確認は、テスト自身が 127.0.0.1 で返す 401 だけを見る。本物の GitHub には繋げない。`xcodegen` はこのワークフローでは走らない。キーチェーンと GitHub 認証、GitHub の LFS はここでは見ない。このワークフローに iPad シミュレータの E2E は入れない。macOS ランナーは別の作業にする。

## iPad シミュレータの E2E

`e2e/` のテストは [e2e](https://www.npmjs.com/package/e2e) 0.26.1 と `@e2e-dev/mobile` 0.13.1。モデルも API キーも使わず、`agent.act` は呼ばない。操作と確認は `screen.getByTestId` と `expect`。対象は iPad シミュレータだけ。設定は `e2e/e2e.config.ts` で、デバイス名は `iPad Pro 13-inch (M5)`。実機は XCTest ランナーの署名が要るので、ここでは起動しない。

Node はリポジトリ直下の `mise.toml`（`node = "24"`）と、コミットしてある `mise.lock`。テストの依存は `e2e/package-lock.json`。

作業ツリーにファイルを足す画面は無い。ファイルはファイルアプリから来る想定で、テストは `xcrun simctl get_app_container` でアプリの Documents に書く。clone、push、LFS、壊れたリポジトリ、ファイルアプリ、`BGContinuedProcessingTask` はテストしない。

`.accessibilityIdentifier()` は、テストが触るボタン、入力欄、一覧の行だけに付けてある。

### コマンド

Xcode は `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`。シミュレータの OS は、この Mac では iOS 26.3.1。`xcodebuild -showdestinations` で名前と OS が違うときは、destination の `OS=` をそれに合わせる。デバイス名は `e2e run --device` と同じ `iPad Pro 13-inch (M5)`。署名の設定は変えない。シミュレータ向けビルドは `CODE_SIGNING_ALLOWED=NO`。

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
mise install
cd e2e
npm ci
npx e2e doctor
cd ..
xcodebuild -project ios-git.xcodeproj -scheme ios-git -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M5),OS=26.3.1' \
  -derivedDataPath DerivedData \
  build CODE_SIGNING_ALLOWED=NO
xcrun simctl boot "iPad Pro 13-inch (M5)" || true
xcrun simctl bootstatus "iPad Pro 13-inch (M5)"
xcrun simctl install booted DerivedData/Build/Products/Debug-iphonesimulator/ios-git.app
cd e2e
npx e2e run --device 'iPad Pro 13-inch (M5)'
```

`DerivedData/` は `.gitignore` にある。`npx e2e doctor` は、モデルが無いとき「agent のステップは失敗する」と出す。locator のテストはそのまま走る。

通る操作と、節 3 のどの行に当たるか:

| テスト | 節 3 |
| --- | --- |
| `documents-init.e2e.ts` | 3.3 の成功パス。一覧が「git」。コミット前はブランチが無く、「HEAD はブランチを指していません」になる。最初のコミットで `main` ができることは `branch.e2e.ts` が `main` へ戻れることで見る |
| `status.e2e.ts` | 3.7 の、ファイルを足すとパスと「未追跡」が出るところ |
| `add-unstage.e2e.ts` | 3.7 の add と unstage。unstage のあとキャプションは「未ステージの変更」で、作業ツリーは HEAD に戻らない |
| `commit.e2e.ts` | 3.8。著者を保存し、メッセージを入れてコミットすると「変更はありません」 |
| `log.e2e.ts` | 3.10。空なら「履歴がありません」。コミット後は件名と `著者名 <email>` |
| `diff.e2e.ts` | 3.11 の「作業ツリー」。コミットしたあと作業ツリーを変えると、その差分が出る |
| `branch.e2e.ts` | 3.12 の作成（作ったブランチが現在になる）と 3.13 の切り替え（履歴が元のブランチに戻る） |

見ない行は、3.1、3.2、3.4、3.5、3.6、3.9、3.11 のコミット同士の比較、3.12 の同名、3.13 の作業ツリーに変更があるときの拒否、3.14 から 3.16、3.17 から 3.19、3.20 から 3.23、節 4 以降。実機でキーチェーンが残るかは、このコマンドでは分からない。

PAT の保存と削除（3.17、3.18、3.19）は手確認の表に残し、この E2E には入れない。agent-device 0.21.45 は、`SecureField` に `fill` すると XCUITest ランナーを落とす。2026-12-10、iPad Pro 13-inch (M5) / iPadOS 26.3.1 / Xcode 26.3 で、文字を入れ終えたあとランナーが XCTest の失敗を記録して終了し、応答が届かなかった。

```text
ENGINE_FAILURE: perform fill failed: Runner command "type" lost its transport response and the status probe failed, so agent-device invalidated the runner session instead of replaying the command.
```

シミュレータのログは `AGENT_DEVICE_RUNNER_SEND_FAILED=POSIXErrorCode(rawValue: 89)`。`TextField` への `fill` は通る。別のドライバには切り替えない。agent-device が `SecureField` を落とさなくなったら、別の issue で E2E に戻す。

## 実施記録

iPad での手確認はオーナーが行う。このリストを整えた時点では、下の「結果」はすべて未実施。実施した行だけ、結果を `合格` または `不合格` に書き換え、メモを足す。不合格のときは、出た文言と、期待と違った点を書く。トークン本体は書かない。実装の穴をこのファイルの中で直す作業にはしない。

| 項目 | 記入 |
| --- | --- |
| 実施日 | 2026-12-08 |
| 実施者 | |
| iPad の機種 | |
| iPadOS の版 | |
| Xcode の版 | 26.3 (17C529) |
| Mac の macOS | 15.8.3 (24H241) |
| 全体の合否 | 未実施 |
| メモ | Intel MacBook Pro（MacBookPro15,2、Quad-Core Intel Core i7 2.8 GHz）。節 1 のうちシミュレータで見た行だけ記入した。実機の起動、キーチェーン、GitHub、ファイルアプリ、BGContinuedProcessingTask は未実施。 |

## iPad で上から順に確認する

手元の Mac の Xcode と、iPadOS 26 の実機で、この節を上から順にやる。シミュレータだけではファイルアプリとバックグラウンド継続は足りない。Xcode も iPad も、このリストを書いた環境には無い。結果を埋めずに合格とは書かない。

転送が長い手順（4 と 5）では、その場で節 6 も埋める。節 6 を先に読んでから clone を押す。

用意するもの:

- Xcode 26。iPadOS 26 の実機に入れられること。
- 自分の Apple Development Team。`project.yml` の `CODE_SIGN_STYLE` は Automatic。チーム ID はリポジトリに書いていない。
- GitHub の fine-grained PAT。出発点は Contents の読み取り（clone / fetch）と書き込み（push）。権限の実測は節 5 に書く。トークンは画面のメモにも、このファイルにも残さない。
- 自分が push できる GitHub リポジトリが 2 つあるとよい。1 つは小さいテキストだけ。もう 1 つは Git LFS のファイルを含むか、節 5 で足す。

### 1. Xcode でビルドする

1. このリポジトリの `ios-git.xcodeproj` を Xcode で開く。正本は `project.yml`。`.xcodeproj` と `App/Info.plist` は手で編集しない。
2. Signing & Capabilities で自分の Development Team を選ぶ。バンドル ID は `jp.tentashiratori.ios-git`。自分のチームでこの ID が使えず、入れられないときはメモにそう書き、ID は変えない。以降の行は未実施のまま残す。
3. 実行先を iPad の実機にする。Scheme は `ios-git`。
4. Run する。

| ID | 確認 | 結果 | メモ |
| --- | --- | --- | --- |
| 1.1 | `ios-git.xcodeproj` が開き、iPad 実機向けにビルドして起動できる。deployment target は iPadOS 26.0 | 未実施 | 署名なしの iOS Simulator ビルドは成功し、成果物の MinimumOSVersion は 26.0。実機へのインストールと起動はしていない |
| 1.2 | 実行先は iPad だけである。iPhone、Mac Catalyst、Mac Designed for iPad は出ない（`TARGETED_DEVICE_FAMILY` は iPad） | 合格 | `xcodebuild -showdestinations` の具象実行先は iPad シミュレータ（x86_64、iOS 26.3.1）だけ。iPhone、Mac Catalyst、Mac Designed for iPad は出ない。汎用の Any iOS Device / Any iOS Simulator Device はプレースホルダ |
| 1.3 | 起動した UI は SwiftUI で、タイトルは「Documents」 | 未実施 | |
| 1.4 | アプリアイコンは置いていない。空のアイコンやアイコン未設定の警告だけで、ビルド失敗にはしない | 合格 | シミュレータビルドのログに AppIcon の警告は無く、BUILD SUCCEEDED。`ASSETCATALOG_COMPILER_APPICON_NAME` は空 |
| 1.5 | Signing & Capabilities に Background GPU Access は無い。ビルドされた Info.plist に `UIBackgroundModes` は無い。`BGTaskSchedulerPermittedIdentifiers` は `jp.tentashiratori.ios-git.transfer.*` | 合格 | 署名なしシミュレータビルドの Info.plist を見た。`UIBackgroundModes` は無く、`BGTaskSchedulerPermittedIdentifiers` は `jp.tentashiratori.ios-git.transfer.*`。`UIDeviceFamily` は 2。Signing 画面は開いていない |

### 2. ローカルパッケージを解決する

Xcode がパッケージ解決を終えるまで待つ。ネットワークが要る。ローカルパッケージのパスは `Packages/IOSGitCore`。依存の GitKit は exact 2.20.1。`Packages/IOSGitCore/Package.resolved` の revision は `320327936f247b01e3e144d15b5b8a3e9a114f3a`。2.21.0 は `PrivateIndex.refresh` が Xcode 26.3（Swift 6.2.3）で型推論に失敗する。

| ID | 確認 | 結果 | メモ |
| --- | --- | --- | --- |
| 2.1 | プロジェクトにローカルの IOSGitCore が出る。場所は `Packages/IOSGitCore` で、別のコピーやリモート URL ではない | 未実施 | |
| 2.2 | GitKit が 2.20.1 で解決され、解決エラーでアプリのビルドが止まらない | 未実施 | |
| 2.3 | `App/` の SwiftUI と `App/ContinuedGitTransfer.swift`（BackgroundTasks）が、このターゲットのビルドに含まれる | 未実施 | |

### 3. 各画面

壊す試験は、GitHub から clone したフォルダではなく、この節で作った捨てフォルダで行う。

#### Documents と git init

| ID | 確認 | 結果 | メモ |
| --- | --- | --- | --- |
| 3.1 | 一覧に出るのは Documents の中のフォルダだけである。ファイルと、名前が `.` で始まるディレクトリは出ない。Documents の外は扱わない | 未実施 | |
| 3.2 | フォルダが無いときは「フォルダがありません」と出る | 未実施 | |
| 3.3 | 「新規」で名前を入れて「作成して git init」すると、一覧にそのフォルダが「git」として出る。開くと「ブランチ」の現在は `main` | 未実施 | |
| 3.4 | フォルダ名が空のときは「作成して git init」が押せない。`/` を含む名前は「「（名前）」はフォルダ名に使えません」と出て、作られない。既存の名前は「「（名前）」は既にあります」と出て、作られない | 未実施 | |
| 3.5 | ファイルアプリなどから Documents に未初期化のフォルダを置くと、一覧は「未初期化」と「git init」になる。押すとそのフォルダがリポジトリになる | 未実施 | |
| 3.6 | `.git` がファイルのフォルダは「git init」にならず、開くと 3.15 の壊れた表示になる。git init で置き換えない | 未実施 | |

#### ローカル操作

「git」のフォルダを開く。上の切り替いは「状態」「履歴」「差分」「ブランチ」「リモート」「LFS」。

| ID | 確認 | 結果 | メモ |
| --- | --- | --- | --- |
| 3.7 | 作業ツリーにファイルを足すと、「状態」にパスと「未追跡」が出て「add」できる。add のあとキャプションは「ステージ済み」。unstage のあと作業ツリーのファイルは残り、HEAD の内容には戻らない | 未実施 | |
| 3.8 | 「著者」に `user.name` と `user.email` を入れて「保存」すると、そのリポジトリの設定になる。メッセージを入れて「コミット」すると、その著者で commit される | 未実施 | |
| 3.9 | どちらかが空、または空白だけのまま「コミット」すると、タイトル「著者を設定してください」が出て、履歴は増えない。メッセージが空のときは「コミット」が押せない | 未実施 | |
| 3.10 | 「履歴」に件名、`著者名 <email>`、SHA の先頭 7 文字が出る。コミットが無いときは「履歴がありません」 | 未実施 | |
| 3.11 | 「差分」の「作業ツリー」は、作業ツリーとインデックスの差分である。add するとその差分から消える。コミットが 2 つ以上あるとき、「コミット」で選んだ 2 つを比べると、そのあいだの変更が出る | 未実施 | |
| 3.12 | 「ブランチ」に現在のブランチが「現在」と分かる。新しい名前で「作成」すると、そのブランチへ切り替わる。同名のときは「既にあります」と出て、現在のブランチは変わらない | 未実施 | |
| 3.13 | 一覧の別ブランチへ「切り替え」できる。切り替えると作業ツリーと履歴がそのブランチの内容になる。作業ツリーに変更があるときは「作業ツリーに変更があるため、「（名前）」へは切り替えられません」と出て、強制の操作は無く、現在のブランチとファイルは残る | 未実施 | |
| 3.14 | ブランチの削除とリネームは無い | 未実施 | |

#### 壊れたリポジトリ

捨てフォルダで行う。ファイルアプリ、または Mac の Finder で iPad の Documents を開き、隠し項目を表示して `.git` を触る。

| ID | 確認 | 結果 | メモ |
| --- | --- | --- | --- |
| 3.15 | `.git` が空、`.git` がファイル、`HEAD` が無い、`objects` が無い、のいずれかでフォルダを開き直す（または開いた画面を引き下げて更新する）と、「リポジトリが壊れている」だけが出る。修復、再初期化、`.git` を隔離する操作は出ない | 未実施 | |
| 3.16 | `.git` が無いフォルダは、この画面を開かず「未初期化」と「git init」のままである | 未実施 | |

#### 設定とキーチェーン

一覧の「設定」。保存先はキーチェーン（サービス `jp.tentashiratori.ios-git`、アカウント `github-fine-grained-pat`、この端末だけ、iCloud には同期しない）。3.17 から 3.19 はシミュレータの E2E に入れない。理由は「iPad シミュレータの E2E」。agent-device が `SecureField` を落とさなくなったら、別の issue で戻す。

| ID | 確認 | 結果 | メモ |
| --- | --- | --- | --- |
| 3.17 | fine-grained PAT を入力して「保存」すると「保存済み」だけになり、トークンは再表示されない。SecureField に戻らない | 未実施 | |
| 3.18 | アプリを終了して起動し直しても「保存済み」のままである。キーチェーンから読んでいること、この確認で見る | 未実施 | |
| 3.19 | 「削除」の確認のあと未保存に戻り、入力欄が出る。もう一度保存できる。画面、アラート、見えるログにトークン本体は出ない | 未実施 | |
| 3.20 | 設定に SSH 鍵や OAuth の入力は無い。説明は HTTPS のパスワード欄と、ユーザー名 `x-access-token` だけである | 未実施 | |

節 4 の前に、使う PAT を保存し直して「保存済み」にしておく。

#### 画面に無いもの

各画面を見たときに、次が無いこと。

| ID | 確認 | 結果 | メモ |
| --- | --- | --- | --- |
| 3.21 | マージのボタンや、コンフリクトを解消する操作は、どの画面にも無い | 未実施 | |
| 3.22 | 「LFS」にファイルロックのボタンや説明は無い | 未実施 | |
| 3.23 | 状態、履歴、差分、ブランチに、拡張子を LFS へ足す操作は無い。拡張子は「LFS」だけ | 未実施 | |

### 4. GitHub で clone / fetch / pull / push する

PAT は節 3 で保存済みにする。相手は GitHub の HTTPS。Linux の `swift test` が確認しているのは `file://` の bare と、127.0.0.1 の 401 だけなので、この節はそれとは別である。

clone を押す前に節 6 を読む。長い転送の進捗とキャンセルは、この節の操作のあいだに節 6 へ書く。

1. Documents の「clone」を開く。
2. `https://github.com/owner/repo` または末尾が `.git` の同じ形を入れる。フォルダ名は URL から入る。必要なら直す。
3. 「clone」を押す。
4. 同じリポジトリをもう一つのフォルダにも clone する。
5. 一方でファイルを足してコミットし、「リモート」（既定の名前は `origin`）の「push」を押す。
6. もう一方で「fetch」し、作業ツリーが fetch だけでは動かないことを見る。続けて「pull」する。
7. 両方で別々のコミットを作ってから pull し、fast-forward できないときに止まることを見る。

| ID | 確認 | 結果 | メモ |
| --- | --- | --- | --- |
| 4.1 | PAT が未保存のとき、clone の画面は「fine-grained PAT が未保存です。clone の前に設定してください。」と「設定を開く」が出て、「clone」は押せない。リモートの fetch / pull / push も「設定を開く」が出て、ボタンは押せない。トークンは出ない | 未実施 | |
| 4.2 | `http://`、`git@github.com:...`、GitHub 以外のホスト、ユーザー名やトークンを含む URL は「GitHub の HTTPS URL を入力してください」と出て、clone しない | 未実施 | |
| 4.3 | `https://github.com/owner/repo` と、末尾 `.git` の URL で clone でき、一覧に「git」として出る。作業ツリーにファイルが来る | 未実施 | |
| 4.4 | 保存した PAT で push できる。認証に失敗したときは「認証に失敗しました」と出て、文言にトークンは含まれない | 未実施 | |
| 4.5 | fetch の完了は「fetch しました」。履歴と作業ツリーのファイルは fetch だけでは動かない。remote-tracking の SHA は画面に出さない。進んだあとの「pull」で作業ツリーが変わることで、fetch が止まっていなかったことを見る | 未実施 | |
| 4.6 | リモートだけが進んでいるときの pull は fast-forward で HEAD と作業ツリーが進む。完了は「fast-forward しました」。マージコミットは履歴に増えない。既に同じときは「最新です」 | 未実施 | |
| 4.7 | ローカルとリモートが分岐しているときの pull は「fast-forward できないので止めました。マージやコンフリクトの解決はしません。」で止まる。HEAD、現在のブランチ、作業ツリーは pull の前のまま。マージやコンフリクト解決の操作は出ない | 未実施 | |

### 5. GitHub LFS と fine-grained PAT の権限

git と同じ PAT で GitHub の LFS が通るかを、ここで実測する。公式ドキュメントに「LFS に fine-grained PAT を使える」と明記した一文は見つかっていない。推測で権限を足さず、実際に通った組を下の表へ書く。Linux で見ているのは lfs-test-server への Batch API と basic 転送だけで、GitHub の LFS は見ていない。

1. 節 4 のリポジトリを開く。「LFS」に拡張子を入れる。`bin`、`.bin`、`*.bin` のどれでもよい。
2. 「この拡張子を LFS で管理する」を押す。
3. その拡張子の空でないファイルを作業ツリーに置く。`.gitattributes` とそのファイルを add してコミットし、push する。push の前に LFS の送信が進むこと（節 6 の行）を見る。
4. もう一方の clone で pull するか、新しく clone する。作業ツリーのファイルがポインタの 3 行ではなく、実体であることを見る。
5. 実体の置き場所は節 7 で見る。

権限は、通ったトークンに付いていたものを書く。Contents の読み取りだけ、読み取りと書き込み、それ以外に要ったもの（名前）、不要だったもの、を分ける。トークン文字列は書かない。

| 権限 | 付けたか | clone / fetch | push | LFS の取得 | LFS の送信 |
| --- | --- | --- | --- | --- | --- |
| Contents の読み取り | | | | | |
| Contents の書き込み | | | | | |
| それ以外（名前を書く。無ければ「なし」） | | | | | |

| ID | 確認 | 結果 | メモ |
| --- | --- | --- | --- |
| 5.1 | 「この拡張子を LFS で管理する」で `.gitattributes` に `*.ext filter=lfs diff=lfs merge=lfs -text` が 1 行足され、「追記しました」と出る。`bin`、`.bin`、`*.bin` は同じ行になる。同じパターンが既に `filter=lfs` なら足さない | 未実施 | |
| 5.2 | 空の拡張子はボタンが押せない。`/` を含むなど拡張子でない入力は「拡張子として使えません。bin や tar.gz のように書いてください。」と出て、ファイルは増えない | 未実施 | |
| 5.3 | push の前に LFS のアップロードが通り、そのあと git の push が完了する。完了は「push しました」。アップロードに失敗したときは git の push は完了せず、相手のブランチは進まない。失敗文言の例は「LFS のアップロードに失敗したので止めました」。トークンは出ない | 未実施 | |
| 5.4 | clone または pull のあと、作業ツリーのファイルはポインタの 3 行ではなく実体である。`.git/lfs/objects/` に実体があることは節 7 で見る。git オブジェクトがポインタのままであることは Linux の `swift test` で見ている | 未実施 | |
| 5.5 | 上の権限の表を、通った組で埋めた。LFS に Contents 以外が要ったか、要らなかったかをメモした | 未実施 | |

ダウンロードに失敗したときの表示:

成功したあとに、未取得の表示だけを見る。Mac の Finder で iPad の Documents を開き、隠し項目を表示する。`.git/lfs/objects/` の `先頭2桁/次の2桁/oid全体` にある実体のバイト数が `size`、パスをつないだ 64 桁が `oid` である。作業ツリーのそのファイルを、次の 3 行だけに置き換える。文字コードは UTF-8、改行は LF だけ、末尾は LF、全体は 1024 バイト未満。

```
version https://git-lfs.github.com/spec/v1
oid sha256:<oid>
size <バイト数>
```

アプリでそのフォルダを開き直す。

| ID | 確認 | 結果 | メモ |
| --- | --- | --- | --- |
| 5.6 | 作業ツリーがポインタのままのファイルは、「LFS」の未取得にパスと「LFS(未取得)」が出る。未取得が無いときは「未取得の LFS はありません」 | 未実施 | |
| 5.7 | 「状態」に同じパスがあるとき、キャプションにも「LFS(未取得)」が足される | 未実施 | |
| 5.8 | pull で一部が取れなかったときは、完了メッセージにそのパスと「LFS(未取得)」が足される。全部取れたときは「fast-forward しました」または「最新です」だけで、パスは足さない。失敗を再現していないときは未実施のまま、メモにそう書く | 未実施 | |

### 6. BGContinuedProcessingTask の進捗とキャンセル

節 4 の clone と、節 5 の pull / push のあいだに書く。fetch はこの継続処理に載せない。識別子は `jp.tentashiratori.ios-git.transfer.` に一意な接尾辞を足したもので、Info.plist の `jp.tentashiratori.ios-git.transfer.*` に合う。

clone のシートの「キャンセル」は、転送中は押せない。止めるのはシステムの継続処理の表示からである。

| ID | 確認 | 結果 | メモ |
| --- | --- | --- | --- |
| 6.1 | clone、pull、push を始めると、システムの継続処理に進捗が出る。タイトルはそれぞれ clone、pull、push。アプリ内の「進捗」にも行が出る | 未実施 | |
| 6.2 | LFS の取得中は「LFS を取得しています: N%」、送信中は「LFS を送信しています: N%」が、git の進捗と同じ場所に出る | 未実施 | |
| 6.3 | アプリを切り替えても、clone、pull、push の進捗がシステムに残り、処理が続く。fetch はシステムの継続処理には出ない | 未実施 | |
| 6.4 | システムの表示からキャンセルすると、画面は「キャンセルしました」になる。進行中の clone、push、LFS 転送が、キャンセルの直後に止まったか、呼び出しが戻ってから止まったかをメモする | 未実施 | |
| 6.5 | 提出に失敗したときは、その文言をメモする（登録できないときは「バックグラウンド処理を登録できませんでした」）。今の Info.plist（識別子あり、`UIBackgroundModes` なし）のままで提出できたかも書く。Background GPU Access は付けていない | 未実施 | |

### 7. ファイルアプリからの共有

Info.plist の `UIFileSharingEnabled` と `LSSupportsOpeningDocumentsInPlace` で、Documents がファイルアプリから見える。節 3 のフォルダと、節 5 の LFS の実体を、ここで見る。

1. iPad のファイルアプリで、この iPad 上の「ios-git」を開く。
2. アプリで作ったフォルダが見えること、アプリの一覧に出ないファイルをここに置けることを見る。
3. Mac の Finder で iPad を開き、アプリの Documents を開く。隠し項目を表示する（Command-Shift-.）。

| ID | 確認 | 結果 | メモ |
| --- | --- | --- | --- |
| 7.1 | ファイルアプリに、アプリの Documents が見える。節 3 で作ったフォルダがある | 未実施 | |
| 7.2 | ファイルアプリに置いたファイルは、アプリの一覧に出ない。置いたフォルダは「未初期化」か「git」として出る | 未実施 | |
| 7.3 | LFS を含む clone のあと、`.git/lfs/objects/OIDの先頭2桁/次の2桁/OID全体` に実体のファイルがある。作業ツリー側は、取得できていれば実体である | 未実施 | |

## 未検証のもの

上の節 1 から節 7 は、結果が未実施のままなら、すべて未検証である。Xcode でのビルド、ローカルパッケージの解決、SwiftUI の各画面、iPadOS 26 での起動と操作、ファイルアプリからの Documents 共有、キーチェーンへの実保存と起動し直し、本物の GitHub への認証と clone / fetch / pull / push、fast-forward できない pull の画面、GitHub の LFS とそれに要った fine-grained PAT の権限、拡張子の追記、「LFS(未取得)」の表示、`BGContinuedProcessingTask` の登録と進捗とキャンセル、キャンセルのあと転送がすぐ止まるか、`BGTaskSchedulerPermittedIdentifiers` と `UIBackgroundModes` が実機でどう扱われるか、を含む。iPad で動いたとは、この欄が埋まるまで書かない。

Linux で見るのは `Packages/IOSGitCore` の `swift build` と `swift test`（メモリ上の PAT 保存と、`CredentialProvider` が `Credentials.token` を返すこと、ローカル操作、壊れたリポジトリの型と表示用文言、`file://` の bare に対する clone / fetch / pull / push、127.0.0.1 の 401 に PAT が渡ること、Git LFS のオフライン、lfs-test-server への Batch API と basic 転送、ダウンロード失敗時にポインタが残り `displayMessage` が「LFS(未取得)」であること、開いたあとの `reloadUnfetchedLFSFiles()`、LFS の進捗行が `progress` に渡ること）、それに XcodeGen 2.49.0 の `xcodegen generate` がプロジェクトファイルを書き出すこと。CI は lfs-test-server を立ててから `swift build` と `swift test` を `swift:6.4.3-noble` で実行する。`xcodegen` は CI では走らない。CI は GitHub の git ホストにも GitHub の LFS にも繋げない。SwiftUI のソースは `swift test` に含まれない。

iPad シミュレータの E2E が通しても、上の節 1 から節 7 の実機の行は未検証のままである。E2E が見るのは「iPad シミュレータの E2E」に書いた節 3 の操作だけ。実機の iPad、ファイルアプリ、本物の GitHub、GitHub の LFS、`BGContinuedProcessingTask` は見ない。

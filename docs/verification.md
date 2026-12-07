# 確認方法

Linux で自動確認できるのは `Packages/IOSGitCore` の `swift build` / `swift test` と、XcodeGen によるプロジェクトファイルの生成だけ。`swift test` には、メモリ上の PAT 保存と、保存した PAT から作った `CredentialProvider` が `Credentials.token` を返すことの確認を含む。設定画面、キーチェーンへの実保存、GitHub への認証、実機、リモート、LFS は iPad で手で確認する。アプリの殻のソースはある。Xcode と iPad ではまだ見ていない。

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

PAT の保存（メモリ実装）と `CredentialProvider`:

- 未保存の読み出しは nil。保存した文字列を読み出せる。前後の空白は除く。別の値で保存し直すと、読み出しは新しい値になる
- 空白だけを保存しようとすると失敗し、既にあるトークンは残る。エラーの説明にトークン文字列は含まれない
- 削除すると再び nil。未保存のまま削除しても失敗しない
- 保存した PAT から作った `CredentialProvider` は、`CredentialKind.userPassword` のとき `Credentials.token` を返す。ユーザー名の既定は GitKit と同じ `x-access-token`。URL に別のユーザー名があっても同じ。呼び出した時点の保存内容を読む
- 未保存のとき、読み出しに失敗したとき、user/password 以外（SSH 鍵やユーザー名だけ）を求められたときは nil
- メモリ実装の `description` にトークン文字列は出ない
- キーチェーン実装はこのコマンドでは動かさない。Linux では Security フレームワークを呼ばない

アサーションは log と status と、作業ツリーおよび `.git/HEAD` のファイル内容に対して行う。パッケージ内部の私的な状態は見ない。PAT のテストは公開した保存プロトコルと、返った `Credentials` を見る。

アプリターゲットのコンパイルはこのコマンドでは行わない。SwiftUI のソースは Linux の `swift test` に含まれない。Xcode プロジェクトの再生成は `AGENTS.md` の XcodeGen 2.49.0 の手順で、`xcodegen generate` がプロジェクトファイルを書き出すことまでを見る。

メモリ上の PAT 保存と `CredentialProvider` の組み立てはこのコマンドで確認する。キーチェーンへの実保存、設定画面、本物の GitHub への認証、リモート操作、LFS は確認しない。LFS を Linux で自動確認するときは、公式の lfs-test-server を使う。そのテストはまだない。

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

通るのは「コマンド」にある init → add → commit → log と、Documents のフォルダと git init と、メモリ上の PAT 保存と `CredentialProvider`。lfs-test-server は起動しない。`xcodegen` はこのワークフローでは走らない。キーチェーンと GitHub 認証はここでは見ない。

## iPad で手で確認する項目

Xcode でアプリをビルドし、iPadOS 26 の実機で見る。シミュレータだけではファイルアプリ連携とバックグラウンド転送は足りない。

このアプリの殻について、次は未実施。issue の実装では iPad も Xcode も動かしていない。

- Xcode で `ios-git.xcodeproj` を開き、iPad 向けにビルドできる。ターゲットは iPad 専用（`TARGETED_DEVICE_FAMILY` は iPad）。deployment target は iPadOS 26。
- 起動すると、アプリの Documents にあるフォルダが一覧される。ファイルと隠しディレクトリは出ない。
- 「新規」からフォルダを作ると、その場で git init され、一覧に git として出る。空の名前や既存の名前では作れない。
- 未初期化のフォルダで「git init」すると、そのフォルダがリポジトリになる。
- ファイルアプリからその Documents が見える (`UIFileSharingEnabled` と `LSSupportsOpeningDocumentsInPlace`)。
- 設定を開くと、fine-grained PAT を入力して保存できる。保存後は「保存済み」とだけ出て、トークン本体は再表示されない。削除すると未保存に戻る。画面とログに PAT は出ない。

製品全体として、あとから手で確認するもの:

- アプリが iPadOS 26 で起動する。UI は SwiftUI。
- 扱えるのはアプリの Documents の中に作ったフォルダだけである。
- ファイルアプリからその Documents が見える (`UIFileSharingEnabled` と `LSSupportsOpeningDocumentsInPlace`)。
- `.git` を壊すと「リポジトリが壊れている」と表示される。
- ローカル操作: init、status、add、commit、log、diff、ブランチの作成と切り替え。
- GitHub への clone、fetch、pull、push。pull は fast-forward のときだけ成功し、できないときはエラーで止まる。コンフリクト解決とマージはできない。
- HTTPS の fine-grained PAT をキーチェーンに保存し、アプリを起動し直しても「保存済み」のままである。その PAT で GitHub への clone と push ができる。SSH と OAuth はない。git 操作用の出発点は Contents の読み取り（clone / fetch）と書き込み（push）。公式ドキュメントに「LFS に fine-grained PAT を使える」と明記した一文は見つかっていない。LFS に追加の権限が要るかは未検証。この手確認は未実施。
- 拡張子を LFS 管理に足すと `.gitattributes` に追記される。
- clone で LFS の実体を全部取り、`.git/lfs/objects/` に置かれる。push の前に LFS アップロードが通る。
- GitHub の LFS が、git と同じ fine-grained PAT で通る。clone で実体が取れ、push で実体が届く。
- LFS のダウンロードに失敗したファイルはポインタのまま残り、「LFS(未取得)」と表示される。
- ファイルロックはできない。
- 長い clone、push、LFS 転送で `BGContinuedProcessingTask` の進捗が出る。

## 未検証のもの

上の「iPad で手で確認する項目」はすべて未検証。Xcode でのビルドも、iPad での起動も、ファイルアプリからの Documents 表示も未検証。設定画面、キーチェーンへの実保存、本物の GitHub への認証も未検証。Linux で見るのは `Packages/IOSGitCore` の `swift build` と `swift test`（メモリ上の PAT 保存と、`CredentialProvider` が `Credentials.token` を返すことを含む）、それに XcodeGen 2.49.0 の `xcodegen generate` がプロジェクトファイルを書き出すこと。CI は `swift build` と `swift test` を `swift:6.4.3-noble` で実行する。`xcodegen` は CI では走らない。

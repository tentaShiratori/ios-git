# 仕様

iPad 上で、アプリの中に作ったフォルダを git 管理する自分用アプリ。App Store には出さない。git とファイルまわりのロジックは、Linux でテストできる Swift パッケージ `Packages/IOSGitCore` に分ける。

## 対象

アプリの Documents の中に作ったフォルダだけを扱う。ファイルアプリから見えるようにする。Info.plist に `UIFileSharingEnabled` と `LSSupportsOpeningDocumentsInPlace` を入れる。

`.git` が他のアプリに壊されるリスクは受け入れる。壊れたら「リポジトリが壊れている」と表示するだけにする。修復、再初期化、`.git` の隔離はしない。

次を壊れたリポジトリとする。`.git` がない。`.git` が空か、ディレクトリでないなどの不正な届け物。`HEAD` や objects が欠けて、開けない、または履歴を読めない。判定は `LocalRepository.open(at:)` が行い、`RepositoryError.broken` を投げる。表示用の文言は、そのエラーの `displayMessage` から得る「リポジトリが壊れている」に固定する。認証失敗や fast-forward できない pull のような操作エラーは別の型で、このケースにしない。

## UI

UI は SwiftUI。最低 iPadOS 26。iPhone は対象外。

SwiftPM に iPadOS 専用のプラットフォームはない。`Packages/IOSGitCore` の deployment target は `.iOS(.v26)` とする。これは iPadOS 26 に対応する指定。macOS 13 も書いてある。GitKit 2.21.0 の最低が macOS 13 だからで、Mac アプリは作らない。

長い clone / push / LFS 転送は `BGContinuedProcessingTask` で進捗を出す。

## アプリの置き場所

アプリの殻はリポジトリ直下。

- `project.yml` — [XcodeGen](https://github.com/yonaskolb/XcodeGen) 2.49.0 の正本。
- `ios-git.xcodeproj` — `project.yml` から生成してコミットする。手では編集しない。
- `App/` — SwiftUI。Documents のフォルダ一覧、新規フォルダの git init、開いたリポジトリのローカル操作、GitHub HTTPS の clone、既存リポジトリの fetch / pull / push、PAT の設定。壊れたリポジトリは `RepositoryError.broken` の `displayMessage` だけを出す。長い clone と push は `BGContinuedProcessingTask`。iPad での操作は未検証。
- `App/Info.plist` — 生成物。`UIFileSharingEnabled` と `LSSupportsOpeningDocumentsInPlace` を含む。

バンドル ID は `jp.tentashiratori.ios-git`。deployment target は iOS / iPadOS 26。ターゲットは iPad 専用（`TARGETED_DEVICE_FAMILY` は iPad）。

git init は `IOSGitCore.initializeRepository`。中で GitKit の `Repository.initialize` を呼ぶ。初期ブランチの既定は `main`。

## git ライブラリ

[Cocoanetics/GitKit](https://github.com/Cocoanetics/GitKit) 2.x を使う。ピンは 2.21.0。

- 2.21.0 時点の libgit2 は 1.9.4
- GitKit の swift-tools-version は 6.1
- 利用側は `import GitKit`

## ローカル操作

MVP に入れる。

- init
- status
- add
- commit
- log
- diff
- ブランチの作成と切り替え

開いたリポジトリの画面は `LocalRepository` を呼ぶ。commit の前に、そのリポジトリの `user.name` と `user.email` を設定できる。未設定、または空白だけのままでは commit しない。

## リモート

リモートは GitHub だけ。MVP に入れる。

- clone
- fetch
- pull
- push

pull は fast-forward のみ。fast-forward できなければエラーで止める。

## 認証

HTTPS + fine-grained PAT をキーチェーンに保存する。MVP に入れる。SSH と OAuth は入れない。

保存先はプロトコルにする。アプリの実装はキーチェーンで、`App/` に置く。Linux のテストはメモリ実装で、Security フレームワークは呼ばない。設定画面で保存と削除ができる。保存したあとはトークン本体を出さず、「保存済み」とだけ示す。ログにも出さない。

GitKit 2.21.0 の `CredentialProvider` に渡す値は `Credentials.token`（`CredentialProviders.token`）。ユーザー名の既定は `x-access-token`。GitHub の HTTPS ではパスワード欄に PAT を入れる。ユーザー名は認証には使われない。

リモートの clone / push はこの保存とは別で、ここでは組み立てた `CredentialProvider` まで。

## Git LFS

Git LFS も MVP に入れる。

- GitKit の `GitFilters` に `lfs` フィルタを登録する。clean でポインタ化し、smudge で実体化する。
- 実体は `.git/lfs/objects/` に置く。
- [Batch API](https://github.com/git-lfs/git-lfs/blob/main/docs/api/batch.md) と basic 転送を使う。
- clone のときに LFS オブジェクトを全部取る。
- push の前に LFS のアップロードを必ず通す。libgit2 には pre-push フックがない。
- アプリから「この拡張子を LFS で管理する」ができる。実装は `.gitattributes` への追記。
- ダウンロードに失敗したら、ポインタのまま置いて「LFS(未取得)」と表示する。
- LFS の認証は git と同じ PAT を使う。
- 将来の Linux テストは、公式の [lfs-test-server](https://github.com/git-lfs/lfs-test-server) を使う。

## ライセンス

libgit2 は GPLv2 + linking exception。リポジトリ直下に `NOTICE` を置く。GitKit 自身のコードは MIT。

## MVP の外

- コンフリクトの解決
- マージ（pull が fast-forward できないときの統合を含む）
- SSH
- OAuth
- Git LFS のファイルロック
- App Store への公開

## この殻では実装しないもの

次は MVP に入るが、アプリの殻にはまだない。別 issue にする。PAT の保存と設定画面、ローカル操作、リモートの clone / fetch / pull / push の画面は殻にある。キーチェーンへの実保存と、その PAT での GitHub 認証、iPad でのリモート操作と `BGContinuedProcessingTask` の進捗は未検証。

- Git LFS (フィルタ、Batch API、転送、`.gitattributes` への追記)

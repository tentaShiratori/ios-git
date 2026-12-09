# 仕様

iPad 上で、アプリの中に作ったフォルダを git 管理する自分用アプリ。App Store には出さない。git とファイルまわりのロジックは、Linux でテストできる Swift パッケージ `Packages/IOSGitCore` に分ける。

## 対象

アプリの Documents の中に作ったフォルダだけを扱う。ファイルアプリから見えるようにする。Info.plist に `UIFileSharingEnabled` と `LSSupportsOpeningDocumentsInPlace` を入れる。

`.git` が他のアプリに壊されるリスクは受け入れる。壊れたら「リポジトリが壊れている」と表示するだけにする。修復、再初期化、`.git` の隔離はしない。

次を壊れたリポジトリとする。`.git` がない。`.git` が空か、ディレクトリでないなどの不正な届け物。`HEAD` や objects が欠けて、開けない、または履歴を読めない。判定は `LocalRepository.open(at:)` が行い、`RepositoryError.broken` を投げる。表示用の文言は、そのエラーの `displayMessage` から得る「リポジトリが壊れている」に固定する。認証失敗や fast-forward できない pull のような操作エラーは別の型で、このケースにしない。一覧では、`.git` が無いフォルダは開かず「git init」のままにする。`.git` がファイルのものも含め、開いた結果が `RepositoryError.broken` のときは、その文言だけを出す。

## UI

UI は SwiftUI。最低 iPadOS 26。iPhone は対象外。

SwiftPM に iPadOS 専用のプラットフォームはない。`Packages/IOSGitCore` の deployment target は `.iOS(.v26)` とする。これは iPadOS 26 に対応する指定。macOS 13 も書いてある。GitKit 2.20.1 の最低が macOS 13 だからで、Mac アプリは作らない。

長い clone、pull、push（LFS の転送を含む）は `BGContinuedProcessingTask` で進捗を出す。fetch は載せない。

## アプリの置き場所

アプリの殻はリポジトリ直下。

- `project.yml` — [XcodeGen](https://github.com/yonaskolb/XcodeGen) 2.49.0 の正本。
- `ios-git.xcodeproj` — `project.yml` から生成してコミットする。手では編集しない。
- `App/` — SwiftUI。Documents のフォルダ一覧、新規フォルダの git init、開いたリポジトリのローカル操作、GitHub HTTPS の clone、既存リポジトリの fetch / pull / push、PAT の設定、Git LFS の拡張子追跡と「LFS(未取得)」の表示。壊れたリポジトリは `RepositoryError.broken` の `displayMessage` だけを出す。長い clone、pull、push（LFS の転送を含む）は `BGContinuedProcessingTask`。iPad での操作は未検証。転送は `Packages/IOSGitCore`。
- `App/Info.plist` — 生成物。`UIFileSharingEnabled` と `LSSupportsOpeningDocumentsInPlace` を含む。`BGTaskSchedulerPermittedIdentifiers` は `jp.tentashiratori.ios-git.transfer.*`。`UIBackgroundModes` は含まない。

バンドル ID は `jp.tentashiratori.ios-git`。deployment target は iOS / iPadOS 26。ターゲットは iPad 専用（`TARGETED_DEVICE_FAMILY` は iPad）。

git init は `IOSGitCore.initializeRepository`。中で GitKit の `Repository.initialize` を呼ぶ。初期ブランチの既定は `main`。

## git ライブラリ

[Cocoanetics/GitKit](https://github.com/Cocoanetics/GitKit) 2.x を使う。ピンは 2.20.1（revision `320327936f247b01e3e144d15b5b8a3e9a114f3a`）。2.21.0 は `PrivateIndex.refresh` の `let scan = … { try scan(paths:) }` を、Xcode 26.3 の Swift 6.2.3 が型推論できない。この Intel Mac の macOS 15.8.3 で動かせる Xcode は 26.3 までで、26.4 以降は macOS 26.2 以上が要る。2.20.1 にそのファイルは無く、使っている公開 API はここにある。

- 2.20.1 時点の libgit2 は 1.9.4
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

GitKit 2.20.1 の `CredentialProvider` に渡す値は `Credentials.token`（`CredentialProviders.token`）。ユーザー名の既定は `x-access-token`。GitHub の HTTPS ではパスワード欄に PAT を入れる。ユーザー名は認証には使われない。

clone / fetch / pull / push は、この保存から作った `CredentialProvider` を渡す。操作そのものは「リモート」に書いた。

## Git LFS

Git LFS も MVP に入れる。オフライン（ポインタ、ローカルの実体、フィルタ、`.gitattributes`）と、ネットワーク転送は分けて実装する。フィルタはダウンロードしない。転送は `LocalRepository` の clone / pull / push が行う。

オフライン:

- ポインタは [Git LFS の v1](https://github.com/git-lfs/git-lfs/blob/main/docs/spec.md)。`version https://git-lfs.github.com/spec/v1`、`oid sha256:` に小文字 16 進 64 桁、`size` にバイト数。各行は `{key} {value}\n`。`version` が先頭で、残りのキーは昇順。ポインタ自体は 1024 バイト未満。空ファイルはポインタにせず、そのまま通す。
- 実体は `.git/lfs/objects/` に置く。配置は git-lfs と同じ `OID[0:2]/OID[2:4]/OID`（ファイル名は oid 全体）。例: `.git/lfs/objects/4d/7a/4d7a214614ab2935c943f9e0ff69d22eadbb8f32b1258daaa5e2ca24d17e2393`。既にある oid は上書きしない。
- GitKit の `GitFilters` に名前 `lfs` のフィルタを、ストリーム API（`GitFilter` / `GitFilterStream`）で登録する。clean は実体をポインタにして格納へ書く。入力が既にポインタなら、格納せずそのまま出す。smudge は格納にあれば実体を書き、無ければポインタをそのまま残す。ここではダウンロードしない。
- フィルタはプロセス全体のレジストリ。`LocalRepository` を作るときと開くときに `GitLFS.installFilter()` を呼ぶ。clone では GitKit の `clone(…preparation:)` が最初の checkout の前に渡すクロージャの中でも呼ぶ。
- 「この拡張子を LFS で管理する」は `GitLFS.track(fileExtension:in:)`。`.gitattributes` へ `*.ext filter=lfs diff=lfs merge=lfs -text` を追記する。同じパターンが既に `filter=lfs` なら足さない。

転送:

- [サーバー発見](https://github.com/git-lfs/git-lfs/blob/main/docs/api/server-discovery.md) と [Batch API](https://github.com/git-lfs/git-lfs/blob/main/docs/api/batch.md) に従う。転送アダプタは `basic` だけ。`Accept` と `Content-Type` は `application/vnd.git-lfs+json`。SSH の `git-lfs-authenticate` は使わない。
- URL は、ローカルの `lfs.url`、`remote.<name>.lfsurl`、コミットまたは作業ツリーの `.lfsconfig`、HTTPS リモートからの推定（末尾が `.git` でなければ足して `/info/lfs`）の順。`file://` からは推定しない。
- 認証は HTTP Basic。git と同じ `CredentialProvider` を使い、`Credentials.token` のユーザー名の既定は `x-access-token`、パスワードは PAT。アクションが `Authorization` を返すときはそれを優先し、別ホストには git の Basic を足さない。
- clone のあと、および pull の fast-forward の前に、そのツリーのポインタを全部ダウンロードして `.git/lfs/objects/` に置く。GitKit の `preparation` は fetch より前なので、clone では checkout のあと、取れたパスだけ checkout し直して作業ツリーを実体にする。
- push の前に、送るコミットが指す LFS でサーバーに無いものをアップロードする。libgit2 には pre-push フックがない。失敗したら git の push はしない。
- ダウンロードに失敗したファイルはポインタのまま残す。`LFSUnfetchedFile.displayMessage` は「LFS(未取得)」。開いたリポジトリの「LFS」画面と、状態の一覧でそのパスに同じ文言を出す。
- ファイルロックはしない。
- 転送の Linux テストは、公式の [lfs-test-server](https://github.com/git-lfs/lfs-test-server) を使う。GitHub の LFS が同じ fine-grained PAT で通るか、必要な権限は未検証。

## ライセンス

libgit2 は GPLv2 + linking exception。リポジトリ直下に `NOTICE` を置く。GitKit 自身のコードは MIT。

## MVP の外

- コンフリクトの解決
- マージ（pull が fast-forward できないときの統合を含む）
- SSH
- OAuth
- Git LFS のファイルロック
- App Store への公開

## 殻の画面

PAT の保存と設定画面、ローカル操作、リモートの clone / fetch / pull / push、Git LFS の拡張子追跡と「LFS(未取得)」の表示は殻にある。画面は `App/`。ポインタ、フィルタ、`.gitattributes`、Batch API と basic 転送は `Packages/IOSGitCore`。キーチェーンへの実保存は `App/KeychainPersonalAccessTokenStore.swift`（サービス `jp.tentashiratori.ios-git`、アカウント `github-fine-grained-pat`、この端末だけ）。その PAT での GitHub 認証、iPad での操作、`BGContinuedProcessingTask` の進捗、GitHub の LFS が同じ PAT で通るかは未検証。手確認の手順と実施欄は `docs/verification.md`。ファイルロック、SSH、OAuth、マージ、コンフリクト解決の画面は無い。

# ios-git

iPad 上で、アプリの Documents の中に作ったフォルダを git 管理する自分用アプリ。App Store には出さない。

仕様は [`docs/spec.md`](docs/spec.md)。確認方法は [`docs/verification.md`](docs/verification.md)。次の担当向けのビルド手順は [`AGENTS.md`](AGENTS.md)。libgit2 のライセンス表記は [`NOTICE`](NOTICE)。

git とファイルまわりのロジックは `Packages/IOSGitCore` に置く。Linux でテストできる Swift パッケージで、[GitKit](https://github.com/Cocoanetics/GitKit) 2.20.1 に依存する。2.21.0 は Xcode 26.3（Swift 6.2.3）で `PrivateIndex.swift` がコンパイルできない。

アプリの殻はリポジトリ直下の [`App/`](App)。Xcode プロジェクトの正本は [`project.yml`](project.yml) で、[XcodeGen](https://github.com/yonaskolb/XcodeGen) 2.49.0 が `ios-git.xcodeproj` を生成する。生成したプロジェクトもコミットしてある。バンドル ID は `jp.tentashiratori.ios-git`。iPad 専用（`TARGETED_DEVICE_FAMILY` は iPad）で、最低 iPadOS 26。UI は SwiftUI。

起動すると Documents のフォルダを一覧する。新規フォルダを作るとその場で git init する。開いたリポジトリでは、状態、履歴、差分、ブランチ、GitHub への fetch / pull / push、Git LFS の拡張子追跡と「LFS(未取得)」の表示ができる。一覧の「clone」から GitHub の HTTPS URL を clone する。設定で fine-grained PAT を保存・削除でき、保存後は「保存済み」とだけ示す。キーチェーン実装はアプリ側で、Linux のテストはメモリ実装。長い clone、pull、push（LFS の転送を含む）は `BGContinuedProcessingTask` に載せる。fetch は載せない。

iPad での手確認の手順と実施欄は [`docs/verification.md`](docs/verification.md)。Xcode でのビルド、ローカルパッケージの解決、実機での起動、キーチェーンへの実保存、GitHub への clone / fetch / pull / push、GitHub の LFS、`BGContinuedProcessingTask`、ファイルアプリからの共有は、まだ未実施。再生成の手順は [`AGENTS.md`](AGENTS.md)。

## Linux での確認

Swift 6.2 以上と、`zlib1g-dev`、`libssl-dev`、`pkg-config` が必要。詳細は `AGENTS.md`。

```sh
cd Packages/IOSGitCore
swift build
swift test
```

この確認は iPad 上の動作を含まない。

iPad シミュレータの画面操作は [`e2e/`](e2e)。Node はリポジトリ直下の `mise.toml`。回し方は [`docs/verification.md`](docs/verification.md) の「iPad シミュレータの E2E」。実機は見ない。

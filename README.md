# ios-git

iPad 上で、アプリの Documents の中に作ったフォルダを git 管理する自分用アプリ。App Store には出さない。

仕様は [`docs/spec.md`](docs/spec.md)。確認方法は [`docs/verification.md`](docs/verification.md)。次の担当向けのビルド手順は [`AGENTS.md`](AGENTS.md)。libgit2 のライセンス表記は [`NOTICE`](NOTICE)。

git とファイルまわりのロジックは `Packages/IOSGitCore` に置く。Linux でテストできる Swift パッケージで、[GitKit](https://github.com/Cocoanetics/GitKit) 2.21.0 に依存する。

アプリの殻はリポジトリ直下の [`App/`](App)。Xcode プロジェクトの正本は [`project.yml`](project.yml) で、[XcodeGen](https://github.com/yonaskolb/XcodeGen) 2.49.0 が `ios-git.xcodeproj` を生成する。生成したプロジェクトもコミットしてある。起動すると Documents のフォルダを一覧し、新規フォルダを作って git init できる。開いたリポジトリではローカル操作ができる。設定で fine-grained PAT を保存・削除できる。保存後は「保存済み」とだけ示す。キーチェーン実装はアプリ側で、Linux のテストはメモリ実装。バンドル ID は `jp.tentashiratori.ios-git`。iPad 専用で、最低 iPadOS 26。GitHub HTTPS の clone と、既存リポジトリの fetch / pull / push の画面がある。Git LFS の画面はまだない。LFS の Batch API は `Packages/IOSGitCore` にある。Xcode でのビルド、iPad での起動、キーチェーンへの実保存、GitHub への認証、リモート画面は未検証。再生成の手順は [`AGENTS.md`](AGENTS.md)。

## Linux での確認

Swift 6.2 以上と、`zlib1g-dev`、`libssl-dev`、`pkg-config` が必要。詳細は `AGENTS.md`。

```sh
cd Packages/IOSGitCore
swift build
swift test
```

この確認は iPad 上の動作を含まない。

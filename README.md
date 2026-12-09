# ios-git

iPad 上で、アプリの Documents の中に作ったフォルダを git 管理する自分用アプリ。App Store には出さない。

仕様は [`docs/spec.md`](docs/spec.md)。確認方法は [`docs/verification.md`](docs/verification.md)。次の担当向けのビルド手順は [`AGENTS.md`](AGENTS.md)。libgit2 のライセンス表記は [`NOTICE`](NOTICE)。

git とファイルまわりのロジックは `Packages/IOSGitCore` に置く。Linux でテストできる Swift パッケージで、[GitKit](https://github.com/Cocoanetics/GitKit) 2.21.0 に依存する。アプリ本体 (SwiftUI)、リモート、認証、Git LFS はまだない。

## Linux での確認

Swift 6.2 以上と、`zlib1g-dev`、`libssl-dev`、`pkg-config` が必要。詳細は `AGENTS.md`。

```sh
cd Packages/IOSGitCore
swift build
swift test
```

この確認は iPad 上の動作を含まない。

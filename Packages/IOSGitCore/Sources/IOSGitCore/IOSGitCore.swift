import GitKit

/// アプリの Documents 内フォルダに対する git 操作を置くモジュール。
///
/// フォルダの一覧と、GitKit の `Repository.initialize` に相当する初期化を公開する。
/// ローカル操作とリモート（clone / fetch / pull / push）は `LocalRepository`。
/// 壊れたリポジトリは `RepositoryError`。fast-forward できない pull は `RemoteGitError`。
/// PAT の保存と、そこから作る `CredentialProvider` も公開する。キーチェーン実装はアプリ側。
/// LFS は後続の issue。
public enum IOSGitCore {
    /// モジュール名。後続の API はこの名前空間に載せる。
    public static var moduleName: String {
        // GitKit の型を参照し、依存パッケージが未使用のままにならないようにする。
        _ = Repository.self
        return "IOSGitCore"
    }
}

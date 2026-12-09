import GitKit

/// アプリの Documents 内フォルダに対する git 操作を置くモジュール。
///
/// フォルダの一覧と git init は `IOSGitCore` のメソッド。
/// 開いたあとのローカル操作は `LocalRepository`。壊れたリポジトリは `RepositoryError`。
/// リモートと認証は後続の issue。Git LFS のオフライン部分は `GitLFS`。転送は後続。
public enum IOSGitCore {
    /// モジュール名。後続の API はこの名前空間に載せる。
    public static var moduleName: String {
        // GitKit の型を参照し、依存パッケージが未使用のままにならないようにする。
        _ = Repository.self
        return "IOSGitCore"
    }
}

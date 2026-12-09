import GitKit

/// アプリの Documents 内フォルダに対する git 操作を置くモジュール。
///
/// フォルダの一覧と git init は `IOSGitCore` のメソッド。
/// 開いたあとのローカル操作とリモート（clone / fetch / pull / push）は `LocalRepository`。
/// 壊れたリポジトリは `RepositoryError`。fast-forward できない pull は `RemoteGitError`。
/// LFS の取得失敗は `LFSUnfetchedFile`。アップロードの失敗は `LFSTransferError`。
/// PAT の保存と、そこから作る `CredentialProvider` も公開する。キーチェーン実装はアプリ側。
/// Git LFS のオフライン部分は `GitLFS`。Batch API と basic 転送も `LocalRepository`。
public enum IOSGitCore {
    /// モジュール名。後続の API はこの名前空間に載せる。
    public static var moduleName: String {
        // GitKit の型を参照し、依存パッケージが未使用のままにならないようにする。
        _ = Repository.self
        return "IOSGitCore"
    }
}

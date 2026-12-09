import GitKit

/// アプリの Documents 内フォルダに対する git 操作を置くモジュール。
///
/// 雛形。init などの操作、リモート、認証、LFS の実装は後続の issue。
public enum IOSGitCore {
    /// モジュール名。後続の API はこの名前空間に載せる。
    public static var moduleName: String {
        // GitKit の型を参照し、依存パッケージが未使用のままにならないようにする。
        _ = Repository.self
        return "IOSGitCore"
    }
}

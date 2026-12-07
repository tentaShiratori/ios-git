import Foundation
import GitKit

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// アプリが呼ぶ git 操作。
///
/// ローカル操作は GitKit 2.21.0 の公開 API（`open`、`initialize`、`status`、`add(paths:)`、
/// `reset(paths:from:)`、`commitDetailed`、`log`、`diff`、`configGet` / `configSet`、
/// `localBranches`、`currentBranch()`、`checkoutNewBranch`、`checkout`）
/// に委譲する。commit の著者は、このリポジトリの `.git/config` にある
/// `user.name` と `user.email` だけを使う。ホストの環境変数やグローバルな
/// git 設定は見ない。未設定なら commit しない。ブランチの削除とリネームはしない。
/// 壊れた `.git` は修復も再初期化も隔離もしない。
/// 作るときと開くときに ``GitLFS/installFilter()`` を呼ぶ。
///
/// リモート（clone / fetch / pull / push）もこの型に載せる。相手は GitHub の
/// HTTPS を想定し、認証が要るときは `CredentialProvider` を渡す。pull は
/// fast-forward だけ。進捗を画面に出す処理はここではしない。
/// clone と、pull で作業ツリーが動く前に、ポインタが指す LFS を取得する。
/// push の前に、まだサーバーに無い LFS をアップロードする。libgit2 に
/// pre-push フックはない。取得に失敗したファイルはポインタのまま残り、
/// ``unfetchedLFSFiles`` に載る。
public final class LocalRepository {
    /// GitKit のハンドル。リモート操作はこのモジュール内から使う。
    let repository: Repository

    /// clone と pull で実体を取れなかった LFS。開いた直後は空。
    ///
    /// 一覧に出す前は ``reloadUnfetchedLFSFiles()`` を呼ぶ。空なら、ポインタが
    /// 無かったか、全部取得できた。各要素の ``LFSUnfetchedFile/displayMessage``
    /// は「LFS(未取得)」。
    public internal(set) var unfetchedLFSFiles: [LFSUnfetchedFile] = []

    init(repository: Repository) {
        self.repository = repository
    }

    /// ディレクトリを git リポジトリにする（`git init`）。初期ブランチは `main`。
    @discardableResult
    public static func initialize(
        at directory: URL,
        initialBranch: String = "main"
    ) throws -> LocalRepository {
        try GitLFS.installFilter()
        let repository = try Repository.initialize(
            at: directory,
            initialBranch: initialBranch
        )
        return LocalRepository(repository: repository)
    }

    /// 既存の作業ツリーを開く。
    ///
    /// 先に ``GitLFS/installFilter()`` を呼ぶ。その失敗は壊れたリポジトリにしない。
    /// 次のときは ``RepositoryError/broken`` を投げ、ディレクトリは変えない。
    /// `.git` が無い。`.git` が空、またはディレクトリでないなどの不正な届け物。
    /// `HEAD` や objects が欠けて開けない、または HEAD のコミットを読めない。
    /// GitKit の `open` は親ディレクトリも探す。このフォルダ自身がリポジトリ
    /// でないのに親を開いてしまった場合も、壊れているとして扱う。
    /// 認証失敗や fast-forward できない pull のような操作エラーは、別の型のまま残す。
    @discardableResult
    public static func open(at directory: URL) throws -> LocalRepository {
        try GitLFS.installFilter()
        let repository = try mapBroken {
            try Repository.open(at: directory)
        }
        guard let workdir = repository.workdirURL, sameDirectory(workdir, directory) else {
            throw RepositoryError.broken
        }
        // オブジェクトが欠けていても `open` 自体は成功することがある。
        // 先頭のコミットを読めなければ、後続操作の失敗として壊れているとみなす。
        // コミットがまだ無いリポジトリは空の履歴で、壊れてはいない。
        try mapBroken {
            _ = try repository.log(LogQuery(maxCount: 1))
        }
        return LocalRepository(repository: repository)
    }

    /// リポジトリ設定の `user.name`。無ければ nil。
    public func userName() throws -> String? {
        try repository.configGet("user.name", scope: .local)
    }

    /// リポジトリ設定の `user.name` を書く。
    public func setUserName(_ name: String) throws {
        try repository.configSet("user.name", name, scope: .local)
    }

    /// リポジトリ設定の `user.email`。無ければ nil。
    public func userEmail() throws -> String? {
        try repository.configGet("user.email", scope: .local)
    }

    /// リポジトリ設定の `user.email` を書く。
    public func setUserEmail(_ email: String) throws {
        try repository.configSet("user.email", email, scope: .local)
    }

    /// 作業ツリーの status。未追跡ファイルを含む。
    public func status() throws -> RepositoryStatus {
        let report = try repository.status()
        let entries = report.entries.map { entry in
            RepositoryStatus.Entry(
                path: entry.path,
                isUntracked: entry.isUntracked,
                isStaged: entry.indexState != .unchanged && !entry.isConflicted,
                hasUnstagedChanges: entry.workdirState != .unchanged
                    && !entry.isUntracked
                    && !entry.isConflicted
            )
        }
        return RepositoryStatus(entries: entries)
    }

    /// パスをインデックスに載せる（`git add`）。
    public func add(paths: [String]) throws {
        try repository.add(paths: paths)
    }

    /// パスのインデックスだけを HEAD に戻す（`git reset HEAD -- <paths>`）。
    ///
    /// 作業ツリーのファイルは消さないし、中身も戻さない。`paths` が空なら何もしない。
    public func unstage(paths: [String]) throws {
        try repository.reset(paths: paths, from: "HEAD")
    }

    /// インデックスの内容を commit する。
    ///
    /// 著者も committer も、リポジトリローカルの `user.name` と `user.email`
    /// （空白だけは未設定）から作る。どちらかが無ければ ``LocalGitError/commitIdentityNotConfigured(missingName:missingEmail:)``
    /// を投げ、コミットは作らない。ホストの `GIT_AUTHOR_*` / `GIT_COMMITTER_*` や
    /// `commit.gpgsign` は使わない。
    public func commit(message: String) throws -> CommitSummary {
        let name = try nonBlankLocalConfig("user.name")
        let email = try nonBlankLocalConfig("user.email")
        guard let name, let email else {
            throw LocalGitError.commitIdentityNotConfigured(
                missingName: name == nil,
                missingEmail: email == nil
            )
        }

        let details = try repository.commitDetailed(
            message: message,
            author: Signature(name: name, email: email),
            allowEmpty: false,
            env: [:],
            sign: .noSign
        )
        return CommitSummary(
            sha: details.sha,
            message: Self.subject(of: message),
            authorName: details.author.name,
            authorEmail: details.author.email
        )
    }

    /// 新しいコミットから順に履歴を返す。`paths` を渡すとそのパスを変更したコミットだけ。
    public func log(paths: [String] = []) throws -> [CommitSummary] {
        try repository.log(LogQuery(paths: paths)).map { entry in
            CommitSummary(
                sha: entry.sha,
                message: entry.subject,
                authorName: entry.authorName,
                authorEmail: entry.authorEmail
            )
        }
    }

    /// unified diff のテキスト。変更が無ければ空文字。
    public func diff(_ request: DiffRequest) throws -> String {
        switch request {
        case .worktreeAgainstIndex:
            return try repository.diff(.workdirVsIndex)
        case let .commits(from, to):
            return try repository.diff(.commitVsCommit(from, to))
        }
    }

    /// ローカルブランチの短い名前。並びは GitKit の `localBranches` と同じ。
    public func localBranches() throws -> [String] {
        try repository.localBranches()
    }

    /// 現在チェックアウトしているローカルブランチの短い名前。
    /// 未出生の HEAD や detached HEAD では nil。
    public func currentBranch() throws -> String? {
        try repository.currentBranch()
    }

    /// 現在の HEAD から `name` のローカルブランチを作り、そこへ切り替える。
    ///
    /// 同名のローカルブランチがあるときはブランチを作らず、HEAD も動かさない。
    /// 強制で既存ブランチを上書きしない。
    public func createBranch(_ name: String) throws {
        if try repository.localBranches().contains(name) {
            throw LocalGitError.branchAlreadyExists(name: name)
        }
        _ = try repository.checkoutNewBranch(
            name: name,
            startPoint: "HEAD",
            force: false
        )
    }

    /// ローカルブランチ `name` へ切り替える。
    ///
    /// `name` は ``localBranches()`` が返す短い名前。ローカルに無い名前
    /// （リモートブランチ、タグ、SHA を含む）へは切り替えない。作業ツリーの
    /// 変更で安全にチェックアウトできないときはエラーで止まり、強制しない。
    public func switchBranch(to name: String) throws {
        guard try repository.localBranches().contains(name) else {
            throw LocalGitError.localBranchNotFound(name: name)
        }
        do {
            try repository.checkout(ref: name)
        } catch let error as Libgit2Error where error.code == GIT_ECONFLICT.rawValue {
            throw LocalGitError.checkoutBlockedByLocalChanges(branch: name)
        }
    }

    private func nonBlankLocalConfig(_ key: String) throws -> String? {
        guard let raw = try repository.configGet(key, scope: .local) else {
            return nil
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func mapBroken<T>(_ body: () throws -> T) throws -> T {
        do {
            return try body()
        } catch let error as CancellationError {
            throw error
        } catch {
            throw RepositoryError.broken
        }
    }

    /// `stat` で同一ディレクトリかを見る。パス文字列の末尾スラッシュや symlink には依存しない。
    private static func sameDirectory(_ lhs: URL, _ rhs: URL) -> Bool {
        guard let left = directoryIdentity(lhs), let right = directoryIdentity(rhs) else {
            return false
        }
        return left.dev == right.dev && left.ino == right.ino
    }

    private static func directoryIdentity(_ url: URL) -> (dev: UInt64, ino: UInt64)? {
        var info = stat()
        let rc = url.path.withCString { stat($0, &info) }
        guard rc == 0 else { return nil }
        return (UInt64(info.st_dev), UInt64(info.st_ino))
    }

    private static func subject(of message: String) -> String {
        message.split(
            separator: "\n",
            maxSplits: 1,
            omittingEmptySubsequences: false
        ).first.map(String.init) ?? ""
    }
}

/// リポジトリの実体が壊れていて、開けないときに投げる。
///
/// ``LocalGitError``（著者未設定、ブランチの衝突、作業ツリーが切り替えを拒む）や、
/// 後続の認証失敗・fast-forward できない pull とは別の型。修復はしない。
/// UI は ``displayMessage`` をそのまま出す。
public enum RepositoryError: Error, Equatable, Sendable {
    /// `.git` が無い、空、不正な届け物、または `HEAD` や objects が欠けている。
    case broken

    /// UI に出す文言。``broken`` はこの一文に固定する。
    public var displayMessage: String {
        switch self {
        case .broken:
            return "リポジトリが壊れている"
        }
    }
}

/// ローカル操作を、決められた条件で止めるときに投げる。
public enum LocalGitError: Error, Equatable, Sendable {
    /// `user.name` または `user.email` がリポジトリ設定に無い（空白だけも無い扱い）。
    case commitIdentityNotConfigured(missingName: Bool, missingEmail: Bool)
    /// 同名のローカルブランチが既にある。作成も切り替えもしていない。
    case branchAlreadyExists(name: String)
    /// `name` はローカルブランチではない。切り替えない。
    case localBranchNotFound(name: String)
    /// 作業ツリーの変更が安全な切り替えを妨げる。強制チェックアウトはしない。
    case checkoutBlockedByLocalChanges(branch: String)
}

/// ``LocalRepository/status()`` の結果。
public struct RepositoryStatus: Equatable, Sendable {
    /// 1 パス分の状態。
    public struct Entry: Equatable, Sendable {
        public let path: String
        /// インデックスに無く、未追跡。
        public let isUntracked: Bool
        /// HEAD とインデックスに差分がある（ステージ済み）。
        public let isStaged: Bool
        /// 追跡済みファイルで、インデックスと作業ツリーに差分がある。
        public let hasUnstagedChanges: Bool
    }

    public let entries: [Entry]

    /// 変更も未追跡も無い。
    public var isClean: Bool { entries.isEmpty }

    public func entry(path: String) -> Entry? {
        entries.first { $0.path == path }
    }
}

/// `log` と `commit` が返す、1 コミット分の要約。`message` は件名（先頭行）。
public struct CommitSummary: Equatable, Sendable {
    public let sha: String
    public let message: String
    public let authorName: String
    public let authorEmail: String
}

/// ``LocalRepository/diff(_:)`` が比べる対象。
public enum DiffRequest: Sendable, Equatable {
    /// 作業ツリーとインデックス（`git diff`）。
    case worktreeAgainstIndex
    /// 2 つのコミット（`git diff <from> <to>`）。SHA でも `HEAD~1` のような指定でもよい。
    case commits(from: String, to: String)
}

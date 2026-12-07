import Foundation
import GitKit

extension LocalRepository {
    /// `url` を `directory` に clone する。
    ///
    /// 製品が話すリモートは GitHub の HTTPS。Linux のテストは `file://` の
    /// bare リポジトリも渡す。認証が要るときは `credentials`（保存した PAT から
    /// 作った `CredentialProvider`）を渡す。転送の各行は `progress` に渡す。
    /// 画面への接続はしない。git の行と、そのあとの LFS 取得の行を `progress` に渡す。
    @discardableResult
    public static func clone(
        from url: URL,
        to directory: URL,
        credentials: CredentialProvider? = nil,
        progress: @escaping @Sendable (String) -> Void = { _ in }
    ) throws -> LocalRepository {
        let repository = try mapAuthentication {
            try Repository.clone(
                from: url,
                to: directory,
                credentials: credentials,
                progress: progress,
                preparation: RepositoryPreparation { _ in
                    try GitLFS.installFilter()
                }
            )
        }
        let local = LocalRepository(repository: repository)
        // GitKit の preparation は fetch より前なので、ここではまだポインタを読めない。
        // checkout のあとで取得し、取れたファイルだけ作業ツリーを実体に戻す。
        local.unfetchedLFSFiles = try local.fetchLFSForWorktree(
            remote: "origin",
            treeish: "HEAD",
            credentials: credentials,
            progress: progress
        )
        return local
    }

    /// 設定済みの `remote`（名前、または URL）から fetch する。
    ///
    /// 名前のときは、そのリモートに設定された fetch refspec で
    /// remote-tracking ブランチを更新する。HEAD と作業ツリーは動かさない。
    public func fetch(
        remote: String = "origin",
        credentials: CredentialProvider? = nil,
        progress: @escaping @Sendable (String) -> Void = { _ in }
    ) throws {
        try mapAuthentication {
            try repository.fetch(
                remote: remote,
                refspecs: [],
                credentials: credentials,
                progress: progress
            )
        }
    }

    /// `remote` を fetch し、現在のブランチを fast-forward だけ進める。
    ///
    /// GitKit に pull はない。fetch のあと `Repository.merge(ref:fastForward:)` を
    /// `FastForwardMode.onlyFastForward` で呼ぶ。fast-forward できないときは
    /// ``RemoteGitError/notFastForward`` で止まる。マージコミットは作らない。
    /// 既に相手を含んでいれば ``PullOutcome/alreadyUpToDate``。
    /// チェックアウト中のブランチが無いときは ``RemoteGitError/detachedHead``。
    public func pull(
        remote: String = "origin",
        credentials: CredentialProvider? = nil,
        progress: @escaping @Sendable (String) -> Void = { _ in }
    ) throws -> PullOutcome {
        guard let branch = try currentBranch() else {
            throw RemoteGitError.detachedHead
        }
        try fetch(remote: remote, credentials: credentials, progress: progress)
        let ref = try trackingRef(remote: remote, branch: branch)
        // checkout より前に実体だけ置く。作業ツリーはまだ動かさない。
        // ここでポインタを実体に戻すと、fast-forward が作業ツリーの変更と見なす。
        if (try? repository.objectMetadata(of: ref)) != nil {
            try downloadLFSObjects(
                remote: remote,
                treeish: ref,
                credentials: credentials,
                progress: progress
            )
        }
        let outcome = try fastForward(merging: ref)
        if (try? repository.objectMetadata(of: ref)) != nil {
            try materializeLFS(treeish: ref)
            unfetchedLFSFiles = try unfetchedPointers(in: ref)
        }
        return outcome
    }

    /// 現在のブランチを `remote` に push する。
    ///
    /// `refs/heads/<branch>` を同じ名前で送る。upstream はそのリモートに合わせる。
    /// 強制 push はしない。チェックアウト中のブランチが無いときは送らない。
    public func push(
        remote: String = "origin",
        credentials: CredentialProvider? = nil,
        progress: @escaping @Sendable (String) -> Void = { _ in }
    ) throws {
        guard let branch = try currentBranch() else {
            throw RemoteGitError.detachedHead
        }
        try uploadLFSBeforePush(
            remote: remote,
            branch: branch,
            credentials: credentials,
            progress: progress
        )
        let refspec = "refs/heads/\(branch):refs/heads/\(branch)"
        try mapAuthentication {
            try repository.push(
                remote: remote,
                refspec: refspec,
                setUpstream: true,
                credentials: credentials,
                progress: progress
            )
        }
    }

    private func trackingRef(remote: String, branch: String) throws -> String {
        if let upstream = try repository.upstreamBranch(of: branch),
           upstream.hasPrefix("\(remote)/") {
            return "refs/remotes/\(upstream)"
        }
        return "refs/remotes/\(remote)/\(branch)"
    }

    private func fastForward(merging ref: String) throws -> PullOutcome {
        do {
            let outcome = try repository.merge(
                ref: ref,
                fastForward: .onlyFastForward,
                env: [:],
                sign: .noSign
            )
            switch outcome {
            case .alreadyUpToDate:
                return .alreadyUpToDate
            case let .fastForward(oldSHA, newSHA, _, _, _):
                return .fastForward(from: oldSHA, to: newSHA)
            case .mergeCommit, .conflicts:
                throw RemoteGitError.notFastForward
            }
        } catch let error as RemoteGitError {
            throw error
        } catch let error as Libgit2Error where isNotFastForward(error) {
            throw RemoteGitError.notFastForward
        } catch let error as Libgit2Error where isAuthentication(error) {
            throw RemoteGitError.authenticationFailed
        }
    }
}

/// ``LocalRepository/pull(remote:credentials:progress:)`` の結果。
///
/// fast-forward か、既に最新かだけ。マージコミットは含まれない。
public enum PullOutcome: Equatable, Sendable {
    /// fetch したコミットを HEAD が既に含んでいる。HEAD は動かしていない。
    case alreadyUpToDate
    /// HEAD を fast-forward した。`from` は進める前、`to` は進めた後の SHA。
    case fastForward(from: String, to: String)
}

/// リモート操作を、決められた条件で止めるときに投げる。
///
/// ``RepositoryError/broken`` にはしない。トークンや URL の資格情報は載せない。
public enum RemoteGitError: Error, Equatable, Sendable {
    /// pull と push にはチェックアウト中のブランチが要る。無いときは送らない。
    case detachedHead
    /// pull は fast-forward できない。HEAD も作業ツリーも、マージコミットも残していない。
    case notFastForward
    /// リモートが認証を要求し、資格情報では通れなかった。
    case authenticationFailed
}

private func mapAuthentication<T>(_ body: () throws -> T) throws -> T {
    do {
        return try body()
    } catch let error as RemoteGitError {
        throw error
    } catch let error as Libgit2Error where isAuthentication(error) {
        throw RemoteGitError.authenticationFailed
    }
}

private func isNotFastForward(_ error: Libgit2Error) -> Bool {
    error.code == GIT_ENONFASTFORWARD.rawValue
        || error.message.contains("Not possible to fast-forward")
}

private func isAuthentication(_ error: Libgit2Error) -> Bool {
    if error.code == GIT_EAUTH.rawValue || error.code == GIT_EUSER.rawValue {
        return true
    }
    let message = error.message.lowercased()
    return message.contains("authentication")
        || message.contains("credential")
        || message.contains("401")
}

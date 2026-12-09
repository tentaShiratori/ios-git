import Foundation
import IOSGitCore
import Testing

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

@Suite("ローカル操作")
struct LocalOperationTests {
    @Test("未追跡ファイルは add でステージされ、unstage で戻り、作業ツリーは残る")
    func untrackedAddThenUnstageKeepsWorktree() throws {
        try isolateFromHostIdentity()
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repo = try LocalRepository.initialize(at: directory)
        try repo.setUserName("ios-git")
        try repo.setUserEmail("ios-git@example.com")

        try write("base.txt", "base\n", in: directory)
        try repo.add(paths: ["base.txt"])
        _ = try repo.commit(message: "土台")

        let kept = "keep-me\n"
        try write("note.txt", kept, in: directory)

        let beforeAdd = try repo.status()
        #expect(beforeAdd.entry(path: "note.txt")?.isUntracked == true)
        #expect(beforeAdd.entry(path: "note.txt")?.isStaged == false)

        try repo.add(paths: ["note.txt"])
        let staged = try repo.status()
        #expect(staged.entry(path: "note.txt")?.isStaged == true)
        #expect(staged.entry(path: "note.txt")?.isUntracked == false)

        try repo.unstage(paths: ["note.txt"])
        let unstaged = try repo.status()
        #expect(unstaged.entry(path: "note.txt")?.isStaged == false)
        #expect(unstaged.entry(path: "note.txt")?.isUntracked == true)
        #expect(try read("note.txt", in: directory) == kept)

        try repo.add(paths: ["note.txt"])
        _ = try repo.commit(message: "メモを追加")
        let edited = "keep-me\nedited\n"
        try write("note.txt", edited, in: directory)
        try repo.add(paths: ["note.txt"])
        #expect(try repo.status().entry(path: "note.txt")?.isStaged == true)

        try repo.unstage(paths: ["note.txt"])
        let editedStatus = try repo.status().entry(path: "note.txt")
        #expect(editedStatus?.isStaged == false)
        #expect(editedStatus?.hasUnstagedChanges == true)
        #expect(try read("note.txt", in: directory) == edited)
    }

    @Test("user.name と user.email を設定すると log にメッセージと著者が出る")
    func commitRecordsConfiguredAuthor() throws {
        try isolateFromHostIdentity()
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repo = try LocalRepository.initialize(at: directory)

        #expect(try repo.userName() == nil)
        #expect(try repo.userEmail() == nil)
        try repo.setUserName("ios-git")
        try repo.setUserEmail("ios-git@example.com")
        #expect(try repo.userName() == "ios-git")
        #expect(try repo.userEmail() == "ios-git@example.com")

        let message = "最初のメモ"
        try write("note.txt", "hello\n", in: directory)
        try repo.add(paths: ["note.txt"])
        let committed = try repo.commit(message: message)

        let history = try repo.log()
        #expect(history.map(\.message) == [message])
        #expect(history.map(\.authorName) == ["ios-git"])
        #expect(history.map(\.authorEmail) == ["ios-git@example.com"])
        #expect(history.map(\.sha) == [committed.sha])
        #expect(committed.message == message)
        #expect(committed.authorName == "ios-git")
        #expect(committed.authorEmail == "ios-git@example.com")

        let historyOfFile = try repo.log(paths: ["note.txt"])
        #expect(historyOfFile.map(\.message) == [message])
    }

    @Test("user.name または user.email が無いと commit は失敗する")
    func commitFailsWithoutIdentity() throws {
        try isolateFromHostIdentity()
        let cases: [(name: String?, email: String?, missingName: Bool, missingEmail: Bool)] = [
            (nil, nil, true, true),
            ("ios-git", nil, false, true),
            (nil, "ios-git@example.com", true, false),
            ("   ", "ios-git@example.com", true, false),
            ("ios-git", " \n", false, true),
        ]
        for item in cases {
            let directory = try makeTemporaryDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let repo = try LocalRepository.initialize(at: directory)
            if let name = item.name {
                try repo.setUserName(name)
            }
            if let email = item.email {
                try repo.setUserEmail(email)
            }
            try write("note.txt", "hello\n", in: directory)
            try repo.add(paths: ["note.txt"])

            #expect(throws: LocalGitError.commitIdentityNotConfigured(
                missingName: item.missingName,
                missingEmail: item.missingEmail
            )) {
                try repo.commit(message: "届かない")
            }
            #expect(try repo.log().isEmpty)
            #expect(try read("note.txt", in: directory) == "hello\n")
        }
    }

    @Test("commit した変更は前のコミットとの diff に出て、作業ツリーとインデックスの差分も取れる")
    func diffShowsCommittedChangeAndWorktree() throws {
        try isolateFromHostIdentity()
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repo = try LocalRepository.initialize(at: directory)
        try repo.setUserName("ios-git")
        try repo.setUserEmail("ios-git@example.com")

        try write("note.txt", "base\n", in: directory)
        try repo.add(paths: ["note.txt"])
        let first = try repo.commit(message: "最初")

        try write("note.txt", "base\ncommitted-line\n", in: directory)
        try repo.add(paths: ["note.txt"])
        let second = try repo.commit(message: "変更")

        let committed = try repo.diff(.commits(from: first.sha, to: second.sha))
        #expect(committed.contains("note.txt"))
        #expect(committed.contains("committed-line"))
        let againstPrevious = try repo.diff(.commits(from: "HEAD~1", to: "HEAD"))
        #expect(againstPrevious.contains("committed-line"))

        try write("note.txt", "base\ncommitted-line\nunstaged-line\n", in: directory)
        let worktree = try repo.diff(.worktreeAgainstIndex)
        #expect(worktree.contains("unstaged-line"))

        try repo.add(paths: ["note.txt"])
        let staged = try repo.diff(.worktreeAgainstIndex)
        #expect(staged.contains("unstaged-line") == false)
    }
}

private func isolateFromHostIdentity() throws {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("ios-git-host-global.gitconfig")
    let config = """
    [user]
    \tname = Global Name
    \temail = global@example.com
    """
    try Data(config.utf8).write(to: url)
    setenv("GIT_CONFIG_GLOBAL", url.path, 1)
    setenv("GIT_CONFIG_NOSYSTEM", "1", 1)
    setenv("GIT_AUTHOR_NAME", "Host Name", 1)
    setenv("GIT_AUTHOR_EMAIL", "host@example.com", 1)
    setenv("GIT_COMMITTER_NAME", "Host Committer", 1)
    setenv("GIT_COMMITTER_EMAIL", "host-committer@example.com", 1)
}

private func makeTemporaryDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("IOSGitCore-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
}

private func write(_ name: String, _ contents: String, in directory: URL) throws {
    try Data(contents.utf8).write(to: directory.appendingPathComponent(name))
}

private func read(_ name: String, in directory: URL) throws -> String {
    try String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8)
}

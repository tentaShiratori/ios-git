import Foundation
import IOSGitCore
import Testing

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

@Suite("ブランチ")
struct BranchTests {
    @Test("コミットがあるリポジトリでブランチを作ると一覧に出て現在ブランチになる")
    func createBranchAppearsInListAndBecomesCurrent() throws {
        let fixture = try RepositoryFixture()
        let repo = try fixture.makeCommittedRepository()
        #expect(try repo.currentBranch() == "main")
        #expect(try repo.localBranches().contains("main"))

        try repo.createBranch("feature")

        #expect(try repo.currentBranch() == "feature")
        let names = try repo.localBranches()
        #expect(names.contains("feature"))
        #expect(names.contains("main"))
        #expect(names.filter { $0 == "feature" }.count == 1)
    }

    @Test("別ブランチにコミットしたあと元へ戻ると作業ツリーと log がそのブランチの内容に戻る")
    func switchBackRestoresWorktreeAndLog() throws {
        let fixture = try RepositoryFixture()
        let repo = try fixture.makeCommittedRepository()
        let base = try #require(try repo.log().first)
        try fixture.write("note.txt", "on-main\n")
        try repo.add(paths: ["note.txt"])
        let mainCommit = try repo.commit(message: "main のメモ")

        try repo.createBranch("feature")
        try fixture.write("note.txt", "on-feature\n")
        try fixture.write("extra.txt", "feature-only\n")
        try repo.add(paths: ["note.txt", "extra.txt"])
        let featureCommit = try repo.commit(message: "feature のメモ")

        let featureLog = try repo.log()
        #expect(featureLog.map(\.message) == ["feature のメモ", "main のメモ", "土台"])
        #expect(featureLog.map(\.sha) == [featureCommit.sha, mainCommit.sha, base.sha])

        try repo.switchBranch(to: "main")
        #expect(try repo.currentBranch() == "main")
        #expect(try fixture.read("note.txt") == "on-main\n")
        #expect(fixture.exists("extra.txt") == false)
        let mainLog = try repo.log()
        #expect(mainLog.map(\.message) == ["main のメモ", "土台"])
        #expect(mainLog.map(\.sha) == [mainCommit.sha, base.sha])
        #expect(mainLog.map(\.message).contains("feature のメモ") == false)

        try repo.switchBranch(to: "feature")
        #expect(try repo.currentBranch() == "feature")
        #expect(try fixture.read("note.txt") == "on-feature\n")
        #expect(try fixture.read("extra.txt") == "feature-only\n")
        let restoredFeatureLog = try repo.log()
        #expect(restoredFeatureLog.map(\.message) == ["feature のメモ", "main のメモ", "土台"])
        #expect(restoredFeatureLog.map(\.sha) == featureLog.map(\.sha))
    }

    @Test("同名ブランチの作成は失敗する")
    func createBranchFailsWhenNameExists() throws {
        let fixture = try RepositoryFixture()
        let repo = try fixture.makeCommittedRepository()
        try repo.createBranch("feature")

        #expect(throws: LocalGitError.branchAlreadyExists(name: "feature")) {
            try repo.createBranch("feature")
        }
        #expect(throws: LocalGitError.branchAlreadyExists(name: "main")) {
            try repo.createBranch("main")
        }

        #expect(try repo.currentBranch() == "feature")
        let names = try repo.localBranches()
        #expect(names.filter { $0 == "feature" }.count == 1)
        #expect(names.filter { $0 == "main" }.count == 1)
        #expect(try repo.log().map(\.message) == ["土台"])
    }

    @Test("作業ツリーの変更で切り替えられないときはエラーで止まり、強制しない")
    func switchBranchStopsWhenWorktreeChangesBlockCheckout() throws {
        let fixture = try RepositoryFixture()
        let repo = try fixture.makeCommittedRepository()
        try fixture.write("note.txt", "on-main\n")
        try repo.add(paths: ["note.txt"])
        _ = try repo.commit(message: "main のメモ")
        try repo.createBranch("feature")
        try fixture.write("note.txt", "on-feature\n")
        try repo.add(paths: ["note.txt"])
        _ = try repo.commit(message: "feature のメモ")
        try repo.switchBranch(to: "main")

        try fixture.write("note.txt", "dirty-line\n")
        #expect(throws: LocalGitError.checkoutBlockedByLocalChanges(branch: "feature")) {
            try repo.switchBranch(to: "feature")
        }
        #expect(try fixture.read("note.txt") == "dirty-line\n")
        #expect(try repo.currentBranch() == "main")
        #expect(try repo.log().map(\.message) == ["main のメモ", "土台"])
    }

    @Test("ローカルブランチではない名前へは切り替えない")
    func switchBranchRejectsNonLocalNames() throws {
        let fixture = try RepositoryFixture()
        let repo = try fixture.makeCommittedRepository()
        let sha = try #require(try repo.log().first?.sha)

        #expect(throws: LocalGitError.localBranchNotFound(name: "missing")) {
            try repo.switchBranch(to: "missing")
        }
        #expect(throws: LocalGitError.localBranchNotFound(name: sha)) {
            try repo.switchBranch(to: sha)
        }
        #expect(throws: LocalGitError.localBranchNotFound(name: "refs/heads/main")) {
            try repo.switchBranch(to: "refs/heads/main")
        }

        #expect(try repo.currentBranch() == "main")
        #expect(try repo.log().map(\.message) == ["土台"])
    }
}

private final class RepositoryFixture {
    let directory: URL

    init() throws {
        try isolateFromHostIdentity()
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("IOSGitCore-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    func makeCommittedRepository() throws -> LocalRepository {
        let repo = try LocalRepository.initialize(at: directory)
        try repo.setUserName("ios-git")
        try repo.setUserEmail("ios-git@example.com")
        try write("base.txt", "base\n")
        try repo.add(paths: ["base.txt"])
        _ = try repo.commit(message: "土台")
        return repo
    }

    func write(_ name: String, _ contents: String) throws {
        try Data(contents.utf8).write(to: directory.appendingPathComponent(name))
    }

    func read(_ name: String) throws -> String {
        try String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8)
    }

    func exists(_ name: String) -> Bool {
        FileManager.default.fileExists(atPath: directory.appendingPathComponent(name).path)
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

import Foundation
import IOSGitCore
import Testing

@Suite("壊れたリポジトリ")
struct BrokenRepositoryTests {
    @Test("コミットが無いリポジトリも、コミットがあるリポジトリも開ける")
    func openHealthyRepository() throws {
        let fresh = try Fixture()
        _ = try fresh.initialize()
        let openedFresh = try LocalRepository.open(at: fresh.directory)
        #expect(try openedFresh.currentBranch() == nil)
        #expect(try openedFresh.log().isEmpty)
        #expect(try openedFresh.status().isClean)

        let committed = try Fixture()
        let repo = try committed.makeCommittedRepository()
        let opened = try LocalRepository.open(at: committed.directory)
        let openedLog = try opened.log()
        let originalSHAs = try repo.log().map(\.sha)
        #expect(try opened.currentBranch() == "main")
        #expect(openedLog.map(\.message) == ["土台"])
        #expect(openedLog.map(\.sha) == originalSHAs)
        #expect(try opened.status().isClean)
        #expect(try committed.read("base.txt") == "base\n")
    }

    @Test("まだ git にしていないディレクトリは壊れたリポジトリで、.git は作られない")
    func openDirectoryWithoutGit() throws {
        let fixture = try Fixture()
        let error = try #require(throws: RepositoryError.broken) {
            try LocalRepository.open(at: fixture.directory)
        }
        #expect(error.displayMessage == "リポジトリが壊れている")
        #expect(fixture.exists(".git") == false)
    }

    @Test(
        "壊したリポジトリを開くと表示文言が得られ、届け物はそのまま残る",
        arguments: Damage.allCases
    )
    func openDamagedRepository(_ damage: Damage) throws {
        let fixture = try Fixture()
        let repo = try fixture.makeCommittedRepository()
        let sha = try #require(try repo.log().first?.sha)
        try fixture.damage(damage, commitSHA: sha)

        let error = try #require(throws: RepositoryError.broken) {
            try LocalRepository.open(at: fixture.directory)
        }
        #expect(error.displayMessage == "リポジトリが壊れている")
        try fixture.expectStillDamaged(damage, commitSHA: sha)

        #expect(throws: RepositoryError.broken) {
            try LocalRepository.open(at: fixture.directory)
        }
        try fixture.expectStillDamaged(damage, commitSHA: sha)
    }

    @Test("親リポジトリの中の壊れたフォルダは親を開かない")
    func openDoesNotAttachToParentRepository() throws {
        let parent = try Fixture()
        let parentRepo = try parent.makeCommittedRepository()
        let child = parent.directory.appendingPathComponent("nested", isDirectory: true)
        try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)

        let missing = try #require(throws: RepositoryError.broken) {
            try LocalRepository.open(at: child)
        }
        #expect(missing.displayMessage == "リポジトリが壊れている")

        try FileManager.default.createDirectory(
            at: child.appendingPathComponent(".git", isDirectory: true),
            withIntermediateDirectories: true
        )
        let empty = try #require(throws: RepositoryError.broken) {
            try LocalRepository.open(at: child)
        }
        #expect(empty.displayMessage == "リポジトリが壊れている")
        #expect(isDirectory(child.appendingPathComponent(".git")))
        #expect(
            FileManager.default.fileExists(
                atPath: child.appendingPathComponent(".git").appendingPathComponent("HEAD").path
            ) == false
        )

        #expect(try parentRepo.currentBranch() == "main")
        #expect(try parentRepo.log().map(\.message) == ["土台"])
        let reopened = try LocalRepository.open(at: parent.directory)
        #expect(try reopened.currentBranch() == "main")
        #expect(try reopened.log().map(\.message) == ["土台"])
    }

    @Test("著者未設定の commit は壊れたリポジトリではない")
    func missingIdentityIsNotABrokenRepository() throws {
        let fixture = try Fixture()
        let repo = try fixture.initialize()
        try fixture.write("note.txt", "hello\n")
        try repo.add(paths: ["note.txt"])

        #expect(throws: LocalGitError.commitIdentityNotConfigured(
            missingName: true,
            missingEmail: true
        )) {
            try repo.commit(message: "届かない")
        }
        #expect(try repo.log().isEmpty)
        #expect(try fixture.read("note.txt") == "hello\n")

        let opened = try LocalRepository.open(at: fixture.directory)
        #expect(try opened.log().isEmpty)
        #expect(try fixture.read("note.txt") == "hello\n")
    }
}

enum Damage: CaseIterable, Sendable, CustomTestStringConvertible {
    case missingGit
    case emptyGit
    case gitFile
    case missingHead
    case corruptHead
    case missingObjects
    case emptyObjects
    case missingCommitObject

    var testDescription: String {
        switch self {
        case .missingGit: ".git を消した"
        case .emptyGit: ".git を空にした"
        case .gitFile: ".git をファイルに置き換えた"
        case .missingHead: "HEAD を消した"
        case .corruptHead: "HEAD を壊した"
        case .missingObjects: "objects を消した"
        case .emptyObjects: "objects を空にした"
        case .missingCommitObject: "コミットオブジェクトを消した"
        }
    }
}

private final class Fixture {
    let directory: URL
    private let fileManager = FileManager.default

    init() throws {
        directory = fileManager.temporaryDirectory
            .appendingPathComponent("IOSGitCore-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    deinit {
        try? fileManager.removeItem(at: directory)
    }

    func initialize() throws -> LocalRepository {
        try LocalRepository.initialize(at: directory)
    }

    func makeCommittedRepository() throws -> LocalRepository {
        let repo = try initialize()
        try repo.setUserName("ios-git")
        try repo.setUserEmail("ios-git@example.com")
        try write("base.txt", "base\n")
        try repo.add(paths: ["base.txt"])
        _ = try repo.commit(message: "土台")
        return repo
    }

    func damage(_ damage: Damage, commitSHA: String) throws {
        let git = directory.appendingPathComponent(".git", isDirectory: true)
        switch damage {
        case .missingGit:
            try fileManager.removeItem(at: git)
        case .emptyGit:
            try fileManager.removeItem(at: git)
            try fileManager.createDirectory(at: git, withIntermediateDirectories: true)
        case .gitFile:
            try fileManager.removeItem(at: git)
            try Data("not a git directory\n".utf8).write(to: git)
        case .missingHead:
            try fileManager.removeItem(at: git.appendingPathComponent("HEAD"))
        case .corruptHead:
            try Data("garbage\n".utf8).write(to: git.appendingPathComponent("HEAD"))
        case .missingObjects:
            try fileManager.removeItem(at: git.appendingPathComponent("objects", isDirectory: true))
        case .emptyObjects:
            let objects = git.appendingPathComponent("objects", isDirectory: true)
            try fileManager.removeItem(at: objects)
            try fileManager.createDirectory(at: objects, withIntermediateDirectories: true)
        case .missingCommitObject:
            let object = objectURL(commitSHA)
            #expect(fileManager.fileExists(atPath: object.path))
            try fileManager.removeItem(at: object)
        }
    }

    func expectStillDamaged(_ damage: Damage, commitSHA: String) throws {
        let git = directory.appendingPathComponent(".git")
        switch damage {
        case .missingGit:
            #expect(exists(".git") == false)
        case .emptyGit:
            #expect(isDirectory(git))
            #expect(fileManager.fileExists(atPath: git.appendingPathComponent("HEAD").path) == false)
        case .gitFile:
            #expect(try String(contentsOf: git, encoding: .utf8) == "not a git directory\n")
        case .missingHead:
            #expect(fileManager.fileExists(atPath: git.appendingPathComponent("HEAD").path) == false)
            #expect(isDirectory(git.appendingPathComponent("objects")))
        case .corruptHead:
            #expect(try String(contentsOf: git.appendingPathComponent("HEAD"), encoding: .utf8) == "garbage\n")
        case .missingObjects:
            #expect(fileManager.fileExists(atPath: git.appendingPathComponent("objects").path) == false)
            #expect(fileManager.fileExists(atPath: git.appendingPathComponent("HEAD").path))
        case .emptyObjects:
            #expect(isDirectory(git.appendingPathComponent("objects")))
            #expect(fileManager.fileExists(atPath: objectURL(commitSHA).path) == false)
        case .missingCommitObject:
            #expect(isDirectory(git.appendingPathComponent("objects")))
            #expect(fileManager.fileExists(atPath: objectURL(commitSHA).path) == false)
        }
    }

    func write(_ name: String, _ contents: String) throws {
        try Data(contents.utf8).write(to: directory.appendingPathComponent(name))
    }

    func read(_ name: String) throws -> String {
        try String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8)
    }

    func exists(_ name: String) -> Bool {
        fileManager.fileExists(atPath: directory.appendingPathComponent(name).path)
    }

    private func objectURL(_ sha: String) -> URL {
        directory
            .appendingPathComponent(".git", isDirectory: true)
            .appendingPathComponent("objects", isDirectory: true)
            .appendingPathComponent(String(sha.prefix(2)), isDirectory: true)
            .appendingPathComponent(String(sha.dropFirst(2)))
    }
}

private func isDirectory(_ url: URL) -> Bool {
    var isDir: ObjCBool = false
    return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
}

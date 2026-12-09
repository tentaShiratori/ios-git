import Foundation
import GitKit
import IOSGitCore
import Testing

@Suite("init → add → commit → log")
struct InitAddCommitLogTests {
    @Test("一時ディレクトリでコミットすると log にメッセージが出て、ファイルは追跡される")
    func initAddCommitLogTracksFile() throws {
        // テストターゲットが IOSGitCore をリンクしていること。
        _ = IOSGitCore.moduleName

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("IOSGitCore-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let relativePath = "note.txt"
        let message = "最初のメモ"
        let contents = "hello\n"
        let author = Signature(name: "ios-git", email: "ios-git@example.com")
        let env = [
            "GIT_AUTHOR_NAME": author.name,
            "GIT_AUTHOR_EMAIL": author.email,
            "GIT_COMMITTER_NAME": author.name,
            "GIT_COMMITTER_EMAIL": author.email,
        ]

        let repo = try Repository.initialize(at: directory, initialBranch: "main")
        try Data(contents.utf8).write(to: directory.appendingPathComponent(relativePath))

        let beforeAdd = try repo.status()
        #expect(beforeAdd.untrackedEntries.contains { $0.path == relativePath })

        try repo.add(paths: [relativePath])
        _ = try repo.commitDetailed(
            message: message,
            author: author,
            allowEmpty: false,
            env: env
        )

        let history = try repo.log(LogQuery())
        #expect(history.map(\.subject) == [message])

        let historyOfFile = try repo.log(LogQuery(paths: [relativePath]))
        #expect(historyOfFile.map(\.subject) == [message])

        let afterCommit = try repo.status()
        #expect(afterCommit.isClean)
        #expect(afterCommit.untrackedEntries.contains { $0.path == relativePath } == false)

        let onDisk = try String(
            contentsOf: directory.appendingPathComponent(relativePath),
            encoding: .utf8
        )
        #expect(onDisk == contents)
    }
}

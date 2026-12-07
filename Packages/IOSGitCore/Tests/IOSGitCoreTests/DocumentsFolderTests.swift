import Foundation
import IOSGitCore
import Testing

@Suite("Documents のフォルダと git init")
struct DocumentsFolderTests {
    @Test("一覧はフォルダだけを名前順で返し、git init 済みかを示す")
    func listFoldersSkipsFilesAndHiddenDirectories() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        try Data("x".utf8).write(to: root.appendingPathComponent("note.txt"))
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent(".hidden", isDirectory: true),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("zeta", isDirectory: true),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("alpha", isDirectory: true),
            withIntermediateDirectories: true
        )
        try IOSGitCore.initializeRepository(at: root.appendingPathComponent("alpha"))

        let folders = try IOSGitCore.listFolders(in: root)
        #expect(folders.map(\.name) == ["alpha", "zeta"])
        #expect(folders.first { $0.name == "alpha" }?.isRepository == true)
        #expect(folders.first { $0.name == "zeta" }?.isRepository == false)
    }

    @Test("新規フォルダを作ると main で git init され、一覧にリポジトリとして出る")
    func createFolderInitializesRepository() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let created = try IOSGitCore.createFolderAndInitializeRepository(named: " notes ", in: root)
        #expect(created.name == "notes")
        #expect(created.isRepository)
        #expect(IOSGitCore.isGitRepository(at: created.url))

        let head = try String(
            contentsOf: created.url
                .appendingPathComponent(".git", isDirectory: true)
                .appendingPathComponent("HEAD"),
            encoding: .utf8
        )
        #expect(head.contains("refs/heads/main"))

        let folders = try IOSGitCore.listFolders(in: root)
        #expect(folders.map(\.name) == ["notes"])
        #expect(folders.first?.isRepository == true)
    }

    @Test("initializeRepository は指定した初期ブランチで .git を作る。二度目は失敗する")
    func initializeRepositoryUsesInitialBranch() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let directory = root.appendingPathComponent("plain", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let workdir = try IOSGitCore.initializeRepository(at: directory, initialBranch: "trunk")
        let head = try String(
            contentsOf: workdir
                .appendingPathComponent(".git", isDirectory: true)
                .appendingPathComponent("HEAD"),
            encoding: .utf8
        )
        #expect(head.contains("refs/heads/trunk"))
        #expect(IOSGitCore.isGitRepository(at: directory))

        #expect(throws: (any Error).self) {
            try IOSGitCore.initializeRepository(at: directory)
        }
    }

    @Test("空の名前、区切りを含む名前、既存の名前ではフォルダを作らない")
    func rejectedNamesDoNotCreateFolders() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        #expect(throws: DocumentsFolderError.emptyName) {
            try IOSGitCore.createFolderAndInitializeRepository(named: " \n\t ", in: root)
        }

        let escapeName = "IOSGitCore-escape-\(UUID().uuidString)"
        let outside = root.deletingLastPathComponent().appendingPathComponent(escapeName)
        #expect(throws: DocumentsFolderError.invalidName("../\(escapeName)")) {
            try IOSGitCore.createFolderAndInitializeRepository(
                named: "../\(escapeName)",
                in: root
            )
        }
        #expect(FileManager.default.fileExists(atPath: outside.path) == false)

        #expect(throws: DocumentsFolderError.invalidName("..")) {
            try IOSGitCore.createFolderAndInitializeRepository(named: "..", in: root)
        }

        try IOSGitCore.createFolderAndInitializeRepository(named: "notes", in: root)
        #expect(throws: DocumentsFolderError.alreadyExists("notes")) {
            try IOSGitCore.createFolderAndInitializeRepository(named: "notes", in: root)
        }
        #expect(try IOSGitCore.listFolders(in: root).map(\.name) == ["notes"])
    }

    private func makeRoot() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("IOSGitCore-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}

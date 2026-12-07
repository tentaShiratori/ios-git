import Foundation
import GitKit
import IOSGitCore
import Testing

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

@Suite("Git LFS（オフライン）")
struct LFSTests {
    private let sampleOID = "4d7a214614ab2935c943f9e0ff69d22eadbb8f32b1258daaa5e2ca24d17e2393"

    @Test("ポインタの生成と解析が公式形式に合う")
    func pointerMatchesSpec() throws {
        let text = "version https://git-lfs.github.com/spec/v1\noid sha256:\(sampleOID)\nsize 12345\n"
        let parsed = try #require(LFSPointer.parse(Data(text.utf8)))
        #expect(parsed.oid == sampleOID)
        #expect(parsed.size == 12345)
        #expect(parsed.encodedText == text)
        #expect(parsed.encoded == Data(text.utf8))

        let extended = """
        version https://git-lfs.github.com/spec/v1
        ext-0-foo bar
        oid sha256:\(sampleOID)
        size 9

        """
        let extendedPointer = try #require(LFSPointer.parse(Data(extended.utf8)))
        #expect(extendedPointer.oid == sampleOID)
        #expect(extendedPointer.size == 9)

        let abc = LFSPointer.forContent(Data("abc".utf8))
        #expect(abc.oid == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        #expect(abc.size == 3)
        let empty = LFSPointer.forContent(Data())
        #expect(empty.oid == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        #expect(empty.size == 0)
        let million = LFSPointer.forContent(Data(repeating: 0x61, count: 1_000_000))
        #expect(million.oid == "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0")
        #expect(million.size == 1_000_000)

        #expect(LFSPointer.parse(Data()) == nil)
        #expect(LFSPointer.parse(Data("hello\n".utf8)) == nil)
        #expect(LFSPointer.parse(Data(text.dropLast().utf8)) == nil)
        let upper = text.replacingOccurrences(of: sampleOID, with: sampleOID.uppercased())
        #expect(LFSPointer.parse(Data(upper.utf8)) == nil)
        let unsorted = "version https://git-lfs.github.com/spec/v1\nsize 1\noid sha256:\(sampleOID)\n"
        #expect(LFSPointer.parse(Data(unsorted.utf8)) == nil)
        let leadingZero = "version https://git-lfs.github.com/spec/v1\noid sha256:\(sampleOID)\nsize 012\n"
        #expect(LFSPointer.parse(Data(leadingZero.utf8)) == nil)
        #expect(LFSPointer(oid: "abcd", size: 1) == nil)
    }

    @Test("実体を .git/lfs/objects の所定パスに書き、読める")
    func objectStoreUsesGitLFSLayout() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let gitDirectory = directory.appendingPathComponent(".git")
        try FileManager.default.createDirectory(at: gitDirectory, withIntermediateDirectories: true)
        let store = LFSObjectStore(gitDirectory: gitDirectory)

        let url = store.objectURL(for: sampleOID)
        #expect(url.path.hasSuffix(
            ".git/lfs/objects/4d/7a/4d7a214614ab2935c943f9e0ff69d22eadbb8f32b1258daaa5e2ca24d17e2393"
        ))
        #expect(store.contains(oid: sampleOID) == false)
        #expect(try store.read(oid: sampleOID) == nil)

        let body = Data("stored-bytes".utf8)
        let pointer = try store.write(body)
        #expect(pointer == LFSPointer.forContent(body))
        #expect(store.contains(oid: pointer.oid))
        #expect(try store.read(oid: pointer.oid) == body)
        let object = store.objectURL(for: pointer.oid)
        #expect(object.path.hasSuffix("/\(pointer.oid.prefix(2))/\(pointer.oid.dropFirst(2).prefix(2))/\(pointer.oid)"))

        try Data("replaced".utf8).write(to: object)
        #expect(try store.write(body) == pointer)
        #expect(try Data(contentsOf: object) == Data("replaced".utf8))
    }

    @Test("拡張子を足すと .gitattributes に追記され、同じ行は重複しない")
    func trackAppendsAttributesOnce() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try Data("# note\n*.md text".utf8).write(to: directory.appendingPathComponent(".gitattributes"))

        try GitLFS.track(fileExtension: "bin", in: directory)
        try GitLFS.track(fileExtension: ".bin", in: directory)
        try GitLFS.track(fileExtension: "*.bin", in: directory)
        try GitLFS.track(fileExtension: "tar.gz", in: directory)
        try GitLFS.track(fileExtension: "tar.gz", in: directory)

        let text = try String(contentsOf: directory.appendingPathComponent(".gitattributes"), encoding: .utf8)
        #expect(text == """
        # note
        *.md text
        *.bin filter=lfs diff=lfs merge=lfs -text
        *.tar.gz filter=lfs diff=lfs merge=lfs -text

        """)

        try Data("*.png filter=lfs -text\n".utf8).write(to: directory.appendingPathComponent(".gitattributes"))
        try GitLFS.track(fileExtension: "png", in: directory)
        let png = try String(contentsOf: directory.appendingPathComponent(".gitattributes"), encoding: .utf8)
        #expect(png == "*.png filter=lfs -text\n")

        #expect(throws: GitLFSError.invalidFileExtension("")) {
            try GitLFS.track(fileExtension: "", in: directory)
        }
        #expect(throws: GitLFSError.invalidFileExtension("a/b")) {
            try GitLFS.track(fileExtension: "a/b", in: directory)
        }
        #expect(throws: GitLFSError.invalidFileExtension("*")) {
            try GitLFS.track(fileExtension: "*", in: directory)
        }
    }

    @Test("add でインデックスに入るのはポインタで、作業ツリーには実体が残る")
    func addStoresPointerAndKeepsWorktree() throws {
        try isolateFromHostIdentity()
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repo = try LocalRepository.initialize(at: directory)
        try repo.setUserName("ios-git")
        try repo.setUserEmail("ios-git@example.com")
        try GitLFS.installFilter()

        try GitLFS.track(fileExtension: "bin", in: directory)
        var body = Data(repeating: 0, count: 200_000)
        for index in body.indices {
            body[index] = UInt8(index % 251)
        }
        let file = directory.appendingPathComponent("photo.bin")
        try body.write(to: file)
        try Data("plain\n".utf8).write(to: directory.appendingPathComponent("note.txt"))
        try Data().write(to: directory.appendingPathComponent("empty.bin"))
        let orphan = LFSPointer(oid: sampleOID, size: 4)!
        try orphan.encoded.write(to: directory.appendingPathComponent("already.bin"))

        try repo.add(paths: [".gitattributes", "photo.bin", "empty.bin", "note.txt", "already.bin"])
        #expect(try Data(contentsOf: file) == body)
        #expect(try Data(contentsOf: directory.appendingPathComponent("already.bin")) == orphan.encoded)

        // この libgit2 は `:path`（インデックスの直接参照）が unimplemented。
        // add の直後の commit は、そのインデックスのツリーである。
        _ = try repo.commit(message: "stage")
        let git = try Repository.open(at: directory)
        let staged = try git.catFileBlob("HEAD:photo.bin")
        let pointer = try #require(LFSPointer.parse(staged))
        #expect(pointer == LFSPointer.forContent(body))
        #expect(pointer.encoded == staged)

        let store = LFSObjectStore(gitDirectory: directory.appendingPathComponent(".git"))
        #expect(try store.read(oid: pointer.oid) == body)
        #expect(store.objectURL(for: pointer.oid).path.hasSuffix(
            "/\(pointer.oid.prefix(2))/\(pointer.oid.dropFirst(2).prefix(2))/\(pointer.oid)"
        ))

        #expect(try git.catFileBlob("HEAD:empty.bin") == Data())
        #expect(store.contains(oid: LFSPointer.forContent(Data()).oid) == false)
        #expect(try git.catFileBlob("HEAD:note.txt") == Data("plain\n".utf8))
        #expect(try git.catFileBlob("HEAD:already.bin") == orphan.encoded)
        #expect(store.contains(oid: sampleOID) == false)
        let wrapped = LFSPointer.forContent(orphan.encoded)
        #expect(store.contains(oid: wrapped.oid) == false)
    }

    @Test("checkout は格納にあれば実体、無ければポインタのまま")
    func checkoutSmudgesWhenObjectExists() throws {
        try isolateFromHostIdentity()
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repo = try LocalRepository.initialize(at: directory)
        try repo.setUserName("ios-git")
        try repo.setUserEmail("ios-git@example.com")
        try GitLFS.track(fileExtension: "bin", in: directory)

        let body = Data("checkout-body".utf8)
        let file = directory.appendingPathComponent("photo.bin")
        try body.write(to: file)
        try repo.add(paths: [".gitattributes", "photo.bin"])
        _ = try repo.commit(message: "lfs")

        let store = LFSObjectStore(gitDirectory: directory.appendingPathComponent(".git"))
        let pointer = try #require(LFSPointer.parse(try Repository.open(at: directory).catFileBlob("HEAD:photo.bin")))
        #expect(try store.read(oid: pointer.oid) == body)

        try FileManager.default.removeItem(at: file)
        try Repository.open(at: directory).checkoutPaths(["photo.bin"])
        #expect(try Data(contentsOf: file) == body)

        try FileManager.default.removeItem(at: store.objectURL(for: pointer.oid))
        try FileManager.default.removeItem(at: file)
        try Repository.open(at: directory).checkoutPaths(["photo.bin"])
        #expect(try Data(contentsOf: file) == pointer.encoded)
        #expect(try store.read(oid: pointer.oid) == nil)
    }

    @Test("clone の preparation でフィルタを登録すると、最初の checkout で smudge する")
    func clonePreparationSmudges() throws {
        try isolateFromHostIdentity()
        let source = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: source) }
        let repo = try LocalRepository.initialize(at: source)
        try repo.setUserName("ios-git")
        try repo.setUserEmail("ios-git@example.com")
        try GitLFS.track(fileExtension: "bin", in: source)
        let body = Data("cloned-body".utf8)
        try body.write(to: source.appendingPathComponent("photo.bin"))
        try repo.add(paths: [".gitattributes", "photo.bin"])
        _ = try repo.commit(message: "lfs")

        let missing = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: missing) }
        _ = try Repository.clone(
            fromRemote: source.path,
            to: missing,
            progress: { _ in },
            preparation: RepositoryPreparation { _ in
                try GitLFS.installFilter()
            }
        )
        let missingFile = try Data(contentsOf: missing.appendingPathComponent("photo.bin"))
        let pointer = try #require(LFSPointer.parse(missingFile))
        #expect(pointer == LFSPointer.forContent(body))
        #expect(
            LFSObjectStore(gitDirectory: missing.appendingPathComponent(".git"))
                .contains(oid: pointer.oid) == false
        )

        let present = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: present) }
        _ = try Repository.clone(
            fromRemote: source.path,
            to: present,
            progress: { _ in },
            preparation: RepositoryPreparation { _ in
                try GitLFS.installFilter()
                let objects = source.appendingPathComponent(".git/lfs/objects")
                let destination = present.appendingPathComponent(".git/lfs/objects")
                try FileManager.default.createDirectory(
                    at: destination.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try FileManager.default.copyItem(at: objects, to: destination)
            }
        )
        #expect(try Data(contentsOf: present.appendingPathComponent("photo.bin")) == body)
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

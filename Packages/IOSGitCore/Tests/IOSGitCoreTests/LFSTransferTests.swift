import Foundation
import GitKit
import IOSGitCore
import Testing

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Darwin の `SOCK_STREAM` は `Int32`。Linux (glibc) では enum なので `rawValue` を取る。
func streamSocketType() -> Int32 {
    #if os(Linux)
    Int32(SOCK_STREAM.rawValue)
    #else
    SOCK_STREAM
    #endif
}

@Suite("Git LFS（転送）", .serialized)
struct LFSTransferTests {
    @Test("clone で実体が .git/lfs/objects に揃い、作業ツリーは実体になる")
    func cloneDownloadsObjectsAndSmudgesWorktree() throws {
        try isolateFromHostIdentity()
        let server = try RunningLFSServer()
        defer { server.stop() }
        let token = server.password
        let origin = try LFSOrigin(server: server, body: sampleBody("photo"))
        defer { origin.cleanup() }

        let upload = LFSProgress()
        try origin.push(token: token, progress: upload.append)
        #expect(upload.lines.contains { $0.hasPrefix("LFS を送信しています:") })
        try origin.pushTextChange(token: token)

        let destination = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: destination) }
        let download = LFSProgress()
        let cloned = try LocalRepository.clone(
            from: origin.fileURL,
            to: destination,
            credentials: origin.credentials(token: token),
            progress: download.append
        )
        #expect(download.lines.contains { $0.hasPrefix("LFS を取得しています:") })
        #expect(try LocalRepository.open(at: destination).reloadUnfetchedLFSFiles().isEmpty)
        let pointer = LFSPointer.forContent(origin.body)
        #expect(cloned.unfetchedLFSFiles.isEmpty)
        #expect(try Data(contentsOf: destination.appendingPathComponent("photo.bin")) == origin.body)
        #expect(try read("note.txt", in: destination) == "updated\n")
        #expect(try cloned.status().isClean)
        let store = LFSObjectStore(gitDirectory: destination.appendingPathComponent(".git"))
        #expect(try store.read(oid: pointer.oid) == origin.body)
        #expect(store.objectURL(for: pointer.oid).path.hasSuffix(
            "/\(pointer.oid.prefix(2))/\(pointer.oid.dropFirst(2).prefix(2))/\(pointer.oid)"
        ))
        let git = try Repository.open(at: destination)
        #expect(try LFSPointer.parse(git.catFileBlob("HEAD:photo.bin")) == pointer)
        #expect(try git.catFileBlob("HEAD:note.txt") == Data("updated\n".utf8))
    }

    @Test("pull で増えた LFS を取得し、作業ツリーは実体になる")
    func pullDownloadsObjectsAddedOnTheRemote() throws {
        try isolateFromHostIdentity()
        let server = try RunningLFSServer()
        defer { server.stop() }
        let origin = try LFSOrigin(server: server, body: sampleBody("base"))
        defer { origin.cleanup() }
        try origin.push(token: server.password)

        let destination = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: destination) }
        let cloned = try LocalRepository.clone(
            from: origin.fileURL,
            to: destination,
            credentials: origin.credentials(token: server.password)
        )

        let extra = sampleBody("extra")
        try extra.write(to: origin.worktree.appendingPathComponent("extra.bin"))
        let source = try LocalRepository.open(at: origin.worktree)
        try source.add(paths: ["extra.bin"])
        _ = try source.commit(message: "extra")
        try origin.push(token: server.password)

        let progress = LFSProgress()
        let outcome = try cloned.pull(
            credentials: origin.credentials(token: server.password),
            progress: progress.append
        )
        #expect(progress.lines.contains { $0.hasPrefix("LFS を取得しています:") })
        guard case .fastForward = outcome else {
            Issue.record("fast-forward ではなかった")
            return
        }
        #expect(try Data(contentsOf: destination.appendingPathComponent("extra.bin")) == extra)
        #expect(try Data(contentsOf: destination.appendingPathComponent("photo.bin")) == origin.body)
        #expect(cloned.unfetchedLFSFiles.isEmpty)
        #expect(try cloned.status().isClean)
        #expect(
            try LFSObjectStore(gitDirectory: destination.appendingPathComponent(".git"))
                .read(oid: LFSPointer.forContent(extra).oid) == extra
        )
    }

    @Test("別の clone が push の前にアップロードした実体を取得できる")
    func secondCloneReceivesUploadedObject() throws {
        try isolateFromHostIdentity()
        let server = try RunningLFSServer()
        defer { server.stop() }
        let origin = try LFSOrigin(server: server, body: sampleBody("round"))
        defer { origin.cleanup() }
        try origin.push(token: server.password)

        let first = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: first) }
        let firstRepo = try LocalRepository.clone(
            from: origin.fileURL,
            to: first,
            credentials: origin.credentials(token: server.password)
        )
        #expect(try Data(contentsOf: first.appendingPathComponent("photo.bin")) == origin.body)
        #expect(firstRepo.unfetchedLFSFiles.isEmpty)

        let second = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: second) }
        let secondRepo = try LocalRepository.clone(
            from: origin.fileURL,
            to: second,
            credentials: origin.credentials(token: server.password)
        )
        #expect(try Data(contentsOf: second.appendingPathComponent("photo.bin")) == origin.body)
        #expect(secondRepo.unfetchedLFSFiles.isEmpty)
        #expect(
            try LFSObjectStore(gitDirectory: second.appendingPathComponent(".git"))
                .read(oid: LFSPointer.forContent(origin.body).oid) == origin.body
        )
    }

    @Test("ダウンロードに失敗すると作業ツリーはポインタのままで、未取得と分かる")
    func failedDownloadLeavesPointer() throws {
        try isolateFromHostIdentity()
        let origin = try LFSOrigin(endpoint: "http://127.0.0.1:1", body: sampleBody("missing"))
        defer { origin.cleanup() }
        try origin.pushWithGit()

        let destination = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: destination) }
        let download = LFSProgress()
        let cloned = try LocalRepository.clone(
            from: origin.fileURL,
            to: destination,
            progress: download.append
        )
        #expect(download.lines.contains { $0.hasPrefix("LFS を取得しています:") })
        let pointer = LFSPointer.forContent(origin.body)
        #expect(try Data(contentsOf: destination.appendingPathComponent("photo.bin")) == pointer.encoded)
        let missing = cloned.unfetchedLFSFiles
        #expect(missing.map(\.path) == ["photo.bin"])
        #expect(missing.first?.oid == pointer.oid)
        #expect(missing.first?.size == pointer.size)
        #expect(missing.allSatisfy { $0.displayMessage == "LFS(未取得)" })
        let opened = try LocalRepository.open(at: destination)
        #expect(try opened.reloadUnfetchedLFSFiles() == missing)
        #expect(opened.unfetchedLFSFiles == missing)
        #expect(
            LFSObjectStore(gitDirectory: destination.appendingPathComponent(".git"))
                .contains(oid: pointer.oid) == false
        )
        #expect(try cloned.status().entry(path: "note.txt") == nil)
    }

    @Test("一部だけ失敗すると、取れたファイルは実体、失敗したファイルはポインタ")
    func partialDownloadLeavesOnlyTheMissingPointer() throws {
        try isolateFromHostIdentity()
        let server = try RunningLFSServer()
        defer { server.stop() }
        let origin = try LFSOrigin(server: server, body: sampleBody("kept"))
        defer { origin.cleanup() }
        try origin.push(token: server.password)

        let ghost = LFSPointer(
            oid: "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
            size: 4
        )!
        try ghost.encoded.write(to: origin.worktree.appendingPathComponent("ghost.bin"))
        let repo = try LocalRepository.open(at: origin.worktree)
        try repo.add(paths: ["ghost.bin"])
        _ = try repo.commit(message: "ポインタだけ")
        try origin.pushWithGit()

        let destination = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: destination) }
        let cloned = try LocalRepository.clone(
            from: origin.fileURL,
            to: destination,
            credentials: origin.credentials(token: server.password)
        )
        #expect(try Data(contentsOf: destination.appendingPathComponent("photo.bin")) == origin.body)
        #expect(try Data(contentsOf: destination.appendingPathComponent("ghost.bin")) == ghost.encoded)
        #expect(cloned.unfetchedLFSFiles.map(\.path) == ["ghost.bin"])
        #expect(cloned.unfetchedLFSFiles.first?.displayMessage == "LFS(未取得)")
        let store = LFSObjectStore(gitDirectory: destination.appendingPathComponent(".git"))
        #expect(store.contains(oid: LFSPointer.forContent(origin.body).oid))
        #expect(store.contains(oid: ghost.oid) == false)
    }

    @Test("アップロードに失敗すると git の push はしない")
    func failedUploadDoesNotPush() throws {
        try isolateFromHostIdentity()
        let server = try RunningLFSServer()
        defer { server.stop() }
        let origin = try LFSOrigin(server: server, body: sampleBody("denied"))
        defer { origin.cleanup() }
        let wrong = "not-the-lfs-token"
        do {
            try origin.push(token: wrong)
            Issue.record("認証に失敗しても push した")
        } catch let error as LFSTransferError {
            #expect(String(describing: error).contains(wrong) == false)
            #expect(String(describing: error).contains(server.password) == false)
        } catch {
            Issue.record("想定外のエラー: \(String(describing: error))")
        }
        #expect(origin.bareHasMain == false)

        let unreachable = try LFSOrigin(endpoint: "http://127.0.0.1:1", body: sampleBody("down"))
        defer { unreachable.cleanup() }
        #expect(throws: LFSTransferError.transportFailed) {
            try unreachable.push(token: "unused-token")
        }
        #expect(unreachable.bareHasMain == false)
    }

    @Test("リポジトリの lfs.url は .lfsconfig より優先され、URL が無い push は送らない")
    func localURLOverridesLFSConfigAndMissingEndpointSkipsPush() throws {
        try isolateFromHostIdentity()
        let server = try RunningLFSServer()
        defer { server.stop() }
        let origin = try LFSOrigin(endpoint: "http://127.0.0.1:1", body: sampleBody("override"))
        defer { origin.cleanup() }
        try Repository.open(at: origin.worktree).configSet(
            "lfs.url",
            server.baseURL.absoluteString,
            scope: .local
        )
        try origin.push(token: server.password)
        #expect(origin.bareHasMain)

        let destination = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: destination) }
        let cloned = try LocalRepository.clone(
            from: origin.fileURL,
            to: destination,
            credentials: origin.credentials(token: server.password)
        )
        let pointer = LFSPointer.forContent(origin.body)
        #expect(try Data(contentsOf: destination.appendingPathComponent("photo.bin")) == pointer.encoded)
        #expect(cloned.unfetchedLFSFiles.map(\.path) == ["photo.bin"])
        #expect(cloned.unfetchedLFSFiles.first?.displayMessage == "LFS(未取得)")

        let bare = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: bare) }
        let bareGit = bare.appendingPathComponent("remote.git")
        _ = try Repository.initialize(at: bareGit, bare: true, initialBranch: "main")
        let work = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: work) }
        let local = try LocalRepository.initialize(at: work)
        try local.setUserName("ios-git")
        try local.setUserEmail("ios-git@example.com")
        try GitLFS.track(fileExtension: "bin", in: work)
        try sampleBody("nowhere").write(to: work.appendingPathComponent("photo.bin"))
        try local.add(paths: [".gitattributes", "photo.bin"])
        _ = try local.commit(message: "lfs")
        try Repository.open(at: work).addRemote(
            name: "origin",
            url: URL(fileURLWithPath: bareGit.path, isDirectory: true)
        )
        #expect(throws: LFSTransferError.endpointNotFound) {
            try LocalRepository.open(at: work).push()
        }
        #expect(FileManager.default.fileExists(
            atPath: bareGit.appendingPathComponent("refs/heads/main").path
        ) == false)
    }
}

private struct RunningLFSServer {
    let baseURL: URL
    let username: String
    let password: String
    private let process: Process?
    private let logURL: URL?

    init() throws {
        let env = ProcessInfo.processInfo.environment
        if let raw = env["IOSGIT_LFS_TEST_URL"] {
            guard let url = URL(string: raw),
                  let username = env["IOSGIT_LFS_TEST_USER"], !username.isEmpty,
                  let password = env["IOSGIT_LFS_TEST_PASSWORD"], !password.isEmpty else {
                throw LFSFixtureError("IOSGIT_LFS_TEST_URL には USER と PASSWORD も要る")
            }
            baseURL = url
            self.username = username
            self.password = password
            process = nil
            logURL = nil
            return
        }

        guard let binary = Self.findBinary() else {
            throw LFSFixtureError("lfs-test-server が PATH に無い")
        }
        let port = try Self.freePort()
        username = "x-access-token"
        password = "lfs-test-token"
        baseURL = URL(string: "http://127.0.0.1:\(port)")!
        let directory = try makeTemporaryDirectory()
        logURL = directory.appendingPathComponent("server.log")
        let content = directory.appendingPathComponent("content", isDirectory: true)
        try FileManager.default.createDirectory(at: content, withIntermediateDirectories: true)
        _ = FileManager.default.createFile(atPath: logURL!.path, contents: nil)
        let handle = try FileHandle(forWritingTo: logURL!)

        var environment = env
        environment["LFS_LISTEN"] = "tcp://127.0.0.1:\(port)"
        environment["LFS_HOST"] = "127.0.0.1:\(port)"
        environment["LFS_SCHEME"] = "http"
        environment["LFS_CONTENTPATH"] = content.path
        environment["LFS_METADB"] = directory.appendingPathComponent("lfs.db").path
        environment["LFS_ADMINUSER"] = username
        environment["LFS_ADMINPASS"] = password

        let process = Process()
        process.executableURL = URL(fileURLWithPath: binary)
        process.environment = environment
        process.currentDirectoryURL = directory
        process.standardOutput = handle
        process.standardError = handle
        try process.run()
        self.process = process
        do {
            try Self.waitUntilReady(port: port, process: process)
        } catch {
            let log = (try? String(contentsOf: logURL!, encoding: .utf8)) ?? ""
            process.terminate()
            process.waitUntilExit()
            throw LFSFixtureError("lfs-test-server が待受しなかった: \(log)")
        }
    }

    func stop() {
        guard let process else { return }
        if process.isRunning { process.terminate() }
        process.waitUntilExit()
    }

    private static func findBinary() -> String? {
        var directories = ["/usr/local/bin", "/usr/bin"]
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        directories.insert("\(home)/.local/bin", at: 0)
        if let path = ProcessInfo.processInfo.environment["PATH"] {
            directories.append(contentsOf: path.split(separator: ":").map(String.init))
        }
        for directory in directories {
            let candidate = "\(directory)/lfs-test-server"
            if FileManager.default.isExecutableFile(atPath: candidate) { return candidate }
        }
        return nil
    }

    private static func freePort() throws -> UInt16 {
        let fd = socket(AF_INET, streamSocketType(), 0)
        guard fd >= 0 else { throw LFSFixtureError("socket を開けない") }
        defer { close(fd) }
        var reuse: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0, listen(fd, 1) == 0 else { throw LFSFixtureError("待受ポートを取れない") }
        var readBack = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let named = withUnsafeMutablePointer(to: &readBack) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getsockname(fd, $0, &length)
            }
        }
        guard named == 0 else { throw LFSFixtureError("ポート番号が読めない") }
        return UInt16(bigEndian: readBack.sin_port)
    }

    private static func waitUntilReady(port: UInt16, process: Process) throws {
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline {
            if !process.isRunning { throw LFSFixtureError("lfs-test-server が終了した") }
            if portAccepts(port) { return }
            Thread.sleep(forTimeInterval: 0.05)
        }
        throw LFSFixtureError("lfs-test-server の待受がタイムアウトした")
    }

    private static func portAccepts(_ port: UInt16) -> Bool {
        let fd = socket(AF_INET, streamSocketType(), 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        return withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0
            }
        }
    }
}

private struct LFSOrigin {
    let root: URL
    let worktree: URL
    let bare: URL
    let fileURL: URL
    let body: Data
    let username: String

    init(server: RunningLFSServer, body: Data) throws {
        try self.init(endpoint: server.baseURL.absoluteString, body: body, username: server.username)
    }

    init(endpoint: String, body: Data, username: String = "x-access-token") throws {
        self.body = body
        self.username = username
        root = try makeTemporaryDirectory()
        bare = root.appendingPathComponent("remote.git", isDirectory: true)
        worktree = root.appendingPathComponent("source", isDirectory: true)
        _ = try Repository.initialize(at: bare, bare: true, initialBranch: "main")
        fileURL = URL(fileURLWithPath: bare.path, isDirectory: true)
        let repo = try LocalRepository.initialize(at: worktree)
        try repo.setUserName("ios-git")
        try repo.setUserEmail("ios-git@example.com")
        try GitLFS.track(fileExtension: "bin", in: worktree)
        let config = "[lfs]\n\turl = \(endpoint)\n"
        try Data(config.utf8).write(to: worktree.appendingPathComponent(".lfsconfig"))
        try Data("base\n".utf8).write(to: worktree.appendingPathComponent("note.txt"))
        try body.write(to: worktree.appendingPathComponent("photo.bin"))
        try repo.add(paths: [".gitattributes", ".lfsconfig", "note.txt", "photo.bin"])
        _ = try repo.commit(message: "lfs")
        try Repository.open(at: worktree).addRemote(name: "origin", url: fileURL)
    }

    func credentials(token: String) -> CredentialProvider {
        let store = InMemoryPersonalAccessTokenStore()
        try? store.save(token)
        return store.credentialProvider(username: username)
    }

    func push(
        token: String,
        progress: @escaping @Sendable (String) -> Void = { _ in }
    ) throws {
        try LocalRepository.open(at: worktree).push(
            credentials: credentials(token: token),
            progress: progress
        )
    }

    /// LFS をアップロードせず、git のオブジェクトだけ送る。
    func pushWithGit() throws {
        try Repository.open(at: worktree).push(
            remote: "origin",
            refspec: "refs/heads/main:refs/heads/main",
            setUpstream: true,
            progress: { _ in }
        )
    }

    func pushTextChange(token: String) throws {
        let repo = try LocalRepository.open(at: worktree)
        try Data("updated\n".utf8).write(to: worktree.appendingPathComponent("note.txt"))
        try repo.add(paths: ["note.txt"])
        _ = try repo.commit(message: "文言")
        try push(token: token)
    }

    var bareHasMain: Bool {
        if FileManager.default.fileExists(atPath: bare.appendingPathComponent("refs/heads/main").path) {
            return true
        }
        let packed = bare.appendingPathComponent("packed-refs")
        guard let text = try? String(contentsOf: packed, encoding: .utf8) else { return false }
        return text.contains("refs/heads/main")
    }

    func cleanup() {
        try? FileManager.default.removeItem(at: root)
    }
}

private struct LFSFixtureError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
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

private func read(_ name: String, in directory: URL) throws -> String {
    let data = try Data(contentsOf: directory.appendingPathComponent(name))
    guard let text = String(data: data, encoding: .utf8) else {
        throw LFSFixtureError("\(name) が UTF-8 ではない")
    }
    return text
}

private final class LFSProgress: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var lines: [String] = []

    func append(_ line: String) {
        lock.lock()
        lines.append(line)
        lock.unlock()
    }
}

private func sampleBody(_ label: String) -> Data {
    var body = Data(repeating: 0, count: 8192)
    let prefix = Array(Data(label.utf8))
    for index in body.indices {
        let mark = index < prefix.count ? prefix[index] : 0
        body[index] = UInt8((index &* 17 &+ Int(mark) &+ 3) % 251)
    }
    return body
}

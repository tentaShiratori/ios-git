import Foundation
import GitKit
import IOSGitCore
import Testing

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

@Suite("リモート")
struct RemoteOperationTests {
    @Test("file:// の bare を clone し、fetch し、コミットを push できる")
    func cloneFetchAndPushAgainstFileRemote() throws {
        try isolateFromHostIdentity()
        let remote = try SeededBareRemote(file: "note.txt", contents: "base\n", message: "最初")
        defer { remote.cleanup() }

        let progress = ProgressLines()
        let work = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: work) }
        let repo = try LocalRepository.clone(
            from: remote.fileURL,
            to: work,
            progress: progress.append
        )
        #expect(try read("note.txt", in: work) == "base\n")
        #expect(try repo.log().map(\.message) == ["最初"])
        #expect(try repo.currentBranch() == "main")
        let cloned = try #require(try repo.log().first?.sha)

        let again = try repo.pull(progress: progress.append)
        #expect(again == .alreadyUpToDate)
        #expect(try repo.log().first?.sha == cloned)

        let otherDir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: otherDir) }
        let other = try LocalRepository.clone(from: remote.fileURL, to: otherDir)
        try configureAuthor(other)
        try write("note.txt", "base\nmore\n", in: otherDir)
        try other.add(paths: ["note.txt"])
        let pushed = try other.commit(message: "追加")
        let pushProgress = ProgressLines()
        try other.push(progress: pushProgress.append)
        #expect(pushProgress.joined.isEmpty == false)

        let beforeFetch = try repo.log().map(\.sha)
        let fetchProgress = ProgressLines()
        try repo.fetch(progress: fetchProgress.append)
        #expect(fetchProgress.joined.isEmpty == false)
        #expect(try repo.log().map(\.sha) == beforeFetch)
        #expect(try read("note.txt", in: work) == "base\n")
        #expect(try referenceSHA("refs/remotes/origin/main", in: work) == pushed.sha)

        let freshDir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: freshDir) }
        let fresh = try LocalRepository.clone(from: remote.fileURL, to: freshDir)
        #expect(try fresh.log().map(\.message) == ["追加", "最初"])
        #expect(try read("note.txt", in: freshDir) == "base\nmore\n")
    }

    @Test("リモートが進んでいれば pull は fast-forward で HEAD を進める")
    func pullFastForwardsWhenRemoteIsAhead() throws {
        try isolateFromHostIdentity()
        let remote = try SeededBareRemote(file: "note.txt", contents: "base\n", message: "最初")
        defer { remote.cleanup() }

        let work = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: work) }
        let repo = try LocalRepository.clone(from: remote.fileURL, to: work)
        let before = try #require(try repo.log().first?.sha)

        let publisherDir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: publisherDir) }
        let publisher = try LocalRepository.clone(from: remote.fileURL, to: publisherDir)
        try configureAuthor(publisher)
        try write("note.txt", "base\nforward\n", in: publisherDir)
        try publisher.add(paths: ["note.txt"])
        let advanced = try publisher.commit(message: "進めた")
        try publisher.push()

        let progress = ProgressLines()
        let outcome = try repo.pull(progress: progress.append)
        #expect(outcome == .fastForward(from: before, to: advanced.sha))
        #expect(progress.joined.isEmpty == false)
        #expect(try repo.log().first?.sha == advanced.sha)
        #expect(try repo.log().map(\.message) == ["進めた", "最初"])
        #expect(try read("note.txt", in: work) == "base\nforward\n")
        #expect(try commitsAreNotMerges(in: work))

        let second = try repo.pull()
        #expect(second == .alreadyUpToDate)
        #expect(try repo.log().first?.sha == advanced.sha)
    }

    @Test("分岐していると pull はエラーで止まり、マージコミットを作らない")
    func pullStopsWhenNotFastForward() throws {
        try isolateFromHostIdentity()
        let remote = try SeededBareRemote(file: "note.txt", contents: "base\n", message: "最初")
        defer { remote.cleanup() }

        let work = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: work) }
        let repo = try LocalRepository.clone(from: remote.fileURL, to: work)
        try configureAuthor(repo)
        try write("note.txt", "base\nlocal\n", in: work)
        try repo.add(paths: ["note.txt"])
        let local = try repo.commit(message: "手元")
        let beforeLog = try repo.log().map(\.sha)

        let publisherDir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: publisherDir) }
        let publisher = try LocalRepository.clone(from: remote.fileURL, to: publisherDir)
        try configureAuthor(publisher)
        try write("note.txt", "base\nremote\n", in: publisherDir)
        try publisher.add(paths: ["note.txt"])
        _ = try publisher.commit(message: "相手")
        try publisher.push()

        #expect(throws: RemoteGitError.notFastForward) {
            try repo.pull()
        }
        #expect(try repo.log().map(\.sha) == beforeLog)
        #expect(try repo.log().first?.sha == local.sha)
        #expect(try repo.log().map(\.message) == ["手元", "最初"])
        #expect(try repo.currentBranch() == "main")
        #expect(try read("note.txt", in: work) == "base\nlocal\n")
        #expect(FileManager.default.fileExists(atPath: work.appendingPathComponent(".git/MERGE_HEAD").path) == false)
        #expect(try commitsAreNotMerges(in: work))
        #expect(try repo.log().contains { $0.message == "相手" } == false)
    }

    @Test("メモリ上の PAT の CredentialProvider が clone / fetch / pull / push に渡る")
    func credentialProviderIsPassedThrough() throws {
        try isolateFromHostIdentity()
        let token = "github_pat_remote_test_not_for_github"
        let store = InMemoryPersonalAccessTokenStore()
        try store.save(token)
        #expect(store.description.contains(token) == false)

        let probe = try BasicAuthProbe()
        defer { probe.stop() }
        let calls = CallCount()
        let stored = store.credentialProvider()
        let provider: CredentialProvider = { url, username, allowed in
            calls.increment()
            return stored(url, username, allowed)
        }
        let url = try #require(URL(string: "http://127.0.0.1:\(probe.port)/repo.git"))

        let cloneDir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: cloneDir) }
        try expectAuthenticationFailure(token: token) {
            try LocalRepository.clone(from: url, to: cloneDir, credentials: provider, progress: { _ in })
        }
        #expect(calls.value > 0)
        #expect(probe.basicPairs.contains("x-access-token:\(token)"))
        #expect(probe.sawToken(token))

        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repo = try LocalRepository.initialize(at: directory)
        try configureAuthor(repo)
        try write("note.txt", "local\n", in: directory)
        try repo.add(paths: ["note.txt"])
        let committed = try repo.commit(message: "手元だけ")

        calls.reset()
        probe.reset()
        try expectAuthenticationFailure(token: token) {
            try repo.fetch(remote: url.absoluteString, credentials: provider, progress: { _ in })
        }
        #expect(calls.value > 0)
        #expect(probe.sawToken(token))
        #expect(try repo.log().first?.sha == committed.sha)

        calls.reset()
        probe.reset()
        try expectAuthenticationFailure(token: token) {
            _ = try repo.pull(remote: url.absoluteString, credentials: provider, progress: { _ in })
        }
        #expect(calls.value > 0)
        #expect(probe.sawToken(token))
        #expect(try repo.log().first?.sha == committed.sha)
        #expect(try read("note.txt", in: directory) == "local\n")

        calls.reset()
        probe.reset()
        try expectAuthenticationFailure(token: token) {
            try repo.push(remote: url.absoluteString, credentials: provider, progress: { _ in })
        }
        #expect(calls.value > 0)
        #expect(probe.sawToken(token))
        #expect(try repo.log().map(\.message) == ["手元だけ"])
        #expect(String(describing: RemoteGitError.authenticationFailed).contains(token) == false)
    }
}

private func expectAuthenticationFailure(token: String, _ body: () throws -> Void) throws {
    do {
        try body()
        Issue.record("認証に失敗して止まる")
    } catch let error as RemoteGitError {
        #expect(error == .authenticationFailed)
        #expect(String(describing: error).contains(token) == false)
    } catch {
        let redacted = String(describing: error).replacingOccurrences(of: token, with: "[token]")
        Issue.record("想定外のエラー: \(redacted)")
    }
}

private func configureAuthor(_ repository: LocalRepository) throws {
    try repository.setUserName("ios-git")
    try repository.setUserEmail("ios-git@example.com")
}

private func commitsAreNotMerges(in directory: URL) throws -> Bool {
    let opened = try Repository.open(at: directory)
    return try opened.log().allSatisfy { $0.isMerge == false }
}

private func referenceSHA(_ name: String, in directory: URL) throws -> String {
    let git = directory.appendingPathComponent(".git", isDirectory: true)
    let loose = git.appendingPathComponent(name)
    if FileManager.default.fileExists(atPath: loose.path) {
        let text = try String(contentsOf: loose, encoding: .utf8)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    let packed = try String(contentsOf: git.appendingPathComponent("packed-refs"), encoding: .utf8)
    for line in packed.split(separator: "\n") {
        if line.hasPrefix("#") || line.hasPrefix("^") { continue }
        let parts = line.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        if parts.count == 2, parts[1] == Substring(name) {
            return String(parts[0])
        }
    }
    throw RemoteFixtureError("\(name) が無い")
}

private struct SeededBareRemote {
    let root: URL
    let fileURL: URL

    init(file: String, contents: String, message: String) throws {
        root = try makeTemporaryDirectory()
        let bareDir = root.appendingPathComponent("remote.git", isDirectory: true)
        _ = try Repository.initialize(at: bareDir, bare: true, initialBranch: "main")
        let seedDir = root.appendingPathComponent("seed", isDirectory: true)
        let seed = try Repository.initialize(at: seedDir, initialBranch: "main")
        try seed.configSet("user.name", "ios-git", scope: .local)
        try seed.configSet("user.email", "ios-git@example.com", scope: .local)
        try Data(contents.utf8).write(to: seedDir.appendingPathComponent(file))
        try seed.add(paths: [file])
        _ = try seed.commitDetailed(
            message: message,
            author: Signature(name: "ios-git", email: "ios-git@example.com"),
            allowEmpty: false,
            env: [:],
            sign: .noSign
        )
        fileURL = URL(fileURLWithPath: bareDir.path, isDirectory: true)
        try seed.addRemote(name: "origin", url: fileURL)
        try seed.push(
            remote: "origin",
            refspec: "refs/heads/main:refs/heads/main",
            setUpstream: true,
            progress: { _ in }
        )
    }

    func cleanup() {
        try? FileManager.default.removeItem(at: root)
    }
}

private struct RemoteFixtureError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

private final class ProgressLines: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []

    func append(_ line: String) {
        lock.lock()
        lines.append(line)
        lock.unlock()
    }

    var joined: String {
        lock.lock()
        defer { lock.unlock() }
        return lines.joined()
    }
}

private final class CallCount: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    func increment() {
        lock.lock()
        count += 1
        lock.unlock()
    }

    func reset() {
        lock.lock()
        count = 0
        lock.unlock()
    }

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }
}

/// 127.0.0.1 で Basic 認証を要求し続ける。git の中身は返さない。
/// プロバイダが PAT を渡したことだけを見る。GitHub には繋げない。
private final class BasicAuthProbe: @unchecked Sendable {
    let port: UInt16
    private let lock = NSLock()
    private var serverFD: Int32
    private var pairs: [String] = []
    private var stopped = false

    init() throws {
        let fd = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        guard fd >= 0 else { throw RemoteFixtureError("socket を開けない") }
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
        guard bound == 0, listen(fd, 16) == 0 else {
            close(fd)
            throw RemoteFixtureError("待受ポートを取れない")
        }
        var readBack = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let named = withUnsafeMutablePointer(to: &readBack) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getsockname(fd, $0, &length)
            }
        }
        guard named == 0 else {
            close(fd)
            throw RemoteFixtureError("ポート番号が読めない")
        }
        serverFD = fd
        port = UInt16(bigEndian: readBack.sin_port)
        DispatchQueue.global().async { [self] in
            self.acceptLoop()
        }
    }

    func stop() {
        lock.lock()
        let fd = serverFD
        serverFD = -1
        stopped = true
        lock.unlock()
        if fd >= 0 { close(fd) }
    }

    func reset() {
        lock.lock()
        pairs.removeAll()
        lock.unlock()
    }

    var basicPairs: [String] {
        lock.lock()
        defer { lock.unlock() }
        return pairs
    }

    func sawToken(_ token: String) -> Bool {
        basicPairs.contains("x-access-token:\(token)")
    }

    private func acceptLoop() {
        while true {
            lock.lock()
            let fd = serverFD
            let isStopped = stopped
            lock.unlock()
            if fd < 0 || isStopped { return }
            let client = accept(fd, nil, nil)
            if client < 0 { return }
            handle(client)
            close(client)
        }
    }

    private func handle(_ client: Int32) {
        var timeout = timeval(tv_sec: 2, tv_usec: 0)
        _ = setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        var buffer = [UInt8](repeating: 0, count: 4096)
        var received = Data()
        while received.count < 8192 {
            let count = buffer.withUnsafeMutableBytes { raw -> Int in
                guard let base = raw.baseAddress else { return 0 }
                return recv(client, base, raw.count, 0)
            }
            if count <= 0 { break }
            received.append(contentsOf: buffer.prefix(count))
            if received.range(of: Data("\r\n\r\n".utf8)) != nil { break }
        }
        if let text = String(data: received, encoding: .utf8),
           let pair = basicPair(in: text) {
            lock.lock()
            pairs.append(pair)
            lock.unlock()
        }
        let response = Data(
            "HTTP/1.1 401 Unauthorized\r\nWWW-Authenticate: Basic realm=\"git\"\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8
        )
        response.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            _ = send(client, base, response.count, 0)
        }
    }

    private func basicPair(in request: String) -> String? {
        let line = request.split(separator: "\r\n").first { header in
            header.lowercased().hasPrefix("authorization:")
        }
        guard let line else { return nil }
        let value = line.split(separator: ":", maxSplits: 1).dropFirst().first?
            .trimmingCharacters(in: .whitespaces) ?? ""
        guard value.lowercased().hasPrefix("basic ") else { return nil }
        let encoded = String(value.dropFirst(6))
        guard let data = Data(base64Encoded: encoded),
              let decoded = String(data: data, encoding: .utf8) else {
            return nil
        }
        return decoded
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

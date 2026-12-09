import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import GitKit

/// 作業ツリーにポインタのまま残った LFS。
///
/// clone と pull が ``LocalRepository/unfetchedLFSFiles`` に載せる。
/// ``displayMessage`` は後続の UI が「LFS(未取得)」と出す文言。このモジュールは表示しない。
public struct LFSUnfetchedFile: Equatable, Sendable {
    public let path: String
    /// sha256 のダイジェスト。`sha256:` は含まない。
    public let oid: String
    public let size: UInt64

    /// UI に出す文言。
    public var displayMessage: String { "LFS(未取得)" }

    public init(path: String, oid: String, size: UInt64) {
        self.path = path
        self.oid = oid
        self.size = size
    }
}

/// LFS のアップロードを、git の push より前に止めるときに投げる。
///
/// トークンも URL のユーザー情報も載せない。``RepositoryError/broken`` にはしない。
public enum LFSTransferError: Error, Equatable, Sendable {
    /// ポインタがあるのに LFS サーバーの URL が決まらない。git の push はしていない。
    case endpointNotFound
    /// サーバーが basic 以外の転送を指定した。git の push はしていない。
    case unsupportedTransfer(String)
    /// コミットが指す実体が `.git/lfs/objects/` に無い。git の push はしていない。
    case missingLocalObject(oid: String)
    /// サーバーへ届かなかった。git の push はしていない。
    case transportFailed
    /// Batch または PUT が失敗した。`oid` が nil のときはリクエスト全体。
    /// git の push はしていない。
    case uploadFailed(oid: String?, status: Int)
    /// アップロード後の verify が失敗した。git の push はしていない。
    case verifyFailed(oid: String, status: Int)
}

private let lfsMediaType = "application/vnd.git-lfs+json"
private let lfsBatchLimit = 100

private func lfsBatches(_ pointers: [LFSPointer]) -> [[LFSPointer]] {
    stride(from: 0, to: pointers.count, by: lfsBatchLimit).map {
        Array(pointers[$0..<min($0 + lfsBatchLimit, pointers.count)])
    }
}

/// 画面と `BGContinuedProcessingTask` が割合を読める一行。`%` は行末。
private func lfsProgressLine(sending: Bool, completed: Int, total: Int) -> String {
    let percent: Int
    if total <= 0 {
        percent = 0
    } else {
        percent = min(100, max(0, completed * 100 / total))
    }
    let verb = sending ? "送信" : "取得"
    return "LFS を\(verb)しています: \(percent)%"
}

extension LocalRepository {
    /// `treeish` のポインタを取得し、取れたものだけ作業ツリーのポインタを実体に戻す。
    ///
    /// ネットワークの失敗は投げない。作業ツリーにポインタのまま残ったものを返す。
    func fetchLFSForWorktree(
        remote: String,
        treeish: String,
        credentials: CredentialProvider?,
        progress: @escaping @Sendable (String) -> Void = { _ in }
    ) throws -> [LFSUnfetchedFile] {
        try downloadLFSObjects(
            remote: remote,
            treeish: treeish,
            credentials: credentials,
            progress: progress
        )
        try materializeLFS(treeish: treeish)
        return try unfetchedPointers(in: treeish)
    }

    /// 作業ツリーは変えない。fast-forward の checkout より前に呼ぶ。
    func downloadLFSObjects(
        remote: String,
        treeish: String,
        credentials: CredentialProvider?,
        progress: @escaping @Sendable (String) -> Void = { _ in }
    ) throws {
        guard repository.workdirURL != nil else { return }
        guard (try? repository.objectMetadata(of: treeish)) != nil else { return }
        let items = try pointers(in: treeish)
        guard !items.isEmpty else { return }
        guard let endpoint = try lfsEndpoint(remote: remote),
              let directory = gitDirectory() else {
            return
        }
        let store = LFSObjectStore(gitDirectory: directory)
        let missing = uniquePointers(items).filter { !store.contains(oid: $0.oid) }
        guard !missing.isEmpty else { return }
        let client = LFSBatchClient(
            endpoint: endpoint,
            auth: basicAuth(credentials: credentials, endpoint: endpoint),
            ref: try currentRef()
        )
        client.download(missing, into: store, progress: progress)
    }

    /// 格納にある実体で、作業ツリーがまだそのポインタのパスだけ checkout し直す。
    func materializeLFS(treeish: String) throws {
        guard let workdir = repository.workdirURL,
              let directory = gitDirectory() else { return }
        guard (try? repository.objectMetadata(of: treeish)) != nil else { return }
        let store = LFSObjectStore(gitDirectory: directory)
        var restore: [(url: URL, pointer: LFSPointer)] = []
        var paths: [String] = []
        for item in try pointers(in: treeish) where store.contains(oid: item.pointer.oid) {
            let file = worktreeFile(workdir, item.path)
            guard let data = try? Data(contentsOf: file),
                  LFSPointer.parse(data)?.oid == item.pointer.oid else { continue }
            try? FileManager.default.removeItem(at: file)
            restore.append((file, item.pointer))
            paths.append(item.path)
        }
        guard !paths.isEmpty else { return }
        do {
            try repository.checkoutPaths(paths)
        } catch {
            for entry in restore where !FileManager.default.fileExists(atPath: entry.url.path) {
                try? FileManager.default.createDirectory(
                    at: entry.url.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try? entry.pointer.encoded.write(to: entry.url)
            }
        }
    }

    /// push するコミットが指す LFS を、git の push より前に送る。
    ///
    /// ポインタが無ければ何もしない。URL が決まらない、実体がローカルに無い、
    /// アップロードが失敗したときは投げ、git の push は呼ばない。
    func uploadLFSBeforePush(
        remote: String,
        branch: String,
        credentials: CredentialProvider?,
        progress: @escaping @Sendable (String) -> Void = { _ in }
    ) throws {
        let pointers = try pointersBeingPushed(branch: branch, remote: remote)
        guard !pointers.isEmpty else { return }
        guard let endpoint = try lfsEndpoint(remote: remote) else {
            throw LFSTransferError.endpointNotFound
        }
        guard let directory = gitDirectory() else {
            throw LFSTransferError.endpointNotFound
        }
        let store = LFSObjectStore(gitDirectory: directory)
        for pointer in pointers where !store.contains(oid: pointer.oid) {
            throw LFSTransferError.missingLocalObject(oid: pointer.oid)
        }
        let client = LFSBatchClient(
            endpoint: endpoint,
            auth: basicAuth(credentials: credentials, endpoint: endpoint),
            ref: "refs/heads/\(branch)"
        )
        try client.upload(pointers, from: store, progress: progress)
    }

    /// 作業ツリーがポインタのままの LFS を読み、``unfetchedLFSFiles`` を更新する。
    ///
    /// clone と pull は転送のあと自分で載せる。開いたリポジトリの一覧はこれを使う。
    /// 各要素の ``LFSUnfetchedFile/displayMessage`` は「LFS(未取得)」。
    @discardableResult
    public func reloadUnfetchedLFSFiles() throws -> [LFSUnfetchedFile] {
        let missing = try unfetchedPointers(in: "HEAD")
        unfetchedLFSFiles = missing
        return missing
    }

    func unfetchedPointers(in treeish: String) throws -> [LFSUnfetchedFile] {
        guard let workdir = repository.workdirURL else { return [] }
        guard (try? repository.objectMetadata(of: treeish)) != nil else { return [] }
        var missing: [LFSUnfetchedFile] = []
        for item in try pointers(in: treeish) {
            let file = worktreeFile(workdir, item.path)
            guard let data = try? Data(contentsOf: file),
                  let pointer = LFSPointer.parse(data),
                  pointer.oid == item.pointer.oid else { continue }
            missing.append(LFSUnfetchedFile(
                path: item.path,
                oid: pointer.oid,
                size: pointer.size
            ))
        }
        missing.sort { $0.path < $1.path }
        return missing
    }

    private func pointersBeingPushed(branch: String, remote: String) throws -> [LFSPointer] {
        var excludes: [String] = []
        if remoteName(remote) != nil {
            var candidates = ["refs/remotes/\(remote)/\(branch)"]
            if let upstream = try repository.upstreamBranch(of: branch) {
                candidates.append("refs/remotes/\(upstream)")
            }
            for ref in candidates where (try? repository.objectMetadata(of: ref)) != nil {
                excludes = [ref]
                break
            }
        }
        let commits = try repository.log(LogQuery(
            starts: ["refs/heads/\(branch)"],
            excludes: excludes
        ))
        var seen = Set<String>()
        var pointers: [LFSPointer] = []
        for commit in commits {
            for item in try self.pointers(in: commit.sha) where seen.insert(item.pointer.oid).inserted {
                pointers.append(item.pointer)
            }
        }
        return pointers
    }

    private func pointers(in treeish: String) throws -> [PathPointer] {
        var found: [PathPointer] = []
        for entry in try repository.lsTree(treeish: treeish, recursive: true) where entry.kind == .blob {
            guard entry.mode.hasPrefix("100") else { continue }
            let meta = try repository.objectMetadata(of: entry.sha)
            guard meta.kind == .blob, meta.size > 0, meta.size < LFSPointer.maxByteCount else { continue }
            guard let pointer = LFSPointer.parse(try repository.catFileBlob(entry.sha)) else { continue }
            found.append(PathPointer(path: entry.path, pointer: pointer))
        }
        return found
    }

    private func uniquePointers(_ items: [PathPointer]) -> [LFSPointer] {
        var seen = Set<String>()
        var pointers: [LFSPointer] = []
        for item in items where seen.insert(item.pointer.oid).inserted {
            pointers.append(item.pointer)
        }
        return pointers
    }

    /// `lfs.url`、`remote.<name>.lfsurl`、`.lfsconfig`、HTTPS リモートからの推定、の順。
    private func lfsEndpoint(remote: String) throws -> URL? {
        if let url = try configuredURL("lfs.url") { return url }
        if let name = remoteName(remote),
           let url = try configuredURL("remote.\(name).lfsurl") {
            return url
        }
        if let text = lfsConfigText() {
            let parsed = GitConfigText.parse(text)
            if let url = normalizedEndpoint(parsed["lfs"]?["url"]) { return url }
            if let name = remoteName(remote),
               let url = normalizedEndpoint(parsed["remote.\(name)"]?["lfsurl"]) {
                return url
            }
        }
        return Self.guessedEndpoint(remoteLocation(remote))
    }

    private func configuredURL(_ key: String) throws -> URL? {
        normalizedEndpoint(try repository.configGet(key, scope: .local))
    }

    private func lfsConfigText() -> String? {
        if let workdir = repository.workdirURL {
            let url = workdir.appendingPathComponent(".lfsconfig")
            if let data = try? Data(contentsOf: url),
               let text = String(data: data, encoding: .utf8) {
                return text
            }
        }
        guard let data = try? repository.catFileBlob("HEAD:.lfsconfig"),
              let text = String(data: data, encoding: .utf8) else { return nil }
        return text
    }

    private func remoteLocation(_ remote: String) -> String? {
        if let name = remoteName(remote),
           let url = try? repository.remoteURL(named: name) {
            return url.absoluteString
        }
        return remote
    }

    private func remoteName(_ remote: String) -> String? {
        guard !remote.isEmpty,
              !remote.contains("/"),
              !remote.contains(":"),
              !remote.contains("\\") else { return nil }
        return remote
    }

    private func currentRef() throws -> String? {
        guard let branch = try currentBranch() else { return nil }
        return "refs/heads/\(branch)"
    }

    private func gitDirectory() -> URL? {
        repository.workdirURL?.appendingPathComponent(".git", isDirectory: true)
    }

    private func basicAuth(credentials: CredentialProvider?, endpoint: URL) -> LFSBasicAuth? {
        guard let credentials else { return nil }
        switch credentials(endpoint, nil, .userPassword) {
        case let .userPassword(username, password):
            return LFSBasicAuth(username: username, password: password)
        case let .token(token, username):
            return LFSBasicAuth(username: username, password: token)
        default:
            return nil
        }
    }

    private func normalizedEndpoint(_ raw: String?) -> URL? {
        guard var text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return nil
        }
        if text.count >= 2, text.hasPrefix("\""), text.hasSuffix("\"") {
            text = String(text.dropFirst().dropLast())
        }
        while text.hasSuffix("/") { text.removeLast() }
        guard let url = URL(string: text),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return nil }
        return url
    }

    /// `https://host/a/b` は `https://host/a/b.git/info/lfs`。
    /// 末尾が `.git` なら `/info/lfs` だけ足す。`file://` と SSH は推定しない。
    static func guessedEndpoint(_ location: String?) -> URL? {
        guard let location else { return nil }
        let trimmed = location.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return nil }
        var path = components.percentEncodedPath
        if path.count > 1, path.hasSuffix("/") { path.removeLast() }
        if !path.hasSuffix(".git") { path += ".git" }
        path += "/info/lfs"
        components.percentEncodedPath = path
        components.user = nil
        components.password = nil
        components.query = nil
        components.fragment = nil
        return components.url
    }
}

private struct PathPointer {
    var path: String
    var pointer: LFSPointer
}

private struct LFSBasicAuth {
    var username: String
    var password: String

    var headerValue: String {
        let raw = Data("\(username):\(password)".utf8).base64EncodedString()
        return "Basic \(raw)"
    }
}

private func worktreeFile(_ workdir: URL, _ path: String) -> URL {
    path.split(separator: "/").reduce(workdir) { partial, component in
        partial.appendingPathComponent(String(component))
    }
}

/// [Batch API](https://github.com/git-lfs/git-lfs/blob/main/docs/api/batch.md) と basic 転送。
private final class LFSBatchClient: @unchecked Sendable {
    let endpoint: URL
    let auth: LFSBasicAuth?
    let ref: String?
    private let session: URLSession

    init(endpoint: URL, auth: LFSBasicAuth?, ref: String?) {
        self.endpoint = endpoint
        self.auth = auth
        self.ref = ref
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 300
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        session = URLSession(configuration: configuration)
    }

    deinit {
        session.finishTasksAndInvalidate()
    }

    func download(
        _ pointers: [LFSPointer],
        into store: LFSObjectStore,
        progress: @escaping @Sendable (String) -> Void
    ) {
        let total = pointers.count
        guard total > 0 else { return }
        var finished = 0
        let report = {
            progress(lfsProgressLine(sending: false, completed: finished, total: total))
        }
        report()
        for batch in lfsBatches(pointers) {
            guard let response = try? postBatch(operation: "download", objects: batch),
                  response.transfer == nil || response.transfer == "basic" else {
                finished += batch.count
                report()
                continue
            }
            let expected = Dictionary(uniqueKeysWithValues: batch.map { ($0.oid, $0) })
            var handled = Set<String>()
            for item in response.objects {
                handled.insert(item.oid)
                defer {
                    finished += 1
                    report()
                }
                guard item.error == nil,
                      let action = item.actions?["download"],
                      let pointer = expected[item.oid],
                      let href = URL(string: action.href) else { continue }
                guard let (status, data) = try? send(
                    method: "GET",
                    url: href,
                    action: action,
                    authenticated: item.authenticated,
                    body: nil,
                    bodyType: nil
                ), (200..<300).contains(status) else { continue }
                guard data.count == Int(pointer.size),
                      SHA256.hexDigest(of: data) == pointer.oid else { continue }
                _ = try? store.write(data)
            }
            let skipped = batch.filter { !handled.contains($0.oid) }.count
            if skipped > 0 {
                finished += skipped
                report()
            }
        }
    }

    func upload(
        _ pointers: [LFSPointer],
        from store: LFSObjectStore,
        progress: @escaping @Sendable (String) -> Void
    ) throws {
        let total = pointers.count
        guard total > 0 else { return }
        var finished = 0
        let report = {
            progress(lfsProgressLine(sending: true, completed: finished, total: total))
        }
        report()
        for batch in lfsBatches(pointers) {
            let response: BatchResponse
            do {
                response = try postBatch(operation: "upload", objects: batch)
            } catch let error as LFSTransferError {
                throw error
            } catch {
                throw LFSTransferError.transportFailed
            }
            if let transfer = response.transfer, transfer != "basic" {
                throw LFSTransferError.unsupportedTransfer(transfer)
            }
            var handled = Set<String>()
            for item in response.objects {
                handled.insert(item.oid)
                if let error = item.error {
                    throw LFSTransferError.uploadFailed(oid: item.oid, status: error.code)
                }
                if let action = item.actions?["upload"] {
                    guard let bytes = try store.read(oid: item.oid) else {
                        throw LFSTransferError.missingLocalObject(oid: item.oid)
                    }
                    guard let href = URL(string: action.href) else {
                        throw LFSTransferError.uploadFailed(oid: item.oid, status: 0)
                    }
                    let status: Int
                    do {
                        status = try send(
                            method: "PUT",
                            url: href,
                            action: action,
                            authenticated: item.authenticated,
                            body: bytes,
                            bodyType: "application/octet-stream"
                        ).status
                    } catch let error as LFSTransferError {
                        throw error
                    } catch {
                        throw LFSTransferError.transportFailed
                    }
                    guard (200..<300).contains(status) else {
                        throw LFSTransferError.uploadFailed(oid: item.oid, status: status)
                    }
                    if let verify = item.actions?["verify"] {
                        try verifyUpload(item, action: verify)
                    }
                }
                finished += 1
                report()
            }
            let skipped = batch.filter { !handled.contains($0.oid) }.count
            if skipped > 0 {
                finished += skipped
                report()
            }
        }
    }

    private func verifyUpload(_ item: BatchObject, action: BatchAction) throws {
        guard let href = URL(string: action.href) else {
            throw LFSTransferError.verifyFailed(oid: item.oid, status: 0)
        }
        let body = try JSONEncoder().encode(VerifyBody(oid: item.oid, size: item.size))
        let status: Int
        do {
            status = try send(
                method: "POST",
                url: href,
                action: action,
                authenticated: item.authenticated,
                body: body,
                bodyType: lfsMediaType
            ).status
        } catch let error as LFSTransferError {
            throw error
        } catch {
            throw LFSTransferError.transportFailed
        }
        guard (200..<300).contains(status) else {
            throw LFSTransferError.verifyFailed(oid: item.oid, status: status)
        }
    }

    private func postBatch(operation: String, objects: [LFSPointer]) throws -> BatchResponse {
        let body = BatchRequest(
            operation: operation,
            transfers: ["basic"],
            ref: ref.map(BatchRef.init(name:)),
            objects: objects.map { BatchObjectBody(oid: $0.oid, size: Int64($0.size)) },
            hashAlgo: "sha256"
        )
        let batchURL = endpoint
            .appendingPathComponent("objects")
            .appendingPathComponent("batch")
        var request = URLRequest(url: batchURL)
        request.httpMethod = "POST"
        request.httpBody = try JSONEncoder().encode(body)
        request.setValue(lfsMediaType, forHTTPHeaderField: "Accept")
        request.setValue(lfsMediaType, forHTTPHeaderField: "Content-Type")
        if let auth {
            request.setValue(auth.headerValue, forHTTPHeaderField: "Authorization")
        }
        let (status, data) = try send(request)
        guard (200..<300).contains(status) else {
            throw LFSTransferError.uploadFailed(oid: nil, status: status)
        }
        do {
            return try JSONDecoder().decode(BatchResponse.self, from: data)
        } catch {
            throw LFSTransferError.uploadFailed(oid: nil, status: status)
        }
    }

    private func send(
        method: String,
        url: URL,
        action: BatchAction,
        authenticated: Bool?,
        body: Data?,
        bodyType: String?
    ) throws -> (status: Int, data: Data) {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        var sawType = false
        var sawAuth = false
        for (key, value) in action.header ?? [:] {
            request.setValue(value, forHTTPHeaderField: key)
            if key.lowercased() == "content-type" { sawType = true }
            if key.lowercased() == "authorization" { sawAuth = true }
        }
        if let bodyType, !sawType {
            request.setValue(bodyType, forHTTPHeaderField: "Content-Type")
        }
        if !sawAuth, authenticated != true, sameOrigin(url), let auth {
            request.setValue(auth.headerValue, forHTTPHeaderField: "Authorization")
        }
        return try send(request)
    }

    private func sameOrigin(_ url: URL) -> Bool {
        url.host == endpoint.host && url.port == endpoint.port && url.scheme == endpoint.scheme
    }

    private func send(_ request: URLRequest) throws -> (status: Int, data: Data) {
        let box = ResponseBox()
        let semaphore = DispatchSemaphore(value: 0)
        let task = session.dataTask(with: request) { data, response, error in
            box.set(data: data, response: response, error: error)
            semaphore.signal()
        }
        task.resume()
        semaphore.wait()
        return try box.take()
    }
}

private final class ResponseBox: @unchecked Sendable {
    private let lock = NSLock()
    private var data: Data?
    private var response: URLResponse?
    private var error: Error?

    func set(data: Data?, response: URLResponse?, error: Error?) {
        lock.lock()
        self.data = data
        self.response = response
        self.error = error
        lock.unlock()
    }

    func take() throws -> (status: Int, data: Data) {
        lock.lock()
        let data = self.data
        let response = self.response
        let error = self.error
        lock.unlock()
        if error != nil { throw LFSTransferError.transportFailed }
        guard let http = response as? HTTPURLResponse else {
            throw LFSTransferError.transportFailed
        }
        return (http.statusCode, data ?? Data())
    }
}

private struct BatchRequest: Encodable {
    var operation: String
    var transfers: [String]
    var ref: BatchRef?
    var objects: [BatchObjectBody]
    var hashAlgo: String

    enum CodingKeys: String, CodingKey {
        case operation, transfers, ref, objects
        case hashAlgo = "hash_algo"
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(operation, forKey: .operation)
        try container.encode(transfers, forKey: .transfers)
        try container.encodeIfPresent(ref, forKey: .ref)
        try container.encode(objects, forKey: .objects)
        try container.encode(hashAlgo, forKey: .hashAlgo)
    }
}

private struct BatchRef: Encodable {
    var name: String
}

private struct BatchObjectBody: Encodable {
    var oid: String
    var size: Int64
}

private struct VerifyBody: Encodable {
    var oid: String
    var size: Int64
}

private struct BatchResponse: Decodable {
    var transfer: String?
    var objects: [BatchObject]
}

private struct BatchObject: Decodable {
    var oid: String
    var size: Int64
    var authenticated: Bool?
    var actions: [String: BatchAction]?
    var error: BatchObjectError?
}

private struct BatchAction: Decodable {
    var href: String
    var header: [String: String]?
}

private struct BatchObjectError: Decodable {
    var code: Int
}

private enum GitConfigText {
    static func parse(_ text: String) -> [String: [String: String]] {
        var result: [String: [String: String]] = [:]
        var section = ""
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") || trimmed.hasPrefix(";") { continue }
            if trimmed.hasPrefix("["), trimmed.hasSuffix("]") {
                section = sectionName(String(trimmed))
                continue
            }
            guard let eq = trimmed.firstIndex(of: "=") else { continue }
            let key = trimmed[..<eq].trimmingCharacters(in: .whitespaces).lowercased()
            var value = trimmed[trimmed.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            if let hash = value.range(of: " #") ?? value.range(of: " ;") {
                value = value[..<hash.lowerBound].trimmingCharacters(in: .whitespaces)
            }
            if value.count >= 2, value.hasPrefix("\""), value.hasSuffix("\"") {
                value = String(value.dropFirst().dropLast())
            }
            result[section, default: [:]][key] = String(value)
        }
        return result
    }

    private static func sectionName(_ bracket: String) -> String {
        let inner = bracket.dropFirst().dropLast().trimmingCharacters(in: .whitespaces)
        guard let quote = inner.firstIndex(of: "\"") else {
            return inner.lowercased()
        }
        let name = inner[..<quote].trimmingCharacters(in: .whitespaces).lowercased()
        let sub = inner[inner.index(after: quote)...].trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        return "\(name).\(sub)"
    }
}

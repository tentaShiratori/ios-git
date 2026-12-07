import Foundation
import GitKit

/// Git LFS のオフライン部分。ポインタ、`.git/lfs/objects/`、`lfs` フィルタ、
/// `.gitattributes` への追記。Batch API と basic 転送は `LocalRepository` の
/// clone / pull / push が行う。このフィルタ自体はダウンロードしない。
///
/// フィルタはプロセス全体に 1 つ。``installFilter()`` は重ねて呼んでよい。
/// `LocalRepository` を作るときと開くときに呼ぶ。clone では、GitKit の
/// `clone(…preparation:)` が最初の checkout の前に渡すクロージャの中でも呼ぶ。
public enum GitLFS {
    public static let filterName = "lfs"

    private static let installLock = NSLock()

    /// 名前 `lfs` の clean / smudge を登録する。登録済みなら何もしない。
    public static func installFilter() throws {
        installLock.lock()
        defer { installLock.unlock() }
        if GitFilters.isRegistered(filterName) { return }
        try GitFilters.register(
            name: filterName,
            GitFilter(
                clean: { source, output in
                    LFSCleanStream(source: source, output: output)
                },
                smudge: { source, output in
                    LFSSmudgeStream(source: source, output: output)
                }
            )
        )
    }

    /// `worktree` の `.gitattributes` に `*.ext filter=lfs diff=lfs merge=lfs -text` を足す。
    ///
    /// `fileExtension` は `bin`、`.bin`、`*.bin` のどれでも同じ行になる。
    /// 同じパターンが既に `filter=lfs` を持っていれば足さない。
    public static func track(fileExtension: String, in worktree: URL) throws {
        let line = try attributesLine(fileExtension: fileExtension)
        let pattern = String(line.prefix(while: { $0 != " " }))
        let url = worktree.appendingPathComponent(".gitattributes")
        var text = ""
        if FileManager.default.fileExists(atPath: url.path) {
            let data = try Data(contentsOf: url)
            guard let decoded = String(data: data, encoding: .utf8) else {
                throw GitLFSError.attributesNotUTF8
            }
            text = decoded
        }
        if attributes(text, alreadyTracks: pattern) { return }
        if !text.isEmpty, !text.hasSuffix("\n") {
            text.append("\n")
        }
        text.append(line)
        text.append("\n")
        try Data(text.utf8).write(to: url)
    }

    static func attributesLine(fileExtension: String) throws -> String {
        let ext = try normalizedExtension(fileExtension)
        return "*.\(ext) filter=lfs diff=lfs merge=lfs -text"
    }

    private static func normalizedExtension(_ raw: String) throws -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("*.") {
            text.removeFirst(2)
        } else if text.hasPrefix(".") {
            text.removeFirst()
        }
        let forbidden = CharacterSet(charactersIn: "/*?[]:\\")
            .union(.whitespacesAndNewlines)
            .union(.controlCharacters)
        if text.isEmpty || text == "." || text == ".." || text.hasPrefix(".")
            || text.unicodeScalars.contains(where: { forbidden.contains($0) }) {
            throw GitLFSError.invalidFileExtension(raw)
        }
        return text
    }

    private static func attributes(_ text: String, alreadyTracks pattern: String) -> Bool {
        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let fields = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard let first = fields.first, first == pattern else { continue }
            if fields.dropFirst().contains("filter=lfs") { return true }
        }
        return false
    }
}

public enum GitLFSError: Error, Equatable, Sendable {
    /// 拡張子が空、またはパスやグロブとして解釈される文字を含む。
    case invalidFileExtension(String)
    /// `.gitattributes` が UTF-8 ではない。
    case attributesNotUTF8
}

private let lfsVersionPrefix = Data("version \(LFSPointer.version)\n".utf8)

/// clean。実体を一時ファイルへ流しながら SHA-256 し、終わりにポインタを出す。
/// 空ファイルと、既にポインタの内容は格納せずそのまま出す。
private final class LFSCleanStream: GitFilterStream {
    let source: GitFilterSource
    let output: GitFilterOutput
    private var hasher = SHA256()
    private var size: UInt64 = 0
    private var prefix = Data()
    private var temporaryURL: URL?
    private var handle: FileHandle?
    private var stored = false

    init(source: GitFilterSource, output: GitFilterOutput) {
        self.source = source
        self.output = output
    }

    func write(_ chunk: UnsafeRawBufferPointer) throws {
        guard chunk.count > 0, let base = chunk.baseAddress else { return }
        try openTemporaryIfNeeded()
        if prefix.count < LFSPointer.maxByteCount {
            let room = LFSPointer.maxByteCount - prefix.count
            let take = min(room, chunk.count)
            prefix.append(Data(bytes: base, count: take))
        }
        hasher.update(chunk)
        size += UInt64(chunk.count)
        try handle?.write(contentsOf: Data(bytes: base, count: chunk.count))
    }

    func close() throws {
        try handle?.synchronize()
        try handle?.close()
        handle = nil
        defer { if !stored { removeTemporary() } }

        if size == 0 { return }
        if size < UInt64(LFSPointer.maxByteCount),
           prefix.count == Int(size),
           LFSPointer.parse(prefix) != nil {
            try output.write(prefix)
            return
        }

        let oid = SHA256.hex(hasher.finalize())
        guard let temporaryURL else { return }
        try LFSObjectStore(gitDirectory: source.gitDirectory)
            .moveTemporary(temporaryURL, oid: oid)
        self.temporaryURL = nil
        stored = true
        guard let pointer = LFSPointer(oid: oid, size: size) else { return }
        try output.write(pointer.encoded)
    }

    deinit {
        try? handle?.close()
        if !stored { removeTemporary() }
    }

    private func openTemporaryIfNeeded() throws {
        if handle != nil { return }
        let url = try LFSObjectStore(gitDirectory: source.gitDirectory).makeTemporaryFile()
        temporaryURL = url
        handle = try FileHandle(forWritingTo: url)
    }

    private func removeTemporary() {
        guard let temporaryURL else { return }
        try? FileManager.default.removeItem(at: temporaryURL)
        self.temporaryURL = nil
    }
}

/// smudge。ポインタで、格納に実体があればそれを出す。無ければポインタのまま。
/// ポインタでなければ入力をそのまま出す。ダウンロードはしない。
private final class LFSSmudgeStream: GitFilterStream {
    let source: GitFilterSource
    let output: GitFilterOutput
    private var held = Data()
    private var passingThrough = false

    init(source: GitFilterSource, output: GitFilterOutput) {
        self.source = source
        self.output = output
    }

    func write(_ chunk: UnsafeRawBufferPointer) throws {
        guard chunk.count > 0, let base = chunk.baseAddress else { return }
        if passingThrough {
            try output.write(chunk)
            return
        }

        var incoming = Data(bytes: base, count: chunk.count)
        if held.count < lfsVersionPrefix.count {
            let room = lfsVersionPrefix.count - held.count
            if incoming.count < room {
                held.append(incoming)
                return
            }
            held.append(incoming.prefix(room))
            incoming = Data(incoming.dropFirst(room))
            if !held.starts(with: lfsVersionPrefix) {
                try passThrough(incoming)
                return
            }
        }

        let room = LFSPointer.maxByteCount - held.count
        if room > 0, incoming.count < room {
            held.append(incoming)
            return
        }
        if room > 0 {
            held.append(incoming.prefix(room))
            incoming = Data(incoming.dropFirst(room))
        }
        try passThrough(incoming)
    }

    func close() throws {
        if passingThrough { return }
        if let pointer = LFSPointer.parse(held),
           try copyObject(oid: pointer.oid) {
            return
        }
        if !held.isEmpty {
            try output.write(held)
        }
    }

    private func passThrough(_ rest: Data) throws {
        passingThrough = true
        try output.write(held)
        held.removeAll(keepingCapacity: false)
        if !rest.isEmpty {
            try output.write(rest)
        }
    }

    private func copyObject(oid: String) throws -> Bool {
        let url = LFSObjectStore(gitDirectory: source.gitDirectory).objectURL(for: oid)
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        while true {
            let chunk = handle.readData(ofLength: 64 * 1024)
            if chunk.isEmpty { break }
            try output.write(chunk)
        }
        return true
    }
}

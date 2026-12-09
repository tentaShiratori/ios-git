import Foundation

/// `.git/lfs/objects/` の実体。
///
/// 配置は git-lfs と同じ `OID[0:2]/OID[2:4]/OID`。ファイル名は oid 全体で、
/// 先頭 4 文字を除いた残りではない。仕様の例は
/// `.git/lfs/objects/4d/7a/4d7a214614ab2935c943f9e0ff69d22eadbb8f32b1258daaa5e2ca24d17e2393`。
/// 既にある oid は上書きしない。ネットワークには出ない。
public struct LFSObjectStore: Sendable {
    public let gitDirectory: URL

    public init(gitDirectory: URL) {
        self.gitDirectory = gitDirectory
    }

    public func objectURL(for oid: String) -> URL {
        let first = String(oid.prefix(2))
        let second = String(oid.dropFirst(2).prefix(2))
        return gitDirectory
            .appendingPathComponent("lfs", isDirectory: true)
            .appendingPathComponent("objects", isDirectory: true)
            .appendingPathComponent(first, isDirectory: true)
            .appendingPathComponent(second, isDirectory: true)
            .appendingPathComponent(oid, isDirectory: false)
    }

    public func contains(oid: String) -> Bool {
        FileManager.default.fileExists(atPath: objectURL(for: oid).path)
    }

    /// 無ければ nil。
    public func read(oid: String) throws -> Data? {
        let url = objectURL(for: oid)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try Data(contentsOf: url)
    }

    /// 内容を所定のパスへ書く。既にあればそのままにして、そのポインタを返す。
    @discardableResult
    public func write(_ data: Data) throws -> LFSPointer {
        let pointer = LFSPointer.forContent(data)
        let destination = objectURL(for: pointer.oid)
        if FileManager.default.fileExists(atPath: destination.path) {
            return pointer
        }
        let temporary = try makeTemporaryFile()
        defer { try? FileManager.default.removeItem(at: temporary) }
        try data.write(to: temporary)
        try moveTemporary(temporary, oid: pointer.oid)
        return pointer
    }

    func makeTemporaryFile() throws -> URL {
        let directory = gitDirectory
            .appendingPathComponent("lfs", isDirectory: true)
            .appendingPathComponent("tmp", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(UUID().uuidString)
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return url
    }

    func moveTemporary(_ temporary: URL, oid: String) throws {
        let destination = objectURL(for: oid)
        if FileManager.default.fileExists(atPath: destination.path) {
            try? FileManager.default.removeItem(at: temporary)
            return
        }
        try FileManager.default.createDirectory(
            at: destination.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        do {
            try FileManager.default.moveItem(at: temporary, to: destination)
        } catch {
            if FileManager.default.fileExists(atPath: destination.path) {
                try? FileManager.default.removeItem(at: temporary)
                return
            }
            throw error
        }
    }
}

import Foundation

/// Git LFS のポインタファイル。
///
/// 形式は [Git LFS 仕様](https://github.com/git-lfs/git-lfs/blob/main/docs/spec.md) の v1。
/// 生成するバイト列は次の 3 行だけ。
///
/// ```
/// version https://git-lfs.github.com/spec/v1
/// oid sha256:<64 桁の小文字 16 進>
/// size <バイト数>
/// ```
///
/// 解析は、仕様どおり `version` を先頭にし、残りのキーが昇順で、1024 バイト未満の
/// UTF-8 だけをポインタとみなす。知らないキー（拡張）があっても oid と size が
/// 取れればポインタである。空ファイルはポインタにしない（仕様: 空ファイルはそのまま通す）。
public struct LFSPointer: Equatable, Sendable {
    public static let version = "https://git-lfs.github.com/spec/v1"
    /// ポインタファイル自体の上限。これを含むサイズはポインタではない。
    public static let maxByteCount = 1024

    /// sha256 のダイジェスト。小文字 16 進 64 桁。`sha256:` は含まない。
    public let oid: String
    public let size: UInt64

    public init?(oid: String, size: UInt64) {
        guard Self.isOID(oid) else { return nil }
        self.oid = oid
        self.size = size
    }

    /// `data` の SHA-256 とバイト数からポインタを作る。空でも作れる。
    /// フィルタは空ファイルをポインタにせず、そのまま通す。
    public static func forContent(_ data: Data) -> LFSPointer {
        LFSPointer(oid: SHA256.hexDigest(of: data), size: UInt64(data.count))!
    }

    /// 公式の 3 行。末尾は LF。
    public var encoded: Data {
        Data(encodedText.utf8)
    }

    public var encodedText: String {
        "version \(Self.version)\noid sha256:\(oid)\nsize \(size)\n"
    }

    /// ポインタでなければ nil。バイト列は改変しない。
    public static func parse(_ data: Data) -> LFSPointer? {
        guard data.count < maxByteCount, !data.isEmpty else { return nil }
        guard data.last == 0x0a else { return nil }
        guard !data.contains(0x0d) else { return nil }
        guard let text = String(data: data, encoding: .utf8) else { return nil }

        var lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard lines.last?.isEmpty == true else { return nil }
        lines.removeLast()
        guard lines.count >= 3, lines.allSatisfy({ !$0.isEmpty }) else { return nil }

        var fields: [(key: String, value: String)] = []
        fields.reserveCapacity(lines.count)
        for line in lines {
            guard let field = keyValue(line) else { return nil }
            fields.append(field)
        }
        guard fields[0].key == "version", fields[0].value == version else { return nil }

        var previous = ""
        var oid: String?
        var size: UInt64?
        for field in fields.dropFirst() {
            guard field.key > previous else { return nil }
            previous = field.key
            switch field.key {
            case "oid":
                guard oid == nil, let parsed = oidValue(field.value) else { return nil }
                oid = parsed
            case "size":
                guard size == nil, let parsed = sizeValue(field.value) else { return nil }
                size = parsed
            default:
                guard isKey(field.key) else { return nil }
            }
        }
        guard let oid, let size else { return nil }
        return LFSPointer(oid: oid, size: size)
    }

    static func isOID(_ oid: String) -> Bool {
        guard oid.count == 64 else { return false }
        return oid.utf8.allSatisfy { byte in
            (byte >= 0x30 && byte <= 0x39) || (byte >= 0x61 && byte <= 0x66)
        }
    }

    private static func keyValue(_ line: Substring) -> (key: String, value: String)? {
        guard let space = line.firstIndex(of: " ") else { return nil }
        let key = String(line[..<space])
        let valueStart = line.index(after: space)
        guard valueStart < line.endIndex else { return nil }
        let value = String(line[valueStart...])
        guard isKey(key), !value.isEmpty, !value.contains("\n"), !value.contains("\r") else {
            return nil
        }
        return (key, value)
    }

    private static func isKey(_ key: String) -> Bool {
        guard !key.isEmpty else { return false }
        return key.utf8.allSatisfy { byte in
            (byte >= 0x30 && byte <= 0x39)
                || (byte >= 0x61 && byte <= 0x7a)
                || byte == 0x2e
                || byte == 0x2d
        }
    }

    private static func oidValue(_ value: String) -> String? {
        let prefix = "sha256:"
        guard value.hasPrefix(prefix) else { return nil }
        let oid = String(value.dropFirst(prefix.count))
        return isOID(oid) ? oid : nil
    }

    private static func sizeValue(_ value: String) -> UInt64? {
        guard !value.isEmpty else { return nil }
        if value.count > 1, value.hasPrefix("0") { return nil }
        guard value.utf8.allSatisfy({ $0 >= 0x30 && $0 <= 0x39 }) else { return nil }
        return UInt64(value)
    }
}

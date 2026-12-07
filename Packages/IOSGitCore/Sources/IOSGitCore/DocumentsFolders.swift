import Foundation
import GitKit

/// アプリの Documents に並ぶフォルダ。
public struct DocumentsFolder: Equatable, Identifiable, Sendable {
    public var name: String
    public var url: URL
    /// `.git` ディレクトリがあるとき true。
    public var isRepository: Bool

    public var id: URL { url }

    public init(name: String, url: URL, isRepository: Bool) {
        self.name = name
        self.url = url
        self.isRepository = isRepository
    }
}

/// フォルダ名が空、使えない、または既にある。
public enum DocumentsFolderError: Error, Equatable, LocalizedError {
    case emptyName
    case invalidName(String)
    case alreadyExists(String)

    public var errorDescription: String? {
        switch self {
        case .emptyName:
            return "フォルダ名を入力してください"
        case .invalidName(let name):
            return "「\(name)」はフォルダ名に使えません"
        case .alreadyExists(let name):
            return "「\(name)」は既にあります"
        }
    }
}

extension IOSGitCore {
    /// GitKit の `Repository.initialize` と同じ初期化。
    ///
    /// ディレクトリが無ければ作る。既にリポジトリなら失敗する（`reinit` はしない）。
    /// 初期ブランチの既定は `main`。
    @discardableResult
    public static func initializeRepository(
        at directory: URL,
        initialBranch: String = "main"
    ) throws -> URL {
        let repository = try Repository.initialize(
            at: directory,
            initialBranch: initialBranch
        )
        return repository.workdirURL ?? directory
    }

    /// `directory` の直下にあるフォルダを名前順で返す。
    ///
    /// ファイルと、名前が `.` で始まるものは含めない。
    public static func listFolders(in directory: URL) throws -> [DocumentsFolder] {
        let urls = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey, .isHiddenKey],
            options: [.skipsHiddenFiles]
        )
        var folders: [DocumentsFolder] = []
        for url in urls {
            let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isHiddenKey])
            guard values.isDirectory == true, values.isHidden != true else { continue }
            let name = url.lastPathComponent
            guard !name.hasPrefix(".") else { continue }
            folders.append(
                DocumentsFolder(
                    name: name,
                    url: url,
                    isRepository: isGitRepository(at: url)
                )
            )
        }
        folders.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return folders
    }

    /// フォルダを作り、その場で `initializeRepository` する。
    ///
    /// 初期化に失敗したときは、今作ったフォルダを消してからエラーを返す。
    @discardableResult
    public static func createFolderAndInitializeRepository(
        named rawName: String,
        in directory: URL,
        initialBranch: String = "main"
    ) throws -> DocumentsFolder {
        let name = try folderName(from: rawName)
        let url = directory.appendingPathComponent(name, isDirectory: true)
        if FileManager.default.fileExists(atPath: url.path) {
            throw DocumentsFolderError.alreadyExists(name)
        }
        do {
            try FileManager.default.createDirectory(
                at: url,
                withIntermediateDirectories: false
            )
            try initializeRepository(at: url, initialBranch: initialBranch)
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        return DocumentsFolder(name: name, url: url, isRepository: true)
    }

    /// `.git` がディレクトリとしてあるか。
    public static func isGitRepository(at directory: URL) -> Bool {
        var isDirectory = ObjCBool(false)
        let git = directory.appendingPathComponent(".git", isDirectory: true)
        let exists = FileManager.default.fileExists(atPath: git.path, isDirectory: &isDirectory)
        return exists && isDirectory.boolValue
    }

    private static func folderName(from raw: String) throws -> String {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty {
            throw DocumentsFolderError.emptyName
        }
        let hasSeparator = name.contains("/") || name.contains("\\") || name.contains("\0")
        let hasNewline = name.unicodeScalars.contains { CharacterSet.newlines.contains($0) }
        if name == "." || name == ".." || hasSeparator || hasNewline {
            throw DocumentsFolderError.invalidName(name)
        }
        return name
    }
}

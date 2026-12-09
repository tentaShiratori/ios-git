import Foundation
import GitKit

/// fine-grained PAT の保存先。
///
/// iOS のキーチェーン実装はアプリ側に置く。Linux のテストは
/// `InMemoryPersonalAccessTokenStore` を使い、Security フレームワークは呼ばない。
/// 実装はトークン本体をログや `description` に出さない。
public protocol PersonalAccessTokenStore: Sendable {
    /// 前後の空白を除いて保存する。空白だけなら保存せず失敗する。
    func save(_ token: String) throws
    /// 未保存なら nil。
    func load() throws -> String?
    /// 未保存でも成功する。
    func delete() throws
    /// トークン文字列を返さずに、保存済みかを見る。
    func containsToken() throws -> Bool
}

/// 空の PAT は保存しない。
public enum PersonalAccessTokenStoreError: Error, Equatable, LocalizedError, Sendable {
    case empty

    public var errorDescription: String? {
        switch self {
        case .empty:
            return "トークンを入力してください"
        }
    }
}

extension PersonalAccessTokenStore {
    /// 前後の空白を除く。空なら `PersonalAccessTokenStoreError.empty`。
    public static func normalizedToken(_ raw: String) throws -> String {
        let token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else {
            throw PersonalAccessTokenStoreError.empty
        }
        return token
    }

    /// 保存した PAT から GitKit の `CredentialProvider` を作る。
    ///
    /// 呼び出した時点の保存内容を読む。HTTPS が user/password を求めたときだけ
    /// `CredentialProviders.token` を通し、`Credentials.token` を返す。
    /// ユーザー名の既定は GitKit と同じ `x-access-token`。
    /// 未保存、読み出し失敗、user/password 以外の要求では nil。トークンはログに出さない。
    public func credentialProvider(username: String = "x-access-token") -> CredentialProvider {
        { url, usernameFromURL, allowed in
            guard allowed.contains(.userPassword) else { return nil }
            guard let token = try? self.load() else { return nil }
            return CredentialProviders.token(token, username: username)(
                url,
                usernameFromURL,
                allowed
            )
        }
    }
}

/// テスト用。プロセス内のメモリにだけ置く。
public final class InMemoryPersonalAccessTokenStore: PersonalAccessTokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var token: String?

    public init() {}

    public func save(_ token: String) throws {
        let normalized = try Self.normalizedToken(token)
        lock.lock()
        defer { lock.unlock() }
        self.token = normalized
    }

    public func load() throws -> String? {
        lock.lock()
        defer { lock.unlock() }
        return token
    }

    public func delete() throws {
        lock.lock()
        defer { lock.unlock() }
        token = nil
    }

    public func containsToken() throws -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return token != nil
    }
}

extension InMemoryPersonalAccessTokenStore: CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String {
        "InMemoryPersonalAccessTokenStore(saved: \(savedFlag))"
    }

    public var debugDescription: String { description }

    private var savedFlag: Bool {
        lock.lock()
        defer { lock.unlock() }
        return token != nil
    }
}

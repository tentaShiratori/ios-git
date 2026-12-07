import Foundation
import IOSGitCore
import Security

/// fine-grained PAT をこの端末のキーチェーンに置く。
///
/// アプリターゲット専用。Linux の `swift test` には含めない。
/// トークンはログにもエラー文言にも出さない。
/// 読み取りは AfterFirstUnlockThisDeviceOnly。画面ロック後でも読める。iCloud には同期しない。
struct KeychainPersonalAccessTokenStore: PersonalAccessTokenStore {
    private let service = "jp.tentashiratori.ios-git"
    private let account = "github-fine-grained-pat"

    func save(_ token: String) throws {
        let normalized = try PersonalAccessTokenStore.normalizedToken(token)
        guard let data = normalized.data(using: .utf8) else {
            throw PersonalAccessTokenStoreError.empty
        }

        let query = baseQuery()
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }
        if updateStatus != errSecItemNotFound {
            throw KeychainPersonalAccessTokenError(status: updateStatus)
        }

        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let addStatus = SecItemAdd(add as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            throw KeychainPersonalAccessTokenError(status: addStatus)
        }
    }

    func load() throws -> String? {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw KeychainPersonalAccessTokenError(status: status)
        }
        guard let data = result as? Data,
              let token = String(data: data, encoding: .utf8),
              !token.isEmpty
        else {
            throw KeychainPersonalAccessTokenError(status: errSecDecode)
        }
        return token
    }

    func delete() throws {
        let status = SecItemDelete(baseQuery() as CFDictionary)
        if status == errSecSuccess || status == errSecItemNotFound {
            return
        }
        throw KeychainPersonalAccessTokenError(status: status)
    }

    func containsToken() throws -> Bool {
        var query = baseQuery()
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecSuccess {
            return true
        }
        if status == errSecItemNotFound {
            return false
        }
        throw KeychainPersonalAccessTokenError(status: status)
    }

    private func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any,
        ]
    }
}

struct KeychainPersonalAccessTokenError: Error, LocalizedError {
    var status: OSStatus

    var errorDescription: String? {
        "キーチェーンの操作に失敗しました（\(status)）"
    }
}

import Foundation
import GitKit
import IOSGitCore
import Testing

@Suite("PAT の保存と CredentialProvider")
struct PersonalAccessTokenStoreTests {
    private let secret = "github_pat_test_value_not_for_github"

    @Test("保存した文字列を読み出せる。空白は除き、空では上書きしない")
    func saveLoadAndRejectEmpty() throws {
        let store = InMemoryPersonalAccessTokenStore()
        #expect(try store.load() == nil)
        #expect(try store.containsToken() == false)

        try store.save("  \(secret)\n")
        #expect(try store.load() == secret)
        #expect(try store.containsToken())
        #expect(store.description.contains(secret) == false)
        #expect(String(reflecting: store).contains(secret) == false)

        try store.save("second-token")
        #expect(try store.load() == "second-token")

        #expect(throws: PersonalAccessTokenStoreError.empty) {
            try store.save(" \n\t ")
        }
        #expect(try store.load() == "second-token")
        let empty = PersonalAccessTokenStoreError.empty
        #expect(empty.errorDescription == "トークンを入力してください")
        #expect(empty.errorDescription?.contains(secret) == false)
    }

    @Test("削除すると読み出せず、未保存の削除は成功する")
    func deleteRemovesToken() throws {
        let store = InMemoryPersonalAccessTokenStore()
        try store.delete()
        try store.save(secret)
        try store.delete()
        #expect(try store.load() == nil)
        #expect(try store.containsToken() == false)
        try store.delete()
        #expect(store.description.contains(secret) == false)
    }

    @Test("保存した PAT から CredentialProvider が Credentials.token を返す")
    func credentialProviderReturnsToken() throws {
        let store = InMemoryPersonalAccessTokenStore()
        let url = try #require(URL(string: "https://github.com/example/repo.git"))
        let provider = store.credentialProvider()

        #expect(isNil(provider(url, nil, .userPassword)))

        try store.save(secret)
        let parsed = tokenPair(provider(url, "octocat", [.userPassword, .username]))
        #expect(parsed?.token == secret)
        #expect(parsed?.username == "x-access-token")

        let renamed = tokenPair(store.credentialProvider(username: "token-user")(url, nil, .userPassword))
        #expect(renamed?.token == secret)
        #expect(renamed?.username == "token-user")

        #expect(isNil(provider(url, nil, .sshKey)))
        #expect(isNil(provider(url, nil, .username)))

        try store.delete()
        #expect(isNil(provider(url, "octocat", .userPassword)))
    }

    @Test("読み出しに失敗した CredentialProvider は nil を返す")
    func credentialProviderIsNilWhenLoadFails() throws {
        let store = FailingPersonalAccessTokenStore()
        let url = try #require(URL(string: "https://github.com/example/repo.git"))
        #expect(isNil(store.credentialProvider()(url, nil, .userPassword)))
    }
}

private func isNil(_ credentials: Credentials?) -> Bool {
    credentials == nil
}

private func tokenPair(_ credentials: Credentials?) -> (token: String, username: String)? {
    guard case .token(let token, let username) = credentials else { return nil }
    return (token, username)
}

private final class FailingPersonalAccessTokenStore: PersonalAccessTokenStore, @unchecked Sendable {
    func save(_ token: String) throws {
        throw PersonalAccessTokenStoreError.empty
    }

    func load() throws -> String? {
        throw PersonalAccessTokenStoreError.empty
    }

    func delete() throws {}

    func containsToken() throws -> Bool {
        throw PersonalAccessTokenStoreError.empty
    }
}

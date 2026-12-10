import IOSGitCore
import SwiftUI

/// fine-grained PAT を保存・削除する。保存後はトークン本体を出さない。
struct PersonalAccessTokenSettingsView: View {
    private let store: any PersonalAccessTokenStore

    @Environment(\.dismiss) private var dismiss
    @State private var isSaved = false
    @State private var draft = ""
    @State private var errorMessage: String?
    @State private var isConfirmingDelete = false

    init(store: any PersonalAccessTokenStore = KeychainPersonalAccessTokenStore()) {
        self.store = store
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if isSaved {
                        LabeledContent("GitHub PAT") {
                            Text("保存済み")
                                .e2eTestId("settings.saved")
                        }
                        Button("削除", role: .destructive) {
                            isConfirmingDelete = true
                        }
                        .e2eTestId("settings.delete")
                    } else {
                        SecureField("fine-grained PAT", text: $draft)
                            .e2eTestId("settings.pat")
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("保存") { save() }
                            .e2eTestId("settings.save")
                            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                } footer: {
                    Text("HTTPS のパスワード欄に使います。ユーザー名は x-access-token です。保存したあとは「保存済み」とだけ表示し、トークンは出しません。")
                        .font(.footnote)
                }
            }
            .navigationTitle("設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
            .task { refreshSavedFlag() }
            .alert(
                "できませんでした",
                isPresented: errorIsPresented,
                actions: { Button("OK", role: .cancel) {} },
                message: { Text(errorMessage ?? "") }
            )
            .confirmationDialog(
                "保存したトークンを削除しますか",
                isPresented: $isConfirmingDelete,
                titleVisibility: .visible
            ) {
                Button("削除", role: .destructive) { deleteToken() }
                    .e2eTestId("settings.delete.confirm")
                Button("キャンセル", role: .cancel) {}
            }
        }
    }

    private var errorIsPresented: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    errorMessage = nil
                }
            }
        )
    }

    /// 保存済みかだけを見る。トークン文字列は State に入れない。
    private func refreshSavedFlag() {
        do {
            isSaved = try store.containsToken()
            if isSaved {
                draft = ""
            }
        } catch {
            errorMessage = describe(error)
        }
    }

    private func save() {
        do {
            try store.save(draft)
            draft = ""
            isSaved = true
        } catch {
            errorMessage = describe(error)
        }
    }

    private func deleteToken() {
        do {
            try store.delete()
            draft = ""
            isSaved = false
        } catch {
            errorMessage = describe(error)
        }
    }
}

private func describe(_ error: Error) -> String {
    if let localized = error as? LocalizedError, let message = localized.errorDescription {
        return message
    }
    return error.localizedDescription
}

#Preview {
    PersonalAccessTokenSettingsView(store: InMemoryPersonalAccessTokenStore())
}

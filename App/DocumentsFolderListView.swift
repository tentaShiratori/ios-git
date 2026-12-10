import IOSGitCore
import SwiftUI

/// アプリの Documents にあるフォルダを一覧し、新規フォルダを git init する。
/// `.git` があるフォルダは、ローカル操作の画面を開く。
struct DocumentsFolderListView: View {
    @State private var folders: [DocumentsFolder] = []
    @State private var errorMessage: String?
    @State private var isPresentingNewFolder = false
    @State private var isPresentingClone = false
    @State private var isPresentingSettings = false

    var body: some View {
        NavigationStack {
            folderList
                .navigationTitle("Documents")
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("設定") {
                            isPresentingSettings = true
                        }
                        .e2eToolbarTestId("documents.settings")
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button("clone") {
                            isPresentingClone = true
                        }
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button("新規") {
                            isPresentingNewFolder = true
                        }
                        .e2eToolbarTestId("documents.new-folder")
                    }
                }
                .refreshable { reload() }
                .task { reload() }
                .sheet(isPresented: $isPresentingNewFolder) {
                    NewRepositoryFolderView {
                        isPresentingNewFolder = false
                        reload()
                    }
                }
                .sheet(isPresented: $isPresentingClone) {
                    CloneRepositoryView {
                        isPresentingClone = false
                        reload()
                    }
                }
                .sheet(isPresented: $isPresentingSettings) {
                    PersonalAccessTokenSettingsView()
                }
                .alert(
                    "できませんでした",
                    isPresented: errorIsPresented,
                    actions: { Button("OK", role: .cancel) {} },
                    message: { Text(errorMessage ?? "") }
                )
        }
    }

    private var folderList: some View {
        Group {
            if folders.isEmpty {
                ContentUnavailableView(
                    "フォルダがありません",
                    systemImage: "folder",
                    description: Text("新規フォルダを作ると、その場で git init します。GitHub の HTTPS URL からは clone できます。")
                )
                .accessibilityElement(children: .contain)
                .e2eTestId("documents.empty")
            } else {
                List(folders) { folder in
                    if opensRepository(folder) {
                        NavigationLink {
                            LocalRepositoryView(directory: folder.url, name: folder.name)
                        } label: {
                            folderSummary(folder, caption: "git")
                        }
                    } else {
                        HStack {
                            folderSummary(folder, caption: "未初期化")
                            Spacer()
                            Button("git init") {
                                initialize(folder)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
            }
        }
    }

    private func folderSummary(_ folder: DocumentsFolder, caption: String) -> some View {
        HStack {
            Image(systemName: folder.isRepository ? "folder.fill" : "folder")
            VStack(alignment: .leading, spacing: 2) {
                Text(folder.name)
                    .e2eTestId("documents.folder.\(folder.name)")
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .e2eTestId("documents.folder-caption.\(folder.name)")
            }
        }
    }

    /// `.git` がディレクトリでもファイルでも、開いて `LocalRepository` に判定させる。
    /// ファイルの `.git` は一覧では未初期化にならず、git init で置き換えない。
    private func opensRepository(_ folder: DocumentsFolder) -> Bool {
        FileManager.default.fileExists(
            atPath: folder.url.appendingPathComponent(".git").path
        )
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

    private func reload() {
        do {
            folders = try IOSGitCore.listFolders(in: try ApplicationDocuments.url())
        } catch {
            errorMessage = describe(error)
        }
    }

    private func initialize(_ folder: DocumentsFolder) {
        do {
            try IOSGitCore.initializeRepository(at: folder.url)
            reload()
        } catch {
            errorMessage = describe(error)
        }
    }
}

/// フォルダ名を受け取り、Documents に作って git init する画面。
private struct NewRepositoryFolderView: View {
    var onCreated: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                TextField("フォルダ名", text: $name)
                    .e2eTestId("new-folder.name")
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Text("作成すると、このフォルダで git init します。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .navigationTitle("新規フォルダ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("作成して git init") { submit() }
                        .e2eToolbarTestId("new-folder.create")
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .alert(
                "できませんでした",
                isPresented: errorIsPresented,
                actions: { Button("OK", role: .cancel) {} },
                message: { Text(errorMessage ?? "") }
            )
        }
        .presentationDetents([.medium])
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

    private func submit() {
        do {
            try IOSGitCore.createFolderAndInitializeRepository(
                named: name,
                in: try ApplicationDocuments.url()
            )
            onCreated()
        } catch {
            errorMessage = describe(error)
        }
    }
}

enum ApplicationDocuments {
    static func url() throws -> URL {
        guard let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            throw ApplicationDocumentsError.missing
        }
        return url
    }
}

enum ApplicationDocumentsError: LocalizedError {
    case missing

    var errorDescription: String? {
        "Documents が見つかりません"
    }
}

private func describe(_ error: Error) -> String {
    if let localized = error as? LocalizedError, let message = localized.errorDescription {
        return message
    }
    return error.localizedDescription
}

#Preview {
    DocumentsFolderListView()
}

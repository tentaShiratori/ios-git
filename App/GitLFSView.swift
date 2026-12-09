import IOSGitCore
import SwiftUI

/// 開いたリポジトリで拡張子を LFS 管理にし、未取得のファイルを一覧する。
///
/// 追記は ``GitLFS/track(fileExtension:in:)``。未取得の文言は
/// ``LFSUnfetchedFile/displayMessage``（「LFS(未取得)」）。ファイルロックは出さない。
struct GitLFSView: View {
    let directory: URL
    let unfetchedFiles: [LFSUnfetchedFile]
    var onTracked: () -> Void

    @State private var fileExtension = ""
    @State private var noticeTitle: String?
    @State private var noticeMessage: String?

    var body: some View {
        List {
            Section {
                TextField("拡張子", text: $fileExtension)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("この拡張子を LFS で管理する") { track() }
                    .disabled(trimmedExtension == nil)
            } header: {
                Text("拡張子")
            } footer: {
                Text(".gitattributes に *.ext filter=lfs diff=lfs merge=lfs -text を足します。同じパターンが既にあれば足しません。")
            }

            Section {
                if unfetchedFiles.isEmpty {
                    Text("未取得の LFS はありません")
                } else {
                    ForEach(unfetchedFiles, id: \.path) { file in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(file.path)
                            Text(file.displayMessage)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("未取得")
            } footer: {
                Text("作業ツリーがポインタのままのファイルです。")
            }
        }
        .alert(
            noticeTitle ?? "",
            isPresented: noticeIsPresented,
            actions: { Button("OK", role: .cancel) {} },
            message: { Text(noticeMessage ?? "") }
        )
    }

    private var trimmedExtension: String? {
        let value = fileExtension.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    private var noticeIsPresented: Binding<Bool> {
        Binding(
            get: { noticeMessage != nil },
            set: { isPresented in
                if !isPresented {
                    noticeTitle = nil
                    noticeMessage = nil
                }
            }
        )
    }

    private func track() {
        guard let fileExtension = trimmedExtension else { return }
        do {
            try GitLFS.track(fileExtension: fileExtension, in: directory)
            self.fileExtension = ""
            noticeTitle = "追記しました"
            noticeMessage = "この拡張子を LFS で管理します。"
            onTracked()
        } catch {
            noticeTitle = "できませんでした"
            noticeMessage = describeLFS(error)
        }
    }
}

private func describeLFS(_ error: Error) -> String {
    switch error {
    case GitLFSError.invalidFileExtension:
        return "拡張子として使えません。bin や tar.gz のように書いてください。"
    case GitLFSError.attributesNotUTF8:
        return ".gitattributes が UTF-8 ではないので追記できません。"
    case let error as LocalizedError:
        return error.errorDescription ?? error.localizedDescription
    default:
        return error.localizedDescription
    }
}

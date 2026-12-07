import IOSGitCore
import SwiftUI

/// 開いたリポジトリの fetch / pull / push。
///
/// 呼び出し先は `LocalRepository` と、保存した PAT の `credentialProvider`。
/// pull が fast-forward できないときは `RemoteGitError.notFastForward` を表示して止まる。
/// clone、pull、push は LFS の転送を含み、`ContinuedGitTransfer` で進捗を出す。fetch は出さない。
struct RemoteOperationsView: View {
    let directory: URL
    var onRepositoryChanged: () -> Void

    private let store: any PersonalAccessTokenStore

    @State private var remoteName = "origin"
    @State private var tokenIsSaved = false
    @State private var isPresentingSettings = false
    @State private var isRunning = false
    @State private var progressLine = ""
    @State private var fraction: Double?
    @State private var progressSender: ProgressSender?
    @State private var noticeTitle: String?
    @State private var noticeMessage: String?

    init(
        directory: URL,
        store: any PersonalAccessTokenStore = KeychainPersonalAccessTokenStore(),
        onRepositoryChanged: @escaping () -> Void
    ) {
        self.directory = directory
        self.store = store
        self.onRepositoryChanged = onRepositoryChanged
    }

    var body: some View {
        Form {
            tokenSection
            Section {
                TextField("リモート", text: $remoteName)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("fetch") { runFetch() }
                Button("pull") { runPull() }
                Button("push") { runPush() }
            } header: {
                Text("操作")
            } footer: {
                Text("pull は fast-forward できるときだけ HEAD を進めます。できないときはエラーで止まり、マージはしません。pull と push は LFS の転送を含み、アプリを切り替えても進むようにシステムの進捗へ出します。fetch は出しません。")
            }
            .disabled(!tokenIsSaved || isRunning)
            if isRunning {
                progressSection
            }
        }
        .task { refreshToken() }
        .sheet(isPresented: $isPresentingSettings, onDismiss: refreshToken) {
            PersonalAccessTokenSettingsView(store: store)
        }
        .alert(
            noticeTitle ?? "",
            isPresented: noticeIsPresented,
            actions: { Button("OK", role: .cancel) {} },
            message: { Text(noticeMessage ?? "") }
        )
    }

    private var tokenSection: some View {
        Section {
            if tokenIsSaved {
                LabeledContent("GitHub PAT", value: "保存済み")
            } else {
                Text("fine-grained PAT が未保存です。fetch、pull、push の前に設定してください。")
                Button("設定を開く") { isPresentingSettings = true }
            }
        }
    }

    private var progressSection: some View {
        Section("進捗") {
            if let fraction {
                ProgressView(value: fraction)
            } else {
                ProgressView()
            }
            if !progressLine.isEmpty {
                Text(progressLine)
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
            }
        }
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

    private func refreshToken() {
        do {
            tokenIsSaved = try store.containsToken()
        } catch {
            present(error)
        }
    }

    private func runFetch() {
        let remote = remoteName.trimmingCharacters(in: .whitespacesAndNewlines)
        remoteName = remote
        let directory = directory
        let store = store
        runForeground { progress in
            let repository = try LocalRepository.open(at: directory)
            try repository.fetch(
                remote: remote,
                credentials: store.credentialProvider(),
                progress: progress
            )
            return "fetch しました"
        }
    }

    private func runPull() {
        guard begin() else { return }
        let remote = remoteName
        let directory = directory
        let store = store
        let sender = progressSender
        let result = TransferResultBox()
        Task {
            do {
                try await ContinuedGitTransfer.run(
                    title: "pull",
                    subtitle: "開始しています",
                    onProgress: { line in
                        sender?.yield(line)
                    },
                    operation: { progress, isCancelled in
                        if isCancelled() {
                            throw CancellationError()
                        }
                        let repository = try LocalRepository.open(at: directory)
                        let outcome = try repository.pull(
                            remote: remote,
                            credentials: store.credentialProvider(),
                            progress: progress
                        )
                        let head: String
                        switch outcome {
                        case .alreadyUpToDate:
                            head = "最新です"
                        case .fastForward:
                            head = "fast-forward しました"
                        }
                        let lines = [head] + repository.unfetchedLFSFiles.map {
                            "\($0.path) \($0.displayMessage)"
                        }
                        result.store(lines.joined(separator: "\n"))
                    }
                )
                noticeTitle = "完了"
                noticeMessage = result.current()
                onRepositoryChanged()
            } catch {
                present(error)
            }
            isRunning = false
        }
    }

    private func runPush() {
        guard begin() else { return }
        let remote = remoteName
        let directory = directory
        let store = store
        let sender = progressSender
        Task {
            do {
                try await ContinuedGitTransfer.run(
                    title: "push",
                    subtitle: "開始しています",
                    onProgress: { line in
                        sender?.yield(line)
                    },
                    operation: { progress, isCancelled in
                        if isCancelled() {
                            throw CancellationError()
                        }
                        let repository = try LocalRepository.open(at: directory)
                        try repository.push(
                            remote: remote,
                            credentials: store.credentialProvider(),
                            progress: progress
                        )
                    }
                )
                noticeTitle = "完了"
                noticeMessage = "push しました"
                onRepositoryChanged()
            } catch {
                present(error)
            }
            isRunning = false
        }
    }

    /// fetch。LFS の取得はしないので、バックグラウンド継続には載せない。
    private func runForeground(
        _ body: @escaping @Sendable (
            _ progress: @escaping @Sendable (String) -> Void
        ) throws -> String
    ) {
        guard begin() else { return }
        let sender = progressSender
        Task {
            do {
                let message = try await Task.detached {
                    try body { line in
                        sender?.yield(line)
                    }
                }.value
                noticeTitle = "完了"
                noticeMessage = message
                onRepositoryChanged()
            } catch {
                present(error)
            }
            isRunning = false
        }
    }

    private func begin() -> Bool {
        guard !isRunning else { return false }
        guard tokenIsSaved else {
            noticeTitle = "設定が必要です"
            noticeMessage = "fine-grained PAT が未保存です。設定を開いて保存してください。"
            return false
        }
        let name = remoteName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            noticeTitle = "できませんでした"
            noticeMessage = "リモートの名前を入力してください"
            return false
        }
        remoteName = name
        isRunning = true
        progressLine = ""
        fraction = nil
        _ = makeProgressSender()
        return true
    }

    private func makeProgressSender() -> ProgressSender {
        if let progressSender {
            return progressSender
        }
        let (stream, continuation) = AsyncStream.makeStream(of: ProgressSender.Update.self)
        let sender = ProgressSender(continuation)
        progressSender = sender
        Task { @MainActor in
            for await update in stream {
                progressLine = update.line
                fraction = update.fraction
            }
        }
        return sender
    }

    private func present(_ error: Error) {
        noticeTitle = "できませんでした"
        noticeMessage = describeRemote(error)
    }
}

/// GitHub の HTTPS URL を Documents へ clone する。
struct CloneRepositoryView: View {
    var onCloned: () -> Void

    private let store: any PersonalAccessTokenStore

    @Environment(\.dismiss) private var dismiss
    @State private var urlText = ""
    @State private var folderName = ""
    @State private var folderNameEdited = false
    @State private var tokenIsSaved = false
    @State private var isPresentingSettings = false
    @State private var isRunning = false
    @State private var progressLine = ""
    @State private var fraction: Double?
    @State private var progressSender: ProgressSender?
    @State private var errorMessage: String?

    init(
        store: any PersonalAccessTokenStore = KeychainPersonalAccessTokenStore(),
        onCloned: @escaping () -> Void
    ) {
        self.store = store
        self.onCloned = onCloned
    }

    var body: some View {
        NavigationStack {
            Form {
                if tokenIsSaved {
                    LabeledContent("GitHub PAT", value: "保存済み")
                } else {
                    Section {
                        Text("fine-grained PAT が未保存です。clone の前に設定してください。")
                        Button("設定を開く") { isPresentingSettings = true }
                    }
                }
                Section {
                    TextField("https://github.com/owner/repo.git", text: $urlText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    TextField("フォルダ名", text: folderNameBinding)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } footer: {
                    Text("GitHub の HTTPS URL だけを clone します。LFS の取得を含み、アプリを切り替えても進むように、システムの進捗へ出します。")
                }
                .disabled(isRunning)
                if isRunning {
                    Section("進捗") {
                        if let fraction {
                            ProgressView(value: fraction)
                        } else {
                            ProgressView()
                        }
                        if !progressLine.isEmpty {
                            Text(progressLine)
                                .font(.footnote.monospaced())
                                .textSelection(.enabled)
                        }
                    }
                }
            }
            .navigationTitle("clone")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                        .disabled(isRunning)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("clone") { startClone() }
                        .disabled(!canSubmit)
                }
            }
            .task { refreshToken() }
            .onChange(of: urlText) { _, newValue in
                guard !folderNameEdited else { return }
                folderName = suggestedFolderName(from: newValue)
            }
            .sheet(isPresented: $isPresentingSettings, onDismiss: refreshToken) {
                PersonalAccessTokenSettingsView(store: store)
            }
            .alert(
                "できませんでした",
                isPresented: errorIsPresented,
                actions: { Button("OK", role: .cancel) {} },
                message: { Text(errorMessage ?? "") }
            )
        }
    }

    private var canSubmit: Bool {
        tokenIsSaved
            && !urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !folderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !isRunning
    }

    private var folderNameBinding: Binding<String> {
        Binding(
            get: { folderName },
            set: { newValue in
                folderNameEdited = true
                folderName = newValue
            }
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

    private func refreshToken() {
        do {
            tokenIsSaved = try store.containsToken()
        } catch {
            errorMessage = describeRemote(error)
        }
    }

    private func startClone() {
        guard canSubmit, !isRunning else { return }
        let parsed: URL
        let name: String
        let destination: URL
        do {
            parsed = try githubHTTPSRepositoryURL(urlText)
            name = try folderNameForClone(folderName)
            let documents = try ApplicationDocuments.url()
            destination = documents.appendingPathComponent(name, isDirectory: true)
            if FileManager.default.fileExists(atPath: destination.path) {
                throw DocumentsFolderError.alreadyExists(name)
            }
        } catch {
            errorMessage = describeRemote(error)
            return
        }

        isRunning = true
        progressLine = ""
        fraction = nil
        _ = makeProgressSender()
        let store = store
        let sender = progressSender
        Task {
            do {
                try await ContinuedGitTransfer.run(
                    title: "clone",
                    subtitle: "開始しています",
                    onProgress: { line in
                        sender?.yield(line)
                    },
                    operation: { progress, isCancelled in
                        if isCancelled() {
                            throw CancellationError()
                        }
                        _ = try LocalRepository.clone(
                            from: parsed,
                            to: destination,
                            credentials: store.credentialProvider(),
                            progress: progress
                        )
                    }
                )
                onCloned()
            } catch {
                errorMessage = describeRemote(error)
                isRunning = false
            }
        }
    }

    private func makeProgressSender() -> ProgressSender {
        if let progressSender {
            return progressSender
        }
        let (stream, continuation) = AsyncStream.makeStream(of: ProgressSender.Update.self)
        let sender = ProgressSender(continuation)
        progressSender = sender
        Task { @MainActor in
            for await update in stream {
                progressLine = update.line
                fraction = update.fraction
            }
        }
        return sender
    }
}

/// 進捗行を MainActor の画面状態へ渡す。バックグラウンドのコールバックから yield する。
private final class ProgressSender: @unchecked Sendable {
    struct Update: Sendable {
        var line: String
        var fraction: Double?
    }

    private let continuation: AsyncStream<Update>.Continuation

    init(_ continuation: AsyncStream<Update>.Continuation) {
        self.continuation = continuation
    }

    func yield(_ line: String) {
        let text = TransferProgressParsing.displayText(line)
        guard !text.isEmpty else { return }
        continuation.yield(
            Update(
                line: text,
                fraction: TransferProgressParsing.fractionCompleted(in: text)
            )
        )
    }
}

private enum RemoteURLError: Error, LocalizedError {
    case notGitHubHTTPS

    var errorDescription: String? {
        "GitHub の HTTPS URL を入力してください"
    }
}

/// Documents のフォルダ名と同じ規則。空、`.`、`..`、区切り文字は拒む。
private func folderNameForClone(_ raw: String) throws -> String {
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

private func githubHTTPSRepositoryURL(_ raw: String) throws -> URL {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let url = URL(string: trimmed), url.scheme?.lowercased() == "https" else {
        throw RemoteURLError.notGitHubHTTPS
    }
    guard url.user == nil, url.password == nil else {
        throw RemoteURLError.notGitHubHTTPS
    }
    guard url.host?.lowercased() == "github.com" else {
        throw RemoteURLError.notGitHubHTTPS
    }
    let parts = url.path.split(separator: "/").map(String.init).filter { !$0.isEmpty }
    guard parts.count == 2 else {
        throw RemoteURLError.notGitHubHTTPS
    }
    return url
}

private func suggestedFolderName(from raw: String) -> String {
    guard let url = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)) else {
        return ""
    }
    var name = url.lastPathComponent
    if name.lowercased().hasSuffix(".git") {
        name = String(name.dropLast(4))
    }
    return name
}

/// 継続処理の中から、完了メッセージを MainActor へ返す。
private final class TransferResultBox: @unchecked Sendable {
    private let lock = NSLock()
    private var text = ""

    func store(_ text: String) {
        lock.lock()
        self.text = text
        lock.unlock()
    }

    func current() -> String {
        lock.lock()
        defer { lock.unlock() }
        return text
    }
}

private func describeRemote(_ error: Error) -> String {
    if error is CancellationError {
        return "キャンセルしました"
    }
    switch error {
    case let error as RepositoryError:
        return error.displayMessage
    case let error as LFSTransferError:
        switch error {
        case .endpointNotFound:
            return "LFS の URL が決まらないので止めました"
        case .unsupportedTransfer:
            return "LFS の転送方式に対応していないので止めました"
        case .missingLocalObject:
            return "LFS の実体がローカルに無いので止めました"
        case .transportFailed:
            return "LFS サーバーに届きませんでした"
        case .uploadFailed:
            return "LFS のアップロードに失敗したので止めました"
        case .verifyFailed:
            return "LFS の確認に失敗したので止めました"
        }
    case let error as RemoteGitError:
        switch error {
        case .detachedHead:
            return "チェックアウト中のブランチがないので止めました"
        case .notFastForward:
            return "fast-forward できないので止めました。マージやコンフリクトの解決はしません。"
        case .authenticationFailed:
            return "認証に失敗しました"
        }
    case let error as LocalizedError:
        return error.errorDescription ?? error.localizedDescription
    default:
        return error.localizedDescription
    }
}

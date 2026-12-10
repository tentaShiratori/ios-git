import IOSGitCore
import SwiftUI

/// 開いたリポジトリのローカル操作。
///
/// status、add、unstage、commit、log、diff、ブランチの一覧・作成・切り替えを
/// `LocalRepository` に委譲する。著者は、このリポジトリの `user.name` と
/// `user.email` を commit の前に保存する。未設定のままでは commit しない。
/// `RepositoryError` のときは ``RepositoryError/displayMessage`` だけを出す。
/// 修復と再初期化は出さない。リモートは「リモート」、LFS は「LFS」の画面。
struct LocalRepositoryView: View {
    let directory: URL
    let name: String

    @State private var phase: Phase = .loading
    @State private var screen: Screen = .status
    @State private var noticeTitle: String?
    @State private var noticeMessage: String?

    @State private var userName = ""
    @State private var userEmail = ""
    @State private var identityConfigured = false
    @State private var commitMessage = ""
    @State private var statusEntries: [RepositoryStatus.Entry] = []

    @State private var history: [CommitSummary] = []
    @State private var diffMode: DiffMode = .worktree
    @State private var diffFrom = ""
    @State private var diffTo = ""
    @State private var diffText = ""

    @State private var branches: [String] = []
    @State private var currentBranch: String?
    @State private var newBranchName = ""
    @State private var unfetchedFiles: [LFSUnfetchedFile] = []

    var body: some View {
        Group {
            switch phase {
            case .loading:
                ProgressView()
            case .unavailable:
                Text("開けませんでした")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .broken(let message):
                Text(message)
                    .font(.title3)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding()
            case .open:
                openedRepository
            }
        }
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .task { load(replaceIdentityFields: true) }
        .refreshable { load(replaceIdentityFields: true) }
        .alert(
            noticeTitle ?? "",
            isPresented: noticeIsPresented,
            actions: { Button("OK", role: .cancel) {} },
            message: { Text(noticeMessage ?? "") }
        )
    }

    private var openedRepository: some View {
        VStack(spacing: 0) {
            Picker("表示", selection: $screen) {
                ForEach(Screen.allCases) { item in
                    Text(item.title).tag(item).e2eTestId(item.e2eIdentifier)
                }
            }
            .pickerStyle(.segmented)
            .padding()

            switch screen {
            case .status:
                statusForm
            case .log:
                historyList
            case .diff:
                diffView
            case .branches:
                branchForm
            case .remote:
                RemoteOperationsView(directory: directory) {
                    load(replaceIdentityFields: false)
                }
            case .lfs:
                GitLFSView(directory: directory, unfetchedFiles: unfetchedFiles) {
                    load(replaceIdentityFields: false)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var statusForm: some View {
        List {
            Section {
                TextField("user.name", text: $userName)
                    .e2eTestId("repo.user-name")
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("user.email", text: $userEmail)
                    .e2eTestId("repo.user-email")
                    .textInputAutocapitalization(.never)
                    .keyboardType(.emailAddress)
                    .autocorrectionDisabled()
                Button("保存") { saveIdentity() }
                    .e2eTestId("repo.save-identity")
            } header: {
                Text("著者")
            } footer: {
                Text(identityFooter)
            }

            Section {
                TextField("メッセージ", text: $commitMessage, axis: .vertical)
                    .e2eTestId("repo.commit-message")
                    .lineLimit(3...6)
                Button("コミット") { commit() }
                    .e2eTestId("repo.commit")
                    .disabled(trimmed(commitMessage) == nil)
            } header: {
                Text("コミット")
            }

            Section {
                if statusEntries.isEmpty {
                    Text("変更はありません")
                        .e2eTestId("repo.status.empty")
                } else {
                    ForEach(statusEntries, id: \.path) { entry in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(entry.path)
                                .e2eTestId("repo.status.path.\(entry.path)")
                            Text(statusCaption(entry))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .e2eTestId("repo.status.caption.\(entry.path)")
                            HStack {
                                if entry.isUntracked || entry.hasUnstagedChanges {
                                    Button("add") { add(path: entry.path) }
                                        .e2eTestId("repo.status.add.\(entry.path)")
                                }
                                if entry.isStaged {
                                    Button("unstage") { unstage(path: entry.path) }
                                        .e2eTestId("repo.status.unstage.\(entry.path)")
                                }
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
            } header: {
                Text("変更")
            }
        }
    }

    private var historyList: some View {
        Group {
            if history.isEmpty {
                Text("履歴がありません")
                    .e2eTestId("repo.log.empty")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(history, id: \.sha) { commit in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(commit.message)
                            .e2eTestId("repo.log.entry.\(commit.message)")
                        Text("\(commit.authorName) <\(commit.authorEmail)>")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .e2eTestId("repo.log.author.\(commit.message)")
                        Text(String(commit.sha.prefix(7)))
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var diffView: some View {
        VStack(spacing: 0) {
            Picker("差分", selection: diffModeSelection) {
                ForEach(DiffMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .padding([.horizontal, .bottom])

            if diffMode == .commits && history.isEmpty {
                Text("履歴がありません")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                if diffMode == .commits {
                    Picker("比較元", selection: diffFromSelection) {
                        ForEach(history, id: \.sha) { commit in
                            Text(commitLabel(commit)).tag(commit.sha)
                        }
                    }
                    .padding(.horizontal)
                    Picker("比較先", selection: diffToSelection) {
                        ForEach(history, id: \.sha) { commit in
                            Text(commitLabel(commit)).tag(commit.sha)
                        }
                    }
                    .padding(.horizontal)
                }
                diffTextView
            }
        }
    }

    /// ピッカーの変更だけ取り直す。`diff()` が初期値を書くときはここを通さない。
    private var diffModeSelection: Binding<DiffMode> {
        Binding(
            get: { diffMode },
            set: { newValue in
                guard newValue != diffMode else { return }
                diffMode = newValue
                refreshDiff()
            }
        )
    }

    private var diffFromSelection: Binding<String> {
        Binding(
            get: { diffFrom },
            set: { newValue in
                guard newValue != diffFrom else { return }
                diffFrom = newValue
                refreshDiff()
            }
        )
    }

    private var diffToSelection: Binding<String> {
        Binding(
            get: { diffTo },
            set: { newValue in
                guard newValue != diffTo else { return }
                diffTo = newValue
                refreshDiff()
            }
        )
    }

    private var diffTextView: some View {
        ScrollView([.horizontal, .vertical]) {
            Text(diffText.isEmpty ? "差分はありません" : diffText)
                .e2eTestId("repo.diff.text")
                .font(.system(.footnote, design: .monospaced))
                .textSelection(.enabled)
                .fixedSize(horizontal: true, vertical: false)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
    }

    private var branchForm: some View {
        List {
            Section {
                TextField("ブランチ名", text: $newBranchName)
                    .e2eTestId("repo.branch.name")
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("作成") { createBranch() }
                    .e2eTestId("repo.branch.create")
                    .disabled(trimmed(newBranchName) == nil)
            } header: {
                Text("新しいブランチ")
            } footer: {
                Text("現在の HEAD から作り、そのブランチへ切り替えます。")
            }

            Section {
                if branches.isEmpty {
                    Text("ブランチはありません")
                        .e2eTestId("repo.branch.empty")
                } else {
                    ForEach(branches, id: \.self) { branch in
                        HStack {
                            Text(branch)
                                .e2eTestId("repo.branch.\(branch)")
                            Spacer()
                            if branch == currentBranch {
                                Image(systemName: "checkmark")
                                Text("現在")
                                    .foregroundStyle(.secondary)
                                    .e2eTestId("repo.branch.current.\(branch)")
                            } else {
                                Button("切り替え") { switchBranch(to: branch) }
                                    .e2eTestId("repo.branch.switch.\(branch)")
                                    .buttonStyle(.borderless)
                            }
                        }
                    }
                }
            } header: {
                Text(currentBranchLabel)
                    .e2eTestId("repo.branch.head")
            }
        }
    }

    private var identityFooter: String {
        if identityConfigured {
            return "この欄の user.name と user.email を、このリポジトリの commit に使います。"
        }
        return "コミットの前に、このリポジトリの user.name と user.email を入力してください。未入力のままではコミットしません。"
    }

    private var currentBranchLabel: String {
        if let currentBranch {
            return "現在のブランチ: \(currentBranch)"
        }
        return "HEAD はブランチを指していません"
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

    private func load(replaceIdentityFields: Bool) {
        guard let repository = openRepository() else { return }
        do {
            try apply(repository, replaceIdentityFields: replaceIdentityFields)
            phase = .open
        } catch {
            present(error)
            if phase == .loading {
                phase = .unavailable
            }
        }
    }

    private func saveIdentity() {
        let name = userName.trimmingCharacters(in: .whitespacesAndNewlines)
        let email = userEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !email.isEmpty else {
            presentIdentity(
                missingName: name.isEmpty,
                missingEmail: email.isEmpty,
                attemptedCommit: false
            )
            return
        }
        userName = name
        userEmail = email
        mutate { repository in
            try repository.setUserName(name)
            try repository.setUserEmail(email)
        }
    }

    private func commit() {
        guard let message = trimmed(commitMessage) else { return }
        guard let name = trimmed(userName), let email = trimmed(userEmail) else {
            presentIdentity(
                missingName: trimmed(userName) == nil,
                missingEmail: trimmed(userEmail) == nil,
                attemptedCommit: true
            )
            return
        }
        guard let repository = openRepository() else { return }
        do {
            try repository.setUserName(name)
            try repository.setUserEmail(email)
            userName = name
            userEmail = email
            _ = try repository.commit(message: message)
            commitMessage = ""
            try apply(repository, replaceIdentityFields: false)
            phase = .open
        } catch {
            try? apply(repository, replaceIdentityFields: false)
            if case .broken = phase {
                return
            }
            phase = .open
            present(error)
        }
    }

    private func add(path: String) {
        mutate { try $0.add(paths: [path]) }
    }

    private func unstage(path: String) {
        mutate { try $0.unstage(paths: [path]) }
    }

    private func createBranch() {
        guard let branchName = trimmed(newBranchName) else { return }
        mutate { repository in
            try repository.createBranch(branchName)
            newBranchName = ""
        }
    }

    private func switchBranch(to branch: String) {
        mutate { try $0.switchBranch(to: branch) }
    }

    private func refreshDiff() {
        guard phase == .open else { return }
        guard let repository = openRepository() else { return }
        do {
            history = try repository.log()
            diffText = try diff(repository)
        } catch {
            present(error)
        }
    }

    private func mutate(_ change: (LocalRepository) throws -> Void) {
        guard let repository = openRepository() else { return }
        var changeError: Error?
        do {
            try change(repository)
        } catch {
            changeError = error
        }
        do {
            try apply(repository, replaceIdentityFields: false)
        } catch {
            present(error)
            return
        }
        if case .broken = phase {
            return
        }
        phase = .open
        if let changeError {
            present(changeError)
        }
    }

    /// 開けたらリポジトリを返す。壊れているときは表示文言だけを残して nil。
    private func openRepository() -> LocalRepository? {
        do {
            return try LocalRepository.open(at: directory)
        } catch let error as RepositoryError {
            noticeTitle = nil
            noticeMessage = nil
            phase = .broken(error.displayMessage)
            return nil
        } catch {
            presentFailure(error)
            if phase == .loading {
                phase = .unavailable
            }
            return nil
        }
    }

    private func apply(_ repository: LocalRepository, replaceIdentityFields: Bool) throws {
        if replaceIdentityFields {
            userName = try repository.userName() ?? ""
            userEmail = try repository.userEmail() ?? ""
        }
        identityConfigured = try trimmed(repository.userName()) != nil
            && trimmed(repository.userEmail()) != nil
        statusEntries = try repository.status().entries
        unfetchedFiles = try repository.reloadUnfetchedLFSFiles()
        history = try repository.log()
        branches = try repository.localBranches()
        currentBranch = try repository.currentBranch()
        diffText = try diff(repository)
    }

    private func diff(_ repository: LocalRepository) throws -> String {
        switch diffMode {
        case .worktree:
            return try repository.diff(.worktreeAgainstIndex)
        case .commits:
            let shas = history.map(\.sha)
            guard let newest = shas.first, let oldest = shas.last else {
                return ""
            }
            if !shas.contains(diffTo) {
                diffTo = newest
            }
            if !shas.contains(diffFrom) {
                diffFrom = oldest
            }
            return try repository.diff(.commits(from: diffFrom, to: diffTo))
        }
    }

    private func present(_ error: Error) {
        if let broken = error as? RepositoryError {
            noticeTitle = nil
            noticeMessage = nil
            phase = .broken(broken.displayMessage)
            return
        }
        if case let LocalGitError.commitIdentityNotConfigured(missingName, missingEmail) = error {
            presentIdentity(
                missingName: missingName,
                missingEmail: missingEmail,
                attemptedCommit: true
            )
            return
        }
        presentFailure(error)
    }

    private func presentIdentity(missingName: Bool, missingEmail: Bool, attemptedCommit: Bool) {
        let target: String
        switch (missingName, missingEmail) {
        case (true, false):
            target = "user.name"
        case (false, true):
            target = "user.email"
        default:
            target = "user.name と user.email"
        }
        noticeTitle = "著者を設定してください"
        if attemptedCommit {
            noticeMessage = "コミットするには、このリポジトリの \(target) を入力してください。"
        } else {
            noticeMessage = "\(target) を入力してください。"
        }
    }

    private func presentFailure(_ error: Error) {
        noticeTitle = "できませんでした"
        noticeMessage = describe(error)
    }

    private func describe(_ error: Error) -> String {
        switch error {
        case let error as RepositoryError:
            return error.displayMessage
        case let error as LocalGitError:
            switch error {
            case let .commitIdentityNotConfigured(missingName, missingEmail):
                let target: String
                switch (missingName, missingEmail) {
                case (true, false):
                    target = "user.name"
                case (false, true):
                    target = "user.email"
                default:
                    target = "user.name と user.email"
                }
                return "コミットするには、このリポジトリの \(target) を保存してください。"
            case let .branchAlreadyExists(name):
                return "「\(name)」は既にあります"
            case let .localBranchNotFound(name):
                return "「\(name)」はローカルブランチではありません"
            case let .checkoutBlockedByLocalChanges(branch):
                return "作業ツリーに変更があるため、「\(branch)」へは切り替えられません"
            }
        case let error as LocalizedError:
            return error.errorDescription ?? error.localizedDescription
        default:
            return error.localizedDescription
        }
    }

    private func statusCaption(_ entry: RepositoryStatus.Entry) -> String {
        var parts: [String] = []
        if entry.isUntracked {
            parts.append("未追跡")
        }
        if entry.isStaged {
            parts.append("ステージ済み")
        }
        if entry.hasUnstagedChanges {
            parts.append("未ステージの変更")
        }
        if let file = unfetchedFiles.first(where: { $0.path == entry.path }) {
            parts.append(file.displayMessage)
        }
        return parts.joined(separator: "、")
    }

    private func commitLabel(_ commit: CommitSummary) -> String {
        let subject = commit.message.isEmpty ? "(メッセージなし)" : commit.message
        return "\(commit.sha.prefix(7)) \(subject)"
    }

    private func trimmed(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

private enum Phase: Equatable {
    case loading
    case open
    case unavailable
    case broken(String)
}

private enum Screen: String, CaseIterable, Identifiable {
    case status
    case log
    case diff
    case branches
    case remote
    case lfs

    var id: String { rawValue }

    var title: String {
        switch self {
        case .status:
            "状態"
        case .log:
            "履歴"
        case .diff:
            "差分"
        case .branches:
            "ブランチ"
        case .remote:
            "リモート"
        case .lfs:
            "LFS"
        }
    }

    /// `e2e/` の `screen.getByTestId` が読む。テストが開く画面だけ。
    var e2eIdentifier: String? {
        switch self {
        case .status, .log, .diff, .branches:
            "repo.screen.\(rawValue)"
        case .remote, .lfs:
            nil
        }
    }
}

private enum DiffMode: String, CaseIterable, Identifiable {
    case worktree
    case commits

    var id: String { rawValue }

    var title: String {
        switch self {
        case .worktree:
            "作業ツリー"
        case .commits:
            "コミット"
        }
    }
}

#Preview {
    NavigationStack {
        LocalRepositoryView(
            directory: URL(fileURLWithPath: "/tmp/ios-git-preview"),
            name: "preview"
        )
    }
}

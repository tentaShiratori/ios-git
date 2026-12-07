import BackgroundTasks
import Foundation

/// 長い転送の進捗行から、画面と `Progress` に渡す値を取り出す。
///
/// GitKit の進捗は git と同じテキスト（`Receiving objects: 50%` など）で、割合は無い行もある。
enum TransferProgressParsing {
    /// 行末の `%` の直前にある整数。0...1。無ければ nil。
    static func fractionCompleted(in line: String) -> Double? {
        guard let percent = line.lastIndex(of: "%"), percent > line.startIndex else {
            return nil
        }
        var digits: [Character] = []
        var index = line.index(before: percent)
        while true {
            let character = line[index]
            if character.isNumber {
                digits.append(character)
            } else {
                break
            }
            if index == line.startIndex {
                break
            }
            index = line.index(before: index)
        }
        guard !digits.isEmpty, let value = Int(String(digits.reversed())) else {
            return nil
        }
        return Double(min(100, max(0, value))) / 100
    }

    /// 改行とキャリッジリターンを除いた、画面に出す一行。
    static func displayText(_ line: String) -> String {
        line
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// clone、push、後続の LFS 転送が同じ入口で使う継続処理。
///
/// ユーザー操作のあと、フォアグラウンドで `BGContinuedProcessingTask` を登録して提出する。
/// 識別子は `jp.tentashiratori.ios-git.transfer.` に一意な接尾辞を足したもので、
/// Info.plist の `BGTaskSchedulerPermittedIdentifiers` にある
/// `jp.tentashiratori.ios-git.transfer.*` に対応する。GPU は要求しない。
///
/// GitKit の進捗コールバックは転送を中断できない。expiration handler は中断フラグを立て、
/// 呼び出しが戻ったところで `setTaskCompleted(success: false)` にする。
enum ContinuedGitTransfer {
    static let identifierPrefix = "jp.tentashiratori.ios-git.transfer."

    static func run(
        title: String,
        subtitle: String,
        onProgress: @escaping @Sendable (String) -> Void,
        operation: @escaping @Sendable (
            _ progress: @escaping @Sendable (String) -> Void,
            _ isCancelled: @escaping @Sendable () -> Bool
        ) throws -> Void
    ) async throws {
        let identifier = identifierPrefix + UUID().uuidString
        let cancellation = TransferCancellation()
        let bridge = TransferBridge()

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let registered = BGTaskScheduler.shared.register(
                forTaskWithIdentifier: identifier,
                using: nil
            ) { task in
                guard let continued = task as? BGContinuedProcessingTask else {
                    bridge.resume(continuation, throwing: ContinuedGitTransferError.unexpectedTask)
                    return
                }
                let adapter = TaskProgressAdapter(
                    task: continued,
                    title: title,
                    onProgress: onProgress
                )
                continued.expirationHandler = {
                    cancellation.cancel()
                }
                continued.progress.totalUnitCount = 100
                continued.progress.completedUnitCount = 0
                let isCancelled: @Sendable () -> Bool = {
                    cancellation.isCancelled()
                }
                let reportProgress: @Sendable (String) -> Void = { line in
                    adapter.consume(line)
                }
                do {
                    if isCancelled() {
                        continued.setTaskCompleted(success: false)
                        bridge.resume(continuation, throwing: CancellationError())
                        return
                    }
                    try operation(reportProgress, isCancelled)
                    if isCancelled() {
                        continued.setTaskCompleted(success: false)
                        bridge.resume(continuation, throwing: CancellationError())
                    } else {
                        continued.progress.completedUnitCount = continued.progress.totalUnitCount
                        continued.setTaskCompleted(success: true)
                        bridge.resume(continuation)
                    }
                } catch is CancellationError {
                    continued.setTaskCompleted(success: false)
                    bridge.resume(continuation, throwing: CancellationError())
                } catch {
                    continued.setTaskCompleted(success: false)
                    bridge.resume(continuation, throwing: error)
                }
            }

            guard registered else {
                bridge.resume(continuation, throwing: ContinuedGitTransferError.registrationFailed)
                return
            }

            let request = BGContinuedProcessingTaskRequest(
                identifier: identifier,
                title: title,
                subtitle: subtitle
            )
            do {
                try BGTaskScheduler.shared.submit(request)
            } catch {
                bridge.resume(continuation, throwing: error)
            }
        }
    }
}

enum ContinuedGitTransferError: Error, LocalizedError {
    case registrationFailed
    case unexpectedTask

    var errorDescription: String? {
        switch self {
        case .registrationFailed:
            return "バックグラウンド処理を登録できませんでした"
        case .unexpectedTask:
            return "バックグラウンド処理を開始できませんでした"
        }
    }
}

private final class TransferCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    func isCancelled() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }
}

private final class TransferBridge: @unchecked Sendable {
    private let lock = NSLock()
    private var resumed = false

    func resume(_ continuation: CheckedContinuation<Void, Error>) {
        lock.lock()
        if resumed {
            lock.unlock()
            return
        }
        resumed = true
        lock.unlock()
        continuation.resume()
    }

    func resume(_ continuation: CheckedContinuation<Void, Error>, throwing error: Error) {
        lock.lock()
        if resumed {
            lock.unlock()
            return
        }
        resumed = true
        lock.unlock()
        continuation.resume(throwing: error)
    }
}

private final class TaskProgressAdapter: @unchecked Sendable {
    private let task: BGContinuedProcessingTask
    private let title: String
    private let onProgress: @Sendable (String) -> Void
    private let lock = NSLock()

    init(
        task: BGContinuedProcessingTask,
        title: String,
        onProgress: @escaping @Sendable (String) -> Void
    ) {
        self.task = task
        self.title = title
        self.onProgress = onProgress
    }

    func consume(_ line: String) {
        let visible = TransferProgressParsing.displayText(line)
        lock.lock()
        let total = task.progress.totalUnitCount
        var next = task.progress.completedUnitCount + 1
        if let fraction = TransferProgressParsing.fractionCompleted(in: line) {
            let units = Int64((fraction * Double(total)).rounded(.down))
            if units > next {
                next = units
            }
        }
        if total > 1 {
            next = min(next, total - 1)
        }
        task.progress.completedUnitCount = next
        if !visible.isEmpty {
            task.updateTitle(title, subtitle: String(visible.prefix(80)))
        }
        lock.unlock()

        guard !visible.isEmpty else { return }
        onProgress(visible)
    }
}

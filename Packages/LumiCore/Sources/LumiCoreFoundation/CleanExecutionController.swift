import Foundation

/// 控制批量清理的暂停、继续与停止状态（支持 Swift 6 严格并发）。
public actor CleanExecutionController {
    private var paused: Bool = false
    private var cancelled: Bool = false
    private var resumeContinuations: [CheckedContinuation<Void, Never>] = []

    public init() {}

    public var isPaused: Bool { paused }
    public var isCancelled: Bool { cancelled }

    public func pause() {
        guard !cancelled else { return }
        paused = true
    }

    public func resume() {
        paused = false
        let waiting = resumeContinuations
        resumeContinuations.removeAll()
        for cont in waiting {
            cont.resume()
        }
    }

    public func cancel() {
        cancelled = true
        resume()
    }

    /// 如果当前处于暂停状态则挂起等待恢复；返回 `false` 表示已被取消。
    public func waitIfPaused() async -> Bool {
        if cancelled { return false }
        while paused && !cancelled {
            await withCheckedContinuation { continuation in
                resumeContinuations.append(continuation)
            }
        }
        return !cancelled
    }
}

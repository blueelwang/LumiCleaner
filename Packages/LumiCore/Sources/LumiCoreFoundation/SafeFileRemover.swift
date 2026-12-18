import Foundation

public enum RemovalMode: String, Codable, Sendable {
    case moveToTrash
    case permanentDelete
}

public enum SafeRemovalError: Error, LocalizedError, Sendable, Equatable {
    case blockedBySafetyPolicy(path: String, reason: PathRejectionReason)
    case itemNotFound(path: String)
    case privilegedExecutorUnavailable(path: String)
    case privilegedOperationFailed(String)
    case fileSystemError(path: String, message: String)

    public var errorDescription: String? {
        switch self {
        case let .blockedBySafetyPolicy(path, reason):
            return "安全保护拦截，拒绝删除 \(path)（原因：\(reason.rawValue)）"
        case let .itemNotFound(path):
            return "路径不存在或已被移除：\(path)"
        case let .privilegedExecutorUnavailable(path):
            return "需要管理员特权助手才能删除：\(path)"
        case let .privilegedOperationFailed(message):
            return "特权操作失败：\(message)"
        case let .fileSystemError(path, message):
            return "删除失败（\(path)）：\(message)"
        }
    }
}

public protocol TrashHandling: Sendable {
    func trashItem(at url: URL) throws
}

public struct FileManagerTrashHandler: TrashHandling {
    public init() {}

    public func trashItem(at url: URL) throws {
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
    }
}

public struct CleanItemFailure: Sendable, Equatable, Identifiable {
    public var id: String { item.id }
    public let item: CleanItem
    public let reason: String

    public init(item: CleanItem, reason: String) {
        self.item = item
        self.reason = reason
    }
}

public struct CleanBatchSummary: Sendable, Equatable {
    public let succeededItems: [CleanItem]
    public let failures: [CleanItemFailure]
    public let freedBytes: Int64

    public var succeededCount: Int { succeededItems.count }

    public init(
        succeededItems: [CleanItem],
        failures: [CleanItemFailure],
        freedBytes: Int64
    ) {
        self.succeededItems = succeededItems
        self.failures = failures
        self.freedBytes = freedBytes
    }
}

public struct SafeFileRemover: Sendable {
    public let validator: PathSafetyValidator
    public let privilegedExecutor: (any PrivilegedActionExecutor)?
    public let trashHandler: any TrashHandling

    public init(
        validator: PathSafetyValidator = PathSafetyValidator(),
        privilegedExecutor: (any PrivilegedActionExecutor)? = nil,
        trashHandler: any TrashHandling = FileManagerTrashHandler()
    ) {
        self.validator = validator
        self.privilegedExecutor = privilegedExecutor
        self.trashHandler = trashHandler
    }

    public func remove(
        items: [CleanItem],
        mode: RemovalMode = .moveToTrash,
        controller: CleanExecutionController? = nil,
        onProgress: (@Sendable (Int, Int, CleanItem) -> Void)? = nil
    ) async -> CleanBatchSummary {
        var succeeded: [CleanItem] = []
        var failures: [CleanItemFailure] = []
        var freedBytes: Int64 = 0

        for (index, item) in items.enumerated() {
            if Task.isCancelled {
                break
            }
            if let controller {
                let shouldContinue = await controller.waitIfPaused()
                if !shouldContinue {
                    break
                }
            }
            onProgress?(index, items.count, item)

            do {
                try await removeSingle(item: item, mode: mode)
                succeeded.append(item)
                freedBytes += max(0, item.sizeBytes)
            } catch {
                failures.append(CleanItemFailure(item: item, reason: error.localizedDescription))
            }
        }

        return CleanBatchSummary(
            succeededItems: succeeded,
            failures: failures,
            freedBytes: freedBytes
        )
    }

    public func removeSingle(item: CleanItem, mode: RemovalMode = .moveToTrash) async throws {
        let verdict = validator.validate(path: item.path)
        guard verdict.isAllowed else {
            throw SafeRemovalError.blockedBySafetyPolicy(
                path: item.path,
                reason: verdict.reason ?? .protectedSystemPath
            )
        }

        let fileURL = URL(fileURLWithPath: verdict.standardizedPath)
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            throw SafeRemovalError.itemNotFound(path: fileURL.path)
        }

        if item.requiresPrivilege {
            guard let privilegedExecutor else {
                throw SafeRemovalError.privilegedExecutorUnavailable(path: fileURL.path)
            }
            try await privilegedExecutor.removeItem(atPath: fileURL.path)
            return
        }

        do {
            switch mode {
            case .moveToTrash:
                try trashHandler.trashItem(at: fileURL)
            case .permanentDelete:
                try FileManager.default.removeItem(at: fileURL)
            }
        } catch {
            // If user-level removal hits permission denied and helper is available, fallback safely.
            let nsError = error as NSError
            if nsError.domain == NSCocoaErrorDomain &&
                (nsError.code == NSFileWriteNoPermissionError || nsError.code == NSFileReadNoPermissionError),
                let privilegedExecutor
            {
                try await privilegedExecutor.removeItem(atPath: fileURL.path)
                return
            }
            throw SafeRemovalError.fileSystemError(
                path: fileURL.path,
                message: error.localizedDescription
            )
        }
    }
}

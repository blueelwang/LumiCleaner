import Foundation
import LumiCoreFoundation
import ServiceManagement

/// 主 App 侧特权助手客户端：优先使用 SMAppService XPC（免密），若 XPC 未就绪/中断（如 Debug ad-hoc 签名）自动回退至 macOS 原生管理员认证弹窗。
public final class PrivilegedHelperClient: PrivilegedActionExecutor, @unchecked Sendable {
    public static let plistName = "com.lumicleaner.app.helper.plist"

    private let service: SMAppService
    private let validator: PathSafetyValidator

    public init() {
        self.service = SMAppService.daemon(plistName: Self.plistName)
        self.validator = PathSafetyValidator()
    }

    public func currentRegistrationStatus() -> HelperRegistrationStatus {
        switch service.status {
        case .enabled:
            return .enabled
        case .requiresApproval:
            return .requiresApproval
        case .notRegistered:
            return .notRegistered
        case .notFound:
            return .unavailable
        @unknown default:
            return .notRegistered
        }
    }

    public func registerHelper() throws {
        try service.register()
    }

    public func unregisterHelper() async throws {
        try await service.unregister()
    }

    public func removeItem(atPath path: String) async throws {
        let verdict = validator.validate(path: path)
        guard verdict.isAllowed else {
            throw SafeRemovalError.blockedBySafetyPolicy(
                path: path,
                reason: verdict.reason ?? .protectedSystemPath
            )
        }

        do {
            try await withHelperProxy { proxy, finish in
                proxy.removeItem(atPath: verdict.standardizedPath) { ok, errorMessage in
                    if ok {
                        finish(.success(()))
                    } else {
                        finish(.failure(SafeRemovalError.privilegedOperationFailed(errorMessage ?? "未知错误")))
                    }
                }
            }
        } catch {
            // Fallback to native macOS admin prompt when XPC helper is unavailable (e.g. ad-hoc Debug build).
            let quoted = shellQuote(verdict.standardizedPath)
            try runAdminShellCommand("/bin/rm -rf \(quoted)")
        }
    }

    public func unloadLaunchJob(label: String, plistPath: String?) async throws {
        let trimmedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedLabel.isEmpty, !trimmedLabel.lowercased().hasPrefix("com.apple.") else {
            throw SafeRemovalError.privilegedOperationFailed("拒绝卸载系统级 LaunchJob：\(label)")
        }

        do {
            try await withHelperProxy { proxy, finish in
                proxy.unloadLaunchJob(label: trimmedLabel, plistPath: plistPath) { ok, errorMessage in
                    if ok {
                        finish(.success(()))
                    } else {
                        finish(.failure(SafeRemovalError.privilegedOperationFailed(errorMessage ?? "未知错误")))
                    }
                }
            }
        } catch {
            if let plistPath, !plistPath.isEmpty {
                let standardized = URL(fileURLWithPath: plistPath).standardizedFileURL.path
                let allowedPrefix = standardized.hasPrefix("/Library/LaunchDaemons/")
                    || standardized.hasPrefix("/Library/LaunchAgents/")
                guard allowedPrefix, standardized.hasSuffix(".plist") else {
                    throw SafeRemovalError.privilegedOperationFailed("拒绝卸载非标准路径的 LaunchPlist：\(standardized)")
                }
                try runAdminShellCommand("/bin/launchctl bootout system \(shellQuote(standardized)) || true")
            } else {
                try runAdminShellCommand("/bin/launchctl bootout \(shellQuote("system/\(trimmedLabel)")) || true")
            }
        }
    }

    public func purgeInactiveMemory() async throws {
        do {
            try await withHelperProxy { proxy, finish in
                proxy.purgeInactiveMemory { ok, errorMessage in
                    if ok {
                        finish(.success(()))
                    } else {
                        finish(.failure(SafeRemovalError.privilegedOperationFailed(errorMessage ?? "未知错误")))
                    }
                }
            }
        } catch {
            // Fallback to native macOS admin authentication to run /usr/sbin/purge.
            try runAdminShellCommand("/usr/sbin/purge")
        }
    }

    private func runAdminShellCommand(_ shellCommand: String) throws {
        let escaped = shellCommand
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = "do shell script \"\(escaped)\" with administrator privileges"

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]

        let stderrPipe = Pipe()
        process.standardError = stderrPipe

        do {
            try process.run()
            process.waitUntilExit()
            if process.terminationStatus != 0 {
                let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                let errText = String(data: errData, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? "用户取消或管理员授权失败"
                throw SafeRemovalError.privilegedOperationFailed(errText)
            }
        } catch let error as SafeRemovalError {
            throw error
        } catch {
            throw SafeRemovalError.privilegedOperationFailed(error.localizedDescription)
        }
    }

    private func shellQuote(_ raw: String) -> String {
        "'" + raw.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private func withHelperProxy(
        _ call: @escaping @Sendable (LumiHelperXPCProtocol, @escaping @Sendable (Result<Void, Error>) -> Void) -> Void
    ) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let connection = NSXPCConnection(
                machServiceName: HelperConstants.machServiceName,
                options: .privileged
            )
            connection.remoteObjectInterface = NSXPCInterface(with: LumiHelperXPCProtocol.self)

            let gate = XPCCompletionGate(connection: connection, continuation: continuation)

            connection.interruptionHandler = {
                gate.complete(.failure(SafeRemovalError.privilegedOperationFailed("特权助手连接中断")))
            }
            connection.invalidationHandler = {
                gate.complete(.failure(SafeRemovalError.privilegedOperationFailed("特权助手未就绪")))
            }

            connection.resume()

            guard let proxy = connection.remoteObjectProxyWithErrorHandler({ error in
                gate.complete(.failure(SafeRemovalError.privilegedOperationFailed(error.localizedDescription)))
            }) as? LumiHelperXPCProtocol else {
                gate.complete(.failure(SafeRemovalError.privilegedOperationFailed("无法获取特权助手 XPC 代理")))
                return
            }

            call(proxy) { result in
                gate.complete(result)
            }
        }
    }
}

private final class XPCCompletionGate: @unchecked Sendable {
    private let lock = NSLock()
    private let connection: NSXPCConnection
    private var continuation: CheckedContinuation<Void, Error>?

    init(connection: NSXPCConnection, continuation: CheckedContinuation<Void, Error>) {
        self.connection = connection
        self.continuation = continuation
    }

    func complete(_ result: Result<Void, Error>) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()

        guard let pending else { return }
        connection.invalidate()
        pending.resume(with: result)
    }
}

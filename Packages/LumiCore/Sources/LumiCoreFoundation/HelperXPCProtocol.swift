import Foundation

/// 受控的 XPC 接口：仅允许固定原子操作，严禁暴露任意 Shell 命令执行能力。
@objc public protocol LumiHelperXPCProtocol {
    func ping(withReply reply: @escaping @Sendable (String) -> Void)
    func removeItem(atPath path: String, withReply reply: @escaping @Sendable (Bool, String?) -> Void)
    func unloadLaunchJob(
        label: String,
        plistPath: String?,
        withReply reply: @escaping @Sendable (Bool, String?) -> Void
    )
    func purgeInactiveMemory(withReply reply: @escaping @Sendable (Bool, String?) -> Void)
}

/// Swift 并发抽象层，用于解耦核心清理引擎与具体 XPC Helper 实现（便于测试与降级）。
public protocol PrivilegedActionExecutor: Sendable {
    func removeItem(atPath path: String) async throws
    func unloadLaunchJob(label: String, plistPath: String?) async throws
    func purgeInactiveMemory() async throws
}

public enum HelperConstants {
    public static let machServiceName = "com.lumicleaner.app.helper"
    public static let helperVersion = "1.0.0"
}

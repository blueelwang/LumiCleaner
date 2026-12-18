import Foundation
import LumiCoreFoundation

final class HelperToolListener: NSObject, NSXPCListenerDelegate, LumiHelperXPCProtocol, @unchecked Sendable {
    private let listener: NSXPCListener
    private let validator: PathSafetyValidator

    override init() {
        self.listener = NSXPCListener(machServiceName: HelperConstants.machServiceName)
        self.validator = PathSafetyValidator()
        super.init()
        self.listener.delegate = self
    }

    func run() {
        listener.resume()
        RunLoop.current.run()
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection newConnection: NSXPCConnection) -> Bool {
        guard ClientSignatureVerifier.isAuthorizedClient(pid: newConnection.processIdentifier) else {
            return false
        }

        newConnection.exportedInterface = NSXPCInterface(with: LumiHelperXPCProtocol.self)
        newConnection.exportedObject = self
        newConnection.resume()
        return true
    }

    func ping(withReply reply: @escaping @Sendable (String) -> Void) {
        reply(HelperConstants.helperVersion)
    }

    func removeItem(atPath path: String, withReply reply: @escaping @Sendable (Bool, String?) -> Void) {
        let verdict = validator.validate(path: path)
        guard verdict.isAllowed else {
            reply(false, "安全策略拒绝删除：\(verdict.reason?.rawValue ?? "protected")")
            return
        }

        do {
            if FileManager.default.fileExists(atPath: verdict.standardizedPath) {
                try FileManager.default.removeItem(atPath: verdict.standardizedPath)
            }
            reply(true, nil)
        } catch {
            reply(false, error.localizedDescription)
        }
    }

    func unloadLaunchJob(
        label: String,
        plistPath: String?,
        withReply reply: @escaping @Sendable (Bool, String?) -> Void
    ) {
        let trimmedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedLabel.isEmpty, !trimmedLabel.lowercased().hasPrefix("com.apple.") else {
            reply(false, "拒绝卸载非法或系统级 LaunchJob：\(label)")
            return
        }

        var args: [String] = ["bootout"]
        if let plistPath, !plistPath.isEmpty {
            let standardized = URL(fileURLWithPath: plistPath).standardizedFileURL.path
            let allowedPrefix = standardized.hasPrefix("/Library/LaunchDaemons/")
                || standardized.hasPrefix("/Library/LaunchAgents/")
            guard allowedPrefix, standardized.hasSuffix(".plist") else {
                reply(false, "拒绝卸载非标准路径的 LaunchPlist：\(standardized)")
                return
            }
            args.append(contentsOf: ["system", standardized])
        } else {
            args.append("system/\(trimmedLabel)")
        }

        let result = runFixedExecutable(path: "/bin/launchctl", arguments: args)
        reply(result.succeeded, result.errorMessage)
    }

    func purgeInactiveMemory(withReply reply: @escaping @Sendable (Bool, String?) -> Void) {
        let result = runFixedExecutable(path: "/usr/sbin/purge", arguments: [])
        reply(result.succeeded, result.errorMessage)
    }

    private func runFixedExecutable(path: String, arguments: [String]) -> (succeeded: Bool, errorMessage: String?) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments

        let stderrPipe = Pipe()
        process.standardError = stderrPipe

        do {
            try process.run()
            process.waitUntilExit()
            if process.terminationStatus == 0 {
                return (true, nil)
            }
            let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (false, errText?.isEmpty == false ? errText : "Exit code \(process.terminationStatus)")
        } catch {
            return (false, error.localizedDescription)
        }
    }
}

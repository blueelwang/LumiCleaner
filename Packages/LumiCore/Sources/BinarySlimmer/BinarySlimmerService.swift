import AppKit
import AppUninstaller
import Foundation
import LumiCoreFoundation

public struct SlimmingCandidate: Identifiable, Sendable, Equatable {
    public var id: String { app.bundlePath }
    public let app: InstalledApp
    public let universalBinaryPaths: [String]
    public let architectures: [CPUArchitecture]
    public let currentTotalBytes: Int64
    public let estimatedSavingsBytes: Int64

    public var savingsRatio: Double {
        guard currentTotalBytes > 0 else { return 0 }
        return min(1.0, Double(estimatedSavingsBytes) / Double(currentTotalBytes))
    }

    public func toCleanItem() -> CleanItem {
        CleanItem(
            id: app.bundlePath,
            path: app.bundlePath,
            displayName: "\(app.name) 架构瘦身",
            category: .binarySlimming,
            safetyLevel: .reviewL2,
            sizeBytes: estimatedSavingsBytes,
            fileCount: universalBinaryPaths.count,
            lastUsedAt: app.lastUsedAt,
            requiresPrivilege: false,
            ownerAppName: app.name,
            ownerBundleID: app.bundleID,
            defaultSelected: false
        )
    }
}

public enum BinarySlimmingError: Error, LocalizedError, Sendable {
    case appCurrentlyRunning(String)
    case prohibitedApplication(String)
    case appManagementPermissionRequired(String)
    case insufficientWritePermission(String)
    case lipoFailed(String)
    case codesignFailed(String)

    public var errorDescription: String? {
        switch self {
        case let .appCurrentlyRunning(name):
            return "「\(name)」正在运行，请先退出后再执行瘦身"
        case let .prohibitedApplication(reason):
            return "安全策略禁止瘦身：\(reason)"
        case let .appManagementPermissionRequired(name):
            return "macOS 系统拦截了对「\(name)」的修改（Operation not permitted）。请在「系统设置 → 隐私与安全性 → App 管理」中允许 LumiCleaner 后重试。"
        case let .insufficientWritePermission(name):
            return "无权修改「\(name)」内部文件（该应用归属 root 或受系统只读保护，请确认文件权限后再试）"
        case let .lipoFailed(detail):
            return "架构裁剪失败（已自动回滚原文件）：\(detail)"
        case let .codesignFailed(detail):
            return "ad-hoc 重签名失败（已自动回滚原文件）：\(detail)"
        }
    }
}

public struct BinarySlimmerService: Sendable {
    private let parser: MachOHeaderParser
    private let recordStore: SlimmingRecordStore?
    private let hostArch: CPUArchitecture

    /// 高风险强签名自检或 Rosetta 插件依赖黑名单（前缀匹配）。
    private static let highRiskBundlePrefixes: [String] = [
        "com.apple.",
        "com.adobe.",
        "com.parallels.",
        "com.vmware.",
        "com.docker.",
        "com.lumicleaner."
    ]

    public init(
        parser: MachOHeaderParser = MachOHeaderParser(),
        recordStore: SlimmingRecordStore? = nil,
        hostArch: CPUArchitecture = .currentHost
    ) {
        self.parser = parser
        self.recordStore = recordStore
        self.hostArch = hostArch
    }

    public func scanCandidates(from apps: [InstalledApp]) async -> [SlimmingCandidate] {
        var candidates: [SlimmingCandidate] = []

        for app in apps {
            if Task.isCancelled { break }
            // 1. Hard-block App Store apps, SIP system apps, and high-risk blacklist.
            if isProhibited(app: app) {
                continue
            }

            // 2. Skip if this exact version was already slimmed previously.
            if let recordStore,
               await recordStore.isAlreadySlimmed(
                   bundleID: app.bundleID,
                   shortVersion: app.version,
                   buildVersion: app.buildVersion
               )
            {
                continue
            }

            // 3. Inspect Mach-O files inside Contents/{MacOS,Frameworks,Helpers,PlugIns}.
            let inspection = inspectAppBundle(atPath: app.bundlePath)
            guard !inspection.universalPaths.isEmpty, inspection.removableBytes > 0 else {
                // Already single-architecture -> never prompt.
                continue
            }

            candidates.append(
                SlimmingCandidate(
                    app: app,
                    universalBinaryPaths: inspection.universalPaths,
                    architectures: Array(inspection.architectures).sorted { $0.rawValue < $1.rawValue },
                    currentTotalBytes: max(app.bundleSizeBytes, inspection.removableBytes),
                    estimatedSavingsBytes: inspection.removableBytes
                )
            )
        }

        return candidates.sorted { $0.estimatedSavingsBytes > $1.estimatedSavingsBytes }
    }

    public func slim(candidate: SlimmingCandidate) async throws -> SlimmingRecord {
        if isProhibited(app: candidate.app) {
            throw BinarySlimmingError.prohibitedApplication("系统应用、Mac App Store 应用或受保护高风险软件不允许瘦身")
        }

        let isRunning = await MainActor.run {
            !NSRunningApplication.runningApplications(withBundleIdentifier: candidate.app.bundleID).isEmpty
        }
        if isRunning {
            throw BinarySlimmingError.appCurrentlyRunning(candidate.app.name)
        }

        let fm = FileManager.default
        let needsAdminElevation = candidate.universalBinaryPaths.contains { binaryPath in
            let parentPath = URL(fileURLWithPath: binaryPath).deletingLastPathComponent().path
            return !fm.isWritableFile(atPath: binaryPath) || !fm.isWritableFile(atPath: parentPath)
        }

        let backupRoot = fm.temporaryDirectory
            .appendingPathComponent("LumiCleaner-SlimBackup-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: backupRoot, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: backupRoot) }

        var backups: [(original: URL, backup: URL, thinned: URL)] = []

        do {
            // 1. Prepare all thinned binaries in our writable temp directory first (no sudo needed for reading & lipo).
            for (index, binaryPath) in candidate.universalBinaryPaths.enumerated() {
                let originalURL = URL(fileURLWithPath: binaryPath)
                let backupURL = backupRoot.appendingPathComponent("\(index)-\(originalURL.lastPathComponent)")
                let thinnedURL = backupRoot.appendingPathComponent("\(index)-thinned")

                try fm.copyItem(at: originalURL, to: backupURL)

                var lipoResult = runTool(
                    path: "/usr/bin/lipo",
                    arguments: ["-thin", hostArch.rawValue, originalURL.path, "-output", thinnedURL.path]
                )
                if !lipoResult.succeeded {
                    let removeArch = hostArch == .arm64 ? "x86_64" : "arm64"
                    lipoResult = runTool(
                        path: "/usr/bin/lipo",
                        arguments: ["-remove", removeArch, originalURL.path, "-output", thinnedURL.path]
                    )
                }
                guard lipoResult.succeeded else {
                    throw BinarySlimmingError.lipoFailed(lipoResult.error ?? "lipo failed")
                }

                backups.append((originalURL, backupURL, thinnedURL))
            }

            // 2. Replace original binaries and re-sign; fallback to macOS admin authorization if App Management / root blocks direct write.
            if needsAdminElevation {
                try replaceAndResignWithAdminPrivileges(
                    entries: backups,
                    appBundlePath: candidate.app.bundlePath
                )
            } else {
                do {
                    try replaceAndResignDirectly(
                        entries: backups,
                        appBundlePath: candidate.app.bundlePath
                    )
                } catch {
                    if isPermissionDeniedError(error) {
                        // Rollback any partial direct changes before retrying with admin elevation.
                        restoreDirectBackups(backups)
                        try replaceAndResignWithAdminPrivileges(
                            entries: backups,
                            appBundlePath: candidate.app.bundlePath
                        )
                    } else {
                        throw error
                    }
                }
            }

            let record = SlimmingRecord(
                bundleID: candidate.app.bundleID,
                appName: candidate.app.name,
                shortVersion: candidate.app.version,
                buildVersion: candidate.app.buildVersion,
                savedBytes: candidate.estimatedSavingsBytes
            )
            if let recordStore {
                await recordStore.save(record: record)
            }
            return record
        } catch {
            restoreDirectBackups(backups)
            throw error
        }
    }

    private func replaceAndResignDirectly(
        entries: [(original: URL, backup: URL, thinned: URL)],
        appBundlePath: String
    ) throws {
        let fm = FileManager.default
        let entitlementsURL = extractEntitlementsToTemp(appBundlePath: appBundlePath)
        defer {
            if let entitlementsURL { try? fm.removeItem(at: entitlementsURL) }
        }

        for entry in entries {
            let attrs = try? fm.attributesOfItem(atPath: entry.original.path)
            try fm.removeItem(at: entry.original)
            try fm.copyItem(at: entry.thinned, to: entry.original)
            if let posix = attrs?[.posixPermissions] {
                try? fm.setAttributes([.posixPermissions: posix], ofItemAtPath: entry.original.path)
            }
        }

        // Remove quarantine attribute so Gatekeeper does not treat valid ad-hoc re-signed apps as "damaged".
        _ = runTool(path: "/usr/bin/xattr", arguments: ["-dr", "com.apple.quarantine", appBundlePath])

        // Re-sign from deepest nested binaries outward.
        let sortedByDepth = entries.sorted { $0.original.pathComponents.count > $1.original.pathComponents.count }
        for entry in sortedByDepth {
            _ = runTool(
                path: "/usr/bin/codesign",
                arguments: ["--force", "--sign", "-", entry.original.path]
            )
        }

        var signResult: (succeeded: Bool, error: String?) = (false, nil)
        if let entitlementsURL {
            signResult = runTool(
                path: "/usr/bin/codesign",
                arguments: ["--force", "--deep", "--sign", "-", "--entitlements", entitlementsURL.path, appBundlePath]
            )
        }
        if !signResult.succeeded {
            signResult = runTool(
                path: "/usr/bin/codesign",
                arguments: ["--force", "--deep", "--sign", "-", appBundlePath]
            )
        }
        if !signResult.succeeded {
            signResult = runTool(
                path: "/usr/bin/codesign",
                arguments: ["--force", "--sign", "-", appBundlePath]
            )
        }
        guard signResult.succeeded else {
            throw BinarySlimmingError.codesignFailed(signResult.error ?? "codesign failed")
        }

        // Verify signature integrity; if verification fails, trigger automatic rollback.
        let verifyResult = runTool(
            path: "/usr/bin/codesign",
            arguments: ["--verify", "--deep", "--strict", appBundlePath]
        )
        if !verifyResult.succeeded {
            let shallowVerify = runTool(path: "/usr/bin/codesign", arguments: ["--verify", appBundlePath])
            guard shallowVerify.succeeded else {
                throw BinarySlimmingError.codesignFailed("重签后完整性校验未通过：\(verifyResult.error ?? "")")
            }
        }
    }

    private func replaceAndResignWithAdminPrivileges(
        entries: [(original: URL, backup: URL, thinned: URL)],
        appBundlePath: String
    ) throws {
        let entitlementsURL = extractEntitlementsToTemp(appBundlePath: appBundlePath)
        defer {
            if let entitlementsURL { try? FileManager.default.removeItem(at: entitlementsURL) }
        }

        var commands: [String] = ["set -e"]
        let sortedByDepth = entries.sorted { $0.original.pathComponents.count > $1.original.pathComponents.count }
        for entry in sortedByDepth {
            let src = shellQuote(entry.thinned.path)
            let dst = shellQuote(entry.original.path)
            commands.append("/bin/cp -f \(src) \(dst)")
            commands.append("/bin/chmod +x \(dst)")
            commands.append("/usr/bin/codesign --force --sign - \(dst) || true")
        }

        let bundle = shellQuote(appBundlePath)
        // Clear com.apple.quarantine so Gatekeeper won't report "App is damaged" after ad-hoc re-signing.
        commands.append("(/usr/bin/xattr -dr com.apple.quarantine \(bundle) || true)")

        if let entitlementsURL {
            let ent = shellQuote(entitlementsURL.path)
            commands.append(
                "(/usr/bin/codesign --force --deep --sign - --entitlements \(ent) \(bundle) || /usr/bin/codesign --force --deep --sign - \(bundle) || /usr/bin/codesign --force --sign - \(bundle))"
            )
        } else {
            commands.append(
                "(/usr/bin/codesign --force --deep --sign - \(bundle) || /usr/bin/codesign --force --sign - \(bundle))"
            )
        }

        // Verify signature before accepting; if verification fails, restore backups inside admin script!
        let verifyCmd = "(/usr/bin/codesign --verify --deep --strict \(bundle) || /usr/bin/codesign --verify \(bundle))"
        var rollbackParts: [String] = []
        for entry in entries {
            rollbackParts.append("/bin/cp -f \(shellQuote(entry.backup.path)) \(shellQuote(entry.original.path))")
        }
        let rollbackCmd = rollbackParts.joined(separator: "; ")
        commands.append("(\(verifyCmd) || (\(rollbackCmd); exit 1))")

        let shellScript = commands.joined(separator: " && ")
        let escapedForAppleScript = shellScript
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let appleScript = "do shell script \"\(escapedForAppleScript)\" with administrator privileges"

        let result = runTool(path: "/usr/bin/osascript", arguments: ["-e", appleScript])
        guard result.succeeded else {
            let appName = URL(fileURLWithPath: appBundlePath).deletingPathExtension().lastPathComponent
            let detail = result.error ?? "管理员授权失败或已取消"
            if detail.localizedCaseInsensitiveContains("Operation not permitted") {
                throw BinarySlimmingError.appManagementPermissionRequired(appName)
            }
            let shortDetail = String(detail.prefix(160))
            throw BinarySlimmingError.insufficientWritePermission("\(appName)（\(shortDetail)）")
        }
    }

    /// Extracts original app entitlements (e.g. Electron JIT/unsigned-memory) so ad-hoc re-signing preserves them.
    private func extractEntitlementsToTemp(appBundlePath: String) -> URL? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        process.arguments = ["-d", "--entitlements", ":-", appBundlePath]
        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            let data = stdout.fileHandleForReading.readDataToEndOfFile()
            guard !data.isEmpty,
                  let xmlString = String(data: data, encoding: .utf8),
                  xmlString.contains("<plist")
            else { return nil }
            // Strip restricted provisioning-only keys that cannot be used with ad-hoc signing.
            if xmlString.contains("com.apple.developer.") || xmlString.contains("keychain-access-groups") {
                return nil
            }
            let tempFile = FileManager.default.temporaryDirectory
                .appendingPathComponent("lumi-ent-\(UUID().uuidString).plist")
            try data.write(to: tempFile)
            return tempFile
        } catch {
            return nil
        }
    }

    private func restoreDirectBackups(_ entries: [(original: URL, backup: URL, thinned: URL)]) {
        let fm = FileManager.default
        for entry in entries where fm.fileExists(atPath: entry.backup.path) {
            if fm.isWritableFile(atPath: entry.original.deletingLastPathComponent().path) {
                try? fm.removeItem(at: entry.original)
                try? fm.copyItem(at: entry.backup, to: entry.original)
            }
        }
    }

    private func isPermissionDeniedError(_ error: Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain &&
            (nsError.code == NSFileWriteNoPermissionError || nsError.code == NSFileReadNoPermissionError) {
            return true
        }
        if nsError.domain == NSPOSIXErrorDomain && (nsError.code == Int(EACCES) || nsError.code == Int(EPERM)) {
            return true
        }
        let msg = error.localizedDescription.lowercased()
        return msg.contains("permission") || msg.contains("许可") || msg.contains("operation not permitted")
    }

    private func shellQuote(_ raw: String) -> String {
        "'" + raw.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private func isProhibited(app: InstalledApp) -> Bool {
        if app.installSource == .appStore {
            return true
        }
        if app.bundlePath.hasPrefix("/System/") {
            return true
        }
        let receiptPath = URL(fileURLWithPath: app.bundlePath)
            .appendingPathComponent("Contents/_MASReceipt/receipt").path
        if FileManager.default.fileExists(atPath: receiptPath) {
            return true
        }
        let lowerBundle = app.bundleID.lowercased()
        for prefix in Self.highRiskBundlePrefixes {
            if lowerBundle.hasPrefix(prefix) {
                return true
            }
        }
        return false
    }

    private func inspectAppBundle(atPath bundlePath: String) -> (
        universalPaths: [String],
        architectures: Set<CPUArchitecture>,
        removableBytes: Int64
    ) {
        let fm = FileManager.default
        let contentsURL = URL(fileURLWithPath: bundlePath).appendingPathComponent("Contents")
        let scanSubdirs = ["MacOS", "Frameworks", "Helpers", "PlugIns", "Library"]

        var universalPaths: [String] = []
        var archSet: Set<CPUArchitecture> = []
        var totalRemovable: UInt64 = 0

        for subdir in scanSubdirs {
            let dirURL = contentsURL.appendingPathComponent(subdir)
            guard fm.fileExists(atPath: dirURL.path) else { continue }
            guard let enumerator = fm.enumerator(
                at: dirURL,
                includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
                options: [],
                errorHandler: { _, _ in true }
            ) else { continue }

            while let object = enumerator.nextObject() {
                guard let fileURL = object as? URL,
                      let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                      values.isSymbolicLink != true,
                      values.isRegularFile == true
                else { continue }

                guard let info = parser.inspect(fileURL: fileURL) else { continue }
                let removable = info.removableBytes(keeping: hostArch)
                if removable > 0 {
                    universalPaths.append(fileURL.path)
                    archSet.formUnion(info.architectures)
                    totalRemovable += removable
                }
            }
        }

        return (universalPaths, archSet, Int64(totalRemovable))
    }

    private func runTool(path: String, arguments: [String]) -> (succeeded: Bool, error: String?) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let stderr = Pipe()
        process.standardError = stderr
        do {
            try process.run()
            process.waitUntilExit()
            if process.terminationStatus == 0 {
                return (true, nil)
            }
            let data = stderr.fileHandleForReading.readDataToEndOfFile()
            let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (false, text?.isEmpty == false ? text : "exit \(process.terminationStatus)")
        } catch {
            return (false, error.localizedDescription)
        }
    }
}

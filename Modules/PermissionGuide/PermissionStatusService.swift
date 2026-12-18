import AppKit
import Foundation
import Observation
import ServiceManagement
import SwiftUI

public enum HelperRegistrationStatus: String, Sendable {
    case enabled = "已授权"
    case requiresApproval = "待系统设置允许"
    case notRegistered = "未安装"
    case unavailable = "开发调试未签名"
}

@MainActor
@Observable
public final class PermissionStatusService {
    public private(set) var hasFullDiskAccess: Bool = false
    public private(set) var helperStatus: HelperRegistrationStatus = .notRegistered
    public private(set) var lastErrorMessage: String?

    private let helperClient: PrivilegedHelperClient
    private var pollingTask: Task<Void, Never>?

    public init(helperClient: PrivilegedHelperClient) {
        self.helperClient = helperClient
        refreshAll()
    }

    public var overallStatusColor: Color {
        if hasFullDiskAccess && helperStatus == .enabled {
            return .green
        }
        if hasFullDiskAccess {
            return .blue
        }
        return .orange
    }

    public var summaryText: String {
        if hasFullDiskAccess && helperStatus == .enabled {
            return "核心权限已全部就绪"
        }
        if hasFullDiskAccess {
            return "磁盘权限已就绪 · 助手待授权"
        }
        return "待授予完整磁盘访问权限"
    }

    public func refreshAll() {
        hasFullDiskAccess = detectFullDiskAccess()
        helperStatus = helperClient.currentRegistrationStatus()
    }

    public func startPolling(intervalSeconds: TimeInterval = 1.5) {
        stopPolling()
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(intervalSeconds * 1_000_000_000))
                guard let self, !Task.isCancelled else { break }
                self.refreshAll()
            }
        }
    }

    public func stopPolling() {
        pollingTask?.cancel()
        pollingTask = nil
    }

    public func openFullDiskAccessSettings() {
        // Issue real open()/opendir() probes first so macOS TCC records this app when eligible.
        hasFullDiskAccess = detectFullDiskAccess()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    public func revealCurrentAppInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }

    public func copyCurrentAppPathToPasteboard() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(currentAppBundlePath, forType: .string)
    }

    public var currentAppBundleURL: URL {
        Bundle.main.bundleURL
    }

    public var currentAppBundlePath: String {
        Bundle.main.bundleURL.path
    }

    public func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    public func openAppManagementSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AppBundles") {
            NSWorkspace.shared.open(url)
        }
    }

    public func registerPrivilegedHelper() {
        lastErrorMessage = nil
        do {
            try helperClient.registerHelper()
            refreshAll()
        } catch {
            lastErrorMessage = error.localizedDescription
            refreshAll()
        }
    }

    /// Directly probes TCC-protected files/directories (without `isReadableFile` pre-checks)
    /// so real `open()` / `opendir()` syscalls reach TCC and accurately detect Full Disk Access.
    private func detectFullDiskAccess() -> Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let fileProbePaths = [
            "\(home)/Library/Application Support/com.apple.TCC/TCC.db",
            "/Library/Application Support/com.apple.TCC/TCC.db",
            "\(home)/Library/Safari/Bookmarks.plist",
            "\(home)/Library/Safari/CloudTabs.db"
        ]

        for path in fileProbePaths {
            let fd = Darwin.open(path, O_RDONLY)
            if fd >= 0 {
                Darwin.close(fd)
                return true
            }
        }

        let directoryProbePaths = [
            "\(home)/Library/Safari",
            "\(home)/Library/Mail"
        ]

        for path in directoryProbePaths {
            if (try? FileManager.default.contentsOfDirectory(atPath: path)) != nil {
                return true
            }
        }

        return false
    }
}

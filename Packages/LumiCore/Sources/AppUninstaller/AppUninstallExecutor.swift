import AppKit
import Foundation
import LumiCoreFoundation

public struct AppUninstallExecutor: Sendable {
    private let remover: SafeFileRemover
    private let privilegedExecutor: (any PrivilegedActionExecutor)?

    public init(
        remover: SafeFileRemover = SafeFileRemover(),
        privilegedExecutor: (any PrivilegedActionExecutor)? = nil
    ) {
        self.remover = remover
        self.privilegedExecutor = privilegedExecutor
    }

    public func uninstall(
        app: InstalledApp,
        selectedItems: [CleanItem],
        mode: RemovalMode = .moveToTrash,
        syncHomebrewUninstall: Bool = true,
        onProgress: (@Sendable (Int, Int, CleanItem) -> Void)? = nil
    ) async -> CleanBatchSummary {
        // 1. Gracefully terminate running instances of the target app first.
        await terminateRunningAppIfNeeded(bundleID: app.bundleID)

        // 2. Unload any selected LaunchAgents / LaunchDaemons before removing files.
        for item in selectedItems where item.path.hasSuffix(".plist") {
            if item.path.contains("/LaunchDaemons/") || item.path.hasPrefix("/Library/LaunchAgents/") {
                let label = URL(fileURLWithPath: item.path).deletingPathExtension().lastPathComponent
                try? await privilegedExecutor?.unloadLaunchJob(label: label, plistPath: item.path)
            } else if item.path.contains("/Library/LaunchAgents/") {
                unloadUserLaunchAgent(plistPath: item.path)
            }
        }

        // 3. Optionally sync Homebrew Cask metadata before cleaning remaining leftovers.
        var itemsToRemove = selectedItems
        if syncHomebrewUninstall,
           app.installSource == .homebrew,
           let caskToken = app.homebrewCaskToken,
           !caskToken.isEmpty
        {
            if runHomebrewUninstall(caskToken: caskToken) {
                // If brew already removed the .app bundle, exclude missing bundle to avoid false failure.
                itemsToRemove = itemsToRemove.filter { item in
                    if item.path == app.bundlePath {
                        return FileManager.default.fileExists(atPath: item.path)
                    }
                    return true
                }
            }
        }

        // 4. Remove all remaining selected items via SafeFileRemover.
        return await remover.remove(items: itemsToRemove, mode: mode, onProgress: onProgress)
    }

    @MainActor
    private func terminateRunningAppIfNeeded(bundleID: String) async {
        guard !bundleID.isEmpty, !bundleID.hasPrefix("unknown.") else { return }
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        guard !running.isEmpty else { return }
        for instance in running {
            instance.terminate()
        }
        try? await Task.sleep(nanoseconds: 500_000_000)
    }

    private func unloadUserLaunchAgent(plistPath: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        let uid = getuid()
        process.arguments = ["bootout", "gui/\(uid)", plistPath]
        try? process.run()
        process.waitUntilExit()
    }

    private func runHomebrewUninstall(caskToken: String) -> Bool {
        let brewPaths = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"]
        guard let brewExecutable = brewPaths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            return false
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: brewExecutable)
        process.arguments = ["uninstall", "--cask", caskToken]
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }
}

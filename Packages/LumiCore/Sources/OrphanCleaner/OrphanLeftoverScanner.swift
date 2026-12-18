import AppUninstaller
import Foundation
import LumiCoreFoundation

public struct OrphanLeftoverScanner: Sendable {
    public let homeDirectory: String
    public let includeSystemLibrary: Bool
    private let validator: PathSafetyValidator
    private let fileScanner: FileScanner

    private static let userScanDirs: [String] = [
        "Library/Application Support",
        "Library/Caches",
        "Library/Containers",
        "Library/Preferences",
        "Library/Logs",
        "Library/Saved Application State",
        "Library/HTTPStorages",
        "Library/LaunchAgents"
    ]

    private static let systemScanDirs: [String] = [
        "/Library/Application Support",
        "/Library/Caches",
        "/Library/LaunchAgents",
        "/Library/LaunchDaemons"
    ]

    /// 常见系统组件、开发运行时与 CLI 工具白名单（绝不误判为孤儿残留）。
    private static let builtInSafeEntryNames: Set<String> = [
        "apple", "addressbook", "appstore", "assistant", "callhistorydb", "callhistorytransactions",
        "cloudkit", "clouddocs", "contacts", "coredata", "crashreporter", "dock", "fileprovider",
        "icloud", "knowledge", "locationd", "mail", "messages", "mobiledevice", "mobilesync",
        "notifications", "passkit", "preview", "quicklook", "safari", "siri", "spotlight", "syncservices",
        "homebrew", "pip", "go-build", "node-gyp", "npm", "pnpm", "yarn", "cargo", "rustup",
        "jetbrains", "google", "mozilla", "microsoft", "adobe", "docker", "com.docker.docker",
        "lumicleaner", "com.lumicleaner.app", "google-chrome", "chromium", "webkit", "geoservices"
    ]

    public init(
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path,
        includeSystemLibrary: Bool = true,
        fileScanner: FileScanner = FileScanner()
    ) {
        self.homeDirectory = URL(fileURLWithPath: homeDirectory).standardizedFileURL.path
        self.includeSystemLibrary = includeSystemLibrary
        self.validator = PathSafetyValidator(homeDirectory: self.homeDirectory)
        self.fileScanner = fileScanner
    }

    public func scanOrphans(installedApps: [InstalledApp]) async -> [CleanItem] {
        let fm = FileManager.default
        let installedTokens = buildInstalledTokenSet(from: installedApps)

        var roots: [(path: String, privileged: Bool)] = Self.userScanDirs.map {
            ("\(homeDirectory)/\($0)", false)
        }
        if includeSystemLibrary {
            roots.append(contentsOf: Self.systemScanDirs.map { ($0, true) })
        }

        var candidates: [(url: URL, privileged: Bool, isSafeCache: Bool)] = []
        var seen: Set<String> = []

        for root in roots {
            guard let entries = try? fm.contentsOfDirectory(atPath: root.path) else { continue }
            for entry in entries where !entry.hasPrefix(".") {
                let lower = entry.lowercased()
                if shouldSkipEntry(lower: lower, installedTokens: installedTokens) {
                    continue
                }

                let fullURL = URL(fileURLWithPath: root.path).appendingPathComponent(entry)
                let verdict = validator.validate(path: fullURL.path)
                guard verdict.isAllowed else { continue }

                if seen.insert(verdict.standardizedPath).inserted {
                    let isSafeCache = root.path.contains("/Caches")
                        || root.path.contains("/Logs")
                        || root.path.contains("/Saved Application State")
                        || root.path.contains("/HTTPStorages")
                    candidates.append((URL(fileURLWithPath: verdict.standardizedPath), root.privileged, isSafeCache))
                }
            }
        }

        guard !candidates.isEmpty else { return [] }
        let statsMap = await fileScanner.measureBatch(urls: candidates.map(\.url), maxConcurrency: 6)

        return candidates.compactMap { candidate in
            let stats = statsMap[candidate.url] ?? DirectoryStats(totalBytes: 0, fileCount: 1)
            guard stats.totalBytes > 0 else { return nil }
            let values = try? candidate.url.resourceValues(forKeys: [.contentModificationDateKey])
            return CleanItem(
                id: candidate.url.path,
                path: candidate.url.path,
                displayName: candidate.url.lastPathComponent,
                category: .orphanLeftover,
                safetyLevel: candidate.isSafeCache ? .safeL1 : .reviewL2,
                sizeBytes: stats.totalBytes,
                fileCount: max(1, stats.fileCount),
                lastModifiedAt: values?.contentModificationDate,
                requiresPrivilege: candidate.privileged,
                ownerAppName: inferDisplayAppName(from: candidate.url.lastPathComponent),
                defaultSelected: candidate.isSafeCache
            )
        }
        .sorted { $0.sizeBytes > $1.sizeBytes }
    }

    private func buildInstalledTokenSet(from apps: [InstalledApp]) -> Set<String> {
        var tokens: Set<String> = []
        for app in apps {
            let bundle = app.bundleID.lowercased()
            if !bundle.isEmpty && !bundle.hasPrefix("unknown.") {
                tokens.insert(bundle)
                let parts = bundle.split(separator: ".").map(String.init)
                if parts.count >= 2 {
                    tokens.insert(parts[1])
                }
                if let last = parts.last, last.count >= 3 {
                    tokens.insert(last)
                }
            }
            let name = app.name.lowercased()
            if name.count >= 3 {
                tokens.insert(name)
                tokens.insert(name.replacingOccurrences(of: " ", with: ""))
            }
            let stem = URL(fileURLWithPath: app.bundlePath).deletingPathExtension().lastPathComponent.lowercased()
            if stem.count >= 3 {
                tokens.insert(stem)
                tokens.insert(stem.replacingOccurrences(of: " ", with: ""))
            }
            if let cask = app.homebrewCaskToken?.lowercased(), cask.count >= 3 {
                tokens.insert(cask)
            }
        }
        return tokens
    }

    private func shouldSkipEntry(lower: String, installedTokens: Set<String>) -> Bool {
        if lower.hasPrefix("com.apple.") || lower.hasPrefix("group.com.apple.") || lower.hasPrefix("system.") {
            return true
        }
        if lower.contains("shipit") || lower.hasSuffix(".updater") {
            // Handled explicitly by UpdaterResidueScanner to avoid duplicate items.
            return true
        }

        let normalizedStem = lower
            .replacingOccurrences(of: ".plist", with: "")
            .replacingOccurrences(of: ".savedstate", with: "")

        if Self.builtInSafeEntryNames.contains(normalizedStem) {
            return true
        }
        for safe in Self.builtInSafeEntryNames where safe.count >= 5 {
            if normalizedStem == safe || normalizedStem.hasPrefix("\(safe).") || normalizedStem.hasPrefix("\(safe)-") {
                return true
            }
        }

        if installedTokens.contains(normalizedStem) {
            return true
        }
        for token in installedTokens where token.count >= 4 {
            if normalizedStem == token
                || normalizedStem.hasPrefix("\(token).")
                || normalizedStem.hasPrefix("\(token)-")
                || normalizedStem.hasPrefix("\(token)_")
                || normalizedStem.hasSuffix(".\(token)")
                || normalizedStem.contains(token)
            {
                return true
            }
        }
        return false
    }

    private func inferDisplayAppName(from entryName: String) -> String {
        let stripped = entryName
            .replacingOccurrences(of: ".plist", with: "")
            .replacingOccurrences(of: ".savedState", with: "")
        let parts = stripped.split(separator: ".")
        if parts.count >= 3, let last = parts.last {
            return String(last)
        }
        return stripped
    }
}

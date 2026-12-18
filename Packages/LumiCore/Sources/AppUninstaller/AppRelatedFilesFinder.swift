import Foundation
import LumiCoreFoundation

public struct AppRelatedFilesFinder: Sendable {
    public let homeDirectory: String
    public let includeSystemLibrary: Bool
    private let validator: PathSafetyValidator
    private let scanner: FileScanner

    private static let userLibrarySubdirs: [String] = [
        "Library/Application Support",
        "Library/Caches",
        "Library/Preferences",
        "Library/Containers",
        "Library/Group Containers",
        "Library/Logs",
        "Library/Saved Application State",
        "Library/WebKit",
        "Library/HTTPStorages",
        "Library/LaunchAgents"
    ]

    private static let systemLibrarySubdirs: [String] = [
        "/Library/Application Support",
        "/Library/Caches",
        "/Library/Preferences",
        "/Library/LaunchAgents",
        "/Library/LaunchDaemons"
    ]

    public init(
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path,
        includeSystemLibrary: Bool = true,
        fileScanner: FileScanner = FileScanner()
    ) {
        self.homeDirectory = URL(fileURLWithPath: homeDirectory).standardizedFileURL.path
        self.includeSystemLibrary = includeSystemLibrary
        self.validator = PathSafetyValidator(homeDirectory: self.homeDirectory)
        self.scanner = fileScanner
    }

    public func findRelatedItems(for app: InstalledApp) async -> [CleanItem] {
        let fm = FileManager.default
        let matchKeys = buildMatchKeys(for: app)
        guard !matchKeys.isEmpty else { return [] }

        var searchRoots: [(path: String, privileged: Bool)] = Self.userLibrarySubdirs.map {
            ("\(homeDirectory)/\($0)", false)
        }
        if includeSystemLibrary {
            searchRoots.append(contentsOf: Self.systemLibrarySubdirs.map { ($0, true) })
        }

        var candidateURLs: [(url: URL, privileged: Bool)] = []
        var seenPaths: Set<String> = []

        for root in searchRoots {
            guard let entries = try? fm.contentsOfDirectory(atPath: root.path) else { continue }
            for entry in entries where !entry.hasPrefix(".") {
                guard entryMatches(entry, keys: matchKeys) else { continue }
                let fullURL = URL(fileURLWithPath: root.path).appendingPathComponent(entry)
                let verdict = validator.validate(path: fullURL.path)
                guard verdict.isAllowed else { continue }
                if seenPaths.insert(verdict.standardizedPath).inserted {
                    candidateURLs.append((URL(fileURLWithPath: verdict.standardizedPath), root.privileged))
                }
            }
        }

        guard !candidateURLs.isEmpty else { return [] }
        let statsMap = await scanner.measureBatch(urls: candidateURLs.map(\.url), maxConcurrency: 6)

        return candidateURLs.map { candidate in
            let stats = statsMap[candidate.url] ?? DirectoryStats(totalBytes: 0, fileCount: 1)
            let isCacheOrLog = candidate.url.path.contains("/Caches/")
                || candidate.url.path.contains("/Logs/")
                || candidate.url.path.contains("/Saved Application State/")
            return CleanItem(
                id: candidate.url.path,
                path: candidate.url.path,
                displayName: candidate.url.lastPathComponent,
                category: .appRelated,
                safetyLevel: isCacheOrLog ? .safeL1 : .reviewL2,
                sizeBytes: stats.totalBytes,
                fileCount: max(1, stats.fileCount),
                requiresPrivilege: candidate.privileged,
                ownerAppName: app.name,
                ownerBundleID: app.bundleID,
                defaultSelected: true
            )
        }
        .sorted { $0.sizeBytes > $1.sizeBytes }
    }

    private func buildMatchKeys(for app: InstalledApp) -> [String] {
        var keys: Set<String> = []
        let bundleID = app.bundleID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !bundleID.isEmpty && !bundleID.hasPrefix("unknown.") && !bundleID.hasPrefix("com.apple.") {
            keys.insert(bundleID)
        }

        let appName = app.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if appName.count >= 4 {
            keys.insert(appName)
            let compact = appName.replacingOccurrences(of: " ", with: "")
            if compact.count >= 4 {
                keys.insert(compact)
            }
        }

        let fileStem = URL(fileURLWithPath: app.bundlePath)
            .deletingPathExtension()
            .lastPathComponent
            .lowercased()
        if fileStem.count >= 4 {
            keys.insert(fileStem)
        }

        return Array(keys)
    }

    private func entryMatches(_ entryName: String, keys: [String]) -> Bool {
        let lower = entryName.lowercased()
        if lower.hasPrefix("com.apple.") {
            return false
        }
        for key in keys {
            if lower == key
                || lower == "\(key).plist"
                || lower == "\(key).savedstate"
                || lower.hasPrefix("\(key).")
                || lower.hasPrefix("\(key)-")
                || lower.hasPrefix("\(key)_")
                || lower.hasSuffix(".\(key)")
            {
                return true
            }
        }
        return false
    }
}

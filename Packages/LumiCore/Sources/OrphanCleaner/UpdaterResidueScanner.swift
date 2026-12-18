import Foundation
import LumiCoreFoundation

/// 扫描软件自动更新包残留（Sparkle / Squirrel / ShipIt、JetBrains 旧版本目录、Homebrew 旧下载缓存）。
public struct UpdaterResidueScanner: Sendable {
    public let homeDirectory: String
    private let validator: PathSafetyValidator
    private let fileScanner: FileScanner

    public init(
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path,
        fileScanner: FileScanner = FileScanner()
    ) {
        self.homeDirectory = URL(fileURLWithPath: homeDirectory).standardizedFileURL.path
        self.validator = PathSafetyValidator(homeDirectory: self.homeDirectory)
        self.fileScanner = fileScanner
    }

    public func scanUpdaterResidues() async -> [CleanItem] {
        var targets: [(url: URL, displayName: String, ownerApp: String)] = []

        // 1. Electron / Squirrel / ShipIt / Sparkle updater caches in ~/Library/Caches
        let cachesDir = "\(homeDirectory)/Library/Caches"
        if let entries = try? FileManager.default.contentsOfDirectory(atPath: cachesDir) {
            for entry in entries {
                let lower = entry.lowercased()
                if lower.hasSuffix(".shipit")
                    || lower.hasSuffix("-updater")
                    || lower.hasSuffix(".updater")
                    || lower.contains("sparkle")
                {
                    let url = URL(fileURLWithPath: cachesDir).appendingPathComponent(entry)
                    targets.append((url, "自动更新残留：\(entry)", entry))
                }
            }
        }

        // 2. JetBrains IDE legacy version directories (keep newest per product)
        targets.append(contentsOf: findOldJetBrainsDirectories(basePath: "\(homeDirectory)/Library/Caches/JetBrains"))
        targets.append(contentsOf: findOldJetBrainsDirectories(basePath: "\(homeDirectory)/Library/Application Support/JetBrains"))

        // 3. Homebrew downloads cache
        let brewDownloads = URL(fileURLWithPath: "\(homeDirectory)/Library/Caches/Homebrew/downloads")
        if FileManager.default.fileExists(atPath: brewDownloads.path) {
            targets.append((brewDownloads, "Homebrew 历史下载安装包缓存", "Homebrew"))
        }

        let validated = targets.filter { validator.validate(path: $0.url.path).isAllowed }
        guard !validated.isEmpty else { return [] }

        let statsMap = await fileScanner.measureBatch(urls: validated.map(\.url), maxConcurrency: 6)

        return validated.compactMap { target in
            let stats = statsMap[target.url] ?? DirectoryStats(totalBytes: 0, fileCount: 0)
            guard stats.totalBytes > 0 else { return nil }
            let values = try? target.url.resourceValues(forKeys: [.contentModificationDateKey])
            return CleanItem(
                id: target.url.path,
                path: target.url.path,
                displayName: target.displayName,
                category: .updaterResidue,
                safetyLevel: .safeL1,
                sizeBytes: stats.totalBytes,
                fileCount: max(1, stats.fileCount),
                lastModifiedAt: values?.contentModificationDate,
                requiresPrivilege: false,
                ownerAppName: target.ownerApp,
                defaultSelected: true
            )
        }
        .sorted { $0.sizeBytes > $1.sizeBytes }
    }

    private func findOldJetBrainsDirectories(basePath: String) -> [(url: URL, displayName: String, ownerApp: String)] {
        guard let entries = try? FileManager.default.contentsOfDirectory(atPath: basePath) else {
            return []
        }

        // Group entries like "GoLand2024.3", "GoLand2025.2" by product prefix "GoLand".
        var grouped: [String: [(name: String, version: String)]] = [:]
        for entry in entries {
            guard let digitIndex = entry.firstIndex(where: \.isNumber) else { continue }
            let product = String(entry[..<digitIndex])
            let version = String(entry[digitIndex...])
            guard !product.isEmpty, !version.isEmpty else { continue }
            grouped[product, default: []].append((entry, version))
        }

        var legacyTargets: [(url: URL, displayName: String, ownerApp: String)] = []
        for (product, versions) in grouped where versions.count > 1 {
            let sorted = versions.sorted {
                $0.version.compare($1.version, options: .numeric) == .orderedDescending
            }
            // Keep index 0 (newest), mark older versions for cleanup.
            for older in sorted.dropFirst() {
                let url = URL(fileURLWithPath: basePath).appendingPathComponent(older.name)
                legacyTargets.append((url, "JetBrains 旧版本残留：\(older.name)", product))
            }
        }
        return legacyTargets
    }
}

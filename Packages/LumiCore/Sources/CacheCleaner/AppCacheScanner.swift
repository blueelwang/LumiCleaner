import Foundation
import LumiCoreFoundation

/// 应用缓存专项扫描器：支持通配符规则展开、L1/L2 安全分级、L2 按天数过滤以及绝对保护红线校验。
public struct AppCacheScanner: Sendable {
    public let homeDirectory: String
    public let rules: [AppCacheRule]
    private let fileScanner: FileScanner

    public init(
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path,
        rules: [AppCacheRule] = BuiltInCacheRules.all,
        fileScanner: FileScanner = FileScanner()
    ) {
        self.homeDirectory = URL(fileURLWithPath: homeDirectory).standardizedFileURL.path
        self.rules = rules
        self.fileScanner = fileScanner
    }

    /// Scans built-in app cache rules.
    /// - Parameter l2OlderThanDays: When set (e.g. 30/90/180), L2 targets that support age filtering
    ///   return only individual files older than N days, leaving recent files untouched.
    public func scanGroups(l2OlderThanDays: Int? = nil, referenceDate: Date = Date()) async -> [AppCacheGroup] {
        var groups: [AppCacheGroup] = []

        for rule in rules {
            let extraProtected = BuiltInCacheRules.globalProtectedSubstrings + rule.protectedSubstrings
            let validator = PathSafetyValidator(
                homeDirectory: homeDirectory,
                extraProtectedPathSubstrings: extraProtected
            )

            var items: [CleanItem] = []

            for target in rule.targets {
                let matchedURLs = expandPattern(relativePattern: target.relativePattern)
                for url in matchedURLs {
                    if target.safetyLevel == .reviewL2, target.supportsAgeFilter, let days = l2OlderThanDays, days > 0 {
                        let cutoff = referenceDate.addingTimeInterval(-TimeInterval(days) * 86_400)
                        let agedItems = collectAgedFiles(
                            in: url,
                            cutoffDate: cutoff,
                            rule: rule,
                            target: target,
                            validator: validator
                        )
                        items.append(contentsOf: agedItems)
                    } else {
                        guard isPathSafe(url.path, rule: rule, validator: validator) else { continue }
                        guard let stats = try? await fileScanner.measure(url: url), stats.totalBytes > 0 else {
                            continue
                        }
                        let category: CleanCategory = (target.safetyLevel == .safeL1) ? .appCacheL1 : .appCacheL2
                        items.append(
                            CleanItem(
                                id: "\(rule.id)::\(target.id)::\(url.path)",
                                path: url.path,
                                displayName: target.title,
                                category: category,
                                safetyLevel: target.safetyLevel,
                                sizeBytes: stats.totalBytes,
                                fileCount: max(1, stats.fileCount),
                                requiresPrivilege: false,
                                ownerAppName: rule.appName,
                                ownerBundleID: rule.bundleIDs.first,
                                defaultSelected: target.safetyLevel == .safeL1
                            )
                        )
                    }
                }
            }

            if !items.isEmpty {
                let sortedItems = items.sorted { $0.sizeBytes > $1.sizeBytes }
                groups.append(
                    AppCacheGroup(
                        id: rule.id,
                        appName: rule.appName,
                        bundleIDs: rule.bundleIDs,
                        domain: rule.domain,
                        items: sortedItems
                    )
                )
            }
        }

        return groups.sorted { $0.totalBytes > $1.totalBytes }
    }

    private func isPathSafe(_ path: String, rule: AppCacheRule, validator: PathSafetyValidator) -> Bool {
        // Apple Music cache specifically lives under ~/Library/Caches/com.apple.Music;
        // allow only that explicit cache folder while still blocking all other com.apple.* paths.
        if rule.id == "apple-music-cache" && path == "\(homeDirectory)/Library/Caches/com.apple.Music" {
            return true
        }
        return validator.validate(path: path).isAllowed
    }

    private func collectAgedFiles(
        in directory: URL,
        cutoffDate: Date,
        rule: AppCacheRule,
        target: CacheRuleTarget,
        validator: PathSafetyValidator
    ) -> [CleanItem] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey]
        guard let enumerator = fm.enumerator(
            at: directory,
            includingPropertiesForKeys: keys,
            options: [],
            errorHandler: { _, _ in true }
        ) else {
            return []
        }

        var agedItems: [CleanItem] = []
        while let object = enumerator.nextObject() {
            guard let fileURL = object as? URL,
                  let values = try? fileURL.resourceValues(forKeys: Set(keys)),
                  values.isSymbolicLink != true,
                  values.isRegularFile == true
            else {
                continue
            }

            guard isPathSafe(fileURL.path, rule: rule, validator: validator) else { continue }

            let modDate = values.contentModificationDate ?? Date.distantPast
            guard modDate < cutoffDate else { continue }

            let size = Int64(values.fileSize ?? 0)
            guard size > 0 else { continue }

            agedItems.append(
                CleanItem(
                    id: "\(rule.id)::\(target.id)::\(fileURL.path)",
                    path: fileURL.path,
                    displayName: "\(target.title) · \(fileURL.lastPathComponent)",
                    category: .appCacheL2,
                    safetyLevel: .reviewL2,
                    sizeBytes: size,
                    fileCount: 1,
                    lastModifiedAt: modDate,
                    requiresPrivilege: false,
                    ownerAppName: rule.appName,
                    ownerBundleID: rule.bundleIDs.first,
                    defaultSelected: false
                )
            )
        }
        return agedItems
    }

    /// Expands path patterns with `*` segment wildcards under `homeDirectory`.
    private func expandPattern(relativePattern: String) -> [URL] {
        let segments = relativePattern.split(separator: "/").map(String.init)
        var current: [URL] = [URL(fileURLWithPath: homeDirectory, isDirectory: true)]
        let fm = FileManager.default

        for segment in segments {
            var next: [URL] = []
            for base in current {
                if segment.contains("*") {
                    guard let entries = try? fm.contentsOfDirectory(atPath: base.path) else { continue }
                    for entry in entries where !entry.hasPrefix(".") {
                        if matchesWildcard(entry, pattern: segment) {
                            next.append(base.appendingPathComponent(entry))
                        }
                    }
                } else {
                    let candidate = base.appendingPathComponent(segment)
                    if fm.fileExists(atPath: candidate.path) {
                        next.append(candidate)
                    }
                }
            }
            current = next
            if current.isEmpty { break }
        }
        return current
    }

    private func matchesWildcard(_ text: String, pattern: String) -> Bool {
        if pattern == "*" { return true }
        let escaped = NSRegularExpression.escapedPattern(for: pattern)
            .replacingOccurrences(of: "\\*", with: ".*")
        return text.range(of: "^\(escaped)$", options: [.regularExpression, .caseInsensitive]) != nil
    }
}

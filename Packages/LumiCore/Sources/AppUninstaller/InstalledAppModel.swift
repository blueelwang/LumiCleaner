import Foundation
import LumiCoreFoundation

public enum AppInstallSource: String, Codable, Sendable, CaseIterable, Identifiable {
    case homebrew
    case appStore
    case manual

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .homebrew: return "Homebrew"
        case .appStore: return "App Store"
        case .manual: return "手动安装"
        }
    }
}

public enum AppSortOption: String, CaseIterable, Identifiable, Sendable {
    case sizeDescending
    case sizeAscending
    case leastRecentlyUsed
    case mostRecentlyUsed
    case nameAscending

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .sizeDescending: return "占用空间（大→小）"
        case .sizeAscending: return "占用空间（小→大）"
        case .leastRecentlyUsed: return "最久未使用优先"
        case .mostRecentlyUsed: return "最近使用优先"
        case .nameAscending: return "名称（A→Z）"
        }
    }
}

public struct InstalledApp: Identifiable, Codable, Sendable, Hashable {
    public var id: String { bundlePath }
    public let bundleID: String
    public let name: String
    public let version: String
    public let buildVersion: String
    public let bundlePath: String
    public let installSource: AppInstallSource
    public let homebrewCaskToken: String?
    public let bundleSizeBytes: Int64
    public let relatedSizeBytes: Int64
    public let lastUsedAt: Date?

    public var totalSizeBytes: Int64 {
        bundleSizeBytes + relatedSizeBytes
    }

    public init(
        bundleID: String,
        name: String,
        version: String,
        buildVersion: String = "",
        bundlePath: String,
        installSource: AppInstallSource,
        homebrewCaskToken: String? = nil,
        bundleSizeBytes: Int64,
        relatedSizeBytes: Int64 = 0,
        lastUsedAt: Date? = nil
    ) {
        self.bundleID = bundleID
        self.name = name
        self.version = version
        self.buildVersion = buildVersion
        self.bundlePath = bundlePath
        self.installSource = installSource
        self.homebrewCaskToken = homebrewCaskToken
        self.bundleSizeBytes = bundleSizeBytes
        self.relatedSizeBytes = relatedSizeBytes
        self.lastUsedAt = lastUsedAt
    }

    public func toCleanItem() -> CleanItem {
        CleanItem(
            id: bundlePath,
            path: bundlePath,
            displayName: name,
            category: .appBundle,
            safetyLevel: .reviewL2,
            sizeBytes: totalSizeBytes,
            lastUsedAt: lastUsedAt,
            requiresPrivilege: false,
            ownerAppName: name,
            ownerBundleID: bundleID,
            defaultSelected: false
        )
    }
}

public enum AppInventoryQuery {
    public static func apply(
        to apps: [InstalledApp],
        searchText: String,
        sourceFilter: AppInstallSource?,
        sortOption: AppSortOption
    ) -> [InstalledApp] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        let filtered = apps.filter { app in
            if let sourceFilter, app.installSource != sourceFilter {
                return false
            }
            if !query.isEmpty {
                let matchesName = app.name.lowercased().contains(query)
                let matchesBundle = app.bundleID.lowercased().contains(query)
                let matchesCask = app.homebrewCaskToken?.lowercased().contains(query) ?? false
                return matchesName || matchesBundle || matchesCask
            }
            return true
        }

        return filtered.sorted { lhs, rhs in
            switch sortOption {
            case .sizeDescending:
                if lhs.totalSizeBytes != rhs.totalSizeBytes {
                    return lhs.totalSizeBytes > rhs.totalSizeBytes
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            case .sizeAscending:
                if lhs.totalSizeBytes != rhs.totalSizeBytes {
                    return lhs.totalSizeBytes < rhs.totalSizeBytes
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            case .leastRecentlyUsed:
                switch (lhs.lastUsedAt, rhs.lastUsedAt) {
                case (nil, nil):
                    return lhs.totalSizeBytes > rhs.totalSizeBytes
                case (nil, .some):
                    // Put never-used / unknown items after known oldest-used items so truly stale apps surface first.
                    return false
                case (.some, nil):
                    return true
                case let (.some(lDate), .some(rDate)):
                    return lDate < rDate
                }
            case .mostRecentlyUsed:
                switch (lhs.lastUsedAt, rhs.lastUsedAt) {
                case (nil, nil):
                    return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
                case (nil, .some):
                    return false
                case (.some, nil):
                    return true
                case let (.some(lDate), .some(rDate)):
                    return lDate > rDate
                }
            case .nameAscending:
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
        }
    }
}

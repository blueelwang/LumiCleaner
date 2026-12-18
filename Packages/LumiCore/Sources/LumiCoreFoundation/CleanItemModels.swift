import Foundation

public enum CleanCategory: String, Codable, Sendable, CaseIterable {
    case appBundle = "app_bundle"
    case appRelated = "app_related"
    case orphanLeftover = "orphan_leftover"
    case updaterResidue = "updater_residue"
    case appCacheL1 = "app_cache_l1"
    case appCacheL2 = "app_cache_l2"
    case installerArchive = "installer_archive"
    case compressedArchive = "compressed_archive"
    case binarySlimming = "binary_slimming"
}

public enum SafetyLevel: String, Codable, Sendable, Comparable {
    case safeL1 = "l1_safe"
    case reviewL2 = "l2_review"
    case highRisk = "high_risk"

    private var sortRank: Int {
        switch self {
        case .safeL1: return 0
        case .reviewL2: return 1
        case .highRisk: return 2
        }
    }

    public static func < (lhs: SafetyLevel, rhs: SafetyLevel) -> Bool {
        lhs.sortRank < rhs.sortRank
    }
}

public struct CleanItem: Identifiable, Codable, Sendable, Hashable {
    public let id: String
    public let path: String
    public let displayName: String
    public let category: CleanCategory
    public let safetyLevel: SafetyLevel
    public let sizeBytes: Int64
    public let fileCount: Int
    public let createdAt: Date?
    public let lastUsedAt: Date?
    public let lastModifiedAt: Date?
    public let requiresPrivilege: Bool
    public let ownerAppName: String?
    public let ownerBundleID: String?
    public let defaultSelected: Bool

    public init(
        id: String = UUID().uuidString,
        path: String,
        displayName: String,
        category: CleanCategory,
        safetyLevel: SafetyLevel,
        sizeBytes: Int64,
        fileCount: Int = 1,
        createdAt: Date? = nil,
        lastUsedAt: Date? = nil,
        lastModifiedAt: Date? = nil,
        requiresPrivilege: Bool = false,
        ownerAppName: String? = nil,
        ownerBundleID: String? = nil,
        defaultSelected: Bool? = nil
    ) {
        self.id = id
        self.path = path
        self.displayName = displayName
        self.category = category
        self.safetyLevel = safetyLevel
        self.sizeBytes = sizeBytes
        self.fileCount = fileCount
        self.createdAt = createdAt
        self.lastUsedAt = lastUsedAt
        self.lastModifiedAt = lastModifiedAt
        self.requiresPrivilege = requiresPrivilege
        self.ownerAppName = ownerAppName
        self.ownerBundleID = ownerBundleID
        self.defaultSelected = defaultSelected ?? (safetyLevel == .safeL1)
    }
}

public struct DirectoryStats: Sendable, Equatable {
    public let totalBytes: Int64
    public let fileCount: Int

    public init(totalBytes: Int64, fileCount: Int) {
        self.totalBytes = totalBytes
        self.fileCount = fileCount
    }
}

import Foundation
import LumiCoreFoundation

public enum SmartCleanBucket: String, Codable, Sendable, CaseIterable, Identifiable {
    case orphanAndUpdater = "orphan_updater"
    case appCachesSafeL1 = "cache_l1"
    case appCachesMediaL2 = "cache_l2"
    case installersAndArchives = "archives"
    case binarySlimming = "binary_slimming"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .orphanAndUpdater: return "历史卸载残留与更新包"
        case .appCachesSafeL1: return "应用安全缓存（L1）"
        case .appCachesMediaL2: return "聊天媒体与音频缓存（L2）"
        case .installersAndArchives: return "安装包与压缩包"
        case .binarySlimming: return "软件架构瘦身"
        }
    }

    public var subtitle: String {
        switch self {
        case .orphanAndUpdater: return "已卸载软件遗留目录与自动升级残留包"
        case .appCachesSafeL1: return "微信/飞书/音乐/AI 软件/浏览器的可重建临时缓存，安全可删"
        case .appCachesMediaL2: return "聊天图片/视频/附件与试听音频，默认不勾选，建议核对"
        case .installersAndArchives: return "仅自动勾选对应软件已安装的 .dmg/.pkg；普通 .zip 默认不勾选"
        case .binarySlimming: return "移除多余 CPU 架构切片，默认不勾选"
        }
    }

    public var isDefaultSafeBucket: Bool {
        switch self {
        case .orphanAndUpdater, .appCachesSafeL1, .installersAndArchives:
            return true
        case .appCachesMediaL2, .binarySlimming:
            return false
        }
    }
}

public struct SmartCleanSection: Identifiable, Sendable {
    public var id: String { bucket.id }
    public let bucket: SmartCleanBucket
    public let items: [CleanItem]

    public var totalBytes: Int64 {
        items.reduce(0) { $0 + $1.sizeBytes }
    }

    public init(bucket: SmartCleanBucket, items: [CleanItem]) {
        self.bucket = bucket
        self.items = items
    }
}

public struct SmartCleanScanResult: Sendable {
    public let sections: [SmartCleanSection]
    public let durationSeconds: TimeInterval

    public var allItems: [CleanItem] {
        sections.flatMap(\.items)
    }

    public var totalDiscoverableBytes: Int64 {
        sections.reduce(0) { $0 + $1.totalBytes }
    }

    public var defaultSelectedIDs: Set<String> {
        var selected: Set<String> = []
        for section in sections {
            guard section.bucket.isDefaultSafeBucket else { continue }
            for item in section.items where item.defaultSelected && item.safetyLevel == .safeL1 {
                selected.insert(item.id)
            }
        }
        return selected
    }

    public init(sections: [SmartCleanSection], durationSeconds: TimeInterval) {
        self.sections = sections
        self.durationSeconds = durationSeconds
    }
}

public struct BucketBreakdown: Identifiable, Codable, Sendable, Equatable {
    public var id: String { bucket.id }
    public let bucket: SmartCleanBucket
    public let freedBytes: Int64
    public let itemCount: Int

    public init(bucket: SmartCleanBucket, freedBytes: Int64, itemCount: Int) {
        self.bucket = bucket
        self.freedBytes = freedBytes
        self.itemCount = itemCount
    }
}

public struct SmartCleanReport: Sendable, Equatable {
    public let totalFreedBytes: Int64
    public let succeededCount: Int
    public let failures: [CleanItemFailure]
    public let breakdowns: [BucketBreakdown]
    public let completedAt: Date

    public init(
        totalFreedBytes: Int64,
        succeededCount: Int,
        failures: [CleanItemFailure],
        breakdowns: [BucketBreakdown],
        completedAt: Date = Date()
    ) {
        self.totalFreedBytes = totalFreedBytes
        self.succeededCount = succeededCount
        self.failures = failures
        self.breakdowns = breakdowns
        self.completedAt = completedAt
    }
}

public struct CleanHistoryRecord: Identifiable, Sendable, Equatable {
    public let id: String
    public let freedBytes: Int64
    public let itemCount: Int
    public let createdAt: Date

    public init(id: String = UUID().uuidString, freedBytes: Int64, itemCount: Int, createdAt: Date = Date()) {
        self.id = id
        self.freedBytes = freedBytes
        self.itemCount = itemCount
        self.createdAt = createdAt
    }
}

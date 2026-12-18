import Foundation
import LumiCoreFoundation

public struct SanitizedItemMetadata: Codable, Sendable, Equatable {
    public let id: String
    public let displayName: String
    public let sanitizedPath: String
    public let category: String
    public let safetyLevel: String
    public let sizeMB: Double
    public let ownerAppName: String?
    public let ownerBundleID: String?
    public let daysSinceLastUsed: Int?

    public var cacheKey: String {
        "\(category)|\(safetyLevel)|\(ownerBundleID ?? "")|\(sanitizedPath)"
    }
}

/// 严格元数据脱敏器：仅提取结构化路径与属性元数据，替换所有系统用户名，绝不读取文件内容。
public struct MetadataSanitizer: Sendable {
    public let homeDirectory: String

    public init(homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path) {
        self.homeDirectory = URL(fileURLWithPath: homeDirectory).standardizedFileURL.path
    }

    public func sanitizePath(_ rawPath: String) -> String {
        let standardized = URL(fileURLWithPath: rawPath).standardizedFileURL.path
        if standardized == homeDirectory {
            return "~"
        }
        if standardized.hasPrefix(homeDirectory + "/") {
            return "~" + standardized.dropFirst(homeDirectory.count)
        }
        // Replace any /Users/<username>/ segment even if it differs from current homeDirectory.
        if standardized.hasPrefix("/Users/") {
            let remainder = standardized.dropFirst("/Users/".count)
            if let slashIndex = remainder.firstIndex(of: "/") {
                return "~" + remainder[slashIndex...]
            }
            return "~"
        }
        return standardized
    }

    public func sanitize(item: CleanItem, referenceDate: Date = Date()) -> SanitizedItemMetadata {
        let daysSinceUsed: Int?
        if let lastUsed = item.lastUsedAt {
            daysSinceUsed = max(0, Int(referenceDate.timeIntervalSince(lastUsed) / 86_400))
        } else {
            daysSinceUsed = nil
        }

        let sizeMB = (Double(item.sizeBytes) / 1_048_576.0 * 100).rounded() / 100

        return SanitizedItemMetadata(
            id: item.id,
            displayName: item.displayName,
            sanitizedPath: sanitizePath(item.path),
            category: item.category.rawValue,
            safetyLevel: item.safetyLevel.rawValue,
            sizeMB: sizeMB,
            ownerAppName: item.ownerAppName,
            ownerBundleID: item.ownerBundleID,
            daysSinceLastUsed: daysSinceUsed
        )
    }
}

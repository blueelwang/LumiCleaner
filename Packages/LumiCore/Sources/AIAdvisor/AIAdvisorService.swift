import Foundation
import LumiCoreFoundation

public enum AIRecommendationLevel: String, Codable, Sendable, Equatable {
    case stronglyRecommended
    case recommended
    case caution
    case keep

    public var title: String {
        switch self {
        case .stronglyRecommended: return "安全推荐"
        case .recommended: return "建议确认"
        case .caution: return "谨慎保留"
        case .keep: return "不建议清理"
        }
    }

    public static func from(score: Int) -> AIRecommendationLevel {
        switch score {
        case 80...100: return .stronglyRecommended
        case 50..<80: return .recommended
        case 20..<50: return .caution
        default: return .keep
        }
    }
}

public enum AIAdviceSource: String, Codable, Sendable, Equatable {
    case aiModel
    case localRule
}

public struct AIItemAdvice: Codable, Sendable, Equatable {
    public let score: Int
    public let description: String
    public let reason: String
    public let riskWarning: String?
    public let source: AIAdviceSource

    public var level: AIRecommendationLevel {
        AIRecommendationLevel.from(score: score)
    }

    public init(
        score: Int,
        description: String,
        reason: String,
        riskWarning: String? = nil,
        source: AIAdviceSource
    ) {
        self.score = min(100, max(0, score))
        self.description = description
        self.reason = reason
        self.riskWarning = riskWarning
        self.source = source
    }
}

/// 方案 A AI 顾问服务：按需单条“问 AI”或批量合并分析 + SQLite 缓存 + 离线本地规则无感降级。
public actor AIAdvisorService {
    private let client: any AIChatCompleting
    private let cache: AIAdviceCache?
    private let sanitizer: MetadataSanitizer
    private let batchChunkSize: Int

    private static let systemPrompt = """
    你是 macOS 系统清理与安全评估专家。用户会提供一批脱敏后的文件/应用/缓存元数据 JSON 数组。
    请严格返回纯 JSON 数组，不要输出任何额外解释文本。每个元素格式为：
    {
      "id": "与输入完全一致的 id",
      "score": 0到100的整数（越高越推荐清理：80-100安全可删，50-79建议确认，20-49谨慎，0-19不建议清理）,
      "description": "用通俗中文解释这个软件、插件、缓存或目录是干什么的（不超过50字）",
      "reason": "给出推荐分数的一句话理由（不超过35字）",
      "risk_warning": "清理后的潜在影响或风险提示，无风险则为 null"
    }
    安全准则：绝不建议清理聊天记录数据库、账号凭据、工作源码压缩包或有强签名校验风险的 App 瘦身。
    """

    public init(
        client: any AIChatCompleting = OpenAICompatibleClient(),
        cache: AIAdviceCache? = nil,
        sanitizer: MetadataSanitizer = MetadataSanitizer(),
        batchChunkSize: Int = 15
    ) {
        self.client = client
        self.cache = cache
        self.sanitizer = sanitizer
        self.batchChunkSize = max(1, batchChunkSize)
    }

    public func analyzeSingle(
        item: CleanItem,
        config: AIProviderConfig,
        apiKey: String?,
        forceRefresh: Bool = false
    ) async -> AIItemAdvice {
        let map = await analyzeBatch(
            items: [item],
            config: config,
            apiKey: apiKey,
            forceRefresh: forceRefresh
        )
        return map[item.id] ?? localFallbackAdvice(for: item)
    }

    public func analyzeBatch(
        items: [CleanItem],
        config: AIProviderConfig,
        apiKey: String?,
        forceRefresh: Bool = false
    ) async -> [String: AIItemAdvice] {
        guard !items.isEmpty else { return [:] }

        var results: [String: AIItemAdvice] = [:]
        var uncachedPairs: [(CleanItem, SanitizedItemMetadata)] = []

        for item in items {
            let meta = sanitizer.sanitize(item: item)
            if !forceRefresh, let cache, let cached = await cache.lookup(key: meta.cacheKey) {
                results[item.id] = cached
            } else {
                uncachedPairs.append((item, meta))
            }
        }

        guard config.isEnabled, !uncachedPairs.isEmpty else {
            for (item, _) in uncachedPairs {
                results[item.id] = localFallbackAdvice(for: item)
            }
            return results
        }

        // Split uncached items into bounded chunks to control token usage and response latency.
        var startIndex = 0
        while startIndex < uncachedPairs.count {
            let endIndex = min(startIndex + batchChunkSize, uncachedPairs.count)
            let chunk = Array(uncachedPairs[startIndex..<endIndex])
            startIndex = endIndex

            let metadataList = chunk.map(\.1)
            do {
                let jsonData = try JSONEncoder().encode(metadataList)
                let userPrompt = String(data: jsonData, encoding: .utf8) ?? "[]"
                let rawReply = try await client.completeChat(
                    config: config,
                    apiKey: apiKey,
                    systemPrompt: Self.systemPrompt,
                    userPrompt: userPrompt
                )

                let parsed = parseAdviceArray(from: rawReply)
                for (item, meta) in chunk {
                    if let dto = parsed[item.id] {
                        let advice = AIItemAdvice(
                            score: dto.score,
                            description: dto.description,
                            reason: dto.reason,
                            riskWarning: dto.riskWarning,
                            source: .aiModel
                        )
                        results[item.id] = advice
                        if let cache {
                            await cache.store(key: meta.cacheKey, advice: advice)
                        }
                    } else {
                        results[item.id] = localFallbackAdvice(for: item)
                    }
                }
            } catch {
                // Graceful fallback to local heuristic rules when offline, rate-limited, or invalid response.
                for (item, _) in chunk {
                    results[item.id] = localFallbackAdvice(for: item)
                }
            }
        }

        return results
    }

    public func localFallbackAdvice(for item: CleanItem) -> AIItemAdvice {
        switch item.category {
        case .updaterResidue:
            return AIItemAdvice(
                score: 94,
                description: "软件自动升级过程中残留的历史安装包或更新缓存。",
                reason: "升级完成后通常不再需要，可安全清理",
                riskWarning: nil,
                source: .localRule
            )
        case .appCacheL1:
            return AIItemAdvice(
                score: 90,
                description: "\(item.ownerAppName ?? item.displayName) 生成的临时日志、网页或缩略图缓存。",
                reason: "L1 安全缓存，清理后软件会自动重建",
                riskWarning: nil,
                source: .localRule
            )
        case .appCacheL2:
            return AIItemAdvice(
                score: 55,
                description: "\(item.ownerAppName ?? item.displayName) 缓存的媒体图片、视频、离线附件或试听音频。",
                reason: "建议按时间过滤后确认清理",
                riskWarning: "清理后历史图片/附件再次查看时可能需要重新下载或过期无法查看",
                source: .localRule
            )
        case .orphanLeftover:
            return AIItemAdvice(
                score: item.safetyLevel == .safeL1 ? 85 : 65,
                description: "推测为已卸载应用遗留在资源库中的孤儿目录或配置。",
                reason: "当前未检测到对应已安装应用",
                riskWarning: item.safetyLevel == .safeL1 ? nil : "若未来计划重装该软件，可保留其偏好配置",
                source: .localRule
            )
        case .installerArchive:
            return AIItemAdvice(
                score: item.safetyLevel == .safeL1 ? 88 : 68,
                description: "软件安装镜像或安装包文件（.dmg / .pkg）。",
                reason: item.safetyLevel == .safeL1 ? "对应软件已安装，安装包可安全清理" : "安装完成后通常无需长期保留",
                riskWarning: nil,
                source: .localRule
            )
        case .compressedArchive:
            return AIItemAdvice(
                score: 42,
                description: "普通压缩归档文件，可能包含个人资料或项目备份。",
                reason: "压缩包内容未知，建议核对后再决定",
                riskWarning: "请确认压缩包内不含重要工作文档或源码",
                source: .localRule
            )
        case .binarySlimming:
            return AIItemAdvice(
                score: 62,
                description: "Universal 应用中包含的非本机 CPU 架构代码切片。",
                reason: "裁剪后可减少可执行体积，但需 ad-hoc 重签名",
                riskWarning: "若该软件需通过 Rosetta 加载旧架构插件，请勿瘦身",
                source: .localRule
            )
        case .appBundle, .appRelated:
            return AIItemAdvice(
                score: 50,
                description: "\(item.ownerAppName ?? item.displayName) 的应用程序本体或关联数据。",
                reason: "请结合最近使用时间决定是否卸载",
                riskWarning: "彻底卸载会移除应用及其本地配置数据",
                source: .localRule
            )
        }
    }

    private func parseAdviceArray(from rawText: String) -> [String: AdviceResponseDTO] {
        let cleaned = stripMarkdownCodeFences(rawText)
        guard let start = cleaned.firstIndex(of: "["),
              let end = cleaned.lastIndex(of: "]"),
              start <= end
        else {
            return [:]
        }

        let jsonSlice = String(cleaned[start...end])
        guard let data = jsonSlice.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([AdviceResponseDTO].self, from: data)
        else {
            return [:]
        }

        var map: [String: AdviceResponseDTO] = [:]
        for item in decoded {
            map[item.id] = item
        }
        return map
    }

    private func stripMarkdownCodeFences(_ text: String) -> String {
        text
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```JSON", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private struct AdviceResponseDTO: Decodable {
    let id: String
    let score: Int
    let description: String
    let reason: String
    let riskWarning: String?

    enum CodingKeys: String, CodingKey {
        case id
        case score
        case description
        case reason
        case riskWarning = "risk_warning"
    }
}

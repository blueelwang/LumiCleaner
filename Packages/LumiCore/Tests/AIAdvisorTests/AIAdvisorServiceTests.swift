import Foundation
import LumiCoreFoundation
import XCTest
@testable import AIAdvisor

private actor FakeChatClient: AIChatCompleting {
    private(set) var callCount = 0
    private(set) var lastUserPrompt: String?
    var responseToReturn: String = ""
    var errorToThrow: Error?

    func completeChat(
        config: AIProviderConfig,
        apiKey: String?,
        systemPrompt: String,
        userPrompt: String
    ) async throws -> String {
        callCount += 1
        lastUserPrompt = userPrompt
        if let errorToThrow {
            throw errorToThrow
        }
        return responseToReturn
    }

    func setResponse(_ text: String) {
        self.responseToReturn = text
    }

    func setError(_ error: Error?) {
        self.errorToThrow = error
    }
}

final class AIAdvisorServiceTests: XCTestCase {
    private var dbURL: URL!

    override func setUpWithError() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("LumiCleaner-AIAdvisorTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        dbURL = dir.appendingPathComponent("ai_cache.sqlite")
    }

    override func tearDownWithError() throws {
        if let dbURL {
            try? FileManager.default.removeItem(at: dbURL.deletingLastPathComponent())
        }
    }

    func testBatchAnalyzeParsesMarkdownFencedJSONAndCachesResult() async throws {
        let db = try LocalDatabase(path: dbURL.path)
        let cache = try await AIAdviceCache(database: db)
        let fakeClient = FakeChatClient()
        await fakeClient.setResponse(
            """
            ```json
            [
              {
                "id": "item-1",
                "score": 92,
                "description": "这是微信客户端产生的临时网页缓存，不影响聊天记录。",
                "reason": "可安全重建的 L1 临时缓存",
                "risk_warning": null
              }
            ]
            ```
            """
        )

        let service = AIAdvisorService(
            client: fakeClient,
            cache: cache,
            sanitizer: MetadataSanitizer(homeDirectory: "/Users/secretuser")
        )
        let config = AIProviderConfig(
            providerName: "Relay",
            baseURL: "https://relay.example.com/v1",
            modelName: "gpt-4o-mini",
            isEnabled: true
        )
        let item = CleanItem(
            id: "item-1",
            path: "/Users/secretuser/Library/Caches/com.tencent.xinWeChat/WebCache",
            displayName: "WeChat WebCache",
            category: .appCacheL1,
            safetyLevel: .safeL1,
            sizeBytes: 50_000_000
        )

        let first = await service.analyzeBatch(items: [item], config: config, apiKey: "sk-key")
        XCTAssertEqual(first["item-1"]?.score, 92)
        XCTAssertEqual(first["item-1"]?.source, .aiModel)
        XCTAssertEqual(first["item-1"]?.level, .stronglyRecommended)

        let promptSent = await fakeClient.lastUserPrompt ?? ""
        XCTAssertFalse(promptSent.contains("secretuser"), "Username must be sanitized before sending to AI")

        // Second call should hit SQLite cache without invoking AI network client again.
        let second = await service.analyzeBatch(items: [item], config: config, apiKey: "sk-key")
        XCTAssertEqual(second["item-1"]?.score, 92)
        let totalCalls = await fakeClient.callCount
        XCTAssertEqual(totalCalls, 1)
    }

    func testFallsBackToLocalRuleScoreWhenAIDisabledOrOffline() async throws {
        let db = try LocalDatabase(path: dbURL.path)
        let cache = try await AIAdviceCache(database: db)
        let fakeClient = FakeChatClient()
        await fakeClient.setError(URLError(.notConnectedToInternet))

        let service = AIAdvisorService(client: fakeClient, cache: cache)
        let disabledConfig = AIProviderConfig(isEnabled: false)
        let item = CleanItem(
            id: "zip-1",
            path: "/Users/tester/Downloads/project-backup.zip",
            displayName: "project-backup.zip",
            category: .compressedArchive,
            safetyLevel: .reviewL2,
            sizeBytes: 12_000_000
        )

        let results = await service.analyzeBatch(items: [item], config: disabledConfig, apiKey: nil)
        XCTAssertEqual(results["zip-1"]?.source, .localRule)
        XCTAssertLessThan(results["zip-1"]?.score ?? 100, 70)
        let calls = await fakeClient.callCount
        XCTAssertEqual(calls, 0)
    }
}

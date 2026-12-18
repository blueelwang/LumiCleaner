import AIAdvisor
import Foundation
import LumiCoreFoundation
import Observation

@MainActor
@Observable
public final class AISettingsViewModel {
    public var config: AIProviderConfig
    public var apiKeyInput: String = ""
    public var availableModels: [String] = []
    public var isTestingConnection: Bool = false
    public var isFetchingModels: Bool = false
    public var statusMessage: String?
    public var statusIsError: Bool = false
    public var onOpenAISettings: (() -> Void)?

    public var isLocalOllamaEndpoint: Bool {
        let lower = config.baseURL.lowercased()
        return lower.contains("localhost") || lower.contains("127.0.0.1")
    }

    public var isAIConfigured: Bool {
        guard config.isEnabled else { return false }
        let trimmedModel = config.modelName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedModel.isEmpty else { return false }
        if isLocalOllamaEndpoint {
            return true
        }
        return !apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var unconfiguredReason: String {
        if !config.isEnabled {
            return "你尚未开启「启用 AI 分析」开关，且需配置模型 API Key"
        }
        if !isLocalOllamaEndpoint && apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "你已开启 AI 开关，但尚未填写 API Key"
        }
        if config.modelName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "尚未填写模型名称（例如 gpt-4o-mini / deepseek-chat）"
        }
        return "AI 尚未完成配置"
    }

    public func openSettingsPage() {
        onOpenAISettings?()
    }

    private let secretStore: KeychainSecretStore
    private let client: OpenAICompatibleClient
    private let cache: AIAdviceCache?
    public let advisorService: AIAdvisorService

    private static let configDefaultsKey = "lumi.ai.providerConfig"

    public init(database: LocalDatabase?) {
        let store = KeychainSecretStore()
        self.secretStore = store
        self.client = OpenAICompatibleClient()

        if let savedData = UserDefaults.standard.data(forKey: Self.configDefaultsKey),
           let decoded = try? JSONDecoder().decode(AIProviderConfig.self, from: savedData) {
            self.config = decoded
        } else {
            self.config = AIProviderConfig()
        }

        self.apiKeyInput = (try? store.loadSecret()) ?? ""

        // Initialize cache lazily via actor wrapper when database exists.
        self.cache = nil
        self.advisorService = AIAdvisorService(client: self.client, cache: nil)

        if let database {
            Task { [weak self] in
                if let builtCache = try? await AIAdviceCache(database: database) {
                    await self?.attachCache(builtCache)
                }
            }
        }
    }

    private var activeAdvisorService: AIAdvisorService?

    private func attachCache(_ builtCache: AIAdviceCache) {
        self.activeAdvisorService = AIAdvisorService(client: client, cache: builtCache)
    }

    public var currentAdvisorService: AIAdvisorService {
        activeAdvisorService ?? advisorService
    }

    public func applyPreset(_ preset: AIProviderPreset) {
        config.providerName = preset.name
        config.baseURL = preset.defaultBaseURL
        config.modelName = preset.defaultModel
        if !preset.requiresAPIKey {
            apiKeyInput = ""
        }
        saveSettings()
    }

    public func saveSettings() {
        statusMessage = nil
        statusIsError = false
        if let encoded = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(encoded, forKey: Self.configDefaultsKey)
        }
        do {
            let trimmedKey = apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedKey.isEmpty {
                try secretStore.deleteSecret()
            } else {
                try secretStore.saveSecret(trimmedKey)
            }
            statusMessage = "配置已安全保存（API Key 已加密存入 macOS Keychain）"
        } catch {
            statusIsError = true
            statusMessage = error.localizedDescription
        }
    }

    public func testConnection() async {
        saveSettings()
        isTestingConnection = true
        statusMessage = nil
        statusIsError = false
        defer { isTestingConnection = false }

        do {
            let result = try await client.testConnection(
                config: config,
                apiKey: apiKeyInput.isEmpty ? nil : apiKeyInput
            )
            statusMessage = "连接成功！响应延迟 \(result.latencyMs) ms（模型：\(config.modelName)）"
        } catch {
            statusIsError = true
            statusMessage = error.localizedDescription
        }
    }

    public func fetchModelList() async {
        isFetchingModels = true
        statusMessage = nil
        statusIsError = false
        defer { isFetchingModels = false }

        do {
            let models = try await client.fetchModels(
                config: config,
                apiKey: apiKeyInput.isEmpty ? nil : apiKeyInput
            )
            availableModels = models
            if let first = models.first, config.modelName.isEmpty {
                config.modelName = first
            }
            statusMessage = "已拉取 \(models.count) 个可用模型"
        } catch {
            statusIsError = true
            statusMessage = "拉取模型列表失败：\(error.localizedDescription)"
        }
    }

    public func analyzeSingle(item: CleanItem, forceRefresh: Bool = false) async -> AIItemAdvice {
        await currentAdvisorService.analyzeSingle(
            item: item,
            config: config,
            apiKey: apiKeyInput.isEmpty ? nil : apiKeyInput,
            forceRefresh: forceRefresh
        )
    }

    public func analyzeBatch(items: [CleanItem], forceRefresh: Bool = false) async -> [String: AIItemAdvice] {
        await currentAdvisorService.analyzeBatch(
            items: items,
            config: config,
            apiKey: apiKeyInput.isEmpty ? nil : apiKeyInput,
            forceRefresh: forceRefresh
        )
    }
}

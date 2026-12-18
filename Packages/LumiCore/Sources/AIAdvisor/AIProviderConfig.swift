import Foundation

public struct AIProviderPreset: Identifiable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let defaultBaseURL: String
    public let defaultModel: String
    public let requiresAPIKey: Bool

    public static let builtInPresets: [AIProviderPreset] = [
        AIProviderPreset(
            id: "openai",
            name: "OpenAI 官方",
            defaultBaseURL: "https://api.openai.com/v1",
            defaultModel: "gpt-4o-mini",
            requiresAPIKey: true
        ),
        AIProviderPreset(
            id: "deepseek",
            name: "DeepSeek",
            defaultBaseURL: "https://api.deepseek.com/v1",
            defaultModel: "deepseek-chat",
            requiresAPIKey: true
        ),
        AIProviderPreset(
            id: "relay",
            name: "自定义中转站（OpenAI 兼容）",
            defaultBaseURL: "https://your-relay-domain.com/v1",
            defaultModel: "gpt-4o-mini",
            requiresAPIKey: true
        ),
        AIProviderPreset(
            id: "ollama",
            name: "本地 Ollama（零外发）",
            defaultBaseURL: "http://localhost:11434/v1",
            defaultModel: "qwen2.5:7b",
            requiresAPIKey: false
        )
    ]
}

public struct AIProviderConfig: Codable, Sendable, Equatable {
    public var providerName: String
    public var baseURL: String
    public var modelName: String
    public var isEnabled: Bool
    public var timeoutSeconds: TimeInterval

    public init(
        providerName: String = "自定义中转站（OpenAI 兼容）",
        baseURL: String = "https://api.openai.com/v1",
        modelName: String = "gpt-4o-mini",
        isEnabled: Bool = false,
        timeoutSeconds: TimeInterval = 30
    ) {
        self.providerName = providerName
        self.baseURL = baseURL
        self.modelName = modelName
        self.isEnabled = isEnabled
        self.timeoutSeconds = timeoutSeconds
    }

    public func normalizedBaseURL() throws -> URL {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              components.host != nil
        else {
            throw AIClientError.invalidBaseURL(baseURL)
        }

        var path = components.path
        while path.hasSuffix("/") {
            path.removeLast()
        }
        if path.isEmpty {
            path = "/v1"
        }
        components.path = path

        guard let url = components.url else {
            throw AIClientError.invalidBaseURL(baseURL)
        }
        return url
    }

    public func chatCompletionsURL() throws -> URL {
        let base = try normalizedBaseURL()
        if base.path.hasSuffix("/chat/completions") {
            return base
        }
        return base.appendingPathComponent("chat/completions")
    }

    public func modelsURL() throws -> URL {
        let base = try normalizedBaseURL()
        return base.appendingPathComponent("models")
    }
}

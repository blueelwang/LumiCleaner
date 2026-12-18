import Foundation

public enum AIClientError: Error, LocalizedError, Sendable {
    case invalidBaseURL(String)
    case emptyResponse
    case httpError(statusCode: Int, message: String)
    case decodingError(String)

    public var errorDescription: String? {
        switch self {
        case let .invalidBaseURL(url):
            return "无效的 API 地址：\(url)"
        case .emptyResponse:
            return "大模型返回内容为空"
        case let .httpError(code, message):
            return "接口请求失败（HTTP \(code)）：\(message)"
        case let .decodingError(detail):
            return "解析模型响应失败：\(detail)"
        }
    }
}

public struct AIConnectionTestResult: Sendable, Equatable {
    public let succeeded: Bool
    public let latencyMs: Int
    public let replyPreview: String

    public init(succeeded: Bool, latencyMs: Int, replyPreview: String) {
        self.succeeded = succeeded
        self.latencyMs = latencyMs
        self.replyPreview = replyPreview
    }
}

public protocol AIChatCompleting: Sendable {
    func completeChat(
        config: AIProviderConfig,
        apiKey: String?,
        systemPrompt: String,
        userPrompt: String
    ) async throws -> String
}

/// 零第三方依赖的 OpenAI 兼容协议客户端，支持官方接口、各类中转站及本地 Ollama。
public struct OpenAICompatibleClient: AIChatCompleting, Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func completeChat(
        config: AIProviderConfig,
        apiKey: String?,
        systemPrompt: String,
        userPrompt: String
    ) async throws -> String {
        let url = try config.chatCompletionsURL()
        var request = URLRequest(url: url, timeoutInterval: config.timeoutSeconds)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let apiKey, !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            request.setValue("Bearer \(apiKey.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization")
        }

        let payload = ChatCompletionRequest(
            model: config.modelName,
            temperature: 0.1,
            messages: [
                .init(role: "system", content: systemPrompt),
                .init(role: "user", content: userPrompt)
            ]
        )
        request.httpBody = try JSONEncoder().encode(payload)

        let (data, response) = try await session.data(for: request)
        try validateHTTPResponse(response: response, data: data)

        do {
            let decoded = try JSONDecoder().decode(ChatCompletionResponse.self, from: data)
            guard let content = decoded.choices.first?.message.content,
                  !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else {
                throw AIClientError.emptyResponse
            }
            return content
        } catch let error as AIClientError {
            throw error
        } catch {
            throw AIClientError.decodingError(error.localizedDescription)
        }
    }

    public func testConnection(
        config: AIProviderConfig,
        apiKey: String?
    ) async throws -> AIConnectionTestResult {
        let start = Date()
        let reply = try await completeChat(
            config: config,
            apiKey: apiKey,
            systemPrompt: "You are a health check responder.",
            userPrompt: "Reply with 'ok'."
        )
        let latencyMs = max(0, Int(Date().timeIntervalSince(start) * 1000))
        return AIConnectionTestResult(
            succeeded: true,
            latencyMs: latencyMs,
            replyPreview: String(reply.prefix(80))
        )
    }

    public func fetchModels(
        config: AIProviderConfig,
        apiKey: String?
    ) async throws -> [String] {
        let url = try config.modelsURL()
        var request = URLRequest(url: url, timeoutInterval: config.timeoutSeconds)
        request.httpMethod = "GET"
        if let apiKey, !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            request.setValue("Bearer \(apiKey.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization")
        }

        let (data, response) = try await session.data(for: request)
        try validateHTTPResponse(response: response, data: data)

        let decoded = try JSONDecoder().decode(ModelsListResponse.self, from: data)
        return decoded.data.map(\.id).sorted()
    }

    private func validateHTTPResponse(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else {
            throw AIClientError.emptyResponse
        }
        guard (200...299).contains(http.statusCode) else {
            if let apiError = try? JSONDecoder().decode(APIErrorEnvelope.self, from: data),
               let message = apiError.error?.message, !message.isEmpty {
                throw AIClientError.httpError(statusCode: http.statusCode, message: message)
            }
            let fallback = String(data: data, encoding: .utf8)?.prefix(200) ?? "HTTP \(http.statusCode)"
            throw AIClientError.httpError(statusCode: http.statusCode, message: String(fallback))
        }
    }
}

private struct ChatCompletionRequest: Encodable {
    struct Message: Encodable {
        let role: String
        let content: String
    }
    let model: String
    let temperature: Double
    let messages: [Message]
}

private struct ChatCompletionResponse: Decodable {
    struct Choice: Decodable {
        struct Message: Decodable {
            let content: String?
        }
        let message: Message
    }
    let choices: [Choice]
}

private struct ModelsListResponse: Decodable {
    struct ModelEntry: Decodable {
        let id: String
    }
    let data: [ModelEntry]
}

private struct APIErrorEnvelope: Decodable {
    struct ErrorDetail: Decodable {
        let message: String?
    }
    let error: ErrorDetail?
}

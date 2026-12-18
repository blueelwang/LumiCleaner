import Foundation
import XCTest
@testable import AIAdvisor

private final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

final class OpenAICompatibleClientTests: XCTestCase {
    private func makeStubSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: config)
    }

    func testNormalizesCustomRelayBaseURLWithAndWithoutTrailingSlash() throws {
        let configA = AIProviderConfig(
            providerName: "Relay",
            baseURL: "https://relay.example.com/v1/",
            modelName: "gpt-4o-mini"
        )
        let configB = AIProviderConfig(
            providerName: "Relay",
            baseURL: "https://relay.example.com/v1",
            modelName: "gpt-4o-mini"
        )
        let configC = AIProviderConfig(
            providerName: "RelayRoot",
            baseURL: "https://relay.example.com",
            modelName: "deepseek-chat"
        )

        XCTAssertEqual(try configA.chatCompletionsURL().absoluteString, "https://relay.example.com/v1/chat/completions")
        XCTAssertEqual(try configB.chatCompletionsURL().absoluteString, "https://relay.example.com/v1/chat/completions")
        XCTAssertEqual(try configC.chatCompletionsURL().absoluteString, "https://relay.example.com/v1/chat/completions")
        XCTAssertEqual(try configB.modelsURL().absoluteString, "https://relay.example.com/v1/models")
    }

    func testConnectionTestParsesSuccessAndAuthorizationHeader() async throws {
        StubURLProtocol.handler = { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer sk-test-relay-key")
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            let body = """
            {
              "choices": [
                { "message": { "role": "assistant", "content": "pong" } }
              ]
            }
            """.data(using: .utf8)!
            return (response, body)
        }

        let client = OpenAICompatibleClient(session: makeStubSession())
        let config = AIProviderConfig(
            providerName: "CustomRelay",
            baseURL: "https://relay.example.com/v1",
            modelName: "gpt-4o-mini"
        )

        let result = try await client.testConnection(config: config, apiKey: "sk-test-relay-key")
        XCTAssertTrue(result.succeeded)
        XCTAssertGreaterThanOrEqual(result.latencyMs, 0)
    }

    func testFetchModelsReturnsSortedIDs() async throws {
        StubURLProtocol.handler = { request in
            XCTAssertTrue(request.url?.absoluteString.hasSuffix("/models") == true)
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            let body = """
            {
              "data": [
                { "id": "gpt-4o-mini" },
                { "id": "deepseek-chat" }
              ]
            }
            """.data(using: .utf8)!
            return (response, body)
        }

        let client = OpenAICompatibleClient(session: makeStubSession())
        let config = AIProviderConfig(
            providerName: "CustomRelay",
            baseURL: "https://relay.example.com/v1",
            modelName: "gpt-4o-mini"
        )

        let models = try await client.fetchModels(config: config, apiKey: "sk-key")
        XCTAssertEqual(models, ["deepseek-chat", "gpt-4o-mini"])
    }

    func testUnauthorizedReturnsTypedError() async {
        StubURLProtocol.handler = { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 401,
                httpVersion: nil,
                headerFields: nil
            )!
            let body = #"{"error":{"message":"Invalid API key"}}"#.data(using: .utf8)!
            return (response, body)
        }

        let client = OpenAICompatibleClient(session: makeStubSession())
        let config = AIProviderConfig(
            providerName: "Relay",
            baseURL: "https://relay.example.com/v1",
            modelName: "gpt-4o-mini"
        )

        do {
            _ = try await client.testConnection(config: config, apiKey: "bad-key")
            XCTFail("Expected unauthorized error")
        } catch let error as AIClientError {
            if case .httpError(let statusCode, _) = error {
                XCTAssertEqual(statusCode, 401)
            } else {
                XCTFail("Unexpected AIClientError: \(error)")
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}

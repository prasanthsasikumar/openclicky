//
//  CustomEndpointTests.swift
//  OpenClickyTests
//
//  The custom answer source (issue #105): the address a person types becomes the place questions
//  are posted; it answers only with an address and a model; no key is sent when none is saved; a
//  model that takes no tools is asked again without them; and an app that is not running is said
//  in plain words. Canned transports only: no network, no files.
//

import Foundation
import Testing
@testable import OpenClicky

/// Answers each request with the next canned response and records what was sent.
private final class ScriptedTransport: @unchecked Sendable {
    struct Canned { var status = 200; var lines: [String]; var failure: URLError? }
    private let lock = NSLock()
    private var remaining: [Canned]
    private var recorded: [URLRequest] = []

    init(_ responses: [Canned]) { remaining = responses }

    var requests: [URLRequest] { lock.withLock { recorded } }

    var transport: AnswerHTTPTransport {
        { [self] request in
            let canned: Canned = lock.withLock {
                recorded.append(request)
                return remaining.isEmpty ? Canned(lines: []) : remaining.removeFirst()
            }
            if let failure = canned.failure { throw failure }
            let stream = AsyncThrowingStream<String, Error> { continuation in
                for line in canned.lines { continuation.yield(line) }
                continuation.finish()
            }
            return AnswerHTTPResponseLines(statusCode: canned.status, bodyLines: stream)
        }
    }
}

private func body(of request: URLRequest) -> [String: Any] {
    guard let data = request.httpBody, let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [:] }
    return object
}

private let answerLines = [
    #"data: {"choices":[{"delta":{"content":"red"}}]}"#,
    #"data: {"choices":[{"delta":{},"finish_reason":"stop"}]}"#,
    "data: [DONE]",
]

private let oneTool = AnswerRequest.Tool(name: "open_app", description: "opens an app",
                                         inputSchemaJSON: Data(#"{"type":"object","properties":{"name":{"type":"string"}}}"#.utf8))

private func question(tools: [AnswerRequest.Tool] = []) -> AnswerRequest {
    AnswerRequest(images: [AnswerRequest.Image(data: Data([1, 2, 3]), label: "screen", mediaType: "image/png")],
                  systemPrompt: "be brief", history: [], userPrompt: "what is this?", tools: tools)
}

struct CustomEndpointTests {
    // MARK: the address

    @Test(arguments: [
        ("http://localhost:11434", "http://localhost:11434/v1/chat/completions"),
        ("http://localhost:11434/v1/", "http://localhost:11434/v1/chat/completions"),
        ("localhost:1234/v1", "http://localhost:1234/v1/chat/completions"),
        ("192.168.1.20:8080", "http://192.168.1.20:8080/v1/chat/completions"),
        ("https://router.requesty.ai/v1", "https://router.requesty.ai/v1/chat/completions"),
        ("router.requesty.ai/v1", "https://router.requesty.ai/v1/chat/completions"),
        ("https://api.example.com/v1/chat/completions", "https://api.example.com/v1/chat/completions"),
        ("  http://studio.local:1234/v1  ", "http://studio.local:1234/v1/chat/completions"),
        ("https://gateway.example.com/openai/v1?api-version=2", "https://gateway.example.com/openai/v1/chat/completions?api-version=2"),
    ])
    func aTypedAddressBecomesWhereQuestionsArePosted(typed: String, expected: String) throws {
        #expect(try CustomEndpoint.chatCompletionsURL(from: typed)?.absoluteString == expected)
    }

    @Test func nothingTypedIsNoEndpoint() throws {
        #expect(try CustomEndpoint.chatCompletionsURL(from: nil) == nil)
        #expect(try CustomEndpoint.chatCompletionsURL(from: "   ") == nil)
    }

    /// A key and a screenshot never cross the internet unencrypted.
    @Test func plainHTTPIsOnlyForAComputerOnThisNetwork() {
        #expect(throws: CustomEndpoint.AddressError.plainHTTPOffNetwork) { try CustomEndpoint.chatCompletionsURL(from: "http://api.example.com/v1") }
        #expect(CustomEndpoint.AddressError.plainHTTPOffNetwork.sentence == "http only works for a computer on your network. use https.")
        #expect(throws: CustomEndpoint.AddressError.schemeNotHTTP) { try CustomEndpoint.chatCompletionsURL(from: "ftp://x") }
    }

    @Test(arguments: [
        ("localhost", true), ("127.0.0.1", true), ("10.0.0.7", true), ("172.16.4.1", true), ("172.31.255.1", true),
        ("172.32.0.1", false), ("192.168.1.14", true), ("169.254.3.3", true), ("100.64.0.1", true), ("100.128.0.1", false),
        ("8.8.8.8", false), ("studio.local", true), ("mini", true), ("api.openai.com", false),
        ("[::1]", true), ("fe80::1", true), ("fd12:3456::1", true), ("2001:db8::1", false),
    ])
    func whichHostsAreOnThisNetwork(host: String, expected: Bool) {
        #expect(CustomEndpoint.isOnThisNetwork(host: host) == expected)
    }

    @Test func theModelListSitsBesideTheChatAddress() throws {
        let chat = try #require(try CustomEndpoint.chatCompletionsURL(from: "http://localhost:11434/v1"))
        #expect(CustomEndpoint.modelsURL(forChatCompletionsURL: chat)?.absoluteString == "http://localhost:11434/v1/models")
        let listed = CustomEndpoint.modelIds(fromModelsBody: Data(#"{"object":"list","data":[{"id":"llama3.2-vision"},{"id":"qwen3"},{"id":""}]}"#.utf8))
        #expect(listed == ["llama3.2-vision", "qwen3"])
        #expect(CustomEndpoint.modelIds(fromModelsBody: Data("not json".utf8)).isEmpty)
    }

    // MARK: whether it can answer, and when

    @Test func itAnswersOnceItHasAnAddressThatCanBeUsed() {
        func credentials(address: String?, model: String?) -> ProviderCredentials {
            ProviderCredentials(openAIKey: nil, anthropicKey: nil, accountToken: nil, customEndpointAddress: address, customEndpointModel: model)
        }
        #expect(credentials(address: "http://localhost:11434/v1", model: "llama3.2-vision").canAnswer(with: .customOpenAI))
        // No model named is fine: the first one it serves is asked.
        #expect(credentials(address: "http://localhost:11434/v1", model: nil).canAnswer(with: .customOpenAI))
        #expect(!credentials(address: nil, model: "llama3.2-vision").canAnswer(with: .customOpenAI))
        // An address that cannot be used is no endpoint: automatic never picks it.
        #expect(!credentials(address: "http://api.example.com/v1", model: "m").canAnswer(with: .customOpenAI))
    }

    @Test func itComesAfterOwnKeysAndBeforeThePlansAndTheAccount() {
        let credentials = ProviderCredentials(openAIKey: nil, anthropicKey: nil, accountToken: "t", groqKey: "q", openCodeKey: "z",
                                              customEndpointAddress: "localhost:11434", customEndpointModel: "m", codexPlanOn: true)
        #expect(credentials.answerSourcesInOrder == [.groq, .openCode, .customOpenAI, .codexPlan, .openClickyAccount])
        let alone = ProviderCredentials(openAIKey: nil, anthropicKey: nil, accountToken: nil,
                                        customEndpointAddress: "localhost:11434", customEndpointModel: "m")
        #expect(ProviderRouter.route(for: .claude, credentials: alone) == .answerProvider(.customOpenAI))
    }

    @Test func theSettingsFileCarriesItsThreeFields() throws {
        let file = #"{"customOpenAIUrl":"http://localhost:11434/v1","customOpenAIKey":"k","answerModels":{"customOpenAI":"llama3.2-vision"}}"#
        let settings = try JSONDecoder().decode(OpenClickyShellSettings.self, from: Data(file.utf8))
        let credentials = ProviderCredentials(settings: settings)
        #expect(credentials.customEndpointURL?.absoluteString == "http://localhost:11434/v1/chat/completions")
        #expect(credentials.customEndpointKey == "k")
        #expect(credentials.customEndpointModel == "llama3.2-vision")
        #expect(AnswerSource(rawValue: "customOpenAI") == .customOpenAI)
        #expect(AnswerSource.customOpenAI.defaultModel == nil)
    }

    @Test func theFactoryBuildsItFromTheAddressAndModel() async throws {
        let credentials = ProviderCredentials(openAIKey: nil, anthropicKey: nil, accountToken: nil,
                                              customEndpointAddress: "localhost:11434", customEndpointModel: "llama3.2-vision")
        let provider = try #require(try await AnswerProviderFactory.make(for: .customOpenAI, credentials: credentials,
                                                                         modelOverrides: ["customOpenAI": "llama3.2-vision"]) as? OpenAIChatAnswerProvider)
        #expect(provider.endpoint?.absoluteString == "http://localhost:11434/v1/chat/completions")
        #expect(provider.model == "llama3.2-vision")
        #expect(provider.apiKey == nil)

    }

    @Test func withNoModelNamedTheFirstThatSeesImagesIsAsked() {
        #expect(CustomEndpoint.defaultModel(among: ["qwen3", "llama3.2-vision", "llava"]) == "llama3.2-vision")
        #expect(CustomEndpoint.defaultModel(among: ["qwen3", "phi4"]) == "qwen3")
        #expect(CustomEndpoint.defaultModel(among: []) == nil)
        #expect(CustomEndpoint.looksLikeItSeesImages("Qwen2.5-VL-7B"))
        #expect(!CustomEndpoint.looksLikeItSeesImages("deepseek-r1"))
    }

    // MARK: the request

    @Test func noKeyMeansNoAuthorizationHeader() throws {
        let endpoint = try #require(try CustomEndpoint.chatCompletionsURL(from: "localhost:11434"))
        let withoutKey = try OpenAIChatAnswerProvider.makeURLRequest(source: .customOpenAI, apiKey: nil, model: "m", answerRequest: question(), endpoint: endpoint)
        #expect(withoutKey.url == endpoint)
        #expect(withoutKey.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(withoutKey.value(forHTTPHeaderField: "HTTP-Referer") == nil)
        let sent = body(of: withoutKey)
        #expect(sent["model"] as? String == "m")
        #expect(sent["max_tokens"] as? Int == 1024)
        #expect(sent["max_completion_tokens"] == nil)
        #expect(sent["thinking"] == nil)

        let withKey = try OpenAIChatAnswerProvider.makeURLRequest(source: .customOpenAI, apiKey: "rq-1", model: "m", answerRequest: question(), endpoint: endpoint)
        #expect(withKey.value(forHTTPHeaderField: "Authorization") == "Bearer rq-1")
    }

    @Test func aModelThatTakesNoToolsIsAskedAgainWithoutThem() async throws {
        let scripted = ScriptedTransport([
            .init(status: 400, lines: [#"{"error":{"message":"registry.ollama.ai/library/llava:latest does not support tools"}}"#]),
            .init(lines: answerLines),
        ])
        let endpoint = try #require(try CustomEndpoint.chatCompletionsURL(from: "localhost:11434"))
        let provider = OpenAIChatAnswerProvider(source: .customOpenAI, apiKey: nil, model: "llava", endpoint: endpoint, transport: scripted.transport)
        let result = try await provider.answer(question(tools: [oneTool])) { _ in }
        #expect(result.text == "red")
        #expect(scripted.requests.count == 2)
        #expect(body(of: scripted.requests[0])["tools"] != nil)
        #expect(body(of: scripted.requests[1])["tools"] == nil)
    }

    @Test func anyOtherRefusalIsNotAskedAgain() async throws {
        let endpoint = try #require(try CustomEndpoint.chatCompletionsURL(from: "localhost:11434"))
        for (status, message) in [(404, "model 'nope' not found"), (400, "context length exceeded"), (500, "tool runner crashed")] {
            let scripted = ScriptedTransport([.init(status: status, lines: [#"{"error":{"message":"\#(message)"}}"#]), .init(lines: answerLines)])
            let provider = OpenAIChatAnswerProvider(source: .customOpenAI, apiKey: nil, model: "m", endpoint: endpoint, transport: scripted.transport)
            await #expect(throws: AnswerProviderError(source: .customOpenAI, status: status, message: message)) {
                try await provider.answer(question(tools: [oneTool])) { _ in }
            }
            #expect(scripted.requests.count == 1)
        }
        // A vendor's refusal about tools is theirs to report: only the custom source asks again.
        let vendor = ScriptedTransport([.init(status: 400, lines: [#"{"error":{"message":"tools are not supported"}}"#]), .init(lines: answerLines)])
        let groq = OpenAIChatAnswerProvider(source: .groq, apiKey: "k", model: "m", transport: vendor.transport)
        await #expect(throws: AnswerProviderError.self) { try await groq.answer(question(tools: [oneTool])) { _ in } }
        #expect(vendor.requests.count == 1)
    }

    @Test func anAppThatIsNotRunningIsSaidInPlainWords() async throws {
        let scripted = ScriptedTransport([.init(lines: [], failure: URLError(.cannotConnectToHost))])
        let endpoint = try #require(try CustomEndpoint.chatCompletionsURL(from: "localhost:11434"))
        let provider = OpenAIChatAnswerProvider(source: .customOpenAI, apiKey: nil, model: "m", endpoint: endpoint, transport: scripted.transport)
        await #expect(throws: AnswerProviderError(source: .customOpenAI, status: 0,
                                                  message: "nothing answered at localhost:11434. check that the app serving it (ollama, for example) is running.")) {
            try await provider.answer(question()) { _ in }
        }
    }
}

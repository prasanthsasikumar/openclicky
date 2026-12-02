//
//  OpenRouterModelChoiceTests.swift
//  OpenClickyTests
//
//  Settings → Keys → OpenRouter → Model (issue #77): the model typed there is the one the answer
//  request names, empty or blank means the default, and what the field writes is what shell.json's
//  `answerModels` holds. No network, no files.
//

import Foundation
import Testing
@testable import OpenClicky

struct OpenRouterModelChoiceTests {
    private let onlyOpenRouter = ProviderCredentials(openAIKey: nil, anthropicKey: nil, accountToken: nil, openRouterKey: "sk-or-test")

    private var sampleRequest: AnswerRequest {
        AnswerRequest(images: [AnswerRequest.Image(data: Data([1, 2, 3]), label: "screen 1 of 1 (10x10)", mediaType: "image/png")],
                      systemPrompt: "You are Clicky.", history: [], userPrompt: "what is this?", tools: [], maxTokens: 256)
    }

    private func requestedModel(overrides: [String: String]) async throws -> String? {
        let provider = try await AnswerProviderFactory.make(for: .openRouter, credentials: onlyOpenRouter, modelOverrides: overrides)
        let openRouter = try #require(provider as? OpenAIChatAnswerProvider)
        let urlRequest = try OpenAIChatAnswerProvider.makeURLRequest(source: openRouter.source, apiKey: openRouter.apiKey,
                                                                     model: openRouter.model, answerRequest: sampleRequest)
        #expect(urlRequest.url?.host == "openrouter.ai")
        let body = try #require(try JSONSerialization.jsonObject(with: urlRequest.httpBody ?? Data()) as? [String: Any])
        return body["model"] as? String
    }

    @Test func theTypedModelIsTheOneTheRequestNames() async throws {
        #expect(try await requestedModel(overrides: ["openRouter": "deepseek/deepseek-chat-v3.1"]) == "deepseek/deepseek-chat-v3.1")
        #expect(try await requestedModel(overrides: ["openRouter": "  openai/gpt-4.1-mini \n"]) == "openai/gpt-4.1-mini")
        // A hand-written shell.json may spell the key in lower case.
        #expect(try await requestedModel(overrides: ["openrouter": "x-ai/grok-4"]) == "x-ai/grok-4")
    }

    @Test func emptyOrBlankMeansTheDefault() async throws {
        let defaultModel = try #require(AnswerSource.openRouter.defaultModel)
        #expect(try await requestedModel(overrides: [:]) == defaultModel)
        #expect(try await requestedModel(overrides: ["openRouter": ""]) == defaultModel)
        #expect(try await requestedModel(overrides: ["openRouter": "   "]) == defaultModel)
        // Another source's model is not OpenRouter's.
        #expect(try await requestedModel(overrides: ["groq": "llama"]) == defaultModel)
    }

    @Test func theFieldWritesTheSameOverrideShellJSONHolds() {
        #expect(AnswerModelOverrides.setting(" google/gemma-3 ", for: .openRouter, in: nil) == ["openRouter": "google/gemma-3"])
        // Empty removes it (and any other spelling of the key), leaving other sources alone.
        #expect(AnswerModelOverrides.setting("", for: .openRouter, in: ["openrouter": "a/b", "groq": "llama"]) == ["groq": "llama"])
        #expect(AnswerModelOverrides.setting("  ", for: .openRouter, in: ["openRouter": "a/b"]) == nil)
        #expect(AnswerModelOverrides.setting("c/d", for: .openRouter, in: ["openrouter": "a/b"]) == ["openRouter": "c/d"])
    }

    @Test func aShellJSONOverrideDecodes() throws {
        let json = Data(#"{"openRouterApiKey":"sk-or-test","answerModels":{"openRouter":"openai/gpt-4.1-mini"}}"#.utf8)
        let settings = try JSONDecoder().decode(OpenClickyShellSettings.self, from: json)
        #expect(AnswerModelOverrides.model(for: .openRouter, in: settings.answerModels ?? [:]) == "openai/gpt-4.1-mini")
    }
}

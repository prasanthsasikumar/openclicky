//
//  AnswerProviderFactory.swift
//  OpenClicky
//
//  The provider for a source ProviderRouter picked: the key it needs from the credentials, the
//  model (shell.json `answerModels`, else the source's default), and for the two plans the CLI's
//  path on this Mac.
//

import Foundation

nonisolated enum AnswerProviderFactory {
    static func make(for source: AnswerSource, credentials: ProviderCredentials,
                     modelOverrides: [String: String]) async throws -> AnswerProvider {
        let model = AnswerModelOverrides.model(for: source, in: modelOverrides) ?? source.defaultModel
        switch source {
        case .openAI, .openRouter, .groq, .mistral, .xai, .deepseek, .openCode:
            guard let key = credentials.key(for: source), let model else { throw missing(source, "add its key in settings, account.") }
            return OpenAIChatAnswerProvider(source: source, apiKey: key, model: model)
        case .customOpenAI:
            let endpoint: URL?
            do {
                endpoint = try CustomEndpoint.chatCompletionsURL(from: credentials.customEndpointAddress)
            } catch {
                throw missing(source, error.sentence)
            }
            guard let endpoint else { throw missing(source, "add its address in settings, keys and plans.") }
            // No model named: the first one it serves, preferring one that sees images (a question
            // carries a screenshot), as the Windows client does.
            var named = model ?? credentials.customEndpointModel
            if named == nil {
                named = CustomEndpoint.defaultModel(among: await CustomEndpoint.listModels(address: credentials.customEndpointAddress, apiKey: credentials.customEndpointKey))
            }
            guard let model = named else {
                throw missing(source, "couldn’t read which models it has. name one in settings, keys and plans, and check that the app serving it is running.")
            }
            return OpenAIChatAnswerProvider(source: source, apiKey: credentials.customEndpointKey, model: model, endpoint: endpoint,
                                            transport: AnswerHTTPTransports.urlSessionFailingAtOnce)
        case .gemini:
            guard let key = credentials.geminiKey, let model else { throw missing(source, "add its key in settings, account.") }
            return GeminiAnswerProvider(apiKey: key, model: model)
        case .claudeCodePlan:
            guard let path = await PlanCLIs.claudeCodePath() else {
                throw missing(source, "the claude code app (claude) isn't installed on this mac.")
            }
            return ClaudeCodeAnswerProvider(executablePath: path, model: model)
        case .codexPlan:
            guard let path = await PlanCLIs.codexPath() else {
                throw missing(source, "codex isn't installed on this mac.")
            }
            return CodexAnswerProvider(executablePath: path, model: model)
        case .anthropic, .openClickyAccount:
            // ClaudeAPI answers these itself; the router never hands them over.
            throw missing(source, "answers through openclicky's own path.")
        }
    }

    private static func missing(_ source: AnswerSource, _ sentence: String) -> AnswerProviderError {
        AnswerProviderError(source: source, status: 0, message: sentence)
    }
}

/// shell.json's `answerModels`: one model id per source, keyed by AnswerSource's raw value
/// ("openRouter"). Settings → Keys writes the OpenRouter one; a hand-written file may spell the
/// key in another case ("openrouter"), which is read the same.
nonisolated enum AnswerModelOverrides {
    /// The model named for this source, trimmed; nil when none is (empty means the default).
    static func model(for source: AnswerSource, in overrides: [String: String]) -> String? {
        let named = overrides[source.rawValue]
            ?? overrides.first { $0.key.caseInsensitiveCompare(source.rawValue) == .orderedSame }?.value
        let trimmed = (named ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// The overrides with this source's model set to `model` (trimmed), or removed when it is
    /// empty, along with any other spelling of its key; nil when nothing is left.
    static func setting(_ model: String?, for source: AnswerSource, in overrides: [String: String]?) -> [String: String]? {
        var updated = (overrides ?? [:]).filter { $0.key.caseInsensitiveCompare(source.rawValue) != .orderedSame }
        let trimmed = (model ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { updated[source.rawValue] = trimmed }
        return updated.isEmpty ? nil : updated
    }
}

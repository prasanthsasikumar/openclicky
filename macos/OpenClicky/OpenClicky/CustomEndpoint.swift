//
//  CustomEndpoint.swift
//  OpenClicky
//
//  The "customOpenAI" answer source (issue #105): any service that speaks OpenAI's Chat Completions
//  format, at an address the person types. Ollama, LM Studio and llama.cpp on this Mac or another
//  computer on the network; Requesty or a company gateway on the internet. shell.json holds the
//  address (`customOpenAIUrl`), an optional key (`customOpenAIKey`) and the model
//  (`answerModels.customOpenAI`; with none named, the first the endpoint serves, preferring one
//  that sees images).
//
//  The Windows client has had this source under the same names since 0.11.0 (its LocalModels.cs
//  is where the model choice comes from); the Linux client reads the same fields (answers.py).
//

import Foundation

nonisolated enum CustomEndpoint {
    /// Why a typed address cannot be used, in the words Settings shows.
    struct AddressError: Error, Equatable {
        let sentence: String

        static let notAnAddress = AddressError(sentence: "that doesn’t look like an address. try http://localhost:11434/v1")
        static let schemeNotHTTP = AddressError(sentence: "the address has to start with http:// or https://")
        /// A key and the screen would cross the internet unencrypted.
        static let plainHTTPOffNetwork = AddressError(sentence: "http only works for a computer on your network. use https.")
    }

    static let chatCompletionsSuffix = "/chat/completions"

    /// Where questions are posted, from what the person typed: nil for nothing typed.
    /// - no scheme: http for a computer on this network, https for anything else
    /// - http only to a computer on this network
    /// - a bare host gets /v1/chat/completions; a base address (…/v1) gets /chat/completions; a
    ///   full address is kept
    static func chatCompletionsURL(from typed: String?) throws(AddressError) -> URL? {
        let trimmed = (typed ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        var withScheme = trimmed
        if !trimmed.contains("://") {
            // "localhost:1234/v1" parses with "localhost" as its scheme, so the host is read from
            // an http address first.
            guard let host = URLComponents(string: "http://" + trimmed)?.host, !host.isEmpty else { throw .notAnAddress }
            withScheme = (isOnThisNetwork(host: host) ? "http://" : "https://") + trimmed
        }
        guard var components = URLComponents(string: withScheme), let scheme = components.scheme?.lowercased() else { throw .notAnAddress }
        guard scheme == "http" || scheme == "https" else { throw .schemeNotHTTP }
        guard let host = components.host, !host.isEmpty else { throw .notAnAddress }
        if scheme == "http" && !isOnThisNetwork(host: host) { throw .plainHTTPOffNetwork }

        var path = components.path
        while path.hasSuffix("/") { path.removeLast() }
        if path.isEmpty {
            path = "/v1" + chatCompletionsSuffix
        } else if !path.hasSuffix(chatCompletionsSuffix) {
            path += chatCompletionsSuffix
        }
        components.path = path
        components.scheme = scheme
        guard let url = components.url else { throw .notAnAddress }
        return url
    }

    /// The address that lists the endpoint's models (`GET …/models`), beside its chat address.
    static func modelsURL(forChatCompletionsURL chatCompletionsURL: URL) -> URL? {
        guard var components = URLComponents(url: chatCompletionsURL, resolvingAgainstBaseURL: false),
              components.path.hasSuffix(chatCompletionsSuffix) else { return nil }
        components.path = String(components.path.dropLast(chatCompletionsSuffix.count)) + "/models"
        return components.url
    }

    /// Whether `host` is this Mac or a computer on the same network: localhost, a .local name, a
    /// name without a dot, or a private, loopback or link-local address.
    static func isOnThisNetwork(host rawHost: String) -> Bool {
        let host = rawHost.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if host.contains(":") { return isLocalIPv6(host) }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { part in part.allSatisfy(\.isNumber) ? Int(part) : nil }
        if parts.count == 4, numbers.count == 4, numbers.allSatisfy({ (0...255).contains($0) }) {
            switch (numbers[0], numbers[1]) {
            case (127, _), (10, _), (192, 168), (169, 254): return true
            case (172, 16...31): return true
            case (100, 64...127): return true // carrier-grade NAT range, which Tailscale uses
            default: return false
            }
        }
        if host == "localhost" || host.hasSuffix(".local") { return true }
        return !host.contains(".")
    }

    private static func isLocalIPv6(_ host: String) -> Bool {
        let address = host.split(separator: "%").first.map(String.init) ?? host // drop a zone id
        if address == "::1" { return true }
        guard let firstGroup = address.split(separator: ":", omittingEmptySubsequences: false).first,
              let value = UInt16(firstGroup, radix: 16) else { return false }
        return (value & 0xffc0) == 0xfe80 || (value & 0xfe00) == 0xfc00
    }

    /// "localhost:11434", for sentences about the endpoint.
    static func hostAndPort(of url: URL) -> String {
        let host = url.host ?? url.absoluteString
        return url.port.map { "\(host):\($0)" } ?? host
    }

    /// The model ids in a `GET …/models` answer: OpenAI's `{"data":[{"id":…}]}`, which Ollama,
    /// LM Studio and llama.cpp all send. Empty for anything else.
    static func modelIds(fromModelsBody body: Data) -> [String] {
        guard let object = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any],
              let entries = object["data"] as? [[String: Any]] else { return [] }
        return entries.compactMap { $0["id"] as? String }.filter { !$0.isEmpty }
    }

    /// Names that usually mean a model sees images (the Windows client's list, LocalModels.cs).
    static let visionHints = ["llava", "vision", "-vl", "vl-", "gemma3", "gemma-3", "minicpm-v", "pixtral", "moondream", "bakllava",
                              "qwen2.5vl", "granite3.2-vision", "mistral-small3.1"]

    static func looksLikeItSeesImages(_ model: String) -> Bool {
        visionHints.contains { model.localizedCaseInsensitiveContains($0) }
    }

    /// The model asked when none is named: the first that sees images, else the first.
    static func defaultModel(among models: [String]) -> String? {
        models.first(where: looksLikeItSeesImages) ?? models.first
    }

    /// The models the endpoint says it has; empty when it does not say (not every service lists them).
    static func listModels(address: String?, apiKey: String?) async -> [String] {
        guard let chatURL = try? chatCompletionsURL(from: address), let modelsURL = modelsURL(forChatCompletionsURL: chatURL) else { return [] }
        var request = URLRequest(url: modelsURL)
        request.timeoutInterval = 6
        if let apiKey, !apiKey.isEmpty { request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization") }
        guard let (body, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return [] }
        return modelIds(fromModelsBody: body)
    }
}

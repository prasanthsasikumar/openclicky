//
//  FastLaneVocabulary.swift
//  OpenClicky
//
//  The local fast lane's words, as data (design: docs/superpowers/specs/2026-12-20-local-fast-lane-design.md).
//  The source is config/fast-lane-vocabulary.json; the app bundles a byte-identical copy (this
//  folder), and `npm run check:fast-lane` keeps the two the same so the Windows client can load the
//  same file later. Patterns are ICU regex fragments in lowercase with {slot} placeholders; the
//  matcher (LocalCommandMatcher) anchors them and resolves the slots.
//

import Foundation

nonisolated struct FastLaneVocabulary: Decodable, Equatable, Sendable {
    nonisolated struct Action: Decodable, Equatable, Sendable {
        /// A fast-lane tool name (`MacAction.realtimeToolDefinitions`), e.g. "minimize_all".
        let tool: String
        /// "mac" now; "windows" entries are added by the Windows client's own plan.
        let platforms: [String]
        let patterns: [String]
        /// Slot name → tool argument key, e.g. ["app": "name"].
        let slots: [String: String]
        /// Fixed arguments, e.g. ["action": "pause"].
        let arguments: [String: String]
        /// Regex fragments that must not be found in any slot value ("play the video" is not music).
        let avoid: [String]?
    }

    let version: Int
    /// Politeness and filler stripped from both ends ("can you", "please").
    let fillers: [String]
    /// The fillers that may also be stripped from the end ("please", "for me"); "now" or "so" at
    /// the end can be part of a name ("play Right Now"). nil means all fillers.
    let trailingFillers: [String]?
    /// Whole words or phrases that mean more than one request or a pronoun: always a miss.
    let neverLocal: [String]
    let questionOpeners: [String]
    /// Kind ("thanks", "goodbye") → whole-utterance phrasings.
    let chitChat: [String: [String]]
    /// Requests that need something found on screen ("click accept all", "the first link").
    let screen: Screen

    nonisolated struct Screen: Decodable, Equatable, Sendable {
        nonisolated struct Pattern: Decodable, Equatable, Sendable {
            /// "click" or "show" (`ScreenRequest.Intent`).
            let intent: String
            /// Whole-utterance pattern; `{target}` is what to find.
            let pattern: String
            /// A fixed target for a pattern without `{target}` ("send this email" → "send").
            let target: String?
            /// Only a position ("the first link") counts: "open the downloads folder" is an action.
            let ordinalOnly: Bool?
            /// The target must end in a control word ("where's the share button"): "where is my
            /// resume" is a question.
            let needsControlWord: Bool?
        }
        /// Trailing words naming the kind of control, dropped from the target ("button", "link").
        let controlWords: [String]
        /// Spoken position → 1-based index, -1 for "last".
        let ordinals: [String: Int]
        /// What "the first …" may name.
        let ordinalKinds: [String]
        let patterns: [Pattern]
    }
    /// Spoken site → `WebSearchSite` raw value.
    let sites: [String: String]
    let actions: [Action]

    static func decode(_ data: Data) throws -> FastLaneVocabulary {
        try JSONDecoder().decode(FastLaneVocabulary.self, from: data)
    }

    /// The app's copy; nil (with a log line) when it is missing or does not parse, which turns the
    /// local lane off rather than guessing.
    static func bundled() -> FastLaneVocabulary? {
        guard let url = Bundle.main.url(forResource: "fast-lane-vocabulary", withExtension: "json") else {
            AppLog.append("local lane: fast-lane-vocabulary.json is missing from the app")
            return nil
        }
        do {
            return try decode(Data(contentsOf: url))
        } catch {
            AppLog.append("local lane: fast-lane-vocabulary.json does not parse: \(error.localizedDescription)")
            return nil
        }
    }
}

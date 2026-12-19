//
//  LocalCommandMatcher.swift
//  OpenClicky
//
//  The local fast lane's first rung: plain code, every Mac, a few milliseconds. A request is matched
//  against the shared vocabulary (FastLaneVocabulary); only a pattern that accounts for the whole
//  utterance counts, every slot must resolve (an installed app, a known folder or site, a level in
//  0–100), and the result must pass `MacAction.parse`. Wrong is worse than slow, so anything in
//  doubt is a miss and goes up the ladder. Design: docs/superpowers/specs/2026-12-20-local-fast-lane-design.md.
//

import Foundation

nonisolated enum LocalCommandMatch: Equatable, Sendable {
    case hit(toolName: String, arguments: [String: String])
    /// Needs something located on screen ("click the first link", "send this email").
    case screen
    /// A key of the vocabulary's `chitChat` ("thanks", "goodbye").
    case chitChat(kind: String)
    /// The reason is for the log: "question", "two requests", "no app match", "no pattern", …
    case miss(reason: String)
}

nonisolated struct LocalCommandMatcher {
    let vocabulary: FastLaneVocabulary
    var resolveApp: (String) -> String?
    var platform: String = "mac"

    private struct CompiledPattern {
        let action: FastLaneVocabulary.Action
        let expression: NSRegularExpression
        let slotNames: [String]
    }

    private let compiled: [CompiledPattern]
    private let screenExpressions: [NSRegularExpression]

    init(vocabulary: FastLaneVocabulary, resolveApp: @escaping (String) -> String?, platform: String = "mac") {
        self.vocabulary = vocabulary
        self.resolveApp = resolveApp
        self.platform = platform
        let slot = try? NSRegularExpression(pattern: "\\{([a-z]+)\\}")
        var compiled: [CompiledPattern] = []
        for action in vocabulary.actions where action.platforms.contains(platform) {
            for pattern in action.patterns {
                let range = NSRange(pattern.startIndex..., in: pattern)
                let slotNames = (slot?.matches(in: pattern, range: range) ?? []).compactMap { match in
                    Range(match.range(at: 1), in: pattern).map { String(pattern[$0]) }
                }
                let withGroups = slot?.stringByReplacingMatches(in: pattern, range: range, withTemplate: "(?<$1>.+?)") ?? pattern
                if let expression = Self.anchored(withGroups) {
                    compiled.append(CompiledPattern(action: action, expression: expression, slotNames: slotNames))
                }
            }
        }
        self.compiled = compiled
        self.screenExpressions = vocabulary.screen.compactMap(Self.anchored)
    }

    private static func anchored(_ pattern: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: "^(?:" + pattern + ")$", options: [.caseInsensitive])
    }

    // MARK: - Matching

    func match(_ transcript: String) -> LocalCommandMatch {
        let bare = Self.cleaned(transcript, fillers: [])
        let leadingStripped = Self.cleaned(transcript, fillers: vocabulary.fillers, fromTheEndToo: false)
        let cleaned = Self.cleaned(transcript, fillers: vocabulary.fillers)
        let lower = cleaned.lowercased()

        // Before the empty check: "Thank you." is all filler.
        if let kind = chitChatKind(bare.lowercased()) ?? chitChatKind(leadingStripped.lowercased()) ?? chitChatKind(lower) { return .chitChat(kind: kind) }
        guard !lower.isEmpty else { return .miss(reason: "empty") }
        for opener in vocabulary.questionOpeners where lower == opener || lower.hasPrefix(opener + " ") {
            return .miss(reason: "question")
        }
        if screenExpressions.contains(where: { Self.matchesWhole($0, cleaned) }) { return .screen }
        // A bare app name ("Google Chrome.") is a mishearing or a fragment, not a request.
        if let app = resolveApp(cleaned), app.caseInsensitiveCompare(cleaned) == .orderedSame {
            return .miss(reason: "only an app name")
        }

        var firstFailure: String?
        for pattern in compiled {
            let range = NSRange(cleaned.startIndex..., in: cleaned)
            guard let found = pattern.expression.firstMatch(in: cleaned, range: range) else { continue }
            var values: [String: String] = [:]
            for name in pattern.slotNames {
                if let slotRange = Range(found.range(withName: name), in: cleaned) {
                    values[name] = String(cleaned[slotRange]).trimmingCharacters(in: .whitespaces)
                }
            }
            switch arguments(for: pattern.action, slotValues: values) {
            case .success(let arguments):
                return .hit(toolName: pattern.action.tool, arguments: arguments)
            case .failure(let failure):
                firstFailure = firstFailure ?? failure.reason
            }
        }
        return .miss(reason: firstFailure ?? "no pattern")
    }

    private struct SlotFailure: Error { let reason: String }

    /// The tool's arguments from the fixed ones and the resolved slots, checked by the fast lane.
    private func arguments(for action: FastLaneVocabulary.Action, slotValues: [String: String]) -> Result<[String: String], SlotFailure> {
        var arguments = action.arguments
        for (slotName, rawValue) in slotValues {
            // Two requests or a pronoun hiding inside a slot: "open spotify and play…", "open it".
            if containsNeverLocal(rawValue.lowercased()) { return .failure(SlotFailure(reason: "two requests")) }
            guard let key = action.slots[slotName] else { continue }
            guard let value = resolve(slot: slotName, rawValue) else {
                return .failure(SlotFailure(reason: "no \(slotName) match"))
            }
            arguments[key] = value
        }
        guard case .action = MacAction.parse(toolName: action.tool, arguments: arguments) else {
            return .failure(SlotFailure(reason: "fast lane refused"))
        }
        return .success(arguments)
    }

    private func resolve(slot: String, _ raw: String) -> String? {
        let lower = raw.lowercased()
        switch slot {
        case "app", "keep":
            return resolveApp(raw)
        case "folder":
            return MacActionLocation.named(lower)?.rawValue
        case "site":
            return vocabulary.sites[lower]
        case "level":
            for token in SpokenNumbers.digitize(lower).split(whereSeparator: { !$0.isNumber }) {
                if let level = Int(token), (0...100).contains(level) { return String(level) }
            }
            return nil
        case "direction":
            return ScrollDirection(rawValue: lower)?.rawValue
        case "url":
            // Only something shaped like a host: a bare word is an app or a page name, not a site.
            guard lower.contains(".") else { return nil }
            return LocalAskIntentMapper.websiteURL(spoken: lower)
        default:
            return raw.isEmpty ? nil : raw
        }
    }

    private func chitChatKind(_ text: String) -> String? {
        guard !text.isEmpty else { return nil }
        return vocabulary.chitChat.keys.sorted().first { vocabulary.chitChat[$0]?.contains(text) == true }
    }

    private func containsNeverLocal(_ lowerText: String) -> Bool {
        let padded = " " + lowerText + " "
        return vocabulary.neverLocal.contains { padded.contains(" " + $0 + " ") }
    }

    private static func matchesWhole(_ expression: NSRegularExpression, _ text: String) -> Bool {
        expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    // MARK: - Normalising

    /// Lowercased, punctuation and curly quotes gone, fillers stripped from both ends, spaces collapsed.
    static func normalized(_ transcript: String, fillers: [String]) -> String {
        cleaned(transcript, fillers: fillers).lowercased()
    }

    /// As `normalized`, keeping the person's capitals so slots ("Skyline R34", a folder name) read as said.
    /// `fromTheEndToo: false` keeps a trailing filler: "bye for now" must not lose its "now".
    static func cleaned(_ transcript: String, fillers: [String], fromTheEndToo: Bool = true) -> String {
        let characters = Array(transcript.replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "‘", with: "'"))
        var kept = ""
        for (index, character) in characters.enumerated() {
            if character.isLetter || character.isNumber || character == " " {
                kept.append(character)
                continue
            }
            // Dots, hyphens and apostrophes only inside a word: "youtube.com", "lo-fi", "that's".
            let before = index > 0 ? characters[index - 1] : " "
            let after = index + 1 < characters.count ? characters[index + 1] : " "
            let inWord = (before.isLetter || before.isNumber) && (after.isLetter || after.isNumber)
            if inWord, character == "." || character == "-" || character == "'" {
                kept.append(character)
            } else {
                kept.append(" ")
            }
        }
        var words = kept.split(separator: " ").map(String.init)
        let fillerWords = fillers.map { $0.split(separator: " ").map(String.init) }.sorted { $0.count > $1.count }
        var stripped = true
        while stripped && !words.isEmpty {
            stripped = false
            for filler in fillerWords where !filler.isEmpty {
                if words.count >= filler.count, words.prefix(filler.count).map({ $0.lowercased() }) == filler {
                    words.removeFirst(filler.count)
                    stripped = true
                } else if fromTheEndToo, words.count >= filler.count, words.suffix(filler.count).map({ $0.lowercased() }) == filler {
                    words.removeLast(filler.count)
                    stripped = true
                }
            }
        }
        return words.joined(separator: " ")
    }
}

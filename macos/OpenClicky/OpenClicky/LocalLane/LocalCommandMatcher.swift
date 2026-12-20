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
    /// Needs something found on screen ("click accept all", "send this email", "the first link").
    case screen(ScreenRequest)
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
        let avoid: [NSRegularExpression]
    }

    private let compiled: [CompiledPattern]
    private struct CompiledScreenPattern {
        let entry: FastLaneVocabulary.Screen.Pattern
        let expression: NSRegularExpression
    }
    private let screenPatterns: [CompiledScreenPattern]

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
                let avoid = (action.avoid ?? []).compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }
                if let expression = Self.anchored(withGroups) {
                    compiled.append(CompiledPattern(action: action, expression: expression, slotNames: slotNames, avoid: avoid))
                }
            }
        }
        self.compiled = compiled
        self.screenPatterns = vocabulary.screen.patterns.compactMap { entry in
            let withGroup = entry.pattern.replacingOccurrences(of: "{target}", with: "(?<target>.+?)")
            return Self.anchored(withGroup).map { CompiledScreenPattern(entry: entry, expression: $0) }
        }
    }

    private static func anchored(_ pattern: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: "^(?:" + pattern + ")$", options: [.caseInsensitive])
    }

    // MARK: - Matching

    func match(_ transcript: String) -> LocalCommandMatch {
        let bare = Self.cleaned(transcript, fillers: [])
        let leadingStripped = Self.cleaned(transcript, fillers: vocabulary.fillers, fromTheEndToo: false)
        let cleaned = Self.cleaned(transcript, fillers: vocabulary.fillers, trailingFillers: vocabulary.trailingFillers)
        let lower = cleaned.lowercased()

        // Before the empty check: "Thank you." is all filler.
        if let kind = chitChatKind(bare.lowercased()) ?? chitChatKind(leadingStripped.lowercased()) ?? chitChatKind(lower) { return .chitChat(kind: kind) }
        guard !lower.isEmpty else { return .miss(reason: "empty") }
        // "Search for cats, open Safari": a second clause is a second request, even without "and".
        if clauseCount(transcript) > 1 { return .miss(reason: "two requests") }
        // Before the question check: "where's the share button" is a request to be shown it.
        if let request = screenRequest(cleaned) { return .screen(request) }
        for opener in vocabulary.questionOpeners where lower == opener || lower.hasPrefix(opener + " ") {
            return .miss(reason: "question")
        }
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
            if values.values.contains(where: { value in pattern.avoid.contains { Self.found($0, in: value) } }) {
                firstFailure = firstFailure ?? "avoided"
                continue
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

    /// The first screen pattern that accounts for the whole utterance and leaves a usable target:
    /// no pronoun or second request in it, a control word where the pattern needs one, a position
    /// where it needs one.
    private func screenRequest(_ text: String) -> ScreenRequest? {
        let screen = vocabulary.screen
        let range = NSRange(text.startIndex..., in: text)
        for pattern in screenPatterns {
            guard let found = pattern.expression.firstMatch(in: text, range: range),
                  let intent = ScreenRequest.Intent(rawValue: pattern.entry.intent) else { continue }
            if let fixed = pattern.entry.target { return ScreenRequest(intent: intent, target: .named(fixed)) }
            guard let targetRange = Range(found.range(withName: "target"), in: text) else { continue }
            var words = text[targetRange].lowercased()
                .components(separatedBy: CharacterSet.alphanumerics.inverted.subtracting(CharacterSet(charactersIn: "'")))
                .filter { !$0.isEmpty }
            guard !words.isEmpty, !containsNeverLocal(words.joined(separator: " ")) else { continue }
            // "The first link": "link" is a kind here, not a control word to drop.
            if words.count == 2, let index = screen.ordinals[words[0]], screen.ordinalKinds.contains(words[1]) {
                return ScreenRequest(intent: intent, target: .ordinal(index: index, kind: words[1]))
            }
            if pattern.entry.ordinalOnly == true { continue }
            let endsInControlWord = words.count > 1 && screen.controlWords.contains(words[words.count - 1])
            if pattern.entry.needsControlWord == true, !endsInControlWord { continue }
            if endsInControlWord { words.removeLast() }
            return ScreenRequest(intent: intent, target: .named(words.joined(separator: " ")))
        }
        return nil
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
            // Only a level by itself: "up by 10" or "3 notches higher" is a change, not a level.
            let digits = SpokenNumbers.digitize(lower).replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces)
            guard digits.range(of: "^[0-9]{1,3}$", options: .regularExpression) != nil, let level = Int(digits), (0...100).contains(level) else { return nil }
            return String(level)
        case "direction":
            return ScrollDirection(rawValue: lower)?.rawValue
        case "url":
            // Only something shaped like a host: a bare word is an app or a page name, not a site.
            guard lower.contains(".") else { return nil }
            // "Open README.md" is a file, even where .md is a real top-level domain.
            let lastLabel = lower.split(separator: "/").first?.split(separator: ".").last.map(String.init) ?? ""
            guard !Self.fileExtensions.contains(lastLabel) else { return nil }
            return LocalAskIntentMapper.websiteURL(spoken: lower)
        default:
            return raw.isEmpty ? nil : raw
        }
    }

    static let fileExtensions: Set<String> = ["txt", "pdf", "md", "doc", "docx", "rtf", "pages", "key", "numbers", "xls", "xlsx",
                                              "csv", "ppt", "pptx", "png", "jpg", "jpeg", "gif", "heic", "mov", "mp4", "mp3",
                                              "wav", "zip", "dmg", "swift", "py", "js", "ts", "json", "html", "sh"]

    /// Clauses with words in them once fillers are gone: "Open Safari, please!" is one.
    private func clauseCount(_ transcript: String) -> Int {
        let characters = Array(transcript)
        var clauses: [String] = []
        var current = ""
        for (index, character) in characters.enumerated() {
            let breaksClause: Bool
            switch character {
            case ",", ";", "!", "?": breaksClause = true
            case ".":
                // A dot inside a word ("youtube.com", "2.5") does not end a clause.
                let after = index + 1 < characters.count ? characters[index + 1] : " "
                breaksClause = !(after.isLetter || after.isNumber)
            default: breaksClause = false
            }
            if breaksClause { clauses.append(current); current = "" } else { current.append(character) }
        }
        clauses.append(current)
        return clauses.filter { clause in
            let stripped = Self.cleaned(clause, fillers: vocabulary.fillers).lowercased()
            return !stripped.isEmpty && chitChatKind(stripped) == nil
        }.count
    }

    private static func found(_ expression: NSRegularExpression, in text: String) -> Bool {
        expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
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

    // MARK: - App names

    /// The app resolver's answer only when the words name the app outright: its whole name, an
    /// alias ("browser", "email"), or the last word of a longer name ("chrome", "word"). The
    /// resolver's prefix rule ("message" → Messages, "screenshot"… ) is for a model that already
    /// decided an app was meant; here a thing or a file must not open a built-in app.
    static func strictAppResolver(installedAppNames: [String], defaultBrowserName: String?) -> (String) -> String? {
        { spoken in
            guard let resolved = InstalledAppResolver.resolve(spoken: spoken, installedAppNames: installedAppNames, defaultBrowserName: defaultBrowserName) else { return nil }
            let said = spoken.lowercased().split(separator: " ").joined(separator: " ")
            let name = resolved.lowercased()
            let nameWords = name.split(separator: " ")
            if said == name || InstalledAppResolver.isAlias(spoken) { return resolved }
            if nameWords.count >= 2, let last = nameWords.last, said == String(last) { return resolved }
            return nil
        }
    }

    // MARK: - Normalising

    /// Lowercased, punctuation and curly quotes gone, fillers stripped from both ends, spaces collapsed.
    static func normalized(_ transcript: String, fillers: [String]) -> String {
        cleaned(transcript, fillers: fillers).lowercased()
    }

    /// As `normalized`, keeping the person's capitals so slots ("Skyline R34", a folder name) read as said.
    /// `fromTheEndToo: false` keeps a trailing filler: "bye for now" must not lose its "now".
    static func cleaned(_ transcript: String, fillers: [String], fromTheEndToo: Bool = true, trailingFillers: [String]? = nil) -> String {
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
        let trailingWords = Set((trailingFillers ?? fillers).map { $0.split(separator: " ").map(String.init) })
        var stripped = true
        while stripped && !words.isEmpty {
            stripped = false
            for filler in fillerWords where !filler.isEmpty {
                if words.count >= filler.count, words.prefix(filler.count).map({ $0.lowercased() }) == filler {
                    words.removeFirst(filler.count)
                    stripped = true
                } else if fromTheEndToo, trailingWords.contains(filler), words.count > filler.count + 1, words.suffix(filler.count).map({ $0.lowercased() }) == filler {
                    words.removeLast(filler.count)
                    stripped = true
                }
            }
        }
        return words.joined(separator: " ")
    }
}

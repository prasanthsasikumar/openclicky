//
//  L.swift
//  OpenClicky
//
//  The screen language: the English copy in the views is the key, and a bundled JSON dictionary
//  (Localization/<code>.json) says the same thing in another language. English sources are the
//  keys on purpose, so writing a view needs no lookup table, an untranslated line simply shows in
//  English, and `scripts/check-localization.mjs` can prove in both directions that every key is
//  used and every used key exists.
//
//  L is deliberately a one-letter type: `L.t("Screen language")` at a call site is what keeps the
//  views readable. The app target compiles with SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor, so the
//  helpers are nonisolated and their mutable state (the chosen language, the loaded tables) sits
//  behind a lock; `L.table`/`L.language` are read from speech code too, not only from views.
//

import Foundation

/// The screen language's words: what a person reads on buttons, menus and settings.
nonisolated enum L {

    /// The languages with a dictionary in the bundle. Adding one means adding `<code>.json`.
    static let translated: Set<String> = ["zh-CN"]

    /// The language in effect, `"en"` until `setLanguage` is called at launch (and in tests).
    static var language: String {
        languageLock.lock()
        defer { languageLock.unlock() }
        return currentLanguage
    }

    /// Chooses the screen language; anything without a dictionary (and no choice at all) is English.
    static func setLanguage(_ code: String?) {
        let chosenLanguage = canonicalCode(code)
        languageLock.lock()
        currentLanguage = chosenLanguage
        languageLock.unlock()
    }

    /// The words for `english` in the language in effect, or `english` itself.
    static func t(_ english: String) -> String {
        text(in: language, english)
    }

    /// The words for `english` in `code`, or `english` itself. `english` is the exact key in the
    /// dictionary (the English copy the views are written in).
    static func text(in code: String, _ english: String) -> String {
        translation(of: english, in: code) ?? english
    }

    /// A whole sentence's words, matching the dictionary by the exact sentence or case-insensitively
    /// (a sentence rebuilt in code can differ in case from the one the dictionary was written for).
    static func sentence(_ english: String) -> String {
        sentence(in: language, english)
    }

    /// A whole sentence's words in `code`; `english` when nothing matches.
    static func sentence(in code: String, _ english: String) -> String {
        translation(of: english, in: code) ?? english
    }

    /// `englishFormat` with `{0}`, `{1}`, … replaced by the values, in the language in effect.
    /// Not `String(format:)`: the copy has literal `%` in it, and a stray `%@` must never be read
    /// as a placeholder.
    static func f(_ englishFormat: String, _ values: Any...) -> String {
        filled(t(englishFormat), with: values)
    }

    /// `englishFormat` with its `{0}`, `{1}`, … replaced, in `code` (for tests and for callers that
    /// already know the language).
    static func format(in code: String, _ englishFormat: String, _ values: Any...) -> String {
        filled(text(in: code, englishFormat), with: values)
    }

    /// The dictionary for `code`, read once from the bundle and kept. A language without a bundled
    /// file, or a broken one, is logged once and reads as empty (every line then shows in English).
    static func table(_ code: String, bundle: Bundle = .main) -> [String: String] {
        let resolvedCode = canonicalCode(code)
        guard translated.contains(resolvedCode) else { return [:] }
        tablesLock.lock()
        defer { tablesLock.unlock() }
        if let cachedTable = cachedTables[resolvedCode] { return cachedTable }
        let loadedTable = loadTable(named: resolvedCode, from: bundle)
        cachedTables[resolvedCode] = loadedTable
        return loadedTable
    }

    // MARK: - The language codes

    /// The one spelling of a code the dictionary and the settings use: Simplified Chinese's
    /// `zh`, `zh-cn` and `zh-hans` are the same language as its bundled `zh-CN`, and anything
    /// without a dictionary is English.
    static func canonicalCode(_ code: String?) -> String {
        let trimmedCode = (code ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if simplifiedChineseCodes.contains(trimmedCode) { return "zh-CN" }
        if let bundledCode = translated.first(where: { $0.lowercased() == trimmedCode }) { return bundledCode }
        return "en"
    }

    private static let simplifiedChineseCodes: Set<String> = ["zh", "zh-cn", "zh-hans"]

    // MARK: - Loading and lookup

    private static let languageLock = NSLock()
    nonisolated(unsafe) private static var currentLanguage = "en"

    private static let tablesLock = NSLock()
    nonisolated(unsafe) private static var cachedTables: [String: [String: String]] = [:]

    private static func loadTable(named code: String, from bundle: Bundle) -> [String: String] {
        let allJsonUrls = bundle.urls(forResourcesWithExtension: "json", subdirectory: nil) ?? []
        let matchingUrls = allJsonUrls
            .filter { url in
                let fileName = url.lastPathComponent
                return fileName == "\(code).json" || (fileName.hasPrefix("\(code)-") && fileName.hasSuffix(".json"))
            }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        guard !matchingUrls.isEmpty else {
            AppLog.append("localization: could not load \(code).json")
            return [:]
        }
        var mergedTable: [String: String] = [:]
        for url in matchingUrls {
            guard let data = try? Data(contentsOf: url) else {
                AppLog.append("localization: could not load \(url.lastPathComponent)")
                continue
            }
            do {
                let shardTable = try JSONDecoder().decode([String: String].self, from: data)
                for (englishKey, translatedText) in shardTable {
                    mergedTable[englishKey] = translatedText
                }
            } catch {
                AppLog.append("localization: could not load \(url.lastPathComponent)")
            }
        }
        return mergedTable
    }

    /// The dictionary's words for `english`, or nil when the language has none.
    private static func translation(of english: String, in code: String) -> String? {
        let resolvedCode = canonicalCode(code)
        guard translated.contains(resolvedCode) else { return nil }
        let words = table(resolvedCode)
        guard !words.isEmpty else { return nil }
        if let exactMatch = words[english], !exactMatch.isEmpty { return exactMatch }
        let trimmedKey = english.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let lowercaseMatch = words[trimmedKey], !lowercaseMatch.isEmpty { return lowercaseMatch }
        return words.first {
            $0.key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == trimmedKey && !$0.value.isEmpty
        }?.value
    }

    /// Replaces `{0}`, `{1}`, … and leaves every other brace and every `%` exactly as it is.
    private static func filled(_ format: String, with values: [Any]) -> String {
        var filledText = ""
        var remaining = format[...]
        while let openingBrace = remaining.firstIndex(of: "{") {
            let afterOpeningBrace = remaining.index(after: openingBrace)
            guard let closingBrace = remaining[afterOpeningBrace...].firstIndex(of: "}") else { break }
            let digits = remaining[afterOpeningBrace..<closingBrace]
            guard let valueIndex = Int(digits), values.indices.contains(valueIndex) else {
                // Not a placeholder this call has a value for: keep the opening brace and keep scanning
                // in case a real `{0}` follows an unmatched `{`.
                filledText += remaining[remaining.startIndex..<afterOpeningBrace]
                remaining = remaining[afterOpeningBrace...]
                continue
            }
            filledText += remaining[remaining.startIndex..<openingBrace]
            filledText += String(describing: values[valueIndex])
            remaining = remaining[remaining.index(after: closingBrace)...]
        }
        filledText += remaining
        return filledText
    }
}

/// The language on the screen, from `app.language` in UserDefaults (Settings → Clicky → Screen
/// language). Separate from `ReplyLanguage`, which is what Clicky speaks and listens in: the screen
/// language can follow it ("Same as Clicky's language") or be chosen on its own.
nonisolated enum AppLanguage {

    static let preferenceKey = "app.language"

    /// The stored value meaning "whatever Clicky speaks and listens in".
    static let sameAsSpoken = "same"

    /// This personal fork opens in Simplified Chinese; English is a choice.
    static let defaultChoice = "zh-CN"

    /// What Settings offers, in order, each with the words it shows in its own language.
    static var choices: [(value: String, title: String)] {
        [
            ("zh-CN", "简体中文"),
            ("en", "English"),
            (sameAsSpoken, L.t("Same as Clicky’s language")),
        ]
    }

    /// The screen language a stored choice means: the default until one is stored, the spoken
    /// language for `sameAsSpoken`, and otherwise the choice itself with what it has a dictionary of.
    static func resolve(stored: String?, spokenCode: String) -> String {
        let storedChoice = (stored ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if storedChoice.isEmpty { return defaultChoice }
        if storedChoice == sameAsSpoken { return L.canonicalCode(spokenCode) }
        return L.canonicalCode(storedChoice)
    }
}

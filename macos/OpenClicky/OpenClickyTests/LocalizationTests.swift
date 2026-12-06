//
//  LocalizationTests.swift
//  OpenClickyTests
//
//  The screen language's runtime: the bundled dictionary is complete and safe to fill in, lookups
//  fall back to English, placeholders survive translation, and a stored preference resolves to the
//  language the window is drawn in. The source-level rules (every key used, every key translated)
//  live in scripts/check-localization.mjs, because a test host may not read the source tree.
//

import Foundation
import SwiftUI
import Testing
@testable import OpenClicky

@Suite("Localization")
struct LocalizationTests {

    private func dictionary() throws -> [String: String] {
        let allJsonUrls = Bundle.main.urls(forResourcesWithExtension: "json", subdirectory: nil) ?? []
        let dictionaryUrls = allJsonUrls
            .filter { url in
                let fileName = url.lastPathComponent
                return fileName == "zh-CN.json" || (fileName.hasPrefix("zh-CN-") && fileName.hasSuffix(".json"))
            }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        try #require(!dictionaryUrls.isEmpty)
        var merged: [String: String] = [:]
        for url in dictionaryUrls {
            let data = try Data(contentsOf: url)
            let shard = try JSONDecoder().decode([String: String].self, from: data)
            for (english, chinese) in shard {
                merged[english] = chinese
            }
        }
        return merged
    }

    @Test func theSimplifiedChineseDictionaryShipsAndIsComplete() throws {
        let words = try dictionary()
        #expect(!words.isEmpty)
        for (english, chinese) in words {
            #expect(!chinese.isEmpty, "\"\(english)\" has no translation")
        }
    }

    /// A translation that loses `{0}` would show a sentence with a hole in it.
    @Test func everyTranslationKeepsTheEnglishPlaceholders() throws {
        for (english, chinese) in try dictionary() {
            #expect(placeholders(in: chinese) == placeholders(in: english), "\"\(english)\" changed its placeholders")
        }
    }

    @Test func knownKeysReadInSimplifiedChineseAndUnknownOnesStayEnglish() {
        #expect(L.text(in: "zh-CN", "Screen language") == "界面语言")
        #expect(L.text(in: "zh-CN", "Same as Clicky’s language") == "跟随 Clicky 的说话语言")
        #expect(L.text(in: "zh-CN", "A line nobody has translated yet") == "A line nobody has translated yet")
        #expect(L.text(in: "en", "Screen language") == "Screen language")
    }

    /// The picker's three choices, each named in its own language.
    @Test func thePickerOffersChineseEnglishAndFollowingClicky() {
        let choices = AppLanguage.choices
        #expect(choices.map(\.value) == ["zh-CN", "en", AppLanguage.sameAsSpoken])
        #expect(choices.map(\.title) == ["简体中文", "English", "Same as Clicky’s language"])
    }

    /// The copy has literal percent signs; they are not format specifiers, and must not be read as any.
    @Test func formattingFillsPlaceholdersAndLeavesPerCentSignsAlone() {
        #expect(L.format(in: "zh-CN", "Saved {0} of {1}", 3, 5) == "Saved 3 of 5")
        #expect(L.format(in: "zh-CN", "{0}% done", 100) == "100% done")
        #expect(L.format(in: "en", "{0} and {1}", "a", "b") == "a and b")
        #expect(L.format(in: "en", "an { alone", "x") == "an { alone")
        #expect(L.format(in: "en", "{unmatched {0}", "ok") == "{unmatched ok")
        #expect(L.format(in: "en", "{9} is out of reach", "x") == "{9} is out of reach")
    }

    @Test func aSentenceMatchesExactlyOrCaseInsensitively() {
        #expect(L.sentence(in: "zh-CN", "Screen language") == "界面语言")
        #expect(L.sentence(in: "zh-CN", "  screen language  ") == "界面语言")
        #expect(L.sentence(in: "en", "Screen language") == "Screen language")
    }

    @Test func aStoredPreferenceResolvesToTheScreenLanguage() {
        #expect(AppLanguage.resolve(stored: nil, spokenCode: "en") == "zh-CN")
        #expect(AppLanguage.resolve(stored: "", spokenCode: "en") == "zh-CN")
        #expect(AppLanguage.resolve(stored: "  ", spokenCode: "en") == "zh-CN")
        #expect(AppLanguage.resolve(stored: "same", spokenCode: "zh") == "zh-CN")
        #expect(AppLanguage.resolve(stored: "same", spokenCode: "zh-CN") == "zh-CN")
        #expect(AppLanguage.resolve(stored: "same", spokenCode: "zh-Hans") == "zh-CN")
        #expect(AppLanguage.resolve(stored: "same", spokenCode: "en") == "en")
        #expect(AppLanguage.resolve(stored: "same", spokenCode: "hi") == "en")
        #expect(AppLanguage.resolve(stored: "en", spokenCode: "zh") == "en")
        #expect(AppLanguage.resolve(stored: "zh-CN", spokenCode: "en") == "zh-CN")
        #expect(AppLanguage.resolve(stored: "zh", spokenCode: "en") == "zh-CN")
        #expect(AppLanguage.resolve(stored: "fr", spokenCode: "zh") == "en")
    }

    /// The test host launches with English, so every existing assertion on English copy holds.
    @Test func theTestHostRunsInEnglish() {
        #expect(L.language == "en")
        #expect(L.t("Screen language") == "Screen language")
    }

    /// A row the layout table does not name is never drawn: Settings → Clicky has to carry it.
    @Test @MainActor func theScreenLanguageRowIsDrawnOnClicky() {
        let arranged = SettingsLayout.arrange([
            SettingsItem(id: "clicky.screenLanguage", title: L.t("Screen language"), view: AnyView(EmptyView())),
        ])
        #expect(arranged.map(\.id) == ["clicky.screenLanguage"])
        #expect(arranged.first?.page == .clicky)
        #expect(arranged.first?.showsOnPage == true)
    }

    private func placeholders(in text: String) -> [String] {
        let pattern = try? NSRegularExpression(pattern: "\\{\\d+\\}")
        let fullRange = NSRange(text.startIndex..<text.endIndex, in: text)
        return (pattern?.matches(in: text, range: fullRange) ?? []).compactMap { match in
            Range(match.range, in: text).map { String(text[$0]) }
        }.sorted()
    }
}

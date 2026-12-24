//
//  LocalCommandMatcherTests.swift
//  OpenClickyTests
//
//  The local fast lane's plain-code matcher against the shared phrasings fixture
//  (config/fast-lane-phrasings.json, read from the repository so the Windows client can run the
//  same cases). Wrong is worse than slow: no phrase the fixture says must miss may become a hit.
//

import Foundation
import Testing
@testable import OpenClicky

private struct Phrasing: Decodable, CustomTestStringConvertible {
    let say: String
    let expect: String
    let tool: String?
    let arguments: [String: String]?
    let kind: String?
    let intent: String?
    let target: String?
    let ordinal: Int?
    var testDescription: String { "“\(say)” → \(expect)" }
}

private enum Fixture {
    static let repositoryRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // OpenClickyTests
        .deletingLastPathComponent()   // OpenClicky (project)
        .deletingLastPathComponent()   // macos
        .deletingLastPathComponent()   // repository

    static let phrasings: [Phrasing] = {
        let url = repositoryRoot.appendingPathComponent("config/fast-lane-phrasings.json")
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Phrasing].self, from: data)) ?? []
    }()

    static let installedApps = ["safari": "Safari", "spotify": "Spotify", "terminal": "Terminal", "google chrome": "Google Chrome"]

    static func matcher() throws -> LocalCommandMatcher {
        LocalCommandMatcher(vocabulary: try #require(FastLaneVocabulary.bundled()),
                            resolveApp: { installedApps[$0.lowercased()] })
    }
}

struct LocalCommandMatcherTests {

    @Test func fixtureIsThere() {
        #expect(Fixture.phrasings.count >= 40)
    }

    @Test(arguments: Fixture.phrasings)
    fileprivate func fixtureCases(_ phrasing: Phrasing) throws {
        let result = try Fixture.matcher().match(phrasing.say)
        switch phrasing.expect {
        case "hit":
            #expect(result == .hit(toolName: phrasing.tool ?? "", arguments: phrasing.arguments ?? [:]))
        case "screen":
            let target: ScreenRequest.Target = phrasing.ordinal.map { .ordinal(index: $0, kind: phrasing.kind ?? "") }
                ?? .named(phrasing.target ?? "")
            #expect(result == .screen(ScreenRequest(intent: ScreenRequest.Intent(rawValue: phrasing.intent ?? "") ?? .click, target: target)))
        case "chitChat":
            #expect(result == .chitChat(kind: phrasing.kind ?? ""))
        default:
            guard case .miss = result else {
                Issue.record("expected a miss, got \(result)")
                return
            }
        }
    }

    @Test func noFixtureMissBecomesAHit() throws {
        let matcher = try Fixture.matcher()
        let falseHits = Fixture.phrasings.filter { $0.expect == "miss" }.filter {
            if case .hit = matcher.match($0.say) { return true }
            return false
        }
        #expect(falseHits.isEmpty, "\(falseHits.map(\.say))")
    }

    @Test func normalizationStripsPunctuationAndFillers() throws {
        let vocabulary = try #require(FastLaneVocabulary.bundled())
        #expect(LocalCommandMatcher.normalized("Hey, can you open Safari, please!", fillers: vocabulary.fillers) == "open safari")
    }

    @Test func curlyQuotesAndPeriodsDoNotMatter() throws {
        let matcher = try Fixture.matcher()
        #expect(matcher.match("Minimize everything.") == .hit(toolName: "minimize_all", arguments: [:]))
        #expect(matcher.match("“Minimize everything”") == .hit(toolName: "minimize_all", arguments: [:]))
    }
}

/// The matcher with the app's real name resolution over a stock macOS app list: an "open the …"
/// request for a file or a thing must never open a built-in app whose name starts the same way.
struct LocalCommandMatcherRealResolverTests {

    private static let stockApps = ["Safari", "Mail", "Messages", "Notes", "Screenshot", "Games", "Music", "Terminal",
                                    "Google Chrome", "Microsoft Word", "System Settings", "Finder", "Overcast"]

    private static func matcher() throws -> LocalCommandMatcher {
        LocalCommandMatcher(vocabulary: try #require(FastLaneVocabulary.bundled()),
                            resolveApp: LocalCommandMatcher.strictAppResolver(installedAppNames: stockApps, defaultBrowserName: "Safari"))
    }

    @Test(arguments: ["Open the screenshot", "Open the message", "Open the note", "Start the game", "Start over", "Open music videos"])
    func thingsAreNotApps(_ spoken: String) throws {
        guard case .miss = try Self.matcher().match(spoken) else {
            Issue.record("“\(spoken)” should miss")
            return
        }
    }

    @Test func exactNamesAliasesAndLastWordsOpen() throws {
        let matcher = try Self.matcher()
        #expect(matcher.match("Open Safari") == .hit(toolName: "open_app", arguments: ["name": "Safari"]))
        #expect(matcher.match("Open Chrome") == .hit(toolName: "open_app", arguments: ["name": "Google Chrome"]))
        #expect(matcher.match("Open Word") == .hit(toolName: "open_app", arguments: ["name": "Microsoft Word"]))
        #expect(matcher.match("Open system settings") == .hit(toolName: "open_app", arguments: ["name": "System Settings"]))
    }
}

//
//  FastLaneVocabularyTests.swift
//  OpenClickyTests
//
//  The shared fast-lane vocabulary (config/fast-lane-vocabulary.json, bundled in the app): it
//  loads, every action names a real fast-lane tool, every pattern compiles, and every slot lands
//  on an argument.
//

import Foundation
import Testing
@testable import OpenClicky

struct FastLaneVocabularyTests {

    private static func vocabulary() throws -> FastLaneVocabulary {
        try #require(FastLaneVocabulary.bundled())
    }

    @Test func bundledFileLoads() {
        #expect(FastLaneVocabulary.bundled() != nil)
    }

    @Test func everyActionNamesARealTool() throws {
        let toolNames = Set(MacAction.realtimeToolDefinitions().compactMap { $0["name"] as? String })
        for action in try Self.vocabulary().actions {
            #expect(toolNames.contains(action.tool), "\(action.tool) is not a fast-lane tool")
        }
    }

    @Test func everyPatternCompiles() throws {
        let vocabulary = try Self.vocabulary()
        let slot = try NSRegularExpression(pattern: "\\{[a-z]+\\}")
        for pattern in vocabulary.actions.flatMap(\.patterns) + vocabulary.screen.patterns.map(\.pattern) {
            let range = NSRange(pattern.startIndex..., in: pattern)
            let plain = slot.stringByReplacingMatches(in: pattern, range: range, withTemplate: "(.+)")
            #expect(throws: Never.self, "\(pattern)") { _ = try NSRegularExpression(pattern: "^" + plain + "$") }
        }
    }

    @Test func everySlotMapsToAnArgument() throws {
        let slot = try NSRegularExpression(pattern: "\\{([a-z]+)\\}")
        for action in try Self.vocabulary().actions {
            for pattern in action.patterns {
                for match in slot.matches(in: pattern, range: NSRange(pattern.startIndex..., in: pattern)) {
                    let name = String(pattern[Range(match.range(at: 1), in: pattern)!])
                    #expect(action.slots[name] != nil, "\(action.tool): {\(name)} has no argument")
                }
            }
        }
    }

    @Test func badJSONThrows() {
        #expect(throws: (any Error).self) { try FastLaneVocabulary.decode(Data("{}".utf8)) }
    }
}

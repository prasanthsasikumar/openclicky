//
//  ScreenRequestTests.swift
//  OpenClickyTests
//
//  Part 3 of the local fast lane: a screen request says what to do (click, or show where) and
//  which thing (a name on screen, or "the first link"), so it can be found on the Mac.
//

import Foundation
import Testing
@testable import OpenClicky

struct ScreenRequestTests {
    private func matcher() throws -> LocalCommandMatcher {
        LocalCommandMatcher(vocabulary: try #require(FastLaneVocabulary.bundled()), resolveApp: { _ in nil })
    }

    @Test func clickNamesItsTarget() throws {
        let m = try matcher()
        #expect(m.match("Click Accept all.") == .screen(.init(intent: .click, target: .named("accept all"))))
        #expect(m.match("Press the accept all button") == .screen(.init(intent: .click, target: .named("accept all"))))
    }

    @Test func whereIsAControlShows() throws {
        let m = try matcher()
        #expect(m.match("Where's the share button?") == .screen(.init(intent: .show, target: .named("share"))))
        #expect(m.match("Show me the settings icon") == .screen(.init(intent: .show, target: .named("settings"))))
    }

    /// "Where is my file" names no control: a question, not something to point at.
    @Test func whereIsWithoutAControlWordStaysAQuestion() throws {
        #expect(try matcher().match("Where is my resume") == .miss(reason: "question"))
    }

    @Test func ordinalsCarryIndexAndKind() throws {
        let m = try matcher()
        #expect(m.match("Open the first link") == .screen(.init(intent: .click, target: .ordinal(index: 1, kind: "link"))))
        #expect(m.match("Click the first link") == .screen(.init(intent: .click, target: .ordinal(index: 1, kind: "link"))))
        #expect(m.match("Play the last video") == .screen(.init(intent: .click, target: .ordinal(index: -1, kind: "video"))))
    }

    @Test func sendThisEmailIsAClickOnSend() throws {
        #expect(try matcher().match("Send this email") == .screen(.init(intent: .click, target: .named("send"))))
    }

    @Test func howDoIStaysACloudQuestion() throws {
        if case .screen = try matcher().match("How do I turn on dark mode") { Issue.record("how-do-I went to the screen") }
    }

    @Test func aPronounIsNotATarget() throws {
        if case .screen = try matcher().match("click it") { Issue.record("pointed at a pronoun") }
    }

    @Test func clickWithLeftoverRequestIsNotPointed() throws {
        if case .screen = try matcher().match("click send and then close the window") { Issue.record("compound request pointed") }
    }

    /// "Open the downloads folder" is an action, not a thing on screen.
    @Test func openWithoutAnOrdinalIsNotAScreenRequest() throws {
        if case .screen = try matcher().match("Open the downloads folder") { Issue.record("an open action became a screen request") }
    }
}

//
//  LocalLaneTests.swift
//  OpenClickyTests
//
//  The local fast lane's ladder: the plain-code matcher first, Apple's model only on a miss that
//  looks like a command and only where the model exists, the cloud otherwise.
//

import CoreGraphics
import Foundation
import Testing
@testable import OpenClicky

/// Records whether the model was asked, so a matcher hit can be shown never to reach it.
private final class ModelCalls: @unchecked Sendable {
    private let lock = NSLock()
    private var called = false
    func record() { lock.withLock { called = true } }
    var wasCalled: Bool { lock.withLock { called } }
}

private struct RecordingModel: LocalAskModel {
    let calls: ModelCalls
    var intent = LocalAskIntent(kind: .needsCloud)
    var displayName: String { "recording" }
    func classify(transcript: String) async throws -> LocalAskIntent {
        calls.record()
        return intent
    }
    func rewrite(_ text: String, instruction: String) async throws -> String { text }
    func prewarm() {}
}

private func lane(model: RecordingModel?) throws -> LocalLane {
    let vocabulary = try #require(FastLaneVocabulary.bundled())
    let apps = ["safari": "Safari", "notes": "Notes"]
    let resolve: @Sendable (String) -> String? = { apps[$0.lowercased()] }
    let matcher = LocalCommandMatcher(vocabulary: vocabulary, resolveApp: resolve)
    let rung = model.map { LocalAskRung(model: $0, resolveApp: resolve, log: { _ in }) }
    return LocalLane(matcher: matcher, rung: rung, log: { _ in })
}

private struct StubSource: ScreenCaptionSource {
    let captions: [ScreenCaption]
    func accessibilityCaptions() async -> AccessibilityCaptions? { AccessibilityCaptions(captions: captions, isComplete: true) }
    func screenTextCaptions(matching name: String) async -> [ScreenCaption] { [] }
}

private func decide(_ lane: LocalLane, _ transcript: String, language: String = "en") async -> LocalAskDecision {
    await lane.decide(transcript: transcript, replyLanguageCode: language, writingTarget: nil, budgetSeconds: 2)
}

struct LocalLaneTests {

    @Test func matcherHitNeverAsksTheModel() async throws {
        let calls = ModelCalls()
        let decision = await decide(try lane(model: RecordingModel(calls: calls)), "minimize everything")
        #expect(decision == .quickAction(toolName: "minimize_all", arguments: [:]))
        #expect(!calls.wasCalled)
    }

    @Test func chitChatGetsTheCannedReply() async throws {
        #expect(await decide(try lane(model: nil), "thanks that's all") == .chitChat(reply: "You're welcome."))
    }

    @Test func screenFoundIsAPointDecision() async throws {
        let accept = ScreenCaption(text: "Accept all", role: "AXButton", center: CGPoint(x: 10, y: 20))
        var lane = try lane(model: nil)
        lane.pointer = LocalPointer(source: StubSource(captions: [accept]), ordinals: nil, budgetSeconds: 60)
        #expect(await decide(lane, "click accept all") == .point(accept, intent: .click, via: "accessibility"))
        #expect(lane.matchesInstantly("click accept all"))
    }

    @Test func screenUnsureGoesToTheCloud() async throws {
        var lane = try lane(model: nil)
        lane.pointer = LocalPointer(source: StubSource(captions: []), ordinals: nil, budgetSeconds: 60)
        #expect(await decide(lane, "click accept all") == .cloud(reason: "needs the screen: not on screen"))
    }

    @Test func screenGoesToTheCloudInPartOne() async throws {
        #expect(await decide(try lane(model: nil), "click the first link") == .cloud(reason: "needs the screen"))
    }

    @Test func missWithACommandWordAsksTheModel() async throws {
        let calls = ModelCalls()
        _ = await decide(try lane(model: RecordingModel(calls: calls)), "launch the thing called notes app")
        #expect(calls.wasCalled)
    }

    @Test func missWithoutACommandWordSkipsTheModel() async throws {
        let calls = ModelCalls()
        let decision = await decide(try lane(model: RecordingModel(calls: calls)), "how does a jet engine work")
        guard case .cloud = decision else {
            Issue.record("expected the cloud, got \(decision)")
            return
        }
        #expect(!calls.wasCalled)
    }

    @Test func noModelMeansMatcherOnly() async throws {
        let decision = await decide(try lane(model: nil), "how about opening my calendar")
        guard case .cloud = decision else {
            Issue.record("expected the cloud, got \(decision)")
            return
        }
    }

    @Test func nonEnglishSkipsEverything() async throws {
        #expect(await decide(try lane(model: nil), "minimize everything", language: "de") == .cloud(reason: "not english"))
    }

    @Test func matchesInstantlyOnlyForHitsAndChitChat() throws {
        let lane = try lane(model: nil)
        #expect(lane.matchesInstantly("minimize everything"))
        #expect(lane.matchesInstantly("thank you"))
        #expect(!lane.matchesInstantly("click the first link"))
        #expect(!lane.matchesInstantly("how does a jet engine work"))
    }
}

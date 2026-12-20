//
//  FastVoiceLocalLaneTests.swift
//  OpenClickyTests
//
//  The local fast lane on fast voice: when it runs, which actions stay quiet, and what the
//  Realtime conversation is told afterwards.
//

import Testing
@testable import OpenClicky

struct FastVoiceLocalLaneTests {
    @Test func runsOnlyWithEverythingInPlace() {
        #expect(FastVoiceLocalLane.runs(switchOn: true, isPushToTalk: true, speaksOpenAIDialect: true, speechAuthorized: true, laneExists: true))
        #expect(!FastVoiceLocalLane.runs(switchOn: false, isPushToTalk: true, speaksOpenAIDialect: true, speechAuthorized: true, laneExists: true))
        #expect(!FastVoiceLocalLane.runs(switchOn: true, isPushToTalk: false, speaksOpenAIDialect: true, speechAuthorized: true, laneExists: true))
        #expect(!FastVoiceLocalLane.runs(switchOn: true, isPushToTalk: true, speaksOpenAIDialect: false, speechAuthorized: true, laneExists: true))
        #expect(!FastVoiceLocalLane.runs(switchOn: true, isPushToTalk: true, speaksOpenAIDialect: true, speechAuthorized: false, laneExists: true))
        #expect(!FastVoiceLocalLane.runs(switchOn: true, isPushToTalk: true, speaksOpenAIDialect: true, speechAuthorized: true, laneExists: false))
    }

    @Test func silentToolsAreTheWindowAndPlaybackOnes() {
        #expect(FastVoiceLocalLane.silentTools.contains("minimize_all"))
        #expect(FastVoiceLocalLane.silentTools.contains("media_control"))
        #expect(!FastVoiceLocalLane.silentTools.contains("open_app"))
    }

    @Test func noteCarriesTheOutcome() {
        #expect(FastVoiceLocalLane.conversationNote(toolName: "open_app", spokenSentence: "Opened Safari.") == "I did that on this Mac: Opened Safari.")
        #expect(FastVoiceLocalLane.conversationNote(toolName: "minimize_all", spokenSentence: "") == "I did that on this Mac (minimize_all).")
    }

    /// "yes" after "Shall I press Send?" must reach the cloud, where the confirmation waits.
    @MainActor
    @Test func yesDuringAConfirmationGoesToTheCloud() async throws {
        let vocabulary = try #require(FastLaneVocabulary.bundled())
        let lane = LocalLane(matcher: LocalCommandMatcher(vocabulary: vocabulary, resolveApp: { _ in nil }), rung: nil)
        for answer in ["yes", "Yes, send it.", "yeah go ahead"] {
            let decision = await lane.decide(transcript: answer, replyLanguageCode: "en", writingTarget: nil, budgetSeconds: 0)
            guard case .cloud = decision else {
                Issue.record("\(answer) was decided locally: \(decision)")
                continue
            }
        }
    }
}

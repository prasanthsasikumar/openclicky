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
    private func runs(switchOn: Bool = true, isPushToTalk: Bool = true, speaksOpenAIDialect: Bool = true,
                      speechAuthorized: Bool = true, laneExists: Bool = true, isEnglish: Bool = true,
                      awaitsAnAnswer: Bool = false) -> Bool {
        FastVoiceLocalLane.runs(switchOn: switchOn, isPushToTalk: isPushToTalk, speaksOpenAIDialect: speaksOpenAIDialect,
                                speechAuthorized: speechAuthorized, laneExists: laneExists, isEnglish: isEnglish,
                                awaitsAnAnswer: awaitsAnAnswer)
    }

    @Test func runsOnlyWithEverythingInPlace() {
        #expect(runs())
        #expect(!runs(switchOn: false))
        #expect(!runs(isPushToTalk: false))
        #expect(!runs(speaksOpenAIDialect: false))
        #expect(!runs(speechAuthorized: false))
        #expect(!runs(laneExists: false))
    }

    /// The matcher is English; another language would start a recogniser for nothing.
    @Test func notInAnotherLanguage() {
        #expect(!runs(isEnglish: false))
    }

    /// "No, don't send it, minimize everything" after "Shall I press Send?" is the cloud's to hear
    /// whole: taking over the answer microphone mid-sentence would hear only its end.
    @Test func notWhileClickyWaitsForAnAnswer() {
        #expect(!runs(awaitsAnAnswer: true))
    }

    /// Pressed again (or typed, or esc) while the Mac was deciding: the old words do nothing.
    @Test func actsOnlyForTheTurnStillUnderWay() {
        #expect(FastVoiceLocalLane.mayAct(turnIsStillCurrent: true, wasCancelled: false, isListeningAgain: false))
        #expect(!FastVoiceLocalLane.mayAct(turnIsStillCurrent: false, wasCancelled: false, isListeningAgain: false))
        #expect(!FastVoiceLocalLane.mayAct(turnIsStillCurrent: true, wasCancelled: true, isListeningAgain: false))
        #expect(!FastVoiceLocalLane.mayAct(turnIsStillCurrent: true, wasCancelled: false, isListeningAgain: true))
    }

    @Test func silentToolsAreTheWindowAndPlaybackOnes() {
        #expect(FastVoiceLocalLane.silentTools.contains("minimize_all"))
        #expect(FastVoiceLocalLane.silentTools.contains("media_control"))
        #expect(FastVoiceLocalLane.silentTools.contains("browser_tab"))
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

//
//  PushToTalkTurnEndTests.swift
//  OpenClickyTests
//
//  What the end of a fast-voice push-to-talk turn does: nothing heard, done on this Mac, or the cloud.
//

import Testing
@testable import OpenClicky

struct PushToTalkTurnEndTests {
    @Test func noAudioIsNothingHeardEvenIfTheMacSaysItHandledIt() {
        #expect(PushToTalkTurnEnd.decide(hasEnoughAudio: false, localDecisionHandledIt: true) == .nothingHeard)
    }

    @Test func handledOnTheMacSkipsTheCloud() {
        #expect(PushToTalkTurnEnd.decide(hasEnoughAudio: true, localDecisionHandledIt: true) == .handledLocally)
    }

    @Test func otherwiseTheCloud() {
        #expect(PushToTalkTurnEnd.decide(hasEnoughAudio: true, localDecisionHandledIt: false) == .cloud)
    }
}

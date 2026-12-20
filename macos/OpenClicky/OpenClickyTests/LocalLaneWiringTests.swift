//
//  LocalLaneWiringTests.swift
//  OpenClickyTests
//
//  When the ⌃⌥ lane runs the local fast lane, and what Settings says about it on a Mac with and
//  without Apple's model.
//

import Testing
@testable import OpenClicky

struct LocalLaneWiringTests {

    @Test func switchOffNeverRuns() {
        #expect(CompanionManager.localLaneRuns(switchOn: false, isGuidedStepContinuation: false, laneExists: true) == false)
    }

    @Test func guidedStepNeverRuns() {
        #expect(CompanionManager.localLaneRuns(switchOn: true, isGuidedStepContinuation: true, laneExists: true) == false)
    }

    @Test func missingVocabularyNeverRuns() {
        #expect(CompanionManager.localLaneRuns(switchOn: true, isGuidedStepContinuation: false, laneExists: false) == false)
    }

    @Test func otherwiseRuns() {
        #expect(CompanionManager.localLaneRuns(switchOn: true, isGuidedStepContinuation: false, laneExists: true) == true)
    }

    @Test func withoutAppleModelNamesWhatStillWorks() {
        let detail = OnThisMacRow.detailShown(unavailableReason: "needs macos 26", goesToRealtime: false)
        #expect(detail.contains("window tidying"))
        #expect(detail.contains("Rewrites need Apple Intelligence (needs macos 26)"))
    }

    @Test func withAppleModelMentionsRewrites() {
        let detail = OnThisMacRow.detailShown(unavailableReason: nil, goesToRealtime: false)
        #expect(detail.contains("window tidying and rewrites"))
        #expect(!detail.contains("Not available"))
    }

    /// Fast voice is covered now (part 2), but only by the matcher: no rewrites there.
    @Test func onFastVoiceTheRowSaysOpenAIIsNotAsked() {
        let detail = OnThisMacRow.detailShown(unavailableReason: nil, goesToRealtime: true)
        #expect(!detail.contains("Not used while"))
        #expect(detail.contains("OpenAI is not asked"))
        #expect(!detail.contains("rewrites"))
    }
}

/// The About page must not promise the log holds none of your words: requests done on this Mac
/// (and fast voice) are logged as "you said".
struct ReportBugCopyTests {
    @Test func reportBugCopySaysWhichWordsAreLogged() {
        #expect(!SettingsAboutPage.reportBugDetail.contains("not what you said"))
        #expect(SettingsAboutPage.reportBugDetail.contains("not what you dictate"))
    }
}

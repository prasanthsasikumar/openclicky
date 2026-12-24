//
//  HandsFreeTurnFilterTests.swift
//  OpenClickyTests
//
//  Which hands-free turns were said to Clicky. The cases are the lines of 2026-12-20's log.
//

import Foundation
@testable import OpenClicky
import Testing

struct HandsFreeTurnFilterTests {
    private let now = Date()

    private func verdict(_ transcript: String, clickyLines: [HandsFreeTurnFilter.ClickyLine] = []) -> HandsFreeTurnFilter.Verdict {
        HandsFreeTurnFilter.verdict(transcript: transcript, replyLanguageCode: "en", recentClickyLines: clickyLines, now: now)
    }

    @Test func requestsFromThatEveningAreKept() {
        for request in [
            "Make Chrome come to my left and the terminal window come to my right.",
            "In Wikipedia, search for paragliding.", "and then open my Slack.", "Check new emails.",
            "It has something.", "How is Apple stocks doing?", "Hello.", "Hey, are you", "E-mails van Gmail.",
            "delete draft.", "In the To address, type braveen@hclab.org.", "Stop.", "Yes",
        ] {
            #expect(verdict(request) == .forClicky, "\(request)")
        }
    }

    @Test func linesInAnotherScriptAreDropped() {
        for line in [
            "ഇതിന്റെ മെയിൻ അഡ്വാന്റ്റേജ് എന്നുപറയുന്നത് ഇതിന്റെ ഡേറ്റ ആപ്പിൾ മെഷീന്സിൽ ആപ്പിൾ മെഷീന്സന്ന് നിൽക്കുന്നത്",
            "സ്ക്രീൻ എടുക്കുന്നതൊന്നും ഒന്നില്ല", "อ๋อ", "うん、わかるよ。",
        ] {
            #expect(verdict(line) == .notForClicky(reason: "not in the reply language's script"), "\(line)")
        }
    }

    @Test func aStrayWordIsDroppedUnlessClickyJustAsked() {
        #expect(verdict("Olívia") == .notForClicky(reason: "one stray word"))
        #expect(verdict("Bina") == .notForClicky(reason: "one stray word"))
        let question = HandsFreeTurnFilter.ClickyLine(text: "Which app should I open?", saidAt: now.addingTimeInterval(-4))
        #expect(verdict("Spotify.", clickyLines: [question]) == .forClicky)
    }

    @Test func clickysOwnWordsComingBackAreDropped() {
        let said = HandsFreeTurnFilter.ClickyLine(text: "Slack is now open and ready for you.", saidAt: now.addingTimeInterval(-3))
        #expect(verdict("Slack is now open and ready", clickyLines: [said]) == .notForClicky(reason: "Clicky's own words"))
        // The same words long after are the person's.
        let longAgo = HandsFreeTurnFilter.ClickyLine(text: "Slack is now open and ready for you.", saidAt: now.addingTimeInterval(-90))
        #expect(verdict("Slack is now open and ready", clickyLines: [longAgo]) == .forClicky)
        // Sharing a few words with the reply is a follow-up, not an echo.
        #expect(verdict("Is Slack open for me now? Then message Wei", clickyLines: [said]) == .forClicky)
    }

    @Test func noWordsAtAllIsDropped() {
        #expect(verdict("…") == .notForClicky(reason: "no words"))
    }

    @Test func aReplyLanguageInAnotherScriptSkipsTheScriptCheck() {
        let malayalam = "സ്ക്രീൻ എടുക്കുന്നതൊന്നും ഒന്നില്ല"
        #expect(HandsFreeTurnFilter.verdict(transcript: malayalam, replyLanguageCode: "ml", recentClickyLines: [], now: now) == .forClicky)
    }
}

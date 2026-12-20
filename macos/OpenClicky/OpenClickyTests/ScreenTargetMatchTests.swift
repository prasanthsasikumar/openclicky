//
//  ScreenTargetMatchTests.swift
//  OpenClickyTests
//
//  Finding a named thing among the captions on screen. Wrong is worse than slow: two equally good
//  matches are ambiguous, never the first one found.
//

import CoreGraphics
import Testing
@testable import OpenClicky

struct ScreenTargetMatchTests {
    private func button(_ text: String, _ x: CGFloat, _ y: CGFloat = 100) -> ScreenCaption {
        ScreenCaption(text: text, role: "AXButton", center: CGPoint(x: x, y: y))
    }

    @Test func exactBeatsPrefix() {
        let save = button("Save", 100)
        #expect(ScreenTargetMatch.find("save", in: [button("Save As…", 300), save], actionableOnly: true) == .unique(save))
    }

    @Test func aPrefixAloneCounts() {
        let accept = button("Accept all cookies", 100)
        #expect(ScreenTargetMatch.find("accept all", in: [accept, button("Reject", 300)], actionableOnly: true) == .unique(accept))
    }

    @Test func twoExactAreAmbiguous() {
        #expect(ScreenTargetMatch.find("reply", in: [button("Reply", 100), button("Reply", 100, 400)], actionableOnly: true) == .ambiguous(count: 2))
    }

    @Test func aLabelOverItsButtonCountsOnce() {
        let send = button("Send", 100)
        let label = ScreenCaption(text: "Send", role: "AXStaticText", center: CGPoint(x: 102, y: 101))
        #expect(ScreenTargetMatch.find("send", in: [send, label], actionableOnly: false) == .unique(send))
    }

    @Test func staticTextIgnoredWhenActionableOnly() {
        let label = ScreenCaption(text: "Share", role: "AXStaticText", center: CGPoint(x: 100, y: 100))
        #expect(ScreenTargetMatch.find("share", in: [label], actionableOnly: true) == .none)
    }

    @Test func screenTextHasNoRoleAndCountsWhenNotActionableOnly() {
        let line = ScreenCaption(text: "Share", role: nil, center: CGPoint(x: 100, y: 100))
        #expect(ScreenTargetMatch.find("share", in: [line], actionableOnly: false) == .unique(line))
    }

    @Test func nothingMatchesIsNone() {
        #expect(ScreenTargetMatch.find("share", in: [button("Save", 100)], actionableOnly: true) == .none)
    }

    @Test func caseAndPunctuationIgnored() {
        let accept = button("Accept All!", 100)
        #expect(ScreenTargetMatch.find("accept all", in: [accept], actionableOnly: true) == .unique(accept))
    }

    /// Screen text has no role and no edges: only the exact words count, never a line starting with them.
    @Test func screenTextNeedsTheExactWords() {
        let line = ScreenCaption(text: "Reply to this email by Friday", role: nil, center: CGPoint(x: 100, y: 100))
        #expect(ScreenTargetMatch.find("reply", in: [line], actionableOnly: false) == .none)
    }
}

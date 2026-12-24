//
//  LocalPointPlanTests.swift
//  OpenClickyTests
//
//  What the ⌃⌥ lane does with something found on screen: show → point; click → click, unless the
//  control could send, buy or delete (never pressed on ⌃⌥, commit 8e0e066), it sits on a macOS
//  permission prompt, it is not in the front app's window, or only Apple's model placed it.
//

import CoreGraphics
import Testing
@testable import OpenClicky

@MainActor
struct LocalPointPlanTests {
    private func caption(_ text: String) -> ScreenCaption {
        ScreenCaption(text: text, role: "AXButton", center: CGPoint(x: 10, y: 10))
    }
    private func plan(_ intent: ScreenRequest.Intent, _ text: String, via: String = "accessibility",
                      frontAppOwnsIt: Bool = true, onSystemPrompt: Bool = false) -> CompanionManager.LocalPointPlan {
        CompanionManager.localPointPlan(intent: intent, caption: caption(text), via: via,
                                        frontAppOwnsPoint: frontAppOwnsIt, onSystemPrompt: onSystemPrompt)
    }

    @Test func showPointsOnly() {
        #expect(plan(.show, "Share") == .pointOnly(say: "Here it is."))
    }

    @Test(arguments: ["Send", "Delete", "Buy now"])
    func aRiskyClickOnlyPoints(_ text: String) {
        #expect(plan(.click, text) == .pointOnly(say: "Here's \(text). I'll leave that one to you."))
    }

    @Test func whereIsTheDeleteButtonPointsWithoutClicking() {
        #expect(plan(.show, "Delete") == .pointOnly(say: "Here it is."))
    }

    @Test func aSafeClickClicks() {
        #expect(plan(.click, "Accept all") == .click)
    }

    @Test func nothingOnAPermissionPromptIsClicked() {
        #expect(plan(.click, "Open", onSystemPrompt: true) == .refuse(say: "That's a macOS permission prompt. That one's yours to answer."))
    }

    @Test func nothingOutsideTheFrontWindowIsClicked() {
        #expect(plan(.click, "Downloads", frontAppOwnsIt: false) == .pointOnly(say: "Here it is. It's not in the window in front, so I left it."))
    }

    /// Apple's model placing "the first link" is pointed at until its accuracy is measured.
    @Test func whatOnlyTheModelPlacedIsPointedAtNotClicked() {
        #expect(plan(.click, "Rotary engines explained", via: "apple model") == .pointOnly(say: "Here it is."))
    }

    @Test func aLongCaptionIsShortenedWhenSpoken() {
        let long = "Delete this conversation and every message in it forever"
        guard case .pointOnly(let say) = plan(.click, long) else { Issue.record("clicked"); return }
        #expect(say.count < 80)
    }
}

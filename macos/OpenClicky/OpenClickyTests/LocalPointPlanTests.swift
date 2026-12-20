//
//  LocalPointPlanTests.swift
//  OpenClickyTests
//
//  What the ⌃⌥ lane does with something found on screen: show → point; click → click, unless the
//  control could send, buy or delete, which the ⌃⌥ lane never presses (commit 8e0e066).
//

import CoreGraphics
import Testing
@testable import OpenClicky

@MainActor
struct LocalPointPlanTests {
    private func caption(_ text: String) -> ScreenCaption {
        ScreenCaption(text: text, role: "AXButton", center: CGPoint(x: 10, y: 10))
    }

    @Test func showPointsOnly() {
        #expect(CompanionManager.localPointPlan(intent: .show, caption: caption("Share")) == .pointOnly(say: "Here it is."))
    }

    @Test(arguments: ["Send", "Delete", "Buy now"])
    func aRiskyClickOnlyPoints(_ text: String) {
        #expect(CompanionManager.localPointPlan(intent: .click, caption: caption(text)) == .pointOnly(say: "Here's \(text). I'll leave that one to you."))
    }

    @Test func whereIsTheDeleteButtonPointsWithoutClicking() {
        #expect(CompanionManager.localPointPlan(intent: .show, caption: caption("Delete")) == .pointOnly(say: "Here it is."))
    }

    @Test func aSafeClickClicks() {
        #expect(CompanionManager.localPointPlan(intent: .click, caption: caption("Accept all")) == .click)
    }
}

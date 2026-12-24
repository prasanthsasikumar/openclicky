//
//  LocalPointerTests.swift
//  OpenClickyTests
//
//  The local pointer tries Accessibility, then text read off the screen, then (for "the first
//  link") Apple's model, and answers found or unsure. Unsure goes to the cloud as today.
//

import CoreGraphics
import Foundation
import Testing
@testable import OpenClicky

private final class FakeSource: ScreenCaptionSource, @unchecked Sendable {
    var accessibility: [ScreenCaption]?
    var accessibilityIsComplete = true
    var screenText: [ScreenCaption]
    var delaySeconds: Double = 0
    /// A delay that ignores cancellation, as a synchronous Accessibility walk does.
    var blockingDelaySeconds: Double = 0
    private(set) var screenTextAsked = false
    private(set) var finished = false
    init(accessibility: [ScreenCaption]?, screenText: [ScreenCaption] = []) {
        self.accessibility = accessibility
        self.screenText = screenText
    }
    func accessibilityCaptions() async -> AccessibilityCaptions? {
        if delaySeconds > 0 { try? await Task.sleep(for: .seconds(delaySeconds)) }
        if blockingDelaySeconds > 0 {
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                DispatchQueue.global().asyncAfter(deadline: .now() + blockingDelaySeconds) { done.resume() }
            }
        }
        finished = true
        return accessibility.map { AccessibilityCaptions(captions: $0, isComplete: accessibilityIsComplete) }
    }
    func screenTextCaptions(matching name: String) async -> [ScreenCaption] {
        screenTextAsked = true
        return screenText
    }
}

private struct FakeOrdinals: OrdinalFinder {
    let answer: ScreenCaption?
    func find(index: Int, kind: String) async -> ScreenCaption? { answer }
}

struct LocalPointerTests {
    private let accept = ScreenCaption(text: "Accept all", role: "AXButton", center: CGPoint(x: 100, y: 100))
    private func named(_ name: String, _ intent: ScreenRequest.Intent = .click) -> ScreenRequest {
        ScreenRequest(intent: intent, target: .named(name))
    }

    @Test func accessibilityFirst() async {
        let source = FakeSource(accessibility: [accept])
        let result = await LocalPointer(source: source, ordinals: nil, budgetSeconds: 60).locate(named("accept all"))
        #expect(result == .found(accept, via: "accessibility"))
        #expect(!source.screenTextAsked)
    }

    @Test func ambiguousAccessibilityGoesToTheCloud() async {
        let source = FakeSource(accessibility: [ScreenCaption(text: "Reply", role: "AXButton", center: .init(x: 10, y: 10)),
                                                ScreenCaption(text: "Reply", role: "AXButton", center: .init(x: 10, y: 400))])
        let result = await LocalPointer(source: source, ordinals: nil, budgetSeconds: 60).locate(named("reply"))
        #expect(result == .unsure("2 matches"))
        #expect(!source.screenTextAsked)
    }

    @Test func untrustedAccessibilityFallsToScreenText() async {
        let line = ScreenCaption(text: "Accept all", role: nil, center: CGPoint(x: 50, y: 60))
        let result = await LocalPointer(source: FakeSource(accessibility: nil, screenText: [line]), ordinals: nil, budgetSeconds: 60).locate(named("accept all"))
        #expect(result == .found(line, via: "screen text"))
    }

    @Test func nothingAnywhereIsUnsure() async {
        let result = await LocalPointer(source: FakeSource(accessibility: []), ordinals: nil, budgetSeconds: 60).locate(named("share"))
        #expect(result == .unsure("not on screen"))
    }

    @Test func ordinalWithoutModelIsUnsure() async {
        let result = await LocalPointer(source: FakeSource(accessibility: [accept]), ordinals: nil, budgetSeconds: 60)
            .locate(ScreenRequest(intent: .click, target: .ordinal(index: 1, kind: "link")))
        #expect(result == .unsure("no on-device model"))
    }

    @Test func ordinalUsesTheFinder() async {
        let link = ScreenCaption(text: "Example Domain", role: "AXLink", center: CGPoint(x: 10, y: 20))
        let result = await LocalPointer(source: FakeSource(accessibility: []), ordinals: FakeOrdinals(answer: link), budgetSeconds: 60)
            .locate(ScreenRequest(intent: .click, target: .ordinal(index: 1, kind: "link")))
        #expect(result == .found(link, via: "apple model"))
    }

    @Test func slowSourceRunsOutOfBudget() async {
        let source = FakeSource(accessibility: [accept])
        source.delaySeconds = 12
        var pointer = LocalPointer(source: source, ordinals: nil)
        pointer.budgetSeconds = 0.05
        #expect(await pointer.locate(named("accept all")) == .unsure("too slow"))
    }

    @Test func positionsGetALongerBudgetThanNames() {
        #expect(LocalPointer.budget(for: .ordinal(index: 1, kind: "link")) == 1.6)
        #expect(LocalPointer.budget(for: .named("share")) == 0.9)
    }

    /// A walk cut short may have missed a second "Reply": one found is not "the only one".
    @Test func aUniqueMatchFromACutShortWalkIsUnsure() async {
        let source = FakeSource(accessibility: [accept])
        source.accessibilityIsComplete = false
        #expect(await LocalPointer(source: source, ordinals: nil, budgetSeconds: 60).locate(named("accept all")) == .unsure("walk cut short"))
    }

    /// The budget holds even when the source cannot be cancelled (a synchronous AX walk in Chrome).
    @Test func aSourceThatIgnoresCancellationStillAnswersOnBudget() async {
        let source = FakeSource(accessibility: [accept])
        source.blockingDelaySeconds = 3
        var pointer = LocalPointer(source: source, ordinals: nil)
        pointer.budgetSeconds = 0.05
        #expect(await pointer.locate(named("accept all")) == .unsure("too slow"))
        #expect(!source.finished)
    }
}

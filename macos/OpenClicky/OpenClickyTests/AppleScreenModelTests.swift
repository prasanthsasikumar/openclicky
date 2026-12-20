//
//  AppleScreenModelTests.swift
//  OpenClickyTests
//
//  "The first link" on Apple's model: its point (30–100 px off, as with the cloud models) counts
//  only when real text or a control lies close to it, and then the text's own centre is used.
//

import CoreGraphics
import Testing
@testable import OpenClicky

struct AppleScreenModelTests {
    private let size = CGSize(width: 1000, height: 800)
    private let link = ScreenCaption(text: "Example Domain", role: nil, center: CGPoint(x: 200, y: 150))

    @Test func answerWithFoundFalseIsNil() {
        #expect(OrdinalAnswerCheck.snap(found: false, point: CGPoint(x: 200, y: 150), captions: [link], size: size) == nil)
    }

    @Test func pointFarFromAnyTextIsNil() {
        #expect(OrdinalAnswerCheck.snap(found: true, point: CGPoint(x: 600, y: 600), captions: [link], size: size) == nil)
    }

    @Test func pointNearTextSnapsToIt() {
        #expect(OrdinalAnswerCheck.snap(found: true, point: CGPoint(x: 230, y: 170), captions: [link], size: size) == link)
    }

    @Test func pointsOutsideTheScreenshotAreNil() {
        #expect(OrdinalAnswerCheck.snap(found: true, point: CGPoint(x: -5, y: 150), captions: [link], size: size) == nil)
        #expect(OrdinalAnswerCheck.snap(found: true, point: CGPoint(x: 200, y: 900), captions: [link], size: size) == nil)
    }

    @Test func theNearestTextWins() {
        let other = ScreenCaption(text: "More information", role: nil, center: CGPoint(x: 200, y: 185))
        #expect(OrdinalAnswerCheck.snap(found: true, point: CGPoint(x: 205, y: 155), captions: [other, link], size: size) == link)
    }
}

//
//  FrontWindowFilterTests.swift
//  OpenClickyTests
//
//  Only what lies in the front app's own window, uncovered, may be pointed at or clicked: with
//  Safari in front, "click Downloads" must not reach Finder's sidebar behind it.
//

import CoreGraphics
import Testing
@testable import OpenClicky

struct FrontWindowFilterTests {
    // Quartz (top-left) windows on a 1000 pt tall primary display, front to back.
    private let safari = OnScreenWindow(ownerPID: 10, bounds: CGRect(x: 0, y: 0, width: 600, height: 500))
    private let finder = OnScreenWindow(ownerPID: 20, bounds: CGRect(x: 0, y: 0, width: 900, height: 900))
    private func at(_ x: CGFloat, quartzY y: CGFloat) -> ScreenCaption {
        ScreenCaption(text: "x", role: nil, center: CGPoint(x: x, y: 1000 - y))
    }

    @Test func inTheFrontWindowIsKept() {
        let inside = at(100, quartzY: 100)
        #expect(FrontWindowFilter.keep([inside], frontPID: 10, windows: [safari, finder], primaryHeight: 1000) == [inside])
    }

    @Test func aWindowBehindIsDropped() {
        let behind = at(800, quartzY: 100)   // Finder, where Safari does not cover it
        #expect(FrontWindowFilter.keep([behind], frontPID: 10, windows: [safari, finder], primaryHeight: 1000).isEmpty)
    }

    @Test func whereNoWindowIsIsDropped() {
        #expect(FrontWindowFilter.keep([at(950, quartzY: 950)], frontPID: 10, windows: [safari, finder], primaryHeight: 1000).isEmpty)
    }

    @Test func screenTextWordsInAShortLineHaveTheirOwnBox() {
        let line = ScreenTextLine(text: "Accept all Reject", box: CGRect(x: 0, y: 0, width: 170, height: 20))
        let found = ScreenTextOccurrences.find("accept all", in: [line])
        #expect(found.count == 1)
        #expect(found.first?.text == "Accept all")
        #expect((found.first?.box.maxX ?? 999) < 120)
    }

    @Test func aParagraphLineIsNotAControl() {
        let line = ScreenTextLine(text: "Reply to this email by Friday with your answer please", box: CGRect(x: 0, y: 0, width: 600, height: 20))
        #expect(ScreenTextOccurrences.find("reply", in: [line]).isEmpty)
    }

    @Test func aWordInsideAnotherWordIsNotAMatch() {
        let line = ScreenTextLine(text: "Shared", box: CGRect(x: 0, y: 0, width: 60, height: 20))
        #expect(ScreenTextOccurrences.find("share", in: [line]).isEmpty)
    }
}

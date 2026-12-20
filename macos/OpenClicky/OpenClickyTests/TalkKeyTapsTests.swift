//
//  TalkKeyTapsTests.swift
//  OpenClickyTests
//
//  Two quick taps of ⌃⌥ turn hands-free on; one tap while it is on turns it off; a hold is a
//  question as always. Times are given, never read from the clock.
//

import Foundation
import Testing
@testable import OpenClicky

struct TalkKeyTapsTests {

    private let start = Date(timeIntervalSinceReferenceDate: 1_000)

    private func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    @Test func twoQuickTapsAreADoubleTap() {
        var taps = TalkKeyTaps()
        taps.pressed(at: at(0))
        #expect(taps.released(at: at(0.1)) == .tap)
        taps.pressed(at: at(0.3))
        #expect(taps.released(at: at(0.4)) == .doubleTap)
    }

    @Test func aHoldIsNeitherATapNorHalfOfADoubleTap() {
        var taps = TalkKeyTaps()
        taps.pressed(at: at(0))
        #expect(taps.released(at: at(1.5)) == .hold)
        taps.pressed(at: at(1.6))
        #expect(taps.released(at: at(1.7)) == .tap)
    }

    @Test func aTapAfterAHoldDoesNotPairWithATapBeforeIt() {
        var taps = TalkKeyTaps()
        taps.pressed(at: at(0))
        #expect(taps.released(at: at(0.1)) == .tap)
        taps.pressed(at: at(0.2))
        #expect(taps.released(at: at(2)) == .hold)
        taps.pressed(at: at(2.1))
        #expect(taps.released(at: at(2.2)) == .tap)
    }

    @Test func tapsTooFarApartAreTwoTaps() {
        var taps = TalkKeyTaps()
        taps.pressed(at: at(0))
        #expect(taps.released(at: at(0.1)) == .tap)
        taps.pressed(at: at(0.1 + TalkKeyTaps.longestGap + 0.1))
        #expect(taps.released(at: at(0.1 + TalkKeyTaps.longestGap + 0.2)) == .tap)
    }

    @Test func aThirdQuickTapStartsAfresh() {
        var taps = TalkKeyTaps()
        taps.pressed(at: at(0)); _ = taps.released(at: at(0.1))
        taps.pressed(at: at(0.2))
        #expect(taps.released(at: at(0.3)) == .doubleTap)
        taps.pressed(at: at(0.4))
        #expect(taps.released(at: at(0.5)) == .tap)
    }

    @Test func aShortcutInBetweenBreaksThePair() {
        // ⌃⌥ + a key (a VoiceOver command) is not a tap.
        var taps = TalkKeyTaps()
        taps.pressed(at: at(0)); _ = taps.released(at: at(0.1))
        taps.pressed(at: at(0.2))
        taps.cancelled()
        taps.pressed(at: at(0.3))
        #expect(taps.released(at: at(0.35)) == .tap)
    }

    @Test func aReleaseWithoutAPressIsNothing() {
        var taps = TalkKeyTaps()
        #expect(taps.released(at: at(0)) == .hold)
    }

    @Test(arguments: [
        (TalkKeyTaps.Gesture.doubleTap, false, TalkKeyTaps.HandsFreeChange.turnOn),
        (.doubleTap, true, .turnOff),
        (.tap, true, .turnOff),
        (.tap, false, .none),
        (.hold, true, .none),
        (.hold, false, .none),
    ])
    func whatAGestureDoesToHandsFree(gesture: TalkKeyTaps.Gesture, handsFreeIsOn: Bool, change: TalkKeyTaps.HandsFreeChange) {
        #expect(TalkKeyTaps.handsFreeChange(for: gesture, handsFreeIsOn: handsFreeIsOn) == change)
    }

    @Test func aDoubleTapWhileHandsFreeIsOnTurnsItOffOnce() {
        // The first tap turns it off; the second must not turn it straight back on.
        var taps = TalkKeyTaps()
        var handsFreeIsOn = true
        taps.pressed(at: at(0))
        #expect(taps.handsFreeChange(releasedAt: at(0.1), handsFreeIsOn: handsFreeIsOn) == .turnOff)
        handsFreeIsOn = false
        taps.pressed(at: at(0.2))
        #expect(taps.handsFreeChange(releasedAt: at(0.3), handsFreeIsOn: handsFreeIsOn) == .none)
    }

    @Test func aDoubleTapTurnsItOnThroughTheSameCall() {
        var taps = TalkKeyTaps()
        taps.pressed(at: at(0))
        #expect(taps.handsFreeChange(releasedAt: at(0.1), handsFreeIsOn: false) == .none)
        taps.pressed(at: at(0.2))
        #expect(taps.handsFreeChange(releasedAt: at(0.3), handsFreeIsOn: false) == .turnOn)
    }

    @Test func aPressSoonAfterATapMightBeTheSecondTap() {
        // Seen live 2026-12-20: the second tap's press reached the microphone while the first
        // tap's recording was still closing, and was refused; such a press is held back instead.
        var taps = TalkKeyTaps()
        #expect(!taps.mightBeSecondTap(at: at(0)))
        taps.pressed(at: at(0)); _ = taps.released(at: at(0.1))
        #expect(taps.mightBeSecondTap(at: at(0.3)))
        #expect(!taps.mightBeSecondTap(at: at(0.1 + TalkKeyTaps.longestGap + 0.05)))
        taps.pressed(at: at(1)); _ = taps.released(at: at(3))
        #expect(!taps.mightBeSecondTap(at: at(3.1)))
    }

    /// A tap holds no words: the lane is told it was cancelled, so no "didn't catch that" appears
    /// (seen live 2026-12-20 before the double tap that followed it).
    @Test func aTapIsDroppedQuietlyAndAHoldIsAQuestion() {
        var taps = TalkKeyTaps()
        taps.pressed(at: at(0))
        #expect(taps.release(at: at(0.1), handsFreeIsOn: false) == .dropQuietly)
        taps.pressed(at: at(0.2))
        #expect(taps.release(at: at(0.3), handsFreeIsOn: false) == .toggleHandsFree)
        taps.pressed(at: at(5))
        #expect(taps.release(at: at(7), handsFreeIsOn: false) == .question)
        taps.pressed(at: at(10))
        #expect(taps.release(at: at(10.1), handsFreeIsOn: true) == .toggleHandsFree)
    }
}

//
//  FocusHoldMemoryTests.swift
//  OpenClickyTests
//
//  A Chromium app with nothing focused is waited on for 2.5 s once, not before every question.
//

import Foundation
import Testing
@testable import OpenClicky

struct FocusHoldMemoryTests {
    private let spotify: pid_t = 4242
    private let chrome: pid_t = 5151
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func aChromiumAppGetsTheLongHoldTheFirstTime() {
        let memory = FocusHoldMemory()
        #expect(memory.attempts(isChromium: true, processID: spotify, now: start) == FocusHoldMemory.chromiumAttempts)
    }

    @Test func anyOtherAppGetsTheShortHold() {
        let memory = FocusHoldMemory()
        #expect(memory.attempts(isChromium: false, processID: spotify, now: start) == FocusHoldMemory.shortAttempts)
    }

    @Test func anAppJustSeenWithNothingFocusedGetsTheShortHoldNextTime() {
        var memory = FocusHoldMemory()
        memory.noteSnapshot(foundFocusedElement: false, processID: spotify, now: start)
        #expect(memory.attempts(isChromium: true, processID: spotify, now: start.addingTimeInterval(20)) == FocusHoldMemory.shortAttempts)
        // Another app is not affected.
        #expect(memory.attempts(isChromium: true, processID: chrome, now: start.addingTimeInterval(20)) == FocusHoldMemory.chromiumAttempts)
    }

    @Test func theLongHoldComesBackAfterTwoQuietMinutes() {
        var memory = FocusHoldMemory()
        memory.noteSnapshot(foundFocusedElement: false, processID: spotify, now: start)
        let later = start.addingTimeInterval(FocusHoldMemory.forgetAfterSeconds + 1)
        #expect(memory.attempts(isChromium: true, processID: spotify, now: later) == FocusHoldMemory.chromiumAttempts)
    }

    @Test func questionsInARowKeepTheShortHold() {
        var memory = FocusHoldMemory()
        memory.noteSnapshot(foundFocusedElement: false, processID: spotify, now: start)
        memory.noteSnapshot(foundFocusedElement: false, processID: spotify, now: start.addingTimeInterval(100))
        #expect(memory.attempts(isChromium: true, processID: spotify, now: start.addingTimeInterval(200)) == FocusHoldMemory.shortAttempts)
    }

    @Test func aFocusedElementBringsTheLongHoldBack() {
        var memory = FocusHoldMemory()
        memory.noteSnapshot(foundFocusedElement: false, processID: chrome, now: start)
        memory.noteSnapshot(foundFocusedElement: true, processID: chrome, now: start.addingTimeInterval(10))
        #expect(memory.attempts(isChromium: true, processID: chrome, now: start.addingTimeInterval(20)) == FocusHoldMemory.chromiumAttempts)
    }

    @Test func anAppWithNoProcessIsNeverRemembered() {
        var memory = FocusHoldMemory()
        memory.noteSnapshot(foundFocusedElement: false, processID: nil, now: start)
        #expect(memory.attempts(isChromium: true, processID: nil, now: start) == FocusHoldMemory.chromiumAttempts)
    }
}

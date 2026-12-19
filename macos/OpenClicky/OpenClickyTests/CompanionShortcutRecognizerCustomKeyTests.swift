//
//  CompanionShortcutRecognizerCustomKeyTests.swift
//  OpenClickyTests
//
//  A recorded dictation key that is not a modifier (F13) arrives as keyDown/keyUp, with
//  autorepeat, and must behave exactly like fn does on flagsChanged.
//

import AppKit
import Testing
@testable import OpenClicky

struct CompanionShortcutRecognizerCustomKeyTests {
    private static let f13: UInt16 = 105
    private static let aKey: UInt16 = 0
    private static let escape: UInt16 = 53
    private static let leftControl: UInt16 = 59

    private func recognizer(_ keyCode: UInt16 = f13) -> CompanionShortcutRecognizer {
        CompanionShortcutRecognizer(dictationKey: .custom(CustomDictationKey(keyCode: keyCode)))
    }

    @Test func holdingF13DictatesAndReleasingEnds() {
        var r = recognizer()
        #expect(r.handle(.keyDown, keyCode: Self.f13, modifierFlags: [], at: 0) == [.dictationPressed])
        #expect(r.handle(.keyUp, keyCode: Self.f13, modifierFlags: [], at: 1.0)
                == [.dictationReleased(wasTap: false, keyWasPressedDuringHold: false)])
    }

    @Test func autorepeatIsOnePress() {
        var r = recognizer()
        #expect(r.handle(.keyDown, keyCode: Self.f13, modifierFlags: [], at: 0) == [.dictationPressed])
        #expect(r.handle(.keyDown, keyCode: Self.f13, modifierFlags: [], at: 0.5) == [])
        #expect(r.handle(.keyDown, keyCode: Self.f13, modifierFlags: [], at: 0.6) == [])
        #expect(r.handle(.keyUp, keyCode: Self.f13, modifierFlags: [], at: 1.0)
                == [.dictationReleased(wasTap: false, keyWasPressedDuringHold: false)])
    }

    @Test func aTapThenATapIsADoubleTapLikeFn() {
        var custom = recognizer()
        var fn = CompanionShortcutRecognizer(dictationKey: .fn)
        var customEvents: [CompanionShortcutEvent] = []
        var fnEvents: [CompanionShortcutEvent] = []
        for (time, down) in [(0.0, true), (0.1, false), (0.25, true), (0.3, false)] {
            customEvents += custom.handle(down ? .keyDown : .keyUp, keyCode: Self.f13, modifierFlags: [], at: time)
            fnEvents += fn.handle(.flagsChanged, keyCode: 63, modifierFlags: down ? [.function] : [], at: time)
        }
        #expect(customEvents == fnEvents)
        #expect(customEvents.contains(.dictationReleased(wasTap: true, keyWasPressedDuringHold: false)))
    }

    @Test func anotherKeyDuringTheHoldIsReported() {
        var r = recognizer()
        _ = r.handle(.keyDown, keyCode: Self.f13, modifierFlags: [], at: 0)
        _ = r.handle(.keyDown, keyCode: Self.aKey, modifierFlags: [], at: 0.5)
        _ = r.handle(.keyUp, keyCode: Self.aKey, modifierFlags: [], at: 0.55)
        #expect(r.handle(.keyUp, keyCode: Self.f13, modifierFlags: [], at: 1.0)
                == [.dictationReleased(wasTap: false, keyWasPressedDuringHold: true)])
    }

    @Test func controlJoiningMakesAnEdit() {
        var r = recognizer()
        _ = r.handle(.keyDown, keyCode: Self.f13, modifierFlags: [], at: 0)
        let events = r.handle(.flagsChanged, keyCode: Self.leftControl, modifierFlags: [.control], at: 0.5)
        #expect(events.contains(.dictationEditModifierJoined))
    }

    @Test func escapeStillStops() {
        var r = recognizer()
        _ = r.handle(.keyDown, keyCode: Self.f13, modifierFlags: [], at: 0)
        #expect(r.handle(.keyDown, keyCode: Self.escape, modifierFlags: [], at: 0.5).contains(.escapePressed))
    }

    @Test func f13IsIgnoredWhenTheKeyIsFn() {
        var r = CompanionShortcutRecognizer(dictationKey: .fn)
        #expect(r.handle(.keyDown, keyCode: Self.f13, modifierFlags: [], at: 0) == [])
        #expect(!r.isDictationKeyHeld)
    }

    @Test func leftOptionAsTheKeyUsesItsDeviceBit() {
        var r = recognizer(58)
        // Left ⌥ down: option flag + its device bit 0x20.
        let down = NSEvent.ModifierFlags(rawValue: NSEvent.ModifierFlags.option.rawValue | 0x20)
        #expect(r.handle(.flagsChanged, keyCode: 58, modifierFlags: down, at: 0) == [.dictationPressed])
        #expect(r.handle(.flagsChanged, keyCode: 58, modifierFlags: [], at: 1.0)
                == [.dictationReleased(wasTap: false, keyWasPressedDuringHold: false)])
    }

    @Test func talkWithTheRightOptionStillTalksWhenLeftOptionDictates() {
        var r = recognizer(58)
        _ = r.handle(.flagsChanged, keyCode: Self.leftControl, modifierFlags: [.control], at: 0)
        // Right ⌥ (device bit 0x40) with ⌃: talk.
        let flags = NSEvent.ModifierFlags(rawValue: NSEvent.ModifierFlags([.control, .option]).rawValue | 0x40)
        #expect(r.handle(.flagsChanged, keyCode: 61, modifierFlags: flags, at: 0.05) == [.talkPressed])
    }
}

//
//  AccessibilityAdaptationsTests.swift
//  OpenClickyTests
//
//  VoiceOver and Reduce Motion: the talk keys as a setting, a talk hold that turns into a
//  keyboard shortcut (VoiceOver's commands are ⌃⌥ + a key), the ⌃ double tap off while VoiceOver
//  runs, and what VoiceOver is told.
//

import AppKit
import Testing
@testable import OpenClicky

struct AccessibilityAdaptationsTests {
    private static let leftControlKeyCode: UInt16 = 59
    private static let leftOptionKeyCode: UInt16 = 58
    private static let leftShiftKeyCode: UInt16 = 56
    private static let leftArrowKeyCode: UInt16 = 123
    private static let escapeKeyCode: UInt16 = 53
    private static let fnKeyCode: UInt16 = 63

    private func flags(_ recognizer: inout CompanionShortcutRecognizer, _ modifierFlags: NSEvent.ModifierFlags, keyCode: UInt16 = 0, at time: TimeInterval) -> [CompanionShortcutEvent] {
        recognizer.handle(.flagsChanged, keyCode: keyCode, modifierFlags: modifierFlags, at: time)
    }

    // MARK: the setting

    @Test func automaticIsControlOptionUnlessVoiceOverRuns() {
        #expect(TalkShortcut.automatic.resolved(voiceOverIsRunning: false) == .controlOption)
        #expect(TalkShortcut.automatic.resolved(voiceOverIsRunning: true) == .optionShift)
        for chosen in [TalkShortcut.controlOption, .optionShift, .controlShift] {
            #expect(chosen.resolved(voiceOverIsRunning: true) == chosen)
            #expect(chosen.resolved(voiceOverIsRunning: false) == chosen)
        }
    }

    @MainActor @Test func theSettingIsStoredAndDefaultsToAutomatic() {
        let defaults = UserDefaults(suiteName: "AccessibilityAdaptationsTests-\(UUID().uuidString)")!
        let settings = DictationSettings(defaults: defaults)
        #expect(settings.talkShortcut == .automatic)
        #expect(settings.voiceOverReadsAnswers)
        settings.talkShortcut = .controlShift
        settings.voiceOverReadsAnswers = false
        let reloaded = DictationSettings(defaults: defaults)
        #expect(reloaded.talkShortcut == .controlShift)
        #expect(!reloaded.voiceOverReadsAnswers)
        reloaded.resetShortcutsToDefaults()
        #expect(reloaded.talkShortcut == .automatic)
    }

    // MARK: other talk keys

    @Test func optionShiftTalksWhenChosen() {
        var recognizer = CompanionShortcutRecognizer()
        recognizer.talkShortcut = .optionShift
        #expect(flags(&recognizer, [.option], keyCode: Self.leftOptionKeyCode, at: 0) == [])
        #expect(flags(&recognizer, [.option, .shift], keyCode: Self.leftShiftKeyCode, at: 0.05) == [.talkPressed])
        #expect(flags(&recognizer, [.option], keyCode: Self.leftShiftKeyCode, at: 2) == [.talkReleased])
        #expect(flags(&recognizer, [], keyCode: Self.leftOptionKeyCode, at: 2.05) == [])
    }

    @Test func controlOptionDoesNothingWhenOptionShiftIsChosen() {
        var recognizer = CompanionShortcutRecognizer()
        recognizer.talkShortcut = .optionShift
        _ = flags(&recognizer, [.control], keyCode: Self.leftControlKeyCode, at: 0)
        #expect(flags(&recognizer, [.control, .option], keyCode: Self.leftOptionKeyCode, at: 0.05) == [])
        #expect(flags(&recognizer, [.control], keyCode: Self.leftOptionKeyCode, at: 2) == [])
    }

    @Test func voiceOverShiftCommandsAreNotOptionShift() {
        // VO + ⇧ (⌃⌥⇧) is held for VoiceOver's interact commands.
        var recognizer = CompanionShortcutRecognizer()
        recognizer.talkShortcut = .optionShift
        _ = flags(&recognizer, [.control], keyCode: Self.leftControlKeyCode, at: 0)
        _ = flags(&recognizer, [.control, .option], keyCode: Self.leftOptionKeyCode, at: 0.02)
        #expect(flags(&recognizer, [.control, .option, .shift], keyCode: Self.leftShiftKeyCode, at: 0.04) == [])
        #expect(flags(&recognizer, [.option, .shift], keyCode: Self.leftControlKeyCode, at: 0.5) == [.talkPressed])
    }

    @Test func controlShiftTalksOnlyWithoutOption() {
        var recognizer = CompanionShortcutRecognizer()
        recognizer.talkShortcut = .controlShift
        _ = flags(&recognizer, [.control], keyCode: Self.leftControlKeyCode, at: 0)
        #expect(flags(&recognizer, [.control, .shift], keyCode: Self.leftShiftKeyCode, at: 0.05) == [.talkPressed])
        #expect(flags(&recognizer, [.control, .shift, .option], keyCode: Self.leftOptionKeyCode, at: 0.1) == [.talkReleased])
    }

    @Test func controlOptionStillAllowsAThirdModifier() {
        // Unchanged from before the setting: ⌃⌥ with shift joining stays talk.
        var recognizer = CompanionShortcutRecognizer()
        _ = flags(&recognizer, [.control], keyCode: Self.leftControlKeyCode, at: 0)
        #expect(flags(&recognizer, [.control, .option], keyCode: Self.leftOptionKeyCode, at: 0.05) == [.talkPressed])
        #expect(flags(&recognizer, [.control, .option, .shift], keyCode: Self.leftShiftKeyCode, at: 0.1) == [])
    }

    // MARK: a talk hold that is a shortcut

    @Test func aKeyPressedWithTheTalkKeysHeldCancelsTheQuestion() {
        // VoiceOver's "move left" is ⌃⌥←.
        var recognizer = CompanionShortcutRecognizer()
        _ = flags(&recognizer, [.control], keyCode: Self.leftControlKeyCode, at: 0)
        #expect(flags(&recognizer, [.control, .option], keyCode: Self.leftOptionKeyCode, at: 0.02) == [.talkPressed])
        #expect(recognizer.handle(.keyDown, keyCode: Self.leftArrowKeyCode, modifierFlags: [.control, .option], at: 0.1) == [.talkCancelled])
        #expect(!recognizer.isTalkHeld)
        _ = recognizer.handle(.keyUp, keyCode: Self.leftArrowKeyCode, modifierFlags: [.control, .option], at: 0.15)
        // Another arrow while still held, then letting go: nothing more, no release.
        #expect(recognizer.handle(.keyDown, keyCode: Self.leftArrowKeyCode, modifierFlags: [.control, .option], at: 0.3) == [])
        #expect(flags(&recognizer, [.control], keyCode: Self.leftOptionKeyCode, at: 0.4) == [])
        #expect(flags(&recognizer, [], keyCode: Self.leftControlKeyCode, at: 0.45) == [])
        // The next hold is a question again.
        _ = flags(&recognizer, [.control], keyCode: Self.leftControlKeyCode, at: 1)
        #expect(flags(&recognizer, [.control, .option], keyCode: Self.leftOptionKeyCode, at: 1.02) == [.talkPressed])
    }

    @Test func letGoOfOneTalkKeyAndPressItAgainAfterACancelIsNotTalkUntilBothAreUp() {
        var recognizer = CompanionShortcutRecognizer()
        _ = flags(&recognizer, [.control], keyCode: Self.leftControlKeyCode, at: 0)
        _ = flags(&recognizer, [.control, .option], keyCode: Self.leftOptionKeyCode, at: 0.02)
        _ = recognizer.handle(.keyDown, keyCode: Self.leftArrowKeyCode, modifierFlags: [.control, .option], at: 0.1)
        _ = flags(&recognizer, [.control], keyCode: Self.leftOptionKeyCode, at: 0.2)
        // Option back down with control still held: the talk keys came apart, so this is a new hold.
        #expect(flags(&recognizer, [.control, .option], keyCode: Self.leftOptionKeyCode, at: 0.3) == [.talkPressed])
    }

    @Test func escWithTheTalkKeysHeldStillStopsInsteadOfCancelling() {
        var recognizer = CompanionShortcutRecognizer()
        _ = flags(&recognizer, [.control], keyCode: Self.leftControlKeyCode, at: 0)
        _ = flags(&recognizer, [.control, .option], keyCode: Self.leftOptionKeyCode, at: 0.02)
        #expect(recognizer.handle(.keyDown, keyCode: Self.escapeKeyCode, modifierFlags: [.control, .option], at: 0.1) == [.escapePressed])
        #expect(recognizer.isTalkHeld)
    }

    @Test func aKeyUpAloneDoesNotCancel() {
        // The key-up of a letter typed just before the press is not a shortcut.
        var recognizer = CompanionShortcutRecognizer()
        _ = flags(&recognizer, [.control], keyCode: Self.leftControlKeyCode, at: 0)
        _ = flags(&recognizer, [.control, .option], keyCode: Self.leftOptionKeyCode, at: 0.02)
        #expect(recognizer.handle(.keyUp, keyCode: 0, modifierFlags: [.control, .option], at: 0.05) == [])
        #expect(recognizer.isTalkHeld)
    }

    // MARK: ⌃ twice while VoiceOver runs

    @Test func controlTwiceOpensNothingWhenTurnedOff() {
        var recognizer = CompanionShortcutRecognizer()
        recognizer.controlDoubleTapOpensComposer = false
        _ = flags(&recognizer, [.control], keyCode: Self.leftControlKeyCode, at: 0)
        _ = flags(&recognizer, [], keyCode: Self.leftControlKeyCode, at: 0.1)
        _ = flags(&recognizer, [.control], keyCode: Self.leftControlKeyCode, at: 0.3)
        #expect(flags(&recognizer, [], keyCode: Self.leftControlKeyCode, at: 0.4) == [])
    }

    @Test func resetKeepsTheTalkKeysAndTheComposerSwitch() {
        var recognizer = CompanionShortcutRecognizer()
        recognizer.talkShortcut = .optionShift
        recognizer.controlDoubleTapOpensComposer = false
        recognizer.reset()
        #expect(recognizer.talkShortcut == .optionShift)
        #expect(!recognizer.controlDoubleTapOpensComposer)
        _ = flags(&recognizer, [.option], keyCode: Self.leftOptionKeyCode, at: 0)
        #expect(flags(&recognizer, [.option, .shift], keyCode: Self.leftShiftKeyCode, at: 0.05) == [.talkPressed])
    }

    @Test func dictationStillWorksWithOptionShiftTalk() {
        var recognizer = CompanionShortcutRecognizer()
        recognizer.talkShortcut = .optionShift
        #expect(flags(&recognizer, [.function], keyCode: Self.fnKeyCode, at: 0) == [.dictationPressed])
        #expect(flags(&recognizer, [], keyCode: Self.fnKeyCode, at: 2) == [.dictationReleased(wasTap: false)])
    }

    // MARK: what VoiceOver hears

    @Test func thePointerLandingNamesItsLabel() {
        #expect(VoiceOverAnnouncer.pointerLandingAnnouncement(label: " save button ") == "pointing at save button")
        #expect(VoiceOverAnnouncer.pointerLandingAnnouncement(label: nil) == nil)
        #expect(VoiceOverAnnouncer.pointerLandingAnnouncement(label: "  ") == nil)
        let sentence = "this is the button you click when you want to keep your work"
        #expect(VoiceOverAnnouncer.pointerLandingAnnouncement(label: sentence) == sentence)
    }

    @Test func speakingTimeGrowsWithTheWords() {
        #expect(VoiceOverAnnouncer.estimatedSpeakingSeconds(for: "hi") == 0.6)
        #expect(abs(VoiceOverAnnouncer.estimatedSpeakingSeconds(for: Array(repeating: "word", count: 35).joined(separator: " ")) - 10) < 0.001)
    }

    @Test func theVoiceOverVoicePassesTheTextThrough() {
        let audio = VoiceOverAnswerVoice.audio(for: "the save button is top right.")
        #expect(String(decoding: audio, as: UTF8.self) == "the save button is top right.")
    }

    @Test func reduceMotionFollowsTheAppSwitch() {
        #expect(MotionPreference.isReduced(appSetting: true))
        #expect(MotionPreference.isReduced(appSetting: false) == NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }
}

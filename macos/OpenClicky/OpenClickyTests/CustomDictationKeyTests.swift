//
//  CustomDictationKeyTests.swift
//  OpenClickyTests
//
//  "Record a key…": which keys can be the dictation key, and how the choice is stored.
//

import AppKit
import Foundation
import Testing
@testable import OpenClicky

struct CustomDictationKeyTests {
    @Test func fKeysAreAccepted() {
        #expect(CustomDictationKey.choice(forKeyCode: 105) == .key(CustomDictationKey(keyCode: 105)))
        #expect(CustomDictationKey(keyCode: 105).label == "F13")
        #expect(CustomDictationKey(keyCode: 96).label == "F5")
        #expect(CustomDictationKey(keyCode: 105).isModifier == false)
    }

    @Test func typingKeysAreRefused() {
        for code: UInt16 in [0, 18, 49, 36, 76, 48, 53, 51, 123, 124, 125, 126, 43] {
            guard case .refused = CustomDictationKey.choice(forKeyCode: code) else {
                Issue.record("key code \(code) should be refused")
                continue
            }
        }
    }

    @Test func capsLockIsRefusedWithAReason() {
        guard case .refused(let reason) = CustomDictationKey.choice(forKeyCode: 57) else {
            Issue.record("Caps Lock should be refused")
            return
        }
        #expect(reason.contains("Caps Lock"))
    }

    @Test func controlAndLeftCommandAndLeftShiftAreRefused() {
        for code: UInt16 in [59, 55, 56] {
            guard case .refused = CustomDictationKey.choice(forKeyCode: code) else {
                Issue.record("key code \(code) should be refused")
                continue
            }
        }
    }

    @Test func presetCodesSelectThePreset() {
        #expect(CustomDictationKey.choice(forKeyCode: 63) == .preset(.fn))
        #expect(CustomDictationKey.choice(forKeyCode: 61) == .preset(.rightOption))
        #expect(CustomDictationKey.choice(forKeyCode: 54) == .preset(.rightCommand))
        #expect(CustomDictationKey.choice(forKeyCode: 62) == .preset(.rightControl))
    }

    @Test func leftOptionAndRightShiftAreModifierKeys() {
        let leftOption = CustomDictationKey(keyCode: 58)
        #expect(CustomDictationKey.choice(forKeyCode: 58) == .key(leftOption))
        #expect(leftOption.isModifier)
        #expect(leftOption.label == "Left ⌥")
        #expect(leftOption.modifierFlag == .option)
        #expect(CustomDictationKey(keyCode: 60).modifierFlag == .shift)
        #expect(CustomDictationKey(keyCode: 60).label == "Right ⇧")
    }

    @Test func aCustomHotkeyReportsTheKeysOwnCodeAndLabel() {
        let hotkey = DictationHotkey.custom(CustomDictationKey(keyCode: 105))
        #expect(hotkey.keyCode == 105)
        #expect(hotkey.keycapLabel == "F13")
        #expect(hotkey.modifierFlag == [])
        #expect(!DictationHotkey.presets.contains(hotkey))
    }

    private func freshDefaults() -> UserDefaults {
        let name = "CustomDictationKeyTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @MainActor @Test func aRecordedKeyIsStoredAndLoaded() {
        let defaults = freshDefaults()
        let settings = DictationSettings(defaults: defaults)
        settings.dictationKey = .custom(CustomDictationKey(keyCode: 105))
        #expect(DictationSettings(defaults: defaults).dictationKey == .custom(CustomDictationKey(keyCode: 105)))
    }

    @MainActor @Test func presetSettingsLoadUnchanged() {
        let defaults = freshDefaults()
        defaults.set("rightOption", forKey: "dictation.key")
        #expect(DictationSettings(defaults: defaults).dictationKey == .rightOption)
    }

    @MainActor @Test func aStoredKeyThatIsNowRefusedLoadsAsFn() {
        let defaults = freshDefaults()
        defaults.set("custom", forKey: "dictation.key")
        defaults.set(Int(0), forKey: "dictation.customKeyCode")  // A: a typing key, never allowed
        #expect(DictationSettings(defaults: defaults).dictationKey == .fn)
    }
}

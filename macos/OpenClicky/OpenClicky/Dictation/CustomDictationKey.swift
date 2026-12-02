//
//  CustomDictationKey.swift
//  OpenClicky
//
//  A dictation key the person recorded ("Record a key…" in Settings → Dictation), for keyboards
//  whose fn never reaches the Mac (many external keyboards keep fn in their own firmware). Only
//  keys that don't type anything can be recorded: F-keys, Home/End-style keys, the keypad, and two
//  modifiers that no shortcut of the app uses (Left ⌥, Right ⇧). A recorded key that is not a
//  modifier is swallowed by the key watcher while it is the dictation key, so it never also types
//  or changes the volume.
//

import AppKit
import Foundation

struct CustomDictationKey: Hashable, Codable {
    let keyCode: UInt16

    /// What the picker, the hint pill and the keyboard sketch call it ("F13", "Left ⌥").
    var label: String { Self.allowed[keyCode] ?? "key \(keyCode)" }

    /// A modifier sends flagsChanged, not keyDown/keyUp, and is never swallowed.
    var isModifier: Bool { Self.modifierKeys[keyCode] != nil }

    /// The flag a modifier key sets while it is down; empty for every other key.
    var modifierFlag: NSEvent.ModifierFlags { Self.modifierKeys[keyCode]?.flag ?? [] }

    /// IOLLEvent.h's device bits for this modifier and for the same modifier on the other side.
    var deviceBits: (own: UInt, twin: UInt)? { Self.modifierKeys[keyCode]?.bits }

    var isAllowed: Bool { Self.allowed[keyCode] != nil }

    // MARK: - Which keys

    enum Choice: Equatable {
        case key(CustomDictationKey)
        /// The key is one of the four built-in choices: pick that instead of a recorded copy of it.
        case preset(DictationHotkey)
        case refused(reason: String)
    }

    static func choice(forKeyCode keyCode: UInt16) -> Choice {
        if let preset = DictationHotkey.presets.first(where: { $0.keyCode == keyCode }) { return .preset(preset) }
        if allowed[keyCode] != nil { return .key(CustomDictationKey(keyCode: keyCode)) }
        return .refused(reason: refusedReasons[keyCode] ?? typingKeyReason)
    }

    static let typingKeyReason = "That key types or moves the cursor, so it can't be the dictation key. Try an F-key or a key on the right of the space bar."

    private static let refusedReasons: [UInt16: String] = [
        57: "Caps Lock switches on and off instead of being held, so it can't be held to talk. Try an F-key.",
        59: "Control is used for talking to Clicky (⌃⌥) and for edits while dictating, so it can't be the dictation key.",
        62: "Control is used for talking to Clicky (⌃⌥) and for edits while dictating, so it can't be the dictation key.",
        55: "Left ⌘ is in too many shortcuts (⌘C, ⌘V…) to be the dictation key. Right ⌘ is one of the built-in choices.",
        56: "Left ⇧ is held for capitals while typing, so it can't be the dictation key. Right ⇧ works.",
        53: "Esc stops dictation, so it can't start it too.",
    ]

    private static let modifierKeys: [UInt16: (flag: NSEvent.ModifierFlags, bits: (own: UInt, twin: UInt))] = [
        58: (.option, (own: 0x0000_0020, twin: 0x0000_0040)),   // Left ⌥ (twin: right ⌥)
        60: (.shift, (own: 0x0000_0004, twin: 0x0000_0002)),    // Right ⇧ (twin: left ⇧)
    ]

    /// Every key that can be recorded, with its label. Key codes are Carbon's kVK_ values.
    static let allowed: [UInt16: String] = {
        var keys: [UInt16: String] = [
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
            101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15",
            106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
            115: "Home", 119: "End", 116: "Page Up", 121: "Page Down", 114: "Help / Insert",
            117: "Forward Delete",
            58: "Left ⌥", 60: "Right ⇧",
        ]
        let keypad: [UInt16: String] = [
            82: "0", 83: "1", 84: "2", 85: "3", 86: "4", 87: "5", 88: "6", 89: "7", 91: "8", 92: "9",
            65: ".", 67: "*", 69: "+", 75: "/", 78: "−", 81: "=", 71: "Clear",
        ]
        for (code, name) in keypad { keys[code] = "Keypad \(name)" }
        return keys
    }()
}

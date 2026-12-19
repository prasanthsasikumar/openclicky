//
//  DictationHotkey.swift
//  OpenClicky
//
//  The one key that is held (or tapped) to dictate anywhere. fn by default, with the right-hand
//  modifiers as alternatives, or a key the person recorded (`CustomDictationKey`) for keyboards
//  whose fn never reaches the Mac.
//

import AppKit
import Foundation

enum DictationHotkey: Hashable, Identifiable {
    case fn
    case rightOption
    case rightCommand
    case rightControl
    case custom(CustomDictationKey)

    /// The four built-in choices, in the picker's order.
    static let presets: [DictationHotkey] = [.fn, .rightOption, .rightCommand, .rightControl]

    var id: String { storageValue }

    /// How the choice is stored in settings: the preset's name, or "custom" (the key code is stored
    /// beside it).
    var storageValue: String {
        switch self {
        case .fn: return "fn"
        case .rightOption: return "rightOption"
        case .rightCommand: return "rightCommand"
        case .rightControl: return "rightControl"
        case .custom: return "custom"
        }
    }

    /// The stored choice; a recorded key that is no longer allowed (or missing) is nil.
    init?(storageValue: String, customKeyCode: Int?) {
        if let preset = Self.presets.first(where: { $0.storageValue == storageValue }) {
            self = preset
            return
        }
        guard storageValue == "custom", let customKeyCode, let code = UInt16(exactly: customKeyCode) else { return nil }
        guard case .key(let key) = CustomDictationKey.choice(forKeyCode: code) else { return nil }
        self = .custom(key)
    }

    var customKey: CustomDictationKey? {
        if case .custom(let key) = self { return key }
        return nil
    }

    /// A recorded key that sends keyDown/keyUp instead of flagsChanged; the key watcher swallows it.
    var isNonModifierKey: Bool { customKey.map { !$0.isModifier } ?? false }

    /// The key code a `flagsChanged` (or, for a recorded non-modifier key, keyDown/keyUp) event
    /// carries when this physical key moves.
    var keyCode: UInt16 {
        switch self {
        case .fn: return 63
        case .rightOption: return 61
        case .rightCommand: return 54
        case .rightControl: return 62
        case .custom(let key): return key.keyCode
        }
    }

    /// The modifier flag this key sets while it is down; empty for a recorded non-modifier key.
    var modifierFlag: NSEvent.ModifierFlags {
        switch self {
        case .fn: return .function
        case .rightOption: return .option
        case .rightCommand: return .command
        case .rightControl: return .control
        case .custom(let key): return key.modifierFlag
        }
    }

    /// What the settings page and the hint pill call it.
    var keycapLabel: String {
        switch self {
        case .fn: return "fn"
        case .rightOption: return "right ⌥"
        case .rightCommand: return "right ⌘"
        case .rightControl: return "right ⌃"
        case .custom(let key): return key.label
        }
    }

    var displayName: String {
        switch self {
        case .fn: return "fn"
        case .rightOption: return "right option"
        case .rightCommand: return "right command"
        case .rightControl: return "right control"
        case .custom(let key): return key.label
        }
    }

    /// Whether a `flagsChanged` event with this key code and these flags means the key went down.
    func isDown(keyCode: UInt16, modifierFlags: NSEvent.ModifierFlags) -> Bool? {
        guard keyCode == self.keyCode, !modifierFlag.isEmpty else { return nil }
        return modifierFlags.contains(modifierFlag)
    }
}

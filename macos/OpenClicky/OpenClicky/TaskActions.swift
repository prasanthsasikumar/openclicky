//
//  TaskActions.swift
//  OpenClicky
//
//  Doing a task on screen by voice, step by step: the two actions `click` and `scroll` were
//  missing to get through one (typing into the field in front, pressing a key), the rule for
//  which of them wait for a spoken yes, and the limit on how many actions one request may take.
//  Before this the voice lane could open a page and click a link on it, but "search for flights
//  to Boston" stopped at the search box: nothing could type into it or press Return, and every
//  multi-step request was handed to the Codex agent, which works on files, not on app windows.
//
//  The voice model drives it with the tools it already has: one action, a fresh screenshot, the
//  next action (see `RealtimeVoiceClient`). What is here keeps a mishearing harmless:
//
//  - Typing never goes into a password field or a terminal, and never presses Return.
//  - Keys are a closed set. Return outside a one-line field (a chat box, an email, a focused
//    button) could send or confirm something, so it waits for a yes, like a risky click does.
//  - A yes only counts when the person said it after being asked: the action is remembered when
//    it is first refused, and the same action is let through once, on a later turn of theirs
//    that says yes.
//
//  The pure parts are unit-tested (`TaskActionsTests`); the event posting is not.
//

import AppKit
import ApplicationServices

/// What has the keyboard in the app in front, as far as the rules here need to know.
enum TaskFocus: Equatable {
    /// A one-line field: a search box, an address bar, a form field. Return submits what was typed.
    case singleLineText
    /// A multi-line box: a chat message, an email body, a document. Return may send.
    case multiLineText
    /// A password field. Nothing is typed into it.
    case secureText
    /// Something that is not text: a button, a link, a list. Return or Space would press it.
    case other
    /// Accessibility reports nothing focused (some apps never do).
    case unknown

    /// From the focused element's Accessibility role and subrole.
    static func from(role: String?, subrole: String?) -> TaskFocus {
        guard let role else { return .unknown }
        if subrole == "AXSecureTextField" { return .secureText }
        switch role {
        case "AXTextField", "AXSearchField", "AXComboBox": return .singleLineText
        case "AXTextArea": return .multiLineText
        default: return .other
        }
    }
}

/// A key the voice lane may press: a closed set, so no spoken phrase can widen it.
struct TaskKeyPress: Equatable {
    enum Key: String, CaseIterable {
        case `return`, tab, escape, delete, up, down, left, right
        case pageUp = "pageup"
        case pageDown = "pagedown"
        // Letters, only as part of an allowed shortcut.
        case a, c, f, l, n, r, t, v, z

        var keyCode: CGKeyCode {
            switch self {
            case .return: return 36
            case .tab: return 48
            case .escape: return 53
            case .delete: return 51
            case .up: return 126
            case .down: return 125
            case .left: return 123
            case .right: return 124
            case .pageUp: return 116
            case .pageDown: return 121
            case .a: return 0
            case .c: return 8
            case .f: return 3
            case .l: return 37
            case .n: return 45
            case .r: return 15
            case .t: return 17
            case .v: return 9
            case .z: return 6
            }
        }

        var isLetter: Bool { rawValue.count == 1 }
    }

    enum Modifier: String, CaseIterable, Comparable {
        case cmd, shift

        static func < (lhs: Modifier, rhs: Modifier) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    let key: Key
    let modifiers: Set<Modifier>

    /// "cmd+l", "return": how it is written in the log, the tool output and a confirmation.
    var name: String {
        (modifiers.sorted().map(\.rawValue) + [key.rawValue]).joined(separator: "+")
    }

    var flags: CGEventFlags {
        var flags: CGEventFlags = []
        if modifiers.contains(.cmd) { flags.insert(.maskCommand) }
        if modifiers.contains(.shift) { flags.insert(.maskShift) }
        return flags
    }

    /// The shortcuts that move around an app without committing anything: the address bar, a new
    /// tab or window, find, select all, copy, paste, undo, reload, and Shift+Tab to go back a
    /// field. Close, quit, delete and send shortcuts are not here and cannot be pressed.
    static let allowedShortcuts: Set<String> = [
        "cmd+l", "cmd+t", "cmd+n", "cmd+f", "cmd+a", "cmd+c", "cmd+v", "cmd+z", "cmd+r", "shift+tab",
    ]

    /// Every press the tool offers, by name: the plain keys, then the shortcuts.
    static let offeredKeyNames: [String] = Key.allCases.filter { !$0.isLetter }.map(\.rawValue) + allowedShortcuts.sorted()

    /// What the model wrote ("Enter", "cmd+L", "Command + T", "page down") as a key press, or nil
    /// for anything outside the set.
    static func parse(_ raw: String) -> TaskKeyPress? {
        let parts = raw.lowercased()
            .replacingOccurrences(of: "page down", with: "pagedown")
            .replacingOccurrences(of: "page up", with: "pageup")
            .split(whereSeparator: { $0 == "+" || $0 == " " || $0 == "-" })
            .map(String.init)
        guard let last = parts.last, !parts.isEmpty, parts.count <= 3 else { return nil }
        let keyAliases = ["enter": "return", "esc": "escape", "backspace": "delete", "arrowup": "up", "arrowdown": "down", "arrowleft": "left", "arrowright": "right"]
        guard let key = Key(rawValue: keyAliases[last] ?? last) else { return nil }
        var modifiers: Set<Modifier> = []
        for part in parts.dropLast() {
            switch part {
            case "cmd", "command", "⌘": modifiers.insert(.cmd)
            case "shift", "⇧": modifiers.insert(.shift)
            default: return nil
            }
        }
        let press = TaskKeyPress(key: key, modifiers: modifiers)
        if modifiers.isEmpty { return key.isLetter ? nil : press }
        return allowedShortcuts.contains(press.name) ? press : nil
    }

    /// Whether this press waits for a spoken yes. Only Return can commit something: in a one-line
    /// field it submits what was just typed (a search, an address), which is what was asked for;
    /// anywhere else it may send a message, press the focused button or confirm a dialog.
    func needsConfirmation(focus: TaskFocus) -> Bool {
        key == .return && modifiers.isEmpty && focus != .singleLineText
    }
}

/// Why text was not typed.
enum TaskTypingRefusal: Equatable {
    case passwordField
    case terminal
    case notATextField
    case nothingInFront
    case needsAccessibility
}

enum TaskTypingResult: Equatable {
    case typed
    case refused(TaskTypingRefusal)
}

enum TaskKeyResult: Equatable {
    case pressed
    case needsConfirmation
    case nothingInFront
    case needsAccessibility
}

enum TaskActions {
    /// The longest text one `type_text` call types: a message or a paragraph, not a document.
    static let maximumTypedCharacters = 2000

    /// How many actions the voice lane takes for one spoken request before it stops and says
    /// where it got to. A task that needs more is going wrong or belongs to the agent.
    static let maximumActionsPerRequest = 20

    static func isWithinActionLimit(actionsSoFar: Int) -> Bool { actionsSoFar < maximumActionsPerRequest }

    /// Terminals run what is pasted into them, so nothing is typed there by voice.
    static let terminalBundleIdentifiers: Set<String> = [
        "com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "dev.warp.Warp-Stable",
        "net.kovidgoyal.kitty", "org.alacritty", "com.github.wez.wezterm", "co.zeit.hyper",
    ]

    /// Text as it will be typed: trimmed of surrounding line breaks, nil when empty or too long.
    static func typedText(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .newlines)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.count <= maximumTypedCharacters else { return nil }
        return text
    }

    /// Whether typing may go ahead, from where the keyboard is. An app that reports no focus at
    /// all is typed into (the paste lands wherever its cursor is); one that reports a button or a
    /// list is not, since the text would go nowhere.
    static func typingRefusal(focus: TaskFocus, frontBundleIdentifier: String?) -> TaskTypingRefusal? {
        if let frontBundleIdentifier, terminalBundleIdentifiers.contains(frontBundleIdentifier) { return .terminal }
        switch focus {
        case .secureText: return .passwordField
        case .other: return .notATextField
        case .singleLineText, .multiLineText, .unknown: return nil
        }
    }

    // MARK: - Live

    private static let ownPID = ProcessInfo.processInfo.processIdentifier

    /// What has the keyboard right now.
    static func currentFocus() -> TaskFocus {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return .unknown }
        let element = value as! AXUIElement
        var role: CFTypeRef?
        var subrole: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
        AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subrole)
        return TaskFocus.from(role: role as? String, subrole: subrole as? String)
    }

    /// Types into the field that has the keyboard in the app in front (a paste, with the
    /// clipboard put back afterwards). Never presses Return.
    @MainActor
    static func type(_ text: String) -> TaskTypingResult {
        guard AXIsProcessTrusted() else { return .refused(.needsAccessibility) }
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != ownPID else { return .refused(.nothingInFront) }
        if let refusal = typingRefusal(focus: currentFocus(), frontBundleIdentifier: app.bundleIdentifier) { return .refused(refusal) }
        return FrontAppTextInserter.insert(text) == .typed ? .typed : .refused(.needsAccessibility)
    }

    /// Presses a key in the app in front. `confirmed`: the person said yes to this very press.
    static func press(_ keyPress: TaskKeyPress, confirmed: Bool) -> TaskKeyResult {
        guard AXIsProcessTrusted() else { return .needsAccessibility }
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != ownPID else { return .nothingInFront }
        if !confirmed, keyPress.needsConfirmation(focus: currentFocus()) { return .needsConfirmation }
        let source = CGEventSource(stateID: .combinedSessionState)
        for isDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: keyPress.key.keyCode, keyDown: isDown) else { continue }
            event.flags = keyPress.flags
            event.post(tap: .cghidEventTap)
        }
        return .pressed
    }
}

/// A risky action waiting for the person's yes: which one, and the turn of theirs it was refused on.
struct PendingTaskConfirmation: Equatable {
    let signature: String
    let userTurn: Int
}

enum TaskConfirmation {
    /// Words that say go ahead, whole words only. A few languages OpenClicky answers in; a yes in
    /// another one is not understood, and the person presses the control themselves.
    static let yesWords: [String] = [
        "yes", "yeah", "yep", "yup", "sure", "ok", "okay", "go ahead", "do it", "please do", "confirm", "confirmed",
        "sí", "si", "sì", "oui", "ja", "sim", "haan", "हाँ", "ஆம்",
    ]

    /// Words that take a yes back in the same breath: "no, don't send it yet, okay?".
    static let noWords: [String] = ["no", "not", "don't", "dont", "do not", "stop", "cancel", "wait", "never", "nope", "non", "nein", "não", "nahi", "नहीं"]

    static func saysYes(_ transcript: String) -> Bool {
        let words = transcript.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .components(separatedBy: CharacterSet.letters.union(.nonBaseCharacters).union(CharacterSet(charactersIn: "'")).inverted)
            .filter { !$0.isEmpty }
        let joined = " " + words.joined(separator: " ") + " "
        guard !noWords.contains(where: { joined.contains(" \($0) ") }) else { return false }
        return yesWords.contains { joined.contains(" \($0) ") }
    }

    /// The name a risky action is remembered under: the same control asked about twice has the
    /// same one, whatever case or spacing the model gave it the second time.
    static func signature(kind: String, name: String) -> String {
        let cleaned = name.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
        return "\(kind):\(cleaned)"
    }

    /// Whether the person has said yes to exactly this action: it was refused and asked about on
    /// their last turn, and what they said on this one says yes. A model that calls the action
    /// twice in one turn, or sets a flag by itself, confirms nothing; nor does a yes to some
    /// other question several turns later.
    static func isConfirmed(signature: String, pending: PendingTaskConfirmation?, userTurn: Int, wordsOfThisTurn: String?) -> Bool {
        guard let pending, pending.signature == signature, userTurn == pending.userTurn + 1, let wordsOfThisTurn else { return false }
        return saysYes(wordsOfThisTurn)
    }
}

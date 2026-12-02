//
//  AccessibilityAdaptations.swift
//  OpenClicky
//
//  What OpenClicky changes for people who use VoiceOver or Reduce Motion (asked for on Reddit,
//  2026-11-05):
//    - Talk keys. ⌃⌥ is VoiceOver's own modifier, held for nearly every VoiceOver command, and a
//      tap of ⌃ is how VoiceOver is silenced. The talk keys are a setting; on "automatic" they are
//      ⌥⇧ while VoiceOver runs, and ⌃ twice opens no text box then (`TalkShortcut`).
//    - Answers. While VoiceOver runs, an answer goes to VoiceOver as announcements (in the
//      person's own VoiceOver voice and rate) instead of being spoken over it, and the pointer
//      says what it landed on (`VoiceOverAnnouncer`).
//    - Motion. The pointer jumps instead of flying when the system's Reduce Motion is on, as
//      well as with OpenClicky's own "reduce motion" switch (`MotionPreference`).
//

import AppKit
import Foundation

/// Which keys, held together, ask OpenClicky a question (Settings → Shortcuts).
enum TalkShortcut: String, CaseIterable, Identifiable {
    /// ⌃⌥, or ⌥⇧ while VoiceOver runs.
    case automatic
    case controlOption
    case optionShift
    case controlShift

    var id: String { rawValue }

    /// Where Settings keeps the choice.
    static let defaultsKey = "companion.talkShortcut"

    /// The keys that talk right now, read from the stored setting: for hints shown by code that
    /// has no `DictationSettings` at hand.
    static var current: TalkShortcut {
        let stored = TalkShortcut(rawValue: UserDefaults.standard.string(forKey: defaultsKey) ?? "") ?? .automatic
        return stored.resolved(voiceOverIsRunning: VoiceOverAnnouncer.isVoiceOverRunning)
    }

    /// The keys this choice means right now.
    func resolved(voiceOverIsRunning: Bool) -> TalkShortcut {
        guard self == .automatic else { return self }
        return voiceOverIsRunning ? .optionShift : .controlOption
    }

    /// The modifiers to hold (for `.automatic`, resolve it first).
    var modifiers: NSEvent.ModifierFlags {
        switch self {
        case .automatic, .controlOption: return [.control, .option]
        case .optionShift: return [.option, .shift]
        case .controlShift: return [.control, .shift]
        }
    }

    /// ⌃⌥ has always tolerated a third modifier being down; the others count only on their own,
    /// so VoiceOver's ⌃⌥⇧ commands are never ⌥⇧ or ⌃⇧.
    var allowsOtherModifiers: Bool {
        switch self {
        case .automatic, .controlOption: return true
        case .optionShift, .controlShift: return false
        }
    }

    /// "⌃⌥", for captions and Settings.
    var keycapLabel: String {
        switch self {
        case .automatic, .controlOption: return "⌃⌥"
        case .optionShift: return "⌥⇧"
        case .controlShift: return "⌃⇧"
        }
    }

    /// The keycaps one by one, for Settings' key chips.
    var keycaps: [String] {
        switch self {
        case .automatic, .controlOption: return ["⌃", "⌥"]
        case .optionShift: return ["⌥", "⇧"]
        case .controlShift: return ["⌃", "⇧"]
        }
    }

    /// "control + option", for anything said out loud.
    var spokenName: String {
        switch self {
        case .automatic, .controlOption: return "control + option"
        case .optionShift: return "option + shift"
        case .controlShift: return "control + shift"
        }
    }

    /// The pop-up's label.
    var settingsTitle: String {
        switch self {
        case .automatic: return "Automatic"
        case .controlOption: return "Control Option ⌃⌥"
        case .optionShift: return "Option Shift ⌥⇧"
        case .controlShift: return "Control Shift ⌃⇧"
        }
    }
}

/// Whether VoiceOver is running, and announcements to it.
enum VoiceOverAnnouncer {
    static var isVoiceOverRunning: Bool { NSWorkspace.shared.isVoiceOverEnabled }

    /// Says `text` through VoiceOver. High priority interrupts what VoiceOver is saying; medium
    /// waits its turn behind it (used for the pieces of one answer, so they follow each other).
    @MainActor
    static func announce(_ text: String, priority: NSAccessibilityPriorityLevel = .high) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        // Announcements are posted for the app; an accessory app has no main window to post them on.
        let element: Any = NSApp.mainWindow ?? NSApp as Any
        NSAccessibility.post(element: element, notification: .announcementRequested, userInfo: [
            .announcement: trimmed,
            .priority: priority.rawValue,
        ])
    }

    /// Roughly how long VoiceOver takes to say `text`, so whatever waits on an answer being said
    /// (the island's "speaking", a guided step's watcher) waits about as long. VoiceOver reports no
    /// end of speech; this assumes a brisk 3.5 words a second, the pace many listeners set it to.
    static func estimatedSpeakingSeconds(for text: String) -> TimeInterval {
        let words = text.split(whereSeparator: \.isWhitespace).count
        return max(0.6, Double(words) / 3.5)
    }

    /// What the pointer announces when it lands ("pointing at save button").
    static func pointerLandingAnnouncement(label: String?) -> String? {
        guard let label = label?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty else { return nil }
        // A [POINT] label is a few words ("save button"); the tour's bubbles are whole sentences,
        // which read better as they are.
        let wordCount = label.split(whereSeparator: \.isWhitespace).count
        return wordCount <= 5 ? "pointing at \(label)" : label
    }
}

/// Whether to keep movement to a minimum: the system's Reduce Motion, or OpenClicky's own switch.
enum MotionPreference {
    static func isReduced(appSetting: Bool) -> Bool {
        appSetting || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
}

/// Plays an answer's pieces through VoiceOver instead of a voice of OpenClicky's own: the
/// `SpeechQueue` "audio" of a piece is its text, and "playing" it is announcing it, then waiting
/// about as long as VoiceOver takes to say it, so the next piece follows instead of cutting in.
@MainActor
final class VoiceOverAnswerVoice {
    private var piecesSaid = 0

    /// The piece's text, as the queue's audio.
    nonisolated static func audio(for pieceText: String) -> Data { Data(pieceText.utf8) }

    func play(_ audio: Data) async throws {
        let text = String(decoding: audio, as: UTF8.self)
        // The first piece cuts in (whatever VoiceOver was reading is older than the answer); the
        // rest wait their turn behind it.
        VoiceOverAnnouncer.announce(text, priority: piecesSaid == 0 ? .high : .medium)
        piecesSaid += 1
        try await Task.sleep(nanoseconds: UInt64(VoiceOverAnnouncer.estimatedSpeakingSeconds(for: text) * 1_000_000_000))
    }
}

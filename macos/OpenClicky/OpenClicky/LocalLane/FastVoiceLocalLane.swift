//
//  FastVoiceLocalLane.swift
//  OpenClicky
//
//  The local fast lane on fast voice (own OpenAI key, push-to-talk): the pure parts. The wiring is
//  in CompanionManager; the client hook is `RealtimeVoiceClient.decidePushToTalkTurnLocally`.
//  Matcher only: Apple's model stays on the ⌃⌥ lane (design, part 2).
//

import Foundation

nonisolated enum FastVoiceLocalLane {
    /// Whether this push-to-talk turn gets an on-device session at all.
    /// Not in another language (the vocabulary is English), and not while Clicky waits for an
    /// answer ("Shall I press Send?"): that answer is the cloud's to hear whole.
    static func runs(switchOn: Bool, isPushToTalk: Bool, speaksOpenAIDialect: Bool, speechAuthorized: Bool, laneExists: Bool,
                     isEnglish: Bool, awaitsAnAnswer: Bool) -> Bool {
        switchOn && isPushToTalk && speaksOpenAIDialect && speechAuthorized && laneExists && isEnglish && !awaitsAnAnswer
    }

    /// The words arrived; may they still act? Not when a new press, a typed turn or esc came
    /// while the Mac was deciding.
    static func mayAct(turnIsStillCurrent: Bool, wasCancelled: Bool, isListeningAgain: Bool) -> Bool {
        turnIsStillCurrent && !wasCancelled && !isListeningAgain
    }

    /// Actions whose result is plain to see: a sound and the caption, no voice.
    static let silentTools: Set<String> = ["minimize_all", "restore_windows", "scroll", "stop_scrolling", "media_control", "browser_tab"]

    /// What the Realtime conversation is told, so a follow-up ("now bring them back") makes sense.
    static func conversationNote(toolName: String, spokenSentence: String) -> String {
        let sentence = spokenSentence.trimmingCharacters(in: .whitespacesAndNewlines)
        return sentence.isEmpty ? "I did that on this Mac (\(toolName))." : "I did that on this Mac: \(sentence)"
    }
}

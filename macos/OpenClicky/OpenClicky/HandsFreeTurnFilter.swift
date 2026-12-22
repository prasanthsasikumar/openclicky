//
//  HandsFreeTurnFilter.swift
//  OpenClicky
//
//  Whether a hands-free turn was said to Clicky. Hands-free hears everything the microphone does,
//  and on 2026-12-20 that was a conversation in Malayalam with someone in the room, single stray
//  words ("Olívia", "Bina") and lines the transcriber wrote in Thai and Japanese from room noise.
//  Each became a turn: a screenshot, a request, and a cancel of whatever reply was on its way.
//  The transcript is the only thing we can judge by (the model hears the audio itself), so this
//  errs toward keeping a turn: it drops only what is clearly not a request.
//

import Foundation

nonisolated enum HandsFreeTurnFilter {
    enum Verdict: Equatable {
        case forClicky
        case notForClicky(reason: String)
    }

    /// Something Clicky said, and when, to recognise its own words coming back through the room.
    struct ClickyLine: Equatable {
        let text: String
        let saidAt: Date
    }

    /// How long Clicky's own words can come back: the reply plus the room.
    static let ownWordsWindowSeconds: TimeInterval = 30

    /// One word that is a whole request or answer on its own; any other single word is a stray
    /// (a name in the room, a noise the transcriber turned into a word).
    static let wordsThatStandAlone: Set<String> = [
        "yes", "yeah", "yep", "yup", "no", "nope", "ok", "okay", "sure", "stop", "wait", "pause",
        "play", "continue", "next", "previous", "back", "again", "done", "cancel", "go", "more",
        "less", "louder", "quieter", "thanks", "thank", "hello", "hi", "hey", "bye", "goodbye",
        "help", "what", "why", "how", "really", "right", "correct", "exactly", "perfect", "great",
        "cool", "nice", "sorry", "please", "undo", "close", "open", "mute", "unmute", "skip",
    ]

    /// Reply languages written in the Latin alphabet: for these, a line mostly in another script
    /// was not said to Clicky.
    static let latinScriptLanguageCodes: Set<String> = [
        "en", "es", "fr", "de", "it", "pt", "nl", "sv", "da", "no", "nb", "fi", "pl", "cs", "sk",
        "sl", "hr", "ro", "hu", "et", "lv", "lt", "mt", "tr", "id", "ms", "vi", "tl", "sw",
    ]

    static func verdict(transcript: String, replyLanguageCode: String, recentClickyLines: [ClickyLine],
                        now: Date = Date()) -> Verdict {
        let letters = transcript.unicodeScalars.filter { CharacterSet.letters.contains($0) }
        guard !letters.isEmpty else { return .notForClicky(reason: "no words") }

        if latinScriptLanguageCodes.contains(replyLanguageCode) {
            let latinLetterCount = letters.filter(isLatinLetter).count
            if Double(latinLetterCount) / Double(letters.count) < 0.5 {
                return .notForClicky(reason: "not in the reply language's script")
            }
        }

        let words = normalizedWords(transcript)
        let recentLines = recentClickyLines.filter { now.timeIntervalSince($0.saidAt) <= ownWordsWindowSeconds }

        if words.count == 1, !wordsThatStandAlone.contains(words[0]) {
            let clickyJustAsked = recentLines.last.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("?") } ?? false
            if !clickyJustAsked { return .notForClicky(reason: "one stray word") }
        }

        if words.count >= 2 {
            for line in recentLines {
                let clickyWords = Set(normalizedWords(line.text))
                let wordsClickySaid = words.filter { clickyWords.contains($0) }.count
                if Double(wordsClickySaid) / Double(words.count) >= 0.8 {
                    return .notForClicky(reason: "Clicky's own words")
                }
            }
        }
        return .forClicky
    }

    static func normalizedWords(_ text: String) -> [String] {
        text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "'’")).inverted)
            .map { $0.replacingOccurrences(of: "’", with: "'") }
            .filter { !$0.isEmpty }
    }

    /// Basic Latin, Latin-1 Supplement, Latin Extended-A/B and Latin Extended Additional letters.
    private static func isLatinLetter(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x41...0x5A, 0x61...0x7A, 0xC0...0x24F, 0x1E00...0x1EFF: return true
        default: return false
        }
    }
}

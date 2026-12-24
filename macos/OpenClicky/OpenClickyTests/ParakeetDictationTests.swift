//
//  ParakeetDictationTests.swift
//  OpenClickyTests
//
//  The offline Parakeet engine: which languages it takes, when it replaces Apple's recogniser,
//  and the session's live and final words (the helper replaced by an injected transcriber).
//

import Foundation
@testable import OpenClicky
import Testing

struct ParakeetDictationTests {
    @Test func hearsAutoDetectAndEuropeanLanguagesButNotIndianOnes() {
        #expect(ParakeetDictation.hears(bareLanguageCode: nil))
        #expect(ParakeetDictation.hears(bareLanguageCode: "en"))
        #expect(ParakeetDictation.hears(bareLanguageCode: "de"))
        #expect(!ParakeetDictation.hears(bareLanguageCode: "hi"))
        #expect(!ParakeetDictation.hears(bareLanguageCode: "ml"))
    }

    @Test func everyMacGetsParakeetWithoutAsking() {
        #expect(ParakeetDictation.isRecommendedForThisMac)
    }

    @Test func anAutomaticDownloadReplacesOnlyTheOldOfflineEngine() {
        #expect(ParakeetDictation.engineAfterAutomaticDownload(current: .offline) == .parakeet)
        #expect(ParakeetDictation.engineAfterAutomaticDownload(current: .sarvam) == .sarvam)
        #expect(ParakeetDictation.engineAfterAutomaticDownload(current: .openclicky) == .openclicky)
    }

    @Test func theEngineSaysWhatItNeeds() {
        func reason(installed: Bool, language: String?) -> String? {
            DictationEngineResolver.unavailableReason(for: .parakeet, kind: .signedOut, isConfigured: false, signedIn: false, sarvamKey: nil,
                                                      parakeetInstalled: installed, bareLanguageCode: language)
        }
        #expect(reason(installed: true, language: nil) == nil)
        #expect(reason(installed: false, language: "en")?.contains("download") == true)
        #expect(reason(installed: true, language: "hi")?.contains("language") == true)
    }

    @Test func pcm16BecomesFloatSamples() {
        var pcm = Data()
        for sample: Int16 in [0, 16384, -32768] { withUnsafeBytes(of: sample.littleEndian) { pcm.append(contentsOf: $0) } }
        #expect(ParakeetEngine.floatSamples(fromPCM16: pcm) == [0, 0.5, -1])
    }

    @Test func theFinalWordsReadTheWholeTake() async {
        let heard = HeardLog()
        let session = ParakeetTranscriptionSession(
            onTranscriptUpdate: { _ in }, onFinalTranscriptReady: { heard.final($0) }, onError: { _ in },
            transcribe: { audio in "\(audio.count) bytes" })
        session.appendPCM16(Data(count: 3200))
        session.appendPCM16(Data(count: 3200))
        session.requestFinalTranscript()
        #expect(await heard.waitForFinal() == "6400 bytes")
    }

    @Test func aCancelledTakeSaysNothing() async {
        let heard = HeardLog()
        let session = ParakeetTranscriptionSession(
            onTranscriptUpdate: { _ in }, onFinalTranscriptReady: { heard.final($0) }, onError: { _ in },
            transcribe: { _ in try await Task.sleep(nanoseconds: 200_000_000); return "words" })
        session.appendPCM16(Data(count: 3200))
        session.requestFinalTranscript()
        session.cancel()
        try? await Task.sleep(nanoseconds: 500_000_000)
        #expect(heard.finals.isEmpty)
    }

    @Test func liveWordsArriveWhileTheKeyIsHeld() async {
        let heard = HeardLog()
        let session = ParakeetTranscriptionSession(
            onTranscriptUpdate: { heard.partial($0) }, onFinalTranscriptReady: { heard.final($0) }, onError: { _ in },
            transcribe: { _ in "so far" })
        session.appendPCM16(Data(count: 32_000))
        // The live words come once a second; a busy CI runner can be late, so wait up to 5 s.
        #expect(await heard.waitForPartial("so far"))
        session.cancel()
    }

    /// A 909 s take crashed the helper (onnxruntime refuses that many frames, 2026-12-20) and a
    /// 400 s one needed 5 GB, so no read ever gets more than one piece: the take is cut at its
    /// quietest moment between 20 and 30 s, and the final words are the pieces joined.
    @Test func aLongTakeIsReadInPiecesAndJoined() async {
        let heard = HeardLog()
        let reads = ReadSizes()
        let session = ParakeetTranscriptionSession(
            onTranscriptUpdate: { heard.partial($0) }, onFinalTranscriptReady: { heard.final($0) }, onError: { _ in },
            transcribe: { audio in reads.record(audio.count); return "[\(audio.count)]" })
        let takeBytes = ParakeetTakePieces.longestPieceBytes * 5 + 64_000
        session.appendPCM16(Data(count: takeBytes))
        session.requestFinalTranscript()
        let final = await heard.waitForFinal()
        #expect(reads.largest <= ParakeetTakePieces.longestPieceBytes)
        let pieceSizes = (final ?? "").split(separator: " ").map { Int($0.dropFirst().dropLast()) ?? -1 }
        #expect(pieceSizes.count >= 6)
        #expect(pieceSizes.reduce(0, +) == takeBytes)
    }

    /// The helper can die under a piece (memory pressure, a crash); the next request starts it
    /// again, so a piece is tried once more before the take fails.
    @Test func aPieceThatFailsIsTriedOnceMore() async {
        let heard = HeardLog()
        let failures = FailOnce()
        let session = ParakeetTranscriptionSession(
            onTranscriptUpdate: { _ in }, onFinalTranscriptReady: { heard.final($0) }, onError: { _ in },
            transcribe: { audio in
                if failures.shouldFail() { throw SherpaHelperError.failed("it stopped") }
                return "\(audio.count) bytes"
            })
        session.appendPCM16(Data(count: 6400))
        session.requestFinalTranscript()
        #expect(await heard.waitForFinal() == "6400 bytes")
    }

    /// Live words no longer stop at 30 s: each live read is the finished pieces plus a read of
    /// the piece still being spoken, never more than one piece of audio.
    @Test func liveWordsKeepComingPastThirtySeconds() async {
        let heard = HeardLog()
        let reads = ReadSizes()
        let session = ParakeetTranscriptionSession(
            onTranscriptUpdate: { heard.partial($0) }, onFinalTranscriptReady: { _ in }, onError: { _ in },
            transcribe: { audio in reads.record(audio.count); return "words" })
        session.appendPCM16(Data(count: ParakeetTakePieces.longestPieceBytes + 64_000))
        #expect(await heard.waitForPartial("words words"))
        #expect(reads.largest <= ParakeetTakePieces.longestPieceBytes)
        session.cancel()
    }

    @Test func aPieceEndsAtTheQuietestMomentBetweenTwentyAndThirtySeconds() {
        // Loud everywhere except a tenth of a second of silence 24 s in.
        var samples = [Int16](repeating: 8000, count: 16_000 * 40)
        let quietStart = 16_000 * 24
        for index in quietStart..<(quietStart + 1600) { samples[index] = 0 }
        let audio = samples.withUnsafeBytes { Data($0) }
        let cut = ParakeetTakePieces.pieceEndByte(in: audio)
        #expect(cut != nil)
        if let cut { #expect(abs(cut / 2 - (quietStart + 800)) <= 800) }
    }

    @Test func audioShorterThanAPieceIsNotCut() {
        #expect(ParakeetTakePieces.pieceEndByte(in: Data(count: ParakeetTakePieces.longestPieceBytes)) == nil)
    }

    /// A failed final read fails the take, so its audio is kept for a retry, instead of pasting
    /// live words that can be minutes behind.
    @Test func aFailedFinalIsNotStoodInForByTheLiveWords() {
        let session = ParakeetTranscriptionSession(onTranscriptUpdate: { _ in }, onFinalTranscriptReady: { _ in }, onError: { _ in },
                                                   transcribe: { _ in "words" })
        #expect(session.liveWordsStandInForAFailedFinal == false)
        session.cancel()
    }

    /// The live-words loop holds the session only weakly: a session nobody keeps goes away.
    @Test func theLiveWordsLoopDoesNotKeepTheSessionAlive() {
        weak var releasedSession: ParakeetTranscriptionSession?
        do {
            let session = ParakeetTranscriptionSession(
                onTranscriptUpdate: { _ in }, onFinalTranscriptReady: { _ in }, onError: { _ in },
                transcribe: { _ in "words" })
            releasedSession = session
        }
        #expect(releasedSession == nil)
    }
}

/// The size of every read the session asked for.
private final class ReadSizes: @unchecked Sendable {
    private let lock = NSLock()
    private var sizes: [Int] = []
    func record(_ size: Int) { lock.withLock { sizes.append(size) } }
    var largest: Int { lock.withLock { sizes.max() ?? 0 } }
}

/// Throws on the first call only.
private final class FailOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var hasFailed = false
    func shouldFail() -> Bool { lock.withLock { defer { hasFailed = true }; return !hasFailed } }
}

/// What a session reported, from whichever thread it reported on.
private final class HeardLog: @unchecked Sendable {
    private let lock = NSLock()
    private var storedFinals: [String] = []
    private var storedPartials: [String] = []

    var finals: [String] { lock.withLock { storedFinals } }
    var partials: [String] { lock.withLock { storedPartials } }
    func final(_ text: String) { lock.withLock { storedFinals.append(text) } }
    func partial(_ text: String) { lock.withLock { storedPartials.append(text) } }

    func waitForPartial(_ words: String) async -> Bool {
        for _ in 0..<250 {
            if partials.contains(words) { return true }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return false
    }

    /// Up to 15 s: a hosted runner stalls whole tests for ten seconds, and one second was not
    /// enough there (CI, 2026-11-21, twice in a row). It returns as soon as the final is in.
    func waitForFinal() async -> String? {
        for _ in 0..<750 {
            if let first = finals.first { return first }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return nil
    }
}

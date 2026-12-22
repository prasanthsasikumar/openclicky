//
//  ParakeetTranscriptionProvider.swift
//  OpenClicky
//
//  The Parakeet engine as a transcription provider. Parakeet is not a streaming model, so the take
//  is collected as 16 kHz PCM16 and read in pieces: once the audio not yet read passes 30 s, the
//  piece up to its quietest moment after 20 s is read while the person keeps talking, and on
//  release only what is left is read. No single read ever gets more than 30 s: a 909 s take read
//  in one go made onnxruntime abort the helper (its attention refuses that many frames) and the
//  take was lost, and a 400 s one needed 5 GB (2026-12-20). While the key is held, the piece being
//  spoken is read again about once a second for the orb's live words, after the finished pieces.
//

import AVFoundation
import Foundation

struct ParakeetTranscriptionProvider: BuddyTranscriptionProvider {
    let displayName = "Parakeet (on this Mac)"
    let requiresSpeechRecognitionPermission = false
    var isConfigured: Bool { unavailableExplanation == nil }
    /// The resolver's rule (downloaded, and a language Parakeet hears), so the provider and the
    /// island never disagree about whether Parakeet can run.
    var unavailableExplanation: String? {
        DictationEngineResolver.parakeetUnavailableReason(
            isInstalled: ParakeetDictation.isInstalled, bareLanguageCode: DictationSettings.storedLanguage().bareCode)
    }

    func startStreamingSession(
        keyterms: [String],
        onTranscriptUpdate: @escaping (String) -> Void,
        onFinalTranscriptReady: @escaping (String) -> Void,
        onError: @escaping (Error) -> Void
    ) async throws -> any BuddyStreamingTranscriptionSession {
        guard ParakeetDictation.isInstalled else { throw ParakeetError.notInstalled }
        ParakeetDictation.shared.prepareForTake()
        return ParakeetTranscriptionSession(onTranscriptUpdate: onTranscriptUpdate, onFinalTranscriptReady: onFinalTranscriptReady, onError: onError)
    }
}

/// Where a long take is cut. Pure, so it is tested without a helper.
nonisolated enum ParakeetTakePieces {
    static let sampleRate = 16_000
    static let bytesPerSecond = sampleRate * MemoryLayout<Int16>.size
    /// No read gets more than this: a live read of it takes a few tenths of a second, and the
    /// helper's memory stays near the model's own.
    static let longestPieceBytes = bytesPerSecond * 30
    /// A piece is never cut before this, so a quiet moment early on doesn't make tiny pieces.
    static let shortestPieceBytes = bytesPerSecond * 20
    /// The stretch compared when looking for the quietest moment: a tenth of a second.
    static let quietWindowBytes = bytesPerSecond / 10

    /// Where the next piece of `audio` (PCM16, starting where the last piece ended) should end: the
    /// middle of its quietest tenth of a second between 20 and 30 s, so a cut falls between words.
    /// Nil while `audio` fits in one piece.
    static func pieceEndByte(in audio: Data) -> Int? {
        guard audio.count > longestPieceBytes else { return nil }
        let quietestWindowStart: Int = audio.withUnsafeBytes { raw in
            let samples = raw.bindMemory(to: Int16.self)
            let windowSamples = quietWindowBytes / 2
            var bestStart = shortestPieceBytes / 2
            var bestEnergy = Int64.max
            var windowStart = shortestPieceBytes / 2
            while windowStart + windowSamples <= longestPieceBytes / 2 {
                var energy: Int64 = 0
                for index in windowStart..<(windowStart + windowSamples) {
                    let sample = Int64(Int16(littleEndian: samples[index]))
                    energy += sample * sample
                }
                if energy < bestEnergy {
                    bestEnergy = energy
                    bestStart = windowStart
                }
                windowStart += windowSamples
            }
            return bestStart
        }
        let middleOfQuietestWindowInSamples = quietestWindowStart + quietWindowBytes / 2 / 2
        return middleOfQuietestWindowInSamples * MemoryLayout<Int16>.size
    }
}

/// Audio arrives on the CoreAudio render thread: the converter is touched only there, everything
/// else only on `stateQueue`.
final class ParakeetTranscriptionSession: BuddyStreamingTranscriptionSession, @unchecked Sendable {
    /// A cold start on an older Mac loads the model (a few seconds) before it reads what is left;
    /// pieces still unread on release (the helper fell behind) add their time.
    var finalTranscriptFallbackDelaySeconds: TimeInterval {
        let unreadBytes = stateQueue.sync { pcm16.count - piecedUpToByte }
        let unreadPieces = Double(unreadBytes) / Double(ParakeetTakePieces.longestPieceBytes)
        return 20 + 6 * unreadPieces.rounded(.up)
    }

    /// A failed final read fails the take (its audio is kept for a retry) instead of pasting the
    /// last live words, which can be seconds or minutes behind: a 15-minute take pasted 10
    /// characters that way (2026-12-20).
    let liveWordsStandInForAFailedFinal = false

    /// How often the piece being spoken is read again for the live words.
    private static let partialIntervalNanoseconds: UInt64 = 1_000_000_000
    /// New audio needed before another live read is worth it: half a second.
    private static let partialMinimumNewBytes = ParakeetTakePieces.bytesPerSecond / 2

    private let onTranscriptUpdate: (String) -> Void
    private let onFinalTranscriptReady: (String) -> Void
    private let onError: (Error) -> Void
    /// Injectable for tests; the live one goes through the helper.
    private let transcribe: @Sendable (Data) async throws -> String

    private let converter = BuddyPCM16AudioConverter(targetSampleRate: Double(ParakeetTakePieces.sampleRate))
    private let stateQueue = DispatchQueue(label: "org.openclicky.parakeet.session")
    // Touched only on `stateQueue`.
    private var pcm16 = Data()
    /// The words of each piece already read, in order, and where the last of them ended.
    private var finishedPieceTexts: [String] = []
    private var piecedUpToByte = 0
    private var bytesAtLastPartial = 0
    private var hasRequestedFinal = false
    private var isCancelled = false
    private var partialTask: Task<Void, Never>?

    init(onTranscriptUpdate: @escaping (String) -> Void,
         onFinalTranscriptReady: @escaping (String) -> Void,
         onError: @escaping (Error) -> Void,
         transcribe: @escaping @Sendable (Data) async throws -> String = { try await ParakeetDictation.shared.transcribe(pcm16: $0) }) {
        self.onTranscriptUpdate = onTranscriptUpdate
        self.onFinalTranscriptReady = onFinalTranscriptReady
        self.onError = onError
        self.transcribe = transcribe
        // The loop holds the session only weakly, and strongly only for the length of one read: a
        // session nobody uses any more goes away instead of being kept alive by its own loop until
        // a cancel that may never come.
        partialTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: Self.partialIntervalNanoseconds)
                guard let session = self, !Task.isCancelled else { return }
                await session.readWhileTheKeyIsHeld()
            }
        }
    }

    deinit {
        partialTask?.cancel()
    }

    func appendAudioBuffer(_ audioBuffer: AVAudioPCMBuffer) {
        guard let converted = converter.convertToPCM16Data(from: audioBuffer), !converted.isEmpty else { return }
        appendPCM16(converted)
    }

    /// The take's audio, already 16 kHz PCM16 (the converter's output; tests feed it directly).
    func appendPCM16(_ converted: Data) {
        stateQueue.async {
            guard !self.hasRequestedFinal, !self.isCancelled else { return }
            self.pcm16.append(converted)
        }
    }

    func requestFinalTranscript() {
        stateQueue.async {
            guard !self.hasRequestedFinal, !self.isCancelled else { return }
            self.hasRequestedFinal = true
            let loopStillReading = self.partialTask
            loopStillReading?.cancel()
            Task { [weak self] in
                // A piece the loop is reading is let finish (the helper can't be interrupted), so
                // its words are kept and the pieces stay in order.
                await loopStillReading?.value
                guard let self else { return }
                do {
                    let text = try await self.readEverythingLeft()
                    if !self.cancelled { self.onFinalTranscriptReady(text) }
                } catch {
                    AppLog.append("transcription (parakeet): \(error.localizedDescription)")
                    if !self.cancelled { self.onError(error) }
                }
            }
        }
    }

    func cancel() {
        stateQueue.async {
            self.isCancelled = true
            self.partialTask?.cancel()
            self.pcm16 = Data()
            self.finishedPieceTexts = []
        }
    }

    private var cancelled: Bool { stateQueue.sync { isCancelled } }

    /// On release: every piece not read yet, then the rest, joined to the pieces already read.
    private func readEverythingLeft() async throws -> String {
        while true {
            let next: Data? = stateQueue.sync {
                let unread = pcm16.subdata(in: piecedUpToByte..<pcm16.count)
                guard !unread.isEmpty, !isCancelled else { return nil }
                return unread.prefix(ParakeetTakePieces.pieceEndByte(in: unread) ?? unread.count)
            }
            guard let next else { break }
            let text = try await readOnePieceTryingTwice(next)
            stateQueue.sync { finishPiece(byteCount: next.count, text: text) }
        }
        return stateQueue.sync { Self.joined(finishedPieceTexts) }
    }

    /// The helper can die under a read (memory pressure, a crash) and the next request starts it
    /// again, so a piece gets a second try before the take fails.
    private func readOnePieceTryingTwice(_ piece: Data) async throws -> String {
        do {
            return try await transcribe(piece)
        } catch {
            AppLog.append("transcription (parakeet): a piece failed (\(error.localizedDescription)); trying it again")
            return try await transcribe(piece)
        }
    }

    // Only on `stateQueue`.
    private func finishPiece(byteCount: Int, text: String) {
        finishedPieceTexts.append(text)
        piecedUpToByte += byteCount
    }

    private static func joined(_ texts: [String]) -> String {
        texts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// One turn of the loop while the key is held: a piece that is long enough is read and kept;
    /// otherwise, when enough new audio arrived, the piece being spoken is read for the live words.
    /// A read still running when the next is due simply delays it (the helper answers one request
    /// at a time).
    private func readWhileTheKeyIsHeld() async {
        enum Work { case nothing, piece(Data), liveWords(Data) }
        let work: Work = stateQueue.sync {
            guard !hasRequestedFinal, !isCancelled else { return .nothing }
            let unread = pcm16.subdata(in: piecedUpToByte..<pcm16.count)
            if let pieceEnd = ParakeetTakePieces.pieceEndByte(in: unread) { return .piece(unread.prefix(pieceEnd)) }
            guard pcm16.count - bytesAtLastPartial >= Self.partialMinimumNewBytes, !unread.isEmpty else { return .nothing }
            bytesAtLastPartial = pcm16.count
            return .liveWords(unread)
        }
        switch work {
        case .nothing:
            return
        case .piece(let piece):
            // Failing here costs nothing: the piece stays unread and release reads it again.
            guard let text = try? await transcribe(piece) else { return }
            let liveWords: String? = stateQueue.sync {
                guard !isCancelled else { return nil }
                finishPiece(byteCount: piece.count, text: text)
                return hasRequestedFinal ? nil : Self.joined(finishedPieceTexts)
            }
            if let liveWords, !liveWords.isEmpty { onTranscriptUpdate(liveWords) }
        case .liveWords(let pieceBeingSpoken):
            guard !Task.isCancelled, let text = try? await transcribe(pieceBeingSpoken), !Task.isCancelled else { return }
            let liveWords: String? = stateQueue.sync {
                guard !hasRequestedFinal, !isCancelled else { return nil }
                return Self.joined(finishedPieceTexts + [text])
            }
            if let liveWords, !liveWords.isEmpty { onTranscriptUpdate(liveWords) }
        }
    }
}

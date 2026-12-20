//
//  LocalVoiceTurnTests.swift
//  OpenClickyTests
//
//  The on-device words for one fast-voice push-to-talk turn: only the final, only in time.
//

import AVFoundation
import Foundation
import Testing
@testable import OpenClicky

/// Stands in for Apple's recogniser: delivers `finalText` after `finalDelay` once asked, or never.
private final class FakeSession: BuddyStreamingTranscriptionSession {
    let finalTranscriptFallbackDelaySeconds: TimeInterval = 1
    var finalText: String?
    var finalDelay: TimeInterval = 0
    var onFinal: ((String) -> Void)?
    private(set) var buffers: [AVAudioPCMBuffer] = []
    private(set) var wasCancelled = false

    func appendAudioBuffer(_ audioBuffer: AVAudioPCMBuffer) { buffers.append(audioBuffer) }
    func requestFinalTranscript() {
        guard let finalText else { return }
        let onFinal = onFinal
        let delay = finalDelay
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            onFinal?(finalText)
        }
    }
    func cancel() { wasCancelled = true }
}

@MainActor
private func makeTurn(_ session: FakeSession, failWith error: Error? = nil) -> LocalVoiceTurn {
    LocalVoiceTurn(startSession: { onFinal, onError in
        session.onFinal = onFinal
        if let error { onError(error) }
        return session
    }, log: { _ in })
}

private struct FakeError: Error {}

@MainActor
struct LocalVoiceTurnTests {
    @Test func finalWithinBudgetIsReturned() async {
        let session = FakeSession()
        session.finalText = "open safari"
        let turn = makeTurn(session)
        await turn.start()
        // A generous budget: CI runners stall for seconds (no wall-clock bound under 10 s).
        #expect(await turn.finish(budgetSeconds: 30) == "open safari")
    }

    @Test func lateFinalIsNil() async throws {
        let session = FakeSession()
        session.finalText = "open safari"
        session.finalDelay = 1.5
        let turn = makeTurn(session)
        await turn.start()
        #expect(await turn.finish(budgetSeconds: 0.05) == nil)
        try await Task.sleep(nanoseconds: 1_700_000_000)   // the late final arrives and does nothing
    }

    @Test func errorBeforeFinishIsNil() async {
        let session = FakeSession()
        session.finalText = "open safari"
        let turn = makeTurn(session, failWith: FakeError())
        await turn.start()
        #expect(await turn.finish(budgetSeconds: 30) == nil)
    }

    @Test func cancelledTurnIgnoresItsFinal() async {
        let session = FakeSession()
        let turn = makeTurn(session)
        await turn.start()
        turn.cancel()
        session.onFinal?("open safari")
        #expect(session.wasCancelled)
        #expect(await turn.finish(budgetSeconds: 0.1) == nil)
    }

    @Test func appendConvertsFrames() async {
        let session = FakeSession()
        let turn = makeTurn(session)
        await turn.start()
        turn.append(pcm16: Data(count: 4800))
        #expect(session.buffers.count == 1)
        #expect(session.buffers.first?.frameLength == 2400)
        #expect(session.buffers.first?.format.sampleRate == 24_000)
    }

    /// The recogniser can take a moment to start; the first words ("don't…") must not be lost,
    /// or "don't open Safari" would be heard as "open Safari".
    @Test func framesBeforeTheRecogniserStartsAreKept() async {
        let session = FakeSession()
        let turn = makeTurn(session)
        turn.append(pcm16: Data(count: 4800))
        await turn.start()
        turn.append(pcm16: Data(count: 4800))
        #expect(session.buffers.count == 2)
    }

    @Test func pcmBufferScalesSamples() throws {
        let samples: [Int16] = [Int16.max, 0, Int16.min]
        let data = samples.withUnsafeBufferPointer { Data(buffer: $0) }
        let buffer = try #require(LocalVoiceTurn.pcmBuffer(fromPCM16: data, sampleRate: 24_000))
        let floats = try #require(buffer.floatChannelData)[0]
        #expect(abs(floats[0] - 1.0) < 0.001)
        #expect(abs(floats[1]) < 0.001)
        #expect(abs(floats[2] + 1.0) < 0.001)
    }
}

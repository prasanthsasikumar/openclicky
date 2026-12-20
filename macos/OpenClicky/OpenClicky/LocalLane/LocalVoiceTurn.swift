//
//  LocalVoiceTurn.swift
//  OpenClicky
//
//  The on-device words for one fast-voice push-to-talk turn. The microphone frames already going
//  to OpenAI are also fed to Apple's recogniser; at key-up only the FINAL transcript counts, and
//  only if it arrives within a short budget. A partial "open Spotify" of "open Spotify and play…"
//  must never act, and a final that comes late is dropped: the cloud turn has already gone.
//

import AVFoundation
import Foundation

@MainActor
final class LocalVoiceTurn {
    /// The most extra wait a cloud question may pay on fast voice (design: 0.15 s).
    static let finalTranscriptBudgetSeconds: TimeInterval = 0.15

    typealias StartSession = (
        _ onFinal: @escaping (String) -> Void,
        _ onError: @escaping (Error) -> Void
    ) async throws -> any BuddyStreamingTranscriptionSession

    private let startSession: StartSession
    private let log: (String) -> Void
    private var session: (any BuddyStreamingTranscriptionSession)?
    /// Frames heard before the recogniser was ready, handed over when it is (at most ~10 s).
    private var earlyBuffers: [AVAudioPCMBuffer] = []
    private static let maximumEarlyBuffers = 500
    private var finalText: String?
    private var hasFailed = false
    private var isCancelled = false
    private var waiter: CheckedContinuation<String?, Never>?

    init(startSession: @escaping StartSession, log: @escaping (String) -> Void = { AppLog.append($0) }) {
        self.startSession = startSession
        self.log = log
    }

    /// Starts the recogniser. A failure is logged and makes `finish` return nil at once.
    func start() async {
        do {
            let session = try await startSession(
                { [weak self] text in Task { @MainActor in self?.receiveFinal(text) } },
                { [weak self] error in Task { @MainActor in self?.receiveError(error) } }
            )
            if isCancelled {
                session.cancel()
            } else {
                self.session = session
                for buffer in earlyBuffers { session.appendAudioBuffer(buffer) }
            }
            earlyBuffers = []
        } catch {
            log("local voice: no on-device words (\(error.localizedDescription))")
            hasFailed = true
            earlyBuffers = []
        }
    }

    /// PCM16 mono frames at the Realtime client's 24 kHz.
    func append(pcm16 data: Data) {
        guard !isCancelled, !hasFailed,
              let buffer = Self.pcmBuffer(fromPCM16: data, sampleRate: RealtimeAudioEngine.sampleRate) else { return }
        if let session {
            session.appendAudioBuffer(buffer)
        } else if earlyBuffers.count < Self.maximumEarlyBuffers {
            earlyBuffers.append(buffer)
        }
    }

    /// Asks for the final words and waits for them, at most `budgetSeconds`. Nil on a miss.
    func finish(budgetSeconds: TimeInterval = LocalVoiceTurn.finalTranscriptBudgetSeconds) async -> String? {
        guard !isCancelled, !hasFailed, let session else { return nil }
        let started = Date()
        let budgetMilliseconds = Int(budgetSeconds * 1000)
        session.requestFinalTranscript()
        let text: String?
        if let finalText {
            text = finalText
        } else {
            text = await withCheckedContinuation { continuation in
                waiter = continuation
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: UInt64(budgetSeconds * 1_000_000_000))
                    self?.resolve(nil)
                }
            }
        }
        if let text {
            log("local voice: final words in \(Int(Date().timeIntervalSince(started) * 1000)) ms (budget \(budgetMilliseconds))")
        } else if !hasFailed {
            log("local voice: no final words within \(budgetMilliseconds) ms")
        }
        cancel()
        return text
    }

    /// Ends the session; a final arriving after this is ignored.
    func cancel() {
        guard !isCancelled else { return }
        isCancelled = true
        session?.cancel()
        session = nil
        earlyBuffers = []
        resolve(nil)
    }

    private func receiveFinal(_ text: String) {
        guard !isCancelled, !hasFailed, finalText == nil else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        finalText = trimmed
        resolve(trimmed.isEmpty ? nil : trimmed)
    }

    private func receiveError(_ error: Error) {
        guard !isCancelled, finalText == nil else { return }
        hasFailed = true
        log("local voice: recogniser failed (\(error.localizedDescription))")
        resolve(nil)
    }

    private func resolve(_ text: String?) {
        guard let waiter else { return }
        self.waiter = nil
        waiter.resume(returning: text)
    }

    /// Int16 samples to a Float32 mono buffer, the format Apple's recognisers accept.
    nonisolated static func pcmBuffer(fromPCM16 data: Data, sampleRate: Double) -> AVAudioPCMBuffer? {
        let frameCount = data.count / MemoryLayout<Int16>.size
        guard frameCount > 0,
              let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frameCount)),
              let channel = buffer.floatChannelData?[0] else { return nil }
        data.withUnsafeBytes { raw in
            let samples = raw.bindMemory(to: Int16.self)
            for index in 0..<frameCount {
                channel[index] = Float(samples[index]) / Float(Int16.max)
            }
        }
        buffer.frameLength = AVAudioFrameCount(frameCount)
        return buffer
    }
}

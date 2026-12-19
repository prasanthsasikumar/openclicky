//
//  StreamedSpeechTests.swift
//  OpenClickyTests
//
//  The free voice's streamed pieces: samples split across chunks come out whole, a piece that stops
//  arriving while it plays is given up on, the first audio is waited for before a fetch returns,
//  a cancelled stream stops its download, and pieces fetched ahead of a cancelled answer are dropped.
//

import Foundation
import Testing
@testable import OpenClicky

struct StreamedSpeechTests {
    /// Polls `condition` on the main actor for up to 20 s.
    @MainActor private static func waitUntil(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<400 {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return condition()
    }

    @Test func aSampleSplitAcrossChunksComesOutWhole() {
        var reassembler = PCM16Reassembler()
        // 0x1234 and -2 (0xFFFE), little-endian, cut after the first and third byte.
        #expect(reassembler.samples(from: Data([0x34])) == [])
        #expect(reassembler.samples(from: Data([0x12, 0xFE])) == [0x1234])
        #expect(reassembler.samples(from: Data([0xFF])) == [-2])
    }

    @Test func chunksComeOutInOrderThenTheEnd() async throws {
        let stream = StreamedPCM()
        await stream.append(Data([1, 2]))
        await stream.append(Data([3, 4]))
        await stream.finish()
        #expect(try await stream.nextChunk(stallSeconds: 1) == Data([1, 2]))
        #expect(try await stream.nextChunk(stallSeconds: 1) == Data([3, 4]))
        #expect(try await stream.nextChunk(stallSeconds: 1) == nil)
    }

    @Test func aPieceThatStopsArrivingWhilePlayingIsGivenUpOn() async throws {
        let stream = StreamedPCM()
        await stream.append(Data([1, 2]))
        _ = try await stream.nextChunk(stallSeconds: 0.2)
        await #expect(throws: StreamedPCM.Stalled.self) {
            _ = try await stream.nextChunk(stallSeconds: 0.2)
        }
    }

    @Test func aChunkArrivingWithinTheStallTimeIsPlayed() async throws {
        let stream = StreamedPCM()
        Task {
            try? await Task.sleep(nanoseconds: 100_000_000)
            await stream.append(Data([9, 9]))
        }
        #expect(try await stream.nextChunk(stallSeconds: 5) == Data([9, 9]))
    }

    @Test func theFetchWaitsForTheFirstAudioOrTheEnd() async throws {
        let stream = StreamedPCM()
        let waited = Task { try await stream.waitForFirstAudio(minimumBytes: 4) }
        await stream.append(Data([1, 2]))
        try? await Task.sleep(nanoseconds: 50_000_000)
        await stream.append(Data([3, 4]))
        try await waited.value

        let short = StreamedPCM()
        await short.append(Data([1, 2]))
        await short.finish()
        try await short.waitForFirstAudio(minimumBytes: 4_800) // a piece shorter than the minimum still plays
    }

    @Test func aStreamThatFailsBeforeAnyAudioFailsTheFetch() async {
        struct Refused: Error {}
        let stream = StreamedPCM()
        await stream.finish(throwing: Refused())
        await #expect(throws: Refused.self) { try await stream.waitForFirstAudio() }
    }

    @Test func cancellingAStreamStopsItsDownloadAndItsPlayer() async {
        let stream = StreamedPCM()
        let reader = Task<Void, Never> {
            while !Task.isCancelled { try? await Task.sleep(nanoseconds: 10_000_000) }
        }
        await stream.setReader(reader)
        let waiting = Task { try await stream.nextChunk(stallSeconds: 10) }
        try? await Task.sleep(nanoseconds: 50_000_000)
        await stream.cancel()
        #expect(reader.isCancelled)
        await #expect(throws: CancellationError.self) { _ = try await waiting.value }
    }

    @Test func theReaderCutsBytesIntoChunksAndEnds() async throws {
        let bytes = AsyncStream<UInt8> { continuation in
            for byte in 0..<5_000 { continuation.yield(UInt8(byte % 256)) }
            continuation.finish()
        }
        let stream = StreamedPCM()
        await StreamedPCM.read(bytes, into: stream)
        var total = 0
        while let chunk = try await stream.nextChunk(stallSeconds: 1) { total += chunk.count }
        #expect(total == 5_000)
    }

    @Test @MainActor func piecesFetchedAheadOfACancelledAnswerAreDropped() async throws {
        let streams = [StreamedPCM(), StreamedPCM(), StreamedPCM()]
        var fetched = 0
        let queue = SpeechQueue(
            fetchSpokenAudio: { _ in
                defer { fetched += 1 }
                return .streamed(streams[fetched])
            },
            playSpokenAudio: { _ in try await Task.sleep(nanoseconds: 10_000_000_000) }
        )
        queue.enqueue("one.")
        queue.enqueue("two.")
        queue.enqueue("three.")
        let run = Task { try await queue.run(onFirstAudio: {}) }
        #expect(await Self.waitUntil { fetched == 2 })
        queue.cancel()
        run.cancel()
        _ = try? await run.value
        // The discard runs a moment later: a cancelled stream answers at once, one never cancelled
        // stalls after 20 s and fails the expectation.
        for stream in streams.prefix(fetched) {
            await #expect(throws: CancellationError.self) { _ = try await stream.nextChunk(stallSeconds: 20) }
        }
        // The third waited for the first one's download (atMostTwoPiecesDownloadAtOnceWhenTheyStream)
        // and was cancelled before it started.
        #expect(fetched == 2)
    }

    /// A streamed fetch returns at its first audio while its download goes on: the next-but-one
    /// piece must wait for that download, or three ElevenLabs requests run at once on the shared key.
    @Test @MainActor func atMostTwoPiecesDownloadAtOnceWhenTheyStream() async throws {
        let streams = [StreamedPCM(), StreamedPCM(), StreamedPCM()]
        var fetched = 0
        let queue = SpeechQueue(
            fetchSpokenAudio: { _ in
                defer { fetched += 1 }
                await streams[fetched].append(Data([0, 0]))
                return .streamed(streams[fetched])
            },
            playSpokenAudio: { _ in try await Task.sleep(nanoseconds: 10_000_000_000) }
        )
        queue.enqueue("one.")
        queue.enqueue("two.")
        queue.enqueue("three.")
        let run = Task { try await queue.run(onFirstAudio: {}) }
        // Waits for conditions, never short fixed sleeps: CI runners stall the main actor for seconds.
        #expect(await Self.waitUntil { fetched == 2 })
        try? await Task.sleep(nanoseconds: 300_000_000)
        #expect(fetched == 2)
        await streams[0].finish()
        #expect(await Self.waitUntil { fetched == 3 })
        queue.cancel()
        run.cancel()
        _ = try? await run.value
    }
}

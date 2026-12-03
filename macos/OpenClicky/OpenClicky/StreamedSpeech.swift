//
//  StreamedSpeech.swift
//  OpenClicky
//
//  The free voice played as it arrives. The backend's /tts answers a stream request with raw PCM
//  (24 kHz, signed 16-bit little-endian, mono) relayed from ElevenLabs as it is made. A piece's
//  fetch returns as soon as its first audio is in, so `AnswerVoiceSession`'s deadline counts to the
//  first sound, and the rest keeps arriving into a `StreamedPCM` while earlier pieces play.
//  `StreamedPCMPlayer` plays it on its own output-only AVAudioEngine, on a private queue (engine
//  calls from the main actor have deadlocked this app before).
//

import AVFoundation
import Foundation

/// One piece's audio: whole bytes (any voice: MP3, WAV, AIFF) or the free voice's PCM as it arrives.
nonisolated enum SpokenAudio: Sendable {
    case whole(Data)
    case streamed(StreamedPCM)

    /// Stops a stream's download; nothing to do for whole audio. For a piece that will never play.
    func discard() async {
        if case .streamed(let stream) = self { await stream.cancel() }
    }
}

/// PCM arriving for one piece. A reader task appends chunks; the player takes them in order.
actor StreamedPCM {
    /// No new audio for `stallSeconds` while the piece was playing.
    struct Stalled: Error {}

    nonisolated static let sampleRate: Double = 24_000
    nonisolated static let contentTypePrefix = "audio/pcm"
    /// The fetch returns once this much is in (0.3 s of audio) or the piece has ended: a cushion so
    /// a short hiccup on a weak link is not heard as a gap mid-word (PCM is ~384 kbit/s). It arrives
    /// several times faster than real time, so it costs well under 0.1 s of waiting.
    nonisolated static let firstAudioBytes = 14_400

    private var chunks: [Data] = []
    private var bufferedBytes = 0
    private var isFinished = false
    private var failure: Error?
    private var reader: Task<Void, Never>?
    private var waiter: (id: Int, continuation: CheckedContinuation<Void, Never>)?
    private var downloadWaiters: [CheckedContinuation<Void, Never>] = []
    private var nextWaiterID = 0

    init() {}

    /// For tests and for a reader built elsewhere: chunks already known.
    init(chunks: [Data], finished: Bool) {
        self.chunks = chunks
        self.bufferedBytes = chunks.reduce(0) { $0 + $1.count }
        self.isFinished = finished
    }

    func setReader(_ task: Task<Void, Never>) {
        if isFinished { task.cancel() } else { reader = task }
    }

    func append(_ chunk: Data) {
        guard !isFinished, !chunk.isEmpty else { return }
        chunks.append(chunk)
        bufferedBytes += chunk.count
        wakeWaiter()
    }

    func finish(throwing error: Error? = nil) {
        guard !isFinished else { return }
        isFinished = true
        failure = error
        wakeWaiter()
        let downloaded = downloadWaiters
        downloadWaiters = []
        downloaded.forEach { $0.resume() }
    }

    /// Returns once the download has ended, however it ended (done, failed, cancelled).
    func waitUntilDownloaded() async {
        guard !isFinished else { return }
        await withCheckedContinuation { downloadWaiters.append($0) }
    }

    /// Stops the download and ends the piece; a player waiting on it stops with CancellationError.
    func cancel() {
        reader?.cancel()
        reader = nil
        finish(throwing: CancellationError())
    }

    /// Returns when `minimumBytes` are buffered or the piece has ended; throws the piece's failure
    /// when it ended with nothing to play.
    func waitForFirstAudio(minimumBytes: Int = StreamedPCM.firstAudioBytes) async throws {
        while bufferedBytes < minimumBytes && !isFinished {
            await waitForChange(timeoutSeconds: nil)
        }
        if bufferedBytes == 0, let failure { throw failure }
    }

    /// The next chunk, or nil once the piece has ended. Waits up to `stallSeconds` for one to arrive.
    func nextChunk(stallSeconds: TimeInterval) async throws -> Data? {
        while true {
            if !chunks.isEmpty {
                let chunk = chunks.removeFirst()
                bufferedBytes -= chunk.count
                return chunk
            }
            if isFinished {
                if let failure { throw failure }
                return nil
            }
            try Task.checkCancellation()
            let changed = await waitForChange(timeoutSeconds: stallSeconds)
            if !changed { throw Stalled() }
        }
    }

    /// Waits for an append or the end. Returns false when `timeoutSeconds` passed first.
    @discardableResult
    private func waitForChange(timeoutSeconds: TimeInterval?) async -> Bool {
        nextWaiterID += 1
        let id = nextWaiterID
        var timedOut = false
        let timer: Task<Void, Never>? = timeoutSeconds.map { seconds in
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                guard !Task.isCancelled else { return }
                await self?.timeOut(waiterID: id)
            }
        }
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                waiter = (id, continuation)
            }
        } onCancel: {
            Task { await self.wakeWaiter() }
        }
        timer?.cancel()
        timedOut = timedOutWaiterIDs.remove(id) != nil
        return !timedOut
    }

    private var timedOutWaiterIDs: Set<Int> = []

    private func timeOut(waiterID: Int) {
        guard let waiter, waiter.id == waiterID else { return }
        timedOutWaiterIDs.insert(waiterID)
        self.waiter = nil
        waiter.continuation.resume()
    }

    private func wakeWaiter() {
        let waiting = waiter
        waiter = nil
        waiting?.continuation.resume()
    }

    /// Reads `bytes` into `stream` in chunks of up to 2,400 bytes (50 ms of audio), then ends it.
    /// Run as the stream's reader task.
    nonisolated static func read<Bytes: AsyncSequence>(_ bytes: Bytes, into stream: StreamedPCM) async
    where Bytes.Element == UInt8 {
        var chunk = Data()
        chunk.reserveCapacity(2_400)
        do {
            for try await byte in bytes {
                chunk.append(byte)
                if chunk.count >= 2_400 {
                    await stream.append(chunk)
                    chunk = Data()
                    chunk.reserveCapacity(2_400)
                }
            }
            await stream.append(chunk)
            await stream.finish()
        } catch {
            await stream.append(chunk)
            await stream.finish(throwing: error)
        }
    }
}

/// Turns arbitrary byte chunks into whole 16-bit samples: a sample split across two chunks keeps
/// its first byte until the next chunk.
nonisolated struct PCM16Reassembler {
    private var carried: UInt8?

    mutating func samples(from chunk: Data) -> [Int16] {
        var bytes = [UInt8]()
        bytes.reserveCapacity(chunk.count + 1)
        if let carried { bytes.append(carried) }
        bytes.append(contentsOf: chunk)
        carried = bytes.count % 2 == 1 ? bytes.removeLast() : nil
        var samples = [Int16]()
        samples.reserveCapacity(bytes.count / 2)
        var index = 0
        while index < bytes.count {
            samples.append(Int16(bitPattern: UInt16(bytes[index]) | (UInt16(bytes[index + 1]) << 8)))
            index += 2
        }
        return samples
    }
}

/// Plays `StreamedPCM` on an output-only engine. Every AVAudioEngine call runs on `queue`.
nonisolated final class StreamedPCMPlayer: @unchecked Sendable {
    /// How long a playing piece may wait for its next audio before it is given up on.
    static let stallSeconds: TimeInterval = 3
    /// The engine is let go after this long with nothing to play, so it does not hold the output device.
    static let idleReleaseSeconds: TimeInterval = 30

    private let queue = DispatchQueue(label: "org.openclicky.streamed-voice")
    private var engine: AVAudioEngine?
    private var playerNode: AVAudioPlayerNode?
    private let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: StreamedPCM.sampleRate, channels: 1, interleaved: false)!
    private var releaseWork: DispatchWorkItem?
    private var configurationObserver: NSObjectProtocol?

    /// Plays `stream` to its end. Cancelling the calling task stops the audio at once.
    func play(_ stream: StreamedPCM) async throws {
        var reassembler = PCM16Reassembler()
        var scheduled = 0
        let played = PlayedCounter()
        do {
            while let chunk = try await stream.nextChunk(stallSeconds: Self.stallSeconds) {
                try Task.checkCancellation()
                let samples = reassembler.samples(from: chunk)
                guard !samples.isEmpty else { continue }
                try await schedule(samples) { played.increment() }
                scheduled += 1
            }
            // Every chunk is scheduled; wait for the last to be heard.
            try await withTaskCancellationHandler {
                try await played.wait(until: scheduled)
            } onCancel: {
                played.cancel()
            }
        } catch {
            await stream.cancel()
            stopNow()
            throw error
        }
        scheduleRelease()
    }

    /// Stops whatever is playing at once (esc, a new question).
    func stopNow() {
        queue.async {
            self.playerNode?.stop()
            self.scheduleReleaseOnQueue()
        }
    }

    private func schedule(_ samples: [Int16], onPlayed: @escaping @Sendable () -> Void) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    let node = try self.runningPlayerNode()
                    guard let buffer = AVAudioPCMBuffer(pcmFormat: self.format, frameCapacity: AVAudioFrameCount(samples.count)),
                          let channel = buffer.floatChannelData?[0] else {
                        continuation.resume()
                        return
                    }
                    for index in samples.indices { channel[index] = Float(samples[index]) / 32768 }
                    buffer.frameLength = AVAudioFrameCount(samples.count)
                    node.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { _ in onPlayed() }
                    // The output device can change between the check above and here; playing a node on
                    // a stopped engine raises an Objective-C exception, so look again.
                    if !node.isPlaying, self.engine?.isRunning == true { node.play() }
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// The player node on a running engine, building the graph on first use or after the output
    /// device changed (the engine stops itself then).
    private func runningPlayerNode() throws -> AVAudioPlayerNode {
        releaseWork?.cancel()
        releaseWork = nil
        if let engine, let playerNode, engine.isRunning { return playerNode }
        tearDown()
        let engine = AVAudioEngine()
        let node = AVAudioPlayerNode()
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        engine.prepare()
        try engine.start()
        configurationObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            self?.queue.async { self?.tearDown() }
        }
        self.engine = engine
        self.playerNode = node
        return node
    }

    private func scheduleRelease() {
        queue.async { self.scheduleReleaseOnQueue() }
    }

    private func scheduleReleaseOnQueue() {
        releaseWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.tearDown() }
        releaseWork = work
        queue.asyncAfter(deadline: .now() + Self.idleReleaseSeconds, execute: work)
    }

    private func tearDown() {
        if let configurationObserver { NotificationCenter.default.removeObserver(configurationObserver) }
        configurationObserver = nil
        playerNode?.stop()
        engine?.stop()
        engine = nil
        playerNode = nil
    }
}

/// Counts buffers heard, so `play` returns when the last one has been played back.
nonisolated final class PlayedCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    private var target: Int?
    private var continuation: CheckedContinuation<Void, Error>?
    private var isCancelled = false

    func increment() {
        lock.lock()
        count += 1
        let resume = target.map { count >= $0 } ?? false ? takeContinuation() : nil
        lock.unlock()
        resume?.resume()
    }

    func wait(until target: Int) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            lock.lock()
            if isCancelled {
                lock.unlock()
                continuation.resume(throwing: CancellationError())
                return
            }
            if count >= target {
                lock.unlock()
                continuation.resume()
                return
            }
            self.target = target
            self.continuation = continuation
            lock.unlock()
        }
    }

    func cancel() {
        lock.lock()
        isCancelled = true
        let waiting = takeContinuation()
        lock.unlock()
        waiting?.resume(throwing: CancellationError())
    }

    private func takeContinuation() -> CheckedContinuation<Void, Error>? {
        let waiting = continuation
        continuation = nil
        return waiting
    }
}

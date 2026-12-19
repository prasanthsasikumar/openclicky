//
//  AnswerVoicePlayer.swift
//  OpenClicky
//
//  Fetches the audio for one piece of a spoken answer and plays it. The voice is the one picked in
//  Settings → Clicky → Voice (`SpeechVoiceChoice`): a key's voice straight from its vendor, Kokoro
//  or this Mac through `CloudVoiceSpeaker`, and only the account's free voice from the OpenClicky
//  backend's /tts (ElevenLabs). Each piece is fetched whole, not streamed; `SpeechQueue` overlaps
//  fetching the next piece with playing the current one, which is what makes the voice start early.
//

import AVFoundation
import Foundation

@MainActor
final class AnswerVoicePlayer {
    /// The /tts URL, read for every request so a backend changed in shell.json while the app runs
    /// is used by the next answer (it was fixed when the client was built).
    private let currentProxyURL: () -> String
    var proxyURL: URL { Self.resolvedProxyURL(fromProxyURL: currentProxyURL()) }
    private let session: URLSession

    /// The audio player for the current TTS playback. Kept alive so the
    /// audio finishes playing even if the caller doesn't hold a reference.
    private var audioPlayer: AVAudioPlayer?
    /// The free voice's streamed piece now playing, and the player for streamed pieces.
    private var playingStream: StreamedPCM?
    private let streamPlayer = StreamedPCMPlayer()
    private var lastWarmUp: Date?
    /// The voice last logged, so app.log says when it changes rather than for every sentence.
    private var lastLoggedVoice: SpeechVoiceChoice?

    /// `proxyURL` is built from the user-configurable backend URL (shell.json or an environment
    /// override), not a compile-time literal, so a malformed value falls back to the hosted
    /// backend's own /tts endpoint instead of crashing the app. That fallback string is a literal
    /// built from a known-good constant, so force-unwrapping it is safe. Pulled out as a pure static
    /// function so the fallback behavior can be unit tested without constructing a full client.
    nonisolated static func resolvedProxyURL(fromProxyURL proxyURL: String) -> URL {
        URL(string: proxyURL) ?? URL(string: "\(OpenClickyConfiguration.hostedBackendURL)/tts")!
    }

    init(currentProxyURL: @escaping () -> String) {
        self.currentProxyURL = currentProxyURL

        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 60
        self.session = URLSession(configuration: configuration)
    }

    /// The voice for one answer, in the voice `SpeechVoiceChoice.current()` names when the answer
    /// starts. The account's free voice comes from the backend's /tts behind `AnswerVoiceSession`'s
    /// deadlines: a late or failed piece, and the rest of that answer, are spoken by the fastest local
    /// voice. Its `audio(for:)` is `SpeechQueue`'s fetch step.
    func makeAnswerSession() -> AnswerVoiceSession {
        // Settings → Clicky → Voice: a key's voice straight from its vendor, Kokoro or this Mac;
        // only the free voice goes through the backend.
        let voice = SpeechVoiceChoice.current()
        if voice != lastLoggedVoice {
            AppLog.append("voice: \(voice.rawValue)")
            lastLoggedVoice = voice
        }
        let speaksWithAccountVoice = voice == .account
        let fallbackVoice = speaksWithAccountVoice
            ? SpeechVoiceChoice.fastestLocalVoice(kokoroInstalled: KokoroVoice.isInstalled, languageCode: ReplyLanguage.currentCode)
            : voice
        return AnswerVoiceSession(
            speaksWithAccountVoice: speaksWithAccountVoice,
            fetchAccountAudio: { [weak self] pieceText in
                guard let self else { throw CancellationError() }
                return try await self.fetchAccountAudio(for: pieceText)
            },
            fetchFallbackAudio: { [session] pieceText in
                .whole(try await CloudVoiceSpeaker.audio(for: pieceText, voice: fallbackVoice, session: session))
            },
            onFirstAccountAudio: { seconds in
                AppLog.append(String(format: "voice: account first sound in %.1f s", seconds))
            },
            onAccountTrouble: { trouble in
                switch trouble {
                case .tooSlow(let pieceNumber, let seconds):
                    AppLog.append(String(format: "voice: account piece %d not back in %.1f s; %@ speaks the rest",
                                         pieceNumber + 1, seconds, fallbackVoice.rawValue))
                case .failed(let pieceNumber, let error):
                    // 402 is the account's voice allowance (tts_budget): the plan, not a failure.
                    let voiceRefusal = error as? BackendHTTPError
                    let isVoiceAllowanceSpent = voiceRefusal?.service == .voice && voiceRefusal?.status == 402
                    if !isVoiceAllowanceSpent {
                        ClickyAnalytics.trackTTSError(error: error.localizedDescription)
                    }
                    AppLog.append("voice: account piece \(pieceNumber + 1) failed (\((error as NSError).code)); \(fallbackVoice.rawValue) speaks the rest")
                }
            },
            onAnswerOnTime: { AccountVoiceRest.recordAnswerOnTime() },
            onTroubledAnswer: { AccountVoiceRest.recordTroubledAnswer() }
        )
    }

    /// The audio for `text` as a one-piece answer, without playing it.
    func fetchAudio(for text: String) async throws -> SpokenAudio {
        try await makeAnswerSession().audio(for: text)
    }

    /// One piece from the backend's /tts, the account's free ElevenLabs voice. Asked for as a stream:
    /// returns as soon as the first audio is in, with the rest arriving while it plays. A server that
    /// answers with whole audio instead (an older or self-hosted backend) is played whole.
    private func fetchAccountAudio(for text: String) async throws -> SpokenAudio {
        var request = URLRequest(url: proxyURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("audio/pcm, audio/mpeg", forHTTPHeaderField: "Accept")
        OpenClickyConfiguration.authorize(&request)
        // The gallery voice and the reply language; the backend picks the model and keeps the voice on its list.
        request.httpBody = try CloudVoiceRequests.accountSpeechBody(
            text: text,
            voiceID: AccountVoices.resolved(OpenClickyConfiguration.settings.accountVoiceID).id,
            languageCode: ReplyLanguage.currentCode,
            stream: true)

        let session = self.session
        let start = try await BackendSignIn.send(request, using: { try await Self.startAccountAudio($0, session: session) },
                                                 readingStatusAndBodyWith: { $0.statusAndBody })
        switch start {
        case .refused(let status, let body):
            throw BackendHTTPError(service: .voice, status: status, body: body)
        case .whole(let data):
            return .whole(data)
        case .streaming(let bytes):
            let stream = StreamedPCM()
            let reader = Task.detached { await StreamedPCM.read(bytes, into: stream) }
            await stream.setReader(reader)
            try await withTaskCancellationHandler {
                try await stream.waitForFirstAudio()
            } onCancel: {
                Task { await stream.cancel() }
            }
            return .streamed(stream)
        }
    }

    private enum AccountAudioStart {
        case refused(status: Int, body: Data)
        case whole(Data)
        case streaming(URLSession.AsyncBytes)

        var statusAndBody: (status: Int, body: Data) {
            switch self {
            case .refused(let status, let body): return (status, body)
            case .whole(let data): return (200, data)
            case .streaming: return (200, Data())
            }
        }
    }

    nonisolated private static func startAccountAudio(_ request: URLRequest, session: URLSession) async throws -> AccountAudioStart {
        let (bytes, response) = try await session.bytes(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw NSError(domain: "ElevenLabsTTS", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid response"])
        }
        let isPCM = (httpResponse.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased().hasPrefix(StreamedPCM.contentTypePrefix)
        if (200...299).contains(httpResponse.statusCode) && isPCM { return .streaming(bytes) }
        var body = Data()
        for try await byte in bytes { body.append(byte) }
        guard (200...299).contains(httpResponse.statusCode) else { return .refused(status: httpResponse.statusCode, body: body) }
        return .whole(body)
    }

    /// Opens the connection to the backend before the first piece is asked for (the TLS setup is
    /// about 0.55 s from India), when the free voice is the answer voice. At most once in 20 s.
    func warmUpConnection() {
        guard SpeechVoiceChoice.current() == .account else { return }
        let now = Date()
        if let lastWarmUp, now.timeIntervalSince(lastWarmUp) < 20 { return }
        lastWarmUp = now
        guard var components = URLComponents(url: proxyURL, resolvingAgainstBaseURL: false) else { return }
        components.path = (components.path as NSString).deletingLastPathComponent
        components.path = components.path.hasSuffix("/") ? components.path + "health" : components.path + "/health"
        guard let healthURL = components.url else { return }
        let session = self.session
        Task.detached { _ = try? await session.data(from: healthURL) }
    }

    /// The audio in a speech answer, or the error that says why there is none.
    private static func audio(from data: Data, response: URLResponse) throws -> Data {
        guard let httpResponse = response as? HTTPURLResponse else {
            throw NSError(domain: "ElevenLabsTTS", code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "Invalid response"])
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            throw BackendHTTPError(service: .voice, status: httpResponse.statusCode, body: data)
        }
        return data
    }

    /// Plays a piece, whole or streaming, and returns when it has finished (or was stopped).
    func playToCompletion(_ audio: SpokenAudio) async throws {
        switch audio {
        case .whole(let data):
            try await playToCompletion(data)
        case .streamed(let stream):
            try Task.checkCancellation()
            playingStream = stream
            defer { if playingStream === stream { playingStream = nil } }
            try await streamPlayer.play(stream)
            try Task.checkCancellation()
        }
    }

    /// Plays `data` and returns when it has finished (or was stopped). Cancelling the calling task
    /// stops the audio.
    func playToCompletion(_ data: Data) async throws {
        try Task.checkCancellation()
        let player = try AVAudioPlayer(data: data)
        let finishObserver = AudioPlayerFinishObserver()
        player.delegate = finishObserver
        self.audioPlayer = player
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                finishObserver.onFinish = { continuation.resume() }
                if !player.play() { finishObserver.finishOnce() }
            }
        } onCancel: {
            Task { @MainActor in
                player.stop()
                finishObserver.finishOnce()
            }
        }
        if audioPlayer === player { audioPlayer = nil }
        try Task.checkCancellation()
    }

    /// Whether TTS audio is currently playing back.
    var isPlaying: Bool {
        playingStream != nil || (audioPlayer?.isPlaying ?? false)
    }

    /// Stops any in-progress playback immediately.
    func stopPlayback() {
        if let playingStream {
            self.playingStream = nil
            Task { await playingStream.cancel() }
            streamPlayer.stopNow()
        }
        if let audioPlayer, let finishObserver = audioPlayer.delegate as? AudioPlayerFinishObserver {
            audioPlayer.stop()
            finishObserver.finishOnce()
        } else {
            audioPlayer?.stop()
        }
        audioPlayer = nil
    }
}

/// Tells `playToCompletion` (and RecordedVoice) when an AVAudioPlayer has finished, exactly once
/// (natural end, decode error, or a stop).
final class AudioPlayerFinishObserver: NSObject, AVAudioPlayerDelegate {
    var onFinish: (() -> Void)?

    func finishOnce() {
        let finish = onFinish
        onFinish = nil
        finish?()
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async { self.finishOnce() }
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        DispatchQueue.main.async { self.finishOnce() }
    }
}

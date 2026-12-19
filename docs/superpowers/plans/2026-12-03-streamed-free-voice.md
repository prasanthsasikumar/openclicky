# Free voice played as it arrives — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans. Steps use `- [ ]`.

**Goal:** the free voice starts playing on its first bytes; the app warms the connection while the person talks.

**Architecture:** `/tts` with `"stream": true` relays ElevenLabs (or OpenAI) 24 kHz 16-bit mono PCM as it
arrives. The apps carry a piece's audio as either whole bytes or a live PCM stream: the account fetch
returns once the first bytes are in (so the existing deadline counts to first sound), and the player
plays chunks as they come. Content type decides: `audio/pcm…` → stream, anything else → whole.

**Spec:** `docs/superpowers/specs/2026-12-03-streamed-free-voice-design.md`

## Global Constraints

- Without `stream: true` the backend answers exactly as v0.15.0 (MP3, whole). Released apps unchanged.
- PCM format: 24,000 Hz, signed 16-bit little-endian, mono. ElevenLabs `output_format=pcm_24000`; OpenAI `response_format: "pcm"`.
- Mid-piece stall: no new bytes for 3 s while playing → the piece fails (SpeechQueue's failure hand-off speaks the rest locally).
- Mac: AVAudioEngine calls only on a private dispatch queue, never from @MainActor code; never touch `inputNode`.
- Warm-up: `GET /health` on the answer player's URLSession, at most once per 20 s, only when the free voice is the answer voice.
- Never name the reference app; don't release or deploy to users without Prasanth (backend deploy is covered by the approved design).

## Review Focus

1. Stop (esc / new question) during a streaming piece: audio cuts at once, no leftover reader task.
2. A fetched-ahead stream whose answer is cancelled before it plays: its download is cancelled.
3. A chunk boundary splitting a 16-bit sample: no click, no misaligned audio.
4. `isPlaying` true while a stream plays (the hands-free half-duplex gate and the wait loops read it).
5. The ledger-less `/tts` path or an old server answering MP3 to a stream request: played whole.

---

### Task 1: Backend streams PCM on request

**Files:** `backend/src/tts.ts`, `backend/test/tts.test.ts`

- [ ] Tests: `stream: true` → ElevenLabs URL `/v1/text-to-speech/<voice>/stream?output_format=pcm_24000`, response `content-type: audio/pcm;rate=24000`, body bytes relayed; no `stream` → unchanged URL and `audio/mpeg`; ElevenLabs fails with `stream` → OpenAI body has `response_format: "pcm"`, response `audio/pcm;rate=24000`.
- [ ] Run, see them fail; implement (`speakWithElevenLabs(..., stream)`, `speakWithOpenAI(..., stream)`); run whole TS CI job from repo root (typecheck, lint, tests). Commit.

### Task 2: Mac — streamed audio through the queue, guard and player

**Files:** create `macos/OpenClicky/OpenClicky/StreamedSpeech.swift` (`SpokenAudio`, `StreamedPCM`, `StreamedPCMPlayer`); modify `SpeechQueue.swift`, `AccountVoiceGuard.swift`, `AnswerVoicePlayer.swift`, `SpeechVoices.swift` (`accountSpeechBody` gains `"stream": true`), callers in `CompanionManager.swift`, `Plugins/DrawStage/*.swift`, tests.

**Interfaces (produces):**
- `enum SpokenAudio { case whole(Data); case streamed(StreamedPCM) }`
- `final class StreamedPCM: @unchecked Sendable` — `init(firstChunk: Data, rest: AsyncThrowingStream<Data, Error>, onCancel: @escaping @Sendable () -> Void)`; `func chunks(stallSeconds: TimeInterval) -> AsyncThrowingStream<Data, Error>`; `func cancel()`.
- `SpeechQueue` fetch/play closures take/return `SpokenAudio`; `AnswerVoiceSession` fetches return `SpokenAudio`.
- `AnswerVoicePlayer.playToCompletion(_ audio: SpokenAudio)` (Data overload kept), `isPlaying` covers streams, `stopPlayback()` stops streams, `warmUpConnection()`.

- [ ] Tests (`StreamedSpeechTests.swift`): odd-byte chunk boundaries reassemble into whole samples; a 3 s gap (injected, short in tests) throws `StreamedPCM.Stalled`; cancelling stops the source. Existing `AccountVoiceGuardTests`/`AskLaneControlTests` updated to `SpokenAudio` and still pass; a streamed account piece that delivers its first chunk in time counts as on time.
- [ ] Implement; `fetchAccountAudio` uses `session.bytes(for:)`, reads until the first ≥ 4,800 bytes (0.1 s) or end, then returns `.streamed` (or `.whole` for a non-PCM content type); a reader task feeds the rest.
- [ ] Warm-up called when the ask lane starts listening (voiceState sink, `.listening`).
- [ ] Run the Mac unit tests (pkill the app first). Commit.

### Task 3: Windows — same shape

**Files:** `windows/src/OpenClicky.Core/Speech/{SpeechQueue,AccountVoiceGuard,AnswerVoicePlayer,CloudVoiceRequests}.cs`, new `StreamedSpeech.cs`, `windows/src/OpenClicky.Windows/Platform/AudioPlayback.cs` (stream play via `StreamingPcmPlayer`), warm-up at listen start, tests in `windows/tests/OpenClicky.Core.Tests/Speech/`.

- [ ] Same tests as Task 2 in xUnit; implement; `dotnet build -p:EnableWindowsTargeting=true` + Core tests (baseline 9 macOS-only failures). Commit.

### Task 4: Ship to Prasanth's Mac and measure

- [ ] Deploy backend (`OPENCLICKY_SERVER=root@104.168.48.121 npm run deploy:backend` from the worktree root); `curl` a `stream: true` call and confirm chunked PCM.
- [ ] `release.sh --no-notarize` install; Prasanth asks 10 questions; compare "account first sound" log lines with the baseline (1.6–3.4 s). CHANGELOG Unreleased line. Push, open PR.

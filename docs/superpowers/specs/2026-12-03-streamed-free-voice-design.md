# Free voice played as it arrives — design

Date: 2026-12-03. Branch: `feature/streamed-voice`. Follows v0.15.0 (free-voice gallery).

## Why

Prasanth wants the least possible delay before the free voice starts. Today the app logs
"account first sound" at 1.6–3.4 s (his last three answers, 2026-12-03). The parts, measured from
India: ~0.55 s opening a TLS connection when none is open, ~0.7 s for the backend to get the
whole piece from ElevenLabs, ~0.7 s round trip plus downloading the whole file; only then does
playback start.

Measured from the VPS (2026-12-03, 3 runs, one sentence, multilingual_v2): ElevenLabs' stream
endpoint sends its first PCM bytes at ~0.57 s; the whole MP3 arrives at ~0.64 s. So streaming on
the server saves only ~0.05 s. The real gains are in the app: playing the first bytes instead of
waiting ~0.85 s for the whole file (measured warm from India: first byte 1.22 s, body 0.85 s),
and no 0.55 s TLS setup on the first piece.

## Goals

- The free voice starts speaking about 1.2 s after a piece is requested on a warm connection
  (estimate from the measurements below; measured after), down from 1.6–3.4 s.
- Mac and Windows both.
- Released apps (which ask for whole MP3s) keep working unchanged.

## Non-goals

- Other voices (Kokoro, Mac voice, own-key cloud voices): unchanged, fetched whole.
- Sending the answer to ElevenLabs word by word (a WebSocket) — option 3, not picked.
- Flash for the first sentence (option 2) and a server nearer India (option 4): decided after measuring this.
- Linux.

## Anti-goals

- Gaps or clicks in the middle of a sentence on a normal connection.
- An answer that goes silent: if the free voice stalls, the local voice still takes over, as today.
- Breaking esc / stop: stopping must cut a streaming piece at once.

## Approaches (Prasanth picked 1, 2026-12-03)

1. **Stream end to end + warm connection (picked).** Backend streams from ElevenLabs and passes
   audio through; app plays bytes as they arrive; app opens the connection while the person is
   still talking. ~1.2 s estimated.
2. 1 plus Flash for the first sentence: ~0.2–0.3 s more, first sentence may sound different. Later, as a measured option.
3. WebSocket text-in streaming: biggest build, little gain over 1 because the first sentence
   already leaves as soon as it is written (SpokenChunker's first piece is 12+ characters).
4. A server near India: removes travel time none of the above can; infra work, can stack on 1.

## Decided (my calls, for review)

**Format: raw PCM, 24 kHz, 16-bit mono**, not MP3. Playing MP3 while it downloads needs a
streaming decoder; PCM needs none, and both apps already have a player for streamed 24 kHz PCM
(Mac: the Realtime lane's AVAudioEngine + AVAudioPlayerNode; Windows: `StreamingPcmPlayer`,
NAudio). Cost: ~48 KB/s instead of ~16 KB/s, still far faster than real time on any usable link.

**Wire.** `/tts` body gains optional `"stream": true`. Then the backend calls ElevenLabs'
`/v1/text-to-speech/{voice}/stream?output_format=pcm_24000` and answers
`content-type: audio/pcm;rate=24000`, relaying chunks as they come. The OpenAI fallback asks for
`response_format: "pcm"` (also 24 kHz 16-bit mono) and streams the same way. Without `stream`,
everything is as in 0.15.0 (MP3, whole). Characters are reserved before the first byte, as now.

**Deadlines.** The first-piece deadline (4 s) and later-piece deadline (6 s) now count to the
piece's *first audio bytes*, not the whole file. A piece that has started and then stalls with
nothing new for 3 s mid-sentence ends there, and the local voice speaks the rest of the answer
from the next piece (the rest of that sentence is lost; rare, and better than silence).

**Fetch ahead.** SpeechQueue still requests up to two pieces ahead; a piece fetched ahead
buffers in memory while the one before it plays, so later pieces play as they do now.

**Warm connection.** When a take starts (the person begins talking) and the free voice is the
answer voice, the app sends `GET /health` on the same URLSession, so the TLS connection is open
by the time the first piece is requested. At most one per take.

**Measure.** Keep the existing "voice: account first sound in X s" log line; compare 10 answers
before and after on this Mac and report the numbers.

## Left to the builder

- How the Mac player node and engine are shared or kept separate from the Realtime lane's (follow
  the existing rule: AVAudioEngine work off the main actor).
- The exact types that let SpeechQueue carry either whole audio or a stream.
- Tests: backend (stream flag → stream URL + pcm content type; no flag → unchanged; OpenAI pcm
  fallback), queue/guard (deadline on first bytes, mid-piece stall hand-off, stop cuts a stream),
  both platforms.

## Done means

- Backend deployed; a live `/tts` call with `stream: true` returns PCM in chunks.
- Mac release build installed; 10 answers measured before/after; esc stops a streaming answer.
- Windows builds and its tests pass; live check on the PC over SSH if reachable, else noted as owed.
- CHANGELOG Unreleased updated.

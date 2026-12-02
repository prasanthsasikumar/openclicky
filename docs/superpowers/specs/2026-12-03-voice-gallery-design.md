# Free-voice gallery, better model, higher limits — design

Date: 2026-12-03. Branch: `feature/voice-gallery`. Scope: projects 1 and 2 of the four agreed on
2026-12-03 (limits, gallery + model). ElevenLabs dictation (3) and the free voice for own-key people
(4) are separate designs, later.

## Why

The ElevenLabs grant is 33,009,561 credits to 2027-10-29. In the five weeks since it went live
(2026-10-29) the free voice used about 719k characters (≈445k credits, 1.3 %). At this rate ~85 %
expires unused. Usage data (oc_usage_events, `/tts`, `eleven_flash_v2_5`): the heaviest account
used 50k of 200k a month, the heaviest guest 16k of 30k; nobody came near a cap. So the limits are
not what holds usage back. What the grant can buy is a better-sounding voice and a choice of
voices, which is what people see in comparable apps (a grid of named voices with an icon and a
one-word personality).

## Goals

- Every free-voice answer (account and guest) uses a better model than Flash where the language allows.
- People pick the free voice from a gallery of tiles in Settings, Mac and Windows, and can hear each one before choosing.
- Limits raised so nobody runs out during a year of normal use.

## Non-goals

- The Realtime (fast voice-to-voice) lane. It speaks only in OpenAI's voices; untouched.
- Voices for own-key providers (OpenAI, Gemini, Kokoro…) in the gallery. Their pickers stay as they are.
- The Linux client.
- Live voice lists from ElevenLabs, custom voice IDs, voice cloning.

## Anti-goals

- The first word getting noticeably later. `AccountVoiceGuard` gives the first piece 2.5 s before
  falling back; the change must not push normal answers into that fallback.
- Anything copied from the reference app: no names of it in the repo, no icons, wording or layout lifted from it.
- Character voices ("warrior", "trickster", "sassy") on the list. Prasanth chose (2026-12-03) to ship the drafted list without auditioning; he can cut or rename voices later.
- Breaking released clients: an old app that sends no voice keeps working and hears the default.

## Approaches considered

1. **Fixed list we choose (picked).** ~16 ElevenLabs stock voices in one shared file read by the
   backend, Mac and Windows. Client sends a voice; backend refuses anything off the list (falls back
   to the default). Predictable, our own descriptions, easy to test.
2. Live list from ElevenLabs' `/v1/voices`. Never stale, but we don't control descriptions, tiles can
   vanish, needs a new endpoint.
3. Any voice ID pasted by the user. Most choice; unvetted voices, hard for the target user.

Prasanth picked 1 on 2026-12-03.

## Decided

**Limits.** `ACCOUNT_MONTHLY_TTS_CHARS` 200k → 500k, `GUEST_TTS_CHARS` 30k → 60k, both in
`backend/src/ledger.ts` defaults and in `/opt/openclicky/backend.env` on the VPS (keep a dated copy
of the old env, as before).

**Model.** Measured 2026-12-03 from this Mac, time to first byte, 3 runs each, same 100-char sentence:

| Model | First byte | Credits/char |
|---|---|---|
| eleven_flash_v2_5 | ~0.40 s (one 1.9 s cold) | 0.5 |
| eleven_turbo_v2_5 | ~0.40 s | 0.5 |
| eleven_multilingual_v2 | ~0.65 s | 1 |
| eleven_v3 | ~0.9 s, whole clip 2.5 s | 1 |

The clients fetch each piece whole (not streamed), so the number the 2.5 s first-piece guard sees is
the whole-piece time: ~0.6 s Flash, ~0.78 s multilingual_v2, ~2.5 s v3 for this sentence. Use
`eleven_multilingual_v2` (+0.2 s whole-piece, well inside the guard; v3 would trip it and send people
into `AccountVoiceRest`). For a reply language it does not cover, use Flash, exactly as today; this
includes te, bn, mr, kn, ml, which neither model claims to support (unchanged behaviour, my call). At 2× credits and today's usage the year costs ~15M credits,
inside the remaining 32.5M; the existing remaining-credits check in `speakOnGrant` still guards the end.

**The list.** One file, `config/account-voices.json`, the single source for all three. Each entry:
`id` (ElevenLabs voice_id), `name`, `trait` (our one word), `icon` (a neutral key the clients map to
an SF Symbol on Mac and a Segoe Fluent glyph on Windows), `accent`. Starting list (stock voices,
excluding the character/"sassy"/"warrior" ones): Sarah, River, Alice, Matilda, Bella, Jessica, Lily,
George, Daniel, Brian, Eric, Chris, Will, Roger, Bill, Charlie. Traits are written by us.
Default: Sarah (`EXAVITQu4vr4xnSDxMaL`), the same default as the own-key ElevenLabs voice. Today's
backend default is Rachel (`21m00Tcm4TlvDq8ikWAM`), a legacy voice not in the stock list; changing it
means existing users hear a new voice after the backend deploy.

**Wire.** `/tts` body gains optional `voice_id` and `language`. Off-list or missing `voice_id` → the
default. Backend picks the model from `language`. The OpenAI fallback inside `speakOnGrant` is unchanged.

**Settings.** On the Voice section of the Clicky page (Mac `SettingsClickyPage.swift`, Windows
`SettingsClickyPage.cs`), only while the free voice is the one speaking (picked, or Automatic landing on it; changed 2026-12-03 after Prasanth saw it under Kokoro), a grid of tiles: icon, name, trait, a check
on the chosen one. Clicking a tile chooses it, plays its sample, and sets the answer voice to the free voice (`.account`), so someone with their own key hears what they picked (Prasanth, 2026-12-03). Stored as a new setting
(`accountVoiceID`), synced into the `/tts` request by `AnswerVoicePlayer` on both platforms.

**Samples.** One short sample per voice, generated once by a script with the grant, saved as small
mp3s and shipped inside both apps. Instant, works offline and for guests, costs no per-click credits.
The script lives in `scripts/` and is rerun when the list changes. (My call: Prasanth did not decide this.)

## Left to the builder

- How the JSON reaches each client (bundle resource on Mac, embedded resource on Windows) and a parity
  test that fails if the backend, Mac and Windows lists differ.
- The exact icon mapping and tile sizes, within the existing Settings look on each platform.
- Which reply languages map to Flash; the language list comes from ElevenLabs' model docs.
- Tests: backend unit tests for allowlisting and model choice; client tests that the setting reaches the request.

## Done means

- Backend deployed to the VPS, limits raised, a live `/tts` call with a gallery voice returns audio in that voice.
- Mac release build (`release.sh --no-notarize`) shows the gallery, a click plays the sample, the next answer speaks in that voice.
- Windows builds and its tests pass; live check on the PC over SSH if reachable, else noted as owed.
- CHANGELOG Unreleased section updated.

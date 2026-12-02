# Free-voice gallery Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let people pick the free (account) voice from a gallery of 16 ElevenLabs voices on Mac and Windows, speak it with `eleven_multilingual_v2`, and raise the free-voice limits.

**Architecture:** One list, `config/account-voices.json`, copied byte-for-byte into the Mac and Windows apps and mirrored as ids in the backend; a check script keeps them equal. Clients send `voice_id` and `language` on `/tts`; the backend allowlists the voice and picks the model from the language. Samples are mp3s generated once by a script and bundled.

**Tech Stack:** Hono/TypeScript + vitest (backend), Swift/SwiftUI + XCTest (Mac), C#/WPF + xUnit (Windows), Node script for samples and the check.

**Spec:** `docs/superpowers/specs/2026-12-03-voice-gallery-design.md`

## Global Constraints

- Never name the reference app anywhere in the repo; no icons, wording or layout copied from it.
- Default voice: Sarah, `EXAVITQu4vr4xnSDxMaL`.
- Model: `eleven_multilingual_v2` except reply languages `te`, `bn`, `mr`, `kn`, `ml` → `eleven_flash_v2_5`. Missing/unknown language → `eleven_multilingual_v2`.
- Limits: `ACCOUNT_MONTHLY_TTS_CHARS` default 500000, `GUEST_TTS_CHARS` default 60000.
- Old clients (no `voice_id`) must keep working and hear the default.
- Own-key ElevenLabs voice (`CloudVoiceRequests.elevenLabsSpeechBody`) is unchanged: still Flash, still its own voice.
- Realtime lane untouched. Linux client untouched.
- Mac + Windows behave the same; xcodebuild tests use default DerivedData; kill the installed app before running them.
- CHANGELOG.md Unreleased section gets one entry.

## Review Focus

1. A stored `accountVoiceID` that is no longer on the list (list trimmed later): the app shows the default as chosen and sends the default; the backend also falls back. → tests in Tasks 4 and 6.
2. A released client that sends no `voice_id`/`language`: backend speaks Sarah on multilingual_v2. → Task 2.
3. A missing sample mp3: clicking the tile still chooses the voice, nothing crashes, one AppLog line. → Tasks 5 and 7.
4. Clicking tiles quickly: the previous sample stops, only one plays. → Tasks 5 and 7.
5. Reply language Malayalam: request goes out with `language: "ml"`, backend uses Flash. → Tasks 2, 4, 6.

## The list (Task 1 writes it)

| id | name | trait | icon | accent |
|---|---|---|---|---|
| EXAVITQu4vr4xnSDxMaL | Sarah | Reassuring | leaf | american |
| SAz9YHcvj6GT2YYXdXww | River | Relaxed | water | american |
| Xb7hH8MSUJpSbSDYk0k2 | Alice | Articulate | book | british |
| XrExE9yKIg1WjnnlVkGX | Matilda | Professional | briefcase | american |
| hpp4J3VqNfWAUOO0d1Us | Bella | Sunny | sun | american |
| cgSgspJ2msm6clMCkdW9 | Jessica | Playful | sparkles | american |
| pFZP5JQG7iQjIQuC4Bku | Lily | Velvety | moon | british |
| JBFqnCBsd6RMkjVDRZzb | George | Storyteller | flame | british |
| onwK4e9ZLuTAKqWW03F9 | Daniel | Steady | radio | british |
| nPczCjzI2devNBz1zQrb | Brian | Comforting | heart | american |
| cjVigY5qzO86Huf0OWal | Eric | Trustworthy | shield | american |
| iP95p4xoKVk53GoZ742B | Chris | Down-to-earth | mountain | american |
| bIHbv24MWmeRgasZH58o | Will | Optimistic | cloud | american |
| CwhRBWXzGAHq8TQ4Fs17 | Roger | Laid-back | cup | american |
| pqHfZKP75CvOlQylNhV4 | Bill | Wise | tree | american |
| IKne3meq5aSn9XLyUdCD | Charlie | Energetic | bolt | australian |

JSON shape: `{ "default": "EXAVITQu4vr4xnSDxMaL", "voices": [ { "id", "name", "trait", "icon", "accent" } ] }`, in table order.

---

### Task 1: The shared list and its check

**Files:**
- Create: `config/account-voices.json`
- Create: `backend/src/accountVoices.ts`
- Create: `scripts/check-account-voices.mjs`
- Modify: `package.json` (script `check:voices`), the CI workflow step that runs `check:skills` (add `npm run check:voices` beside it)
- Test: `backend/test/accountVoices.test.ts`

**Interfaces:**
- Produces: `ACCOUNT_VOICE_IDS: readonly string[]`, `DEFAULT_ACCOUNT_VOICE_ID = "EXAVITQu4vr4xnSDxMaL"`, `accountVoiceId(requested: unknown): string` (on the list → itself, else default).
- Produces: `npm run check:voices` — exits non-zero unless `config/account-voices.json`, `macos/OpenClicky/OpenClicky/AccountVoices/account-voices.json` and `windows/src/OpenClicky.Windows/Assets/AccountVoices/account-voices.json` are byte-identical, `ACCOUNT_VOICE_IDS` (read from the TS source with a regex) equals the JSON ids in order, and each id has `<id>.mp3` in both AccountVoices folders. Until Task 3 the copies and mp3s don't exist; the check lists what is missing.

- [ ] **Step 1: Write the failing test** `backend/test/accountVoices.test.ts`:
  - `accountVoiceId("SAz9YHcvj6GT2YYXdXww") === "SAz9YHcvj6GT2YYXdXww"`
  - `accountVoiceId("21m00Tcm4TlvDq8ikWAM")`, `accountVoiceId(undefined)`, `accountVoiceId(42)` all `=== DEFAULT_ACCOUNT_VOICE_ID`
  - the ids read from `../../config/account-voices.json` (fs) equal `ACCOUNT_VOICE_IDS`, and its `default` equals `DEFAULT_ACCOUNT_VOICE_ID`
- [ ] **Step 2:** `npm test -w backend -- accountVoices` → FAIL (module missing).
- [ ] **Step 3:** Write the JSON from the table and `backend/src/accountVoices.ts`.
- [ ] **Step 4:** `npm test -w backend -- accountVoices` → PASS.
- [ ] **Step 5:** Write `scripts/check-account-voices.mjs` and the `check:voices` script; run it → fails naming the missing copies and mp3s (expected until Task 3).
- [ ] **Step 6:** Commit `Free-voice list shared by backend and apps`.

### Task 2: Backend `/tts` voice, model and limits

**Files:**
- Modify: `backend/src/tts.ts` (`speakOnGrant`, `speakWithElevenLabs`)
- Modify: `backend/src/ledger.ts:43,47` defaults
- Test: `backend/test/tts.test.ts`, `backend/test/ledger.test.ts` (whichever asserts the old 200_000/30_000)

**Interfaces:**
- Consumes: `accountVoiceId` (Task 1).
- Produces: `accountSpeechModel(language: unknown): "eleven_multilingual_v2" | "eleven_flash_v2_5"` exported from `tts.ts`; `/tts` body accepts `{ text, voice_id?, language? }`.

- [ ] **Step 1: Failing tests** in `tts.test.ts` (use the file's existing fetch stub):
  - body `{text:"hi", voice_id:"JBFqnCBsd6RMkjVDRZzb", language:"en"}` → ElevenLabs URL ends `/v1/text-to-speech/JBFqnCBsd6RMkjVDRZzb`, body `model_id === "eleven_multilingual_v2"`
  - body `{text:"hi"}` → URL ends `/EXAVITQu4vr4xnSDxMaL`, model `eleven_multilingual_v2`
  - body `{text:"hi", voice_id:"not-on-list", language:"ml"}` → default voice, model `eleven_flash_v2_5`
  - `accountSpeechModel` for each of `te bn mr kn ml` → flash; `en hi ta zh`, `undefined`, `"xx"` → multilingual
  - `ELEVENLABS_VOICE_ID` env no longer changes the free voice (the list owns it)
  - ledger: limits from an empty env → `ttsCharsMonthly 500_000`, `guestTtsChars 60_000`
- [ ] **Step 2:** `npm test -w backend -- tts ledger` → FAIL.
- [ ] **Step 3:** Parse `voice_id`/`language` beside `text`; pass `accountVoiceId(req.voice_id)` and `accountSpeechModel(req.language)` into `speakWithElevenLabs(env, text, voiceId, modelId)`; change the two defaults.
- [ ] **Step 4:** `npm test -w backend` → all PASS; `npm run typecheck -w backend` clean.
- [ ] **Step 5:** Commit `Free voice: chosen voice, multilingual model, higher limits`.

### Task 3: Samples and the app copies of the list

**Files:**
- Create: `scripts/make-account-voice-samples.mjs`
- Create: `macos/OpenClicky/OpenClicky/AccountVoices/account-voices.json` + 16 `<id>.mp3`
- Create: `windows/src/OpenClicky.Windows/Assets/AccountVoices/account-voices.json` + 16 `<id>.mp3`
- Modify: `windows/src/OpenClicky.Windows/OpenClicky.Windows.csproj` — `<Content Include="Assets\AccountVoices\*" CopyToOutputDirectory="PreserveNewest" />`

**Interfaces:**
- Produces: bundled `account-voices.json` and `<id>.mp3` per voice on both platforms (Mac folder is a synchronized group, so it lands in the bundle under `AccountVoices/`; confirm the build copies it with that subfolder or flattened, and note which in Task 4).

- [ ] **Step 1:** Script reads `config/account-voices.json`, the key from `backend/.dev.vars` (`ELEVENLABS_API_KEY`, never printed), and for each voice POSTs `/v1/text-to-speech/<id>` with model `eleven_multilingual_v2`, `output_format=mp3_44100_64`, text `Hi, I'm <name>. Ask me anything about your screen and I'll talk you through it.`; writes the mp3 into both folders and copies the JSON into both. `--only <id>` regenerates one.
- [ ] **Step 2:** Run it. Expected: 32 mp3s, each 15–60 KB; `afplay` one to hear it.
- [ ] **Step 3:** `npm run check:voices` → PASS.
- [ ] **Step 4:** Commit `Free-voice samples and app copies of the list`.

### Task 4: Mac — the voice reaches `/tts`

**Files:**
- Create: `macos/OpenClicky/OpenClicky/AccountVoices.swift`
- Modify: `OpenClickyConfiguration.swift` (setting), `SpeechVoices.swift` (`CloudVoiceRequests`), `AnswerVoicePlayer.swift:108`
- Test: `macos/OpenClicky/OpenClickyTests/AccountVoicesTests.swift`

**Interfaces:**
- Produces: `struct AccountVoice: Decodable, Identifiable, Equatable { id, name, trait, icon, accent: String }`; `enum AccountVoices { static let all: [AccountVoice]; static let defaultID: String; static func resolved(_ stored: String?) -> AccountVoice; static func sampleURL(for: AccountVoice) -> URL? }` (loads the bundled JSON once).
- Produces: shell setting `accountVoiceID: String?` (JSON key `accountVoiceID`, decodeIfPresent like `kokoroSpeaker`).
- Produces: `CloudVoiceRequests.accountSpeechBody(text: String, voiceID: String, languageCode: String) throws -> Data` → `{"text","voice_id","language"}`.

- [ ] **Step 1: Failing tests** `AccountVoicesTests`:
  - `AccountVoices.all.count == 16`, first is Sarah, `defaultID == "EXAVITQu4vr4xnSDxMaL"`
  - `resolved(nil).id`, `resolved("21m00Tcm4TlvDq8ikWAM").id` == default; `resolved("SAz9YHcvj6GT2YYXdXww").name == "River"`
  - `sampleURL(for:)` non-nil for every voice
  - `accountSpeechBody(text:"hi", voiceID:"SAz9YHcvj6GT2YYXdXww", languageCode:"ml")` decodes to exactly those three keys and values
  - settings round-trip: encode then decode keeps `accountVoiceID`
- [ ] **Step 2:** `xcodebuild test -project macos/OpenClicky/OpenClicky.xcodeproj -scheme OpenClicky -only-testing:OpenClickyTests/AccountVoicesTests` → FAIL.
- [ ] **Step 3:** Implement; `fetchAccountAudio` sends `accountSpeechBody(text:, voiceID: AccountVoices.resolved(settings.accountVoiceID).id, languageCode: ReplyLanguage.currentCode)`.
- [ ] **Step 4:** Same command → PASS; then the full `OpenClickyTests` suite → PASS.
- [ ] **Step 5:** Commit `Mac: free voice sends the chosen voice and language`.

### Task 5: Mac — the gallery

**Files:**
- Create: `macos/OpenClicky/OpenClicky/Dictation/UI/AccountVoiceGallery.swift`
- Modify: `SettingsClickyPage.swift` `SpeechVoiceRows` (after the Voice row, when `OpenClickyConfiguration.hasAccountToken`)
- Test: `AccountVoicesTests.swift` (choice logic)

**Interfaces:**
- Consumes: `AccountVoices`, `accountVoiceID`.
- Produces: `struct AccountVoiceGallery: View`; `enum AccountVoiceChoice { static func choose(_ voice: AccountVoice) }` — writes `accountVoiceID = voice.id` and `speechVoice = SpeechVoiceChoice.account.storedValue`, then `ShellSettingsRevision.shared.noteChanged()`; `final class AccountVoiceSamplePlayer` with `play(_ voice: AccountVoice)` that stops any playing sample first and logs `voice: no sample for <id>` when the file is missing.

- [ ] **Step 1: Failing tests:** after `choose(River)` the settings hold `accountVoiceID == River.id` and `SpeechVoiceChoice(stored: speechVoice) == .account`; `play` on a voice whose sample URL is nil does not throw.
- [ ] **Step 2:** Run → FAIL.
- [ ] **Step 3:** Grid of tiles, 4 columns in the settings form width: icon key → SF Symbol (`leaf`→`leaf.fill`, `water`→`water.waves`, `book`→`book.fill`, `briefcase`→`briefcase.fill`, `sun`→`sun.max.fill`, `sparkles`→`sparkles`, `moon`→`moon.fill`, `flame`→`flame.fill`, `radio`→`radio.fill`, `heart`→`heart.fill`, `shield`→`shield.fill`, `mountain`→`mountain.2.fill`, `cloud`→`cloud.fill`, `cup`→`cup.and.saucer.fill`, `tree`→`tree.fill`, `bolt`→`bolt.fill`), name, trait, a check on `resolved(accountVoiceID)` only while the picked voice is `.account` (or Automatic resolving to it). Click → `choose` + `play`. Each tile is a button with accessibility label "<name>, <trait>" and selected trait. Title row: "Free voice", detail "Tap a voice to hear it. Answers use it from the next question."
- [ ] **Step 4:** Tests PASS; build with `macos/OpenClicky/release.sh --no-notarize`, install, open Settings → Clicky, click three tiles fast (only the last plays), ask a question and hear the chosen voice. Screenshot by window id.
- [ ] **Step 5:** Commit `Mac: free-voice gallery in Settings`.

### Task 6: Windows — the voice reaches `/tts`

**Files:**
- Create: `windows/src/OpenClicky.Core/Speech/AccountVoices.cs`
- Modify: `windows/src/OpenClicky.Core/Configuration/OpenClickyShellSettings.cs` (`[JsonPropertyName("accountVoiceID")] public string? AccountVoiceId`), `Speech/SpeechVoices.cs` (`CloudVoiceRequests`), `Speech/AnswerVoicePlayer.cs:96`, `Settings/SettingsServices.cs` + `LiveSettingsServices.cs` (`PickAccountVoice`)
- Test: `windows/tests/OpenClicky.Core.Tests/Speech/AccountVoicesTests.cs`

**Interfaces:**
- Produces: `record AccountVoice(string Id, string Name, string Trait, string Icon, string Accent)`; `static class AccountVoices { IReadOnlyList<AccountVoice> All; string DefaultId; AccountVoice Resolved(string? stored); string? SamplePath(AccountVoice v); static AccountVoices LoadFrom(string json) }` — the app loads `Assets/AccountVoices/account-voices.json` beside the exe; tests use `LoadFrom` with `config/account-voices.json`.
- Produces: `CloudVoiceRequests.AccountSpeechBody(string text, string voiceId, string languageCode) : byte[]`; `ISettingsServices.PickAccountVoice(string voiceId)` sets `AccountVoiceId` and `SpeechVoice = SpeechVoiceChoice.Account` raw value.

- [ ] **Step 1: Failing tests:** the same five cases as Task 4 Step 1, plus `PickAccountVoice` sets both fields.
- [ ] **Step 2:** `~/.dotnet/dotnet test windows/tests/OpenClicky.Core.Tests --filter AccountVoices` → FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Filtered → PASS; full `OpenClicky.Core.Tests` → PASS.
- [ ] **Step 5:** Commit `Windows: free voice sends the chosen voice and language`.

### Task 7: Windows — the gallery

**Files:**
- Modify: `windows/src/OpenClicky.Windows/MainWindow/SettingsClickyPage.cs` (`SpeechVoiceRows`, a new `AccountVoiceGallery()` card after the Voice card when signed in)
- Modify: `windows/src/OpenClicky.Core/Localization/ur.json` if the localization coverage test requires the new strings

**Interfaces:**
- Consumes: `AccountVoices`, `PickAccountVoice`.

- [ ] **Step 1:** Tiles in a `WrapPanel`, Segoe Fluent Icons glyph per icon key (builder picks the closest glyph for each of the 16 keys), name, trait, check on the resolved voice; same title/detail strings as Mac via `L.T`. Click → `PickAccountVoice` + play the sample with the existing playback used by `SystemVoiceRows`' preview, stopping the previous one; missing file → `AppLog.Write("voice: no sample for <id>")`.
- [ ] **Step 2:** `~/.dotnet/dotnet build windows/src/OpenClicky.Windows -p:EnableWindowsTargeting=true` → 0 errors; full Windows test suite PASS.
- [ ] **Step 3:** If `ssh winpc` answers: build there, open Settings, click a tile, hear sample, ask a question, screenshot. Else note "Windows live check owed" in the PR.
- [ ] **Step 4:** Commit `Windows: free-voice gallery in Settings`.

### Task 8: Ship to the backend, changelog, PR

**Files:**
- Modify: `CHANGELOG.md` (Unreleased: "Pick the free voice: 16 voices in Settings → Clicky, each with a sample, on a more natural ElevenLabs model. Free voice limits raised to 500,000 characters a month (accounts) and 60,000 (guests).")

- [ ] **Step 1:** `npm test` at the root and `npm run check:voices` → PASS.
- [ ] **Step 2:** On the VPS: copy `/opt/openclicky/backend.env` to `backend.env.pre-voice-gallery-20261203`, set `ACCOUNT_MONTHLY_TTS_CHARS=500000`, `GUEST_TTS_CHARS=60000`, remove any `ELEVENLABS_VOICE_ID` line. Then `npm run deploy:backend` (builder prune first, check disk).
- [ ] **Step 3:** Live check: a guest token POST `/tts` with `{"text":"Hello there","voice_id":"JBFqnCBsd6RMkjVDRZzb","language":"en"}` → 200 audio/mpeg; ElevenLabs `GET /v1/history?page_size=1` shows `model_id: eleven_multilingual_v2` and voice George (`oc_usage_events.model` stays `eleven_flash_v2_5`: it is hard-coded in `schema.sql:206`'s reservation function; leave it, it is a label only). Then the installed Mac app answers in the chosen voice.
- [ ] **Step 4:** Commit, push `feature/voice-gallery`, open PR. Do not merge or release without Prasanth.

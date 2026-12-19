# Local fast lane, part 2: fast voice — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** When someone with their own key holds the fast-voice keys and says a simple command,
the Mac hears it on device, matches it, and does it. OpenAI is never asked for a reply, and no
screenshot is sent.

**Architecture:**
- While push-to-talk is held, every microphone frame already going to OpenAI is also fed to an
  on-device Apple speech session. That is `AppleSpeechTranscriptionProvider`: SpeechAnalyzer on
  macOS 26+, on-device `SFSpeechRecognizer` before that.
- At the end of the 400 ms key-up tail, the client asks a local decider first. The decider waits
  at most `LocalVoiceTurn.finalTranscriptBudgetSeconds` for the final words, then runs part 1's
  matcher through `LocalLane` with `rung: nil`.
- **On a hit:**
  - The client clears the input buffer instead of committing it. No screen is attached and no
    response is requested.
  - CompanionManager does the action and says the outcome, or plays a sound for silent actions.
  - CompanionManager adds an assistant note to the Realtime conversation, so a follow-up makes
    sense.
- **On anything else:** today's path, unchanged.

**Tech Stack:** Swift 6, Swift Testing, Speech / SpeechAnalyzer through the existing provider,
AVFoundation.

**Spec:** `docs/superpowers/specs/2026-12-20-local-fast-lane-design.md`. Part 1's plan, already
merged: `docs/superpowers/plans/2026-12-20-local-fast-lane-ask-lane.md`.

## Global Constraints

- **Branch:** worktree `/Users/prasanthsasikumar/Documents/GitHub/openclicky-local-lane`, branch
  `feature/local-fast-lane-voice` (from main 4a0f97a).
- **Push-to-talk only, OpenAI dialect only.**
  - Hands-free (`.alwaysOn`) never runs the local lane.
  - Gemini push-to-talk skips it: its dialect cannot drop an open turn on `input_audio_buffer.clear`.
- **Wrong is worse than slow.** Only the **final** on-device transcript is matched, never a
  partial: a partial "open Spotify" of "open Spotify and play…" must not act. No final within the
  budget means the cloud.
- **Budget:** `finalTranscriptBudgetSeconds = 0.15`. That is the spec's most extra wait a cloud
  question may pay on a mapping-only Mac. The wait starts when the tail ends.
- **Matcher only on fast voice.** `LocalLane(rung: nil)`. Apple's model stays ⌃⌥-only (Ruling P2-1).
- **The switch:** "Simple requests stay on this Mac" (`answerSimpleRequestsOnThisMac`) covers fast
  voice too. Off means today's path, byte for byte.
- **Permission:** Speech Recognition is asked the first time fast voice is used with the switch on
  (approved 2026-12-20). Until it is granted, the local lane is skipped with the log line
  `local voice: no speech permission`.
- **Logging:**
  - A local hit logs `talk: you said: <words, max 300 chars>` (approved).
  - Stages log as `local voice: …` with milliseconds.
  - The final transcript's arrival time is logged on every turn, hit or not, so the budget can be
    judged: `local voice: final words in <ms> ms (budget 150)` or
    `local voice: no final words within 150 ms`.
- **Speaking:**
  - Silent actions (minimize_all, restore_windows, scroll, media_control) play
    `NSSound(named: "Tink")` and show the island caption, with no voice.
  - Others speak `MacActionOutcome.spokenSentence` through the same answer speaker the ⌃⌥ local
    path uses (`performLocalDecision`).
- **Tests:** as in part 1. Default DerivedData, Swift Testing suites as structs, no wall-clock
  assertions under 10 s.
  - TEST = `cd macos/OpenClicky && pkill -x OpenClicky; xcodebuild test -project OpenClicky.xcodeproj -scheme OpenClicky -destination 'platform=macOS' -only-testing:OpenClickyTests/<Suite> 2>&1 | grep -E "TEST (SUCC|FAIL)"`

## Review Focus

1. **Words still arriving at release.** A final transcript that lands after the budget must never
   act later: it is dropped, and the cloud turn already went. Test in Task 1.
2. **Pressing again before the decision.** A new push-to-talk during the wait cancels the old
   local session; its late final does nothing. Test in Task 1.
3. **Speech permission denied, or no on-device recogniser** for the language: no prompt loop, the
   local lane skipped, and the cloud as today. Test in Task 3 (the pure availability function).
4. **Echo.** Frames the echo gate holds back (`MicrophoneEchoGate`) must not reach the local
   session either, so Clicky's own voice cannot become a command. Task 2 feeds the local session
   from `forwardMicrophoneAudio`, after the gate.
5. **A local hit during a pending confirmation** ("yes" after "Shall I press Send?"): chit-chat
   "yes" is not in the vocabulary, so it misses and the cloud's `hasYes` path runs as today. Test
   in Task 3: `"yes"` → `.cloud`.

---

### Task 1: `LocalVoiceTurn`, the on-device words for one push-to-talk turn

**Files:**
- Create: `macos/OpenClicky/OpenClicky/LocalLane/LocalVoiceTurn.swift`
- Test: `macos/OpenClicky/OpenClickyTests/LocalVoiceTurnTests.swift`

**Interfaces:**
- Consumes: `BuddyStreamingTranscriptionSession` (existing protocol: `appendAudioBuffer`,
  `requestFinalTranscript`, `cancel`)
- Produces:
  ```swift
  @MainActor final class LocalVoiceTurn {
      static let finalTranscriptBudgetSeconds: TimeInterval = 0.15
      /// `startSession` is the provider's startStreamingSession, injected; tests pass a fake.
      init(startSession: @escaping (_ onFinal: @escaping (String) -> Void, _ onError: @escaping (Error) -> Void) async throws -> any BuddyStreamingTranscriptionSession,
           log: @escaping (String) -> Void = { AppLog.append($0) })
      func start() async                       // starts the session; failures are logged and make finish() return nil
      func append(pcm16 data: Data)            // 24 kHz mono Int16 frames, the Realtime client's format
      func finish(budgetSeconds: TimeInterval = LocalVoiceTurn.finalTranscriptBudgetSeconds) async -> String?   // requestFinalTranscript, then the final within the budget, else nil
      func cancel()                            // ends the session; a final arriving after this is ignored
      nonisolated static func pcmBuffer(fromPCM16 data: Data, sampleRate: Double) -> AVAudioPCMBuffer?   // Float32 mono, frameLength == data.count / 2
  }
  ```

- [ ] **Step 1: Write the failing tests** in `struct LocalVoiceTurnTests`. Use a
  `FakeSession: BuddyStreamingTranscriptionSession` whose `requestFinalTranscript` calls the
  captured `onFinal` after a set delay, or never.
  - `finalWithinBudgetIsReturned`: delay 0 s, budget 1 s → `"open safari"`.
  - `lateFinalIsNil`: delay 0.5 s, budget 0.05 s → `nil`. Then wait 0.6 s; a second `finish` is
    not called and nothing crashes.
  - `errorBeforeFinishIsNil`: the fake calls `onError` at start → `finish` returns `nil` at once.
  - `cancelledTurnIgnoresItsFinal`: `cancel()`, then the fake fires `onFinal` →
    `finish(budgetSeconds: 0.1)` returns `nil`.
  - `appendConvertsFrames`: append 4,800 bytes → the fake received one buffer with
    `frameLength == 2400` at 24,000 Hz.
  - `pcmBufferScalesSamples`: `[Int16.max, 0, Int16.min]` → floats ≈ `[1.0, 0, -1.0]`, within
    0.001.
- [ ] **Step 2: Run TEST `LocalVoiceTurnTests`.** Expected: FAIL, because `LocalVoiceTurn` is not
  defined.
- [ ] **Step 3: Implement** in `LocalVoiceTurn.swift`. Use a `CheckedContinuation` resumed once by
  whichever comes first, the final or the timer (the same pattern as `RaceFinishLine` in
  `LocalAskRung.swift`). Log `local voice: final words in <ms> ms (budget <ms>)` or
  `local voice: no final words within <ms> ms`.
- [ ] **Step 4: Run TEST.** Expected: PASS.
- [ ] **Step 5: Commit:** `git add macos/OpenClicky/OpenClicky/LocalLane/LocalVoiceTurn.swift macos/OpenClicky/OpenClickyTests/LocalVoiceTurnTests.swift && git commit -m "Local voice: on-device words for one push-to-talk turn, final only, within a budget"`

---

### Task 2: The client asks a local decider before committing a turn

**Files:**
- Modify: `macos/OpenClicky/OpenClicky/RealtimeVoiceClient.swift`
  - `endPushToTalk` tail (around 953–980)
  - `forwardMicrophoneAudio` (around 1190)
  - `beginPushToTalk` / `cancelPushToTalk` (905–950)
- Test: `macos/OpenClicky/OpenClickyTests/PushToTalkTurnEndTests.swift`

**Interfaces:**
- Produces:
  ```swift
  /// What the end of a push-to-talk turn does. Pure, so the order is tested without a socket.
  nonisolated enum PushToTalkTurnEnd: Equatable {
      case nothingHeard          // today's "turn not sent" branch
      case handledLocally        // input_audio_buffer.clear; no screen, no commit, no response
      case cloud                 // today's path: instructions, screen, commit, response
      static func decide(hasEnoughAudio: Bool, localDecisionHandledIt: Bool) -> PushToTalkTurnEnd
  }
  extension RealtimeVoiceClient {
      /// Set by CompanionManager. Called at the end of the key-up tail, before the screen is
      /// attached; true means the turn was done on this Mac.
      var decidePushToTalkTurnLocally: (@MainActor () async -> Bool)?    // stored property on the class
      /// Every frame handed to the socket during push-to-talk, after the echo gate.
      var onPushToTalkAudio: ((Data) -> Void)?                            // stored property
      var speaksOpenAIDialect: Bool { get }                               // dialect is OpenAIWireDialect
  }
  ```
- **Behaviour in the tail:**
  1. The existing audio check runs first.
  2. If `currentMode == .pushToTalk`, `speaksOpenAIDialect`, and the decider is set and returns
     true: send `input_audio_buffer.clear`, log `local voice: turn done on this Mac`, call
     `scheduleIdlePauseIfNeeded()`, and return.
  3. Otherwise run exactly today's code.
- `onPushToTalkAudio` is called inside `forwardMicrophoneAudio`, after a successful `send`, and
  only while `pushToTalkArmed`, or during the tail.

- [ ] **Step 1: Write the failing tests** in `struct PushToTalkTurnEndTests`:
  - `decide(hasEnoughAudio: false, localDecisionHandledIt: true) == .nothingHeard`
  - `decide(true, true) == .handledLocally`
  - `decide(true, false) == .cloud`
- [ ] **Step 2: Run TEST `PushToTalkTurnEndTests`.** Expected: FAIL, because `PushToTalkTurnEnd`
  is not defined.
- [ ] **Step 3: Implement** the enum and the client changes. The tail calls the decider only when
  `hasEnoughAudio`. Then it switches on `PushToTalkTurnEnd.decide(...)`, so the pure function is
  the one place the order lives.
- [ ] **Step 4: Run TEST for `PushToTalkTurnEndTests` and `RealtimeVoiceClientTests`.** Expected:
  PASS. The existing client tests prove today's path is unchanged with no decider set.
- [ ] **Step 5: Commit:** `git commit -am "Realtime: a push-to-talk turn can be done on this Mac before anything is committed"`, adding the new test file first.

---

### Task 3: CompanionManager runs the local lane for fast voice

**Files:**
- Modify: `macos/OpenClicky/OpenClicky/CompanionManager.swift`
  - `configureRealtimeCallbacksIfNeeded` (around 258): set `decidePushToTalkTurnLocally` and
    `onPushToTalkAudio`
  - the push-to-talk `.pressed` / `.released` / `.cancelled` handling (around 2560–2600): start,
    or cancel, a `LocalVoiceTurn`
- Create: `macos/OpenClicky/OpenClicky/LocalLane/FastVoiceLocalLane.swift`, the pure parts
- Modify: `macos/OpenClicky/OpenClicky/Dictation/UI/SettingsClickyPage.swift`. Remove
  `realtimeNote` and its use; fast voice is covered now.
- Test: `macos/OpenClicky/OpenClickyTests/FastVoiceLocalLaneTests.swift`, plus
  `LocalLaneWiringTests` for the row

**Interfaces:**
- Consumes: `LocalVoiceTurn` (Task 1); `decidePushToTalkTurnLocally`, `onPushToTalkAudio`,
  `speaksOpenAIDialect` (Task 2); `LocalLane` and `LocalCommandMatcher` (part 1)
- Produces:
  ```swift
  nonisolated enum FastVoiceLocalLane {
      /// Whether this push-to-talk turn gets a local session at all.
      static func runs(switchOn: Bool, isPushToTalk: Bool, speaksOpenAIDialect: Bool, speechAuthorized: Bool, laneExists: Bool) -> Bool
      /// Tools that get a sound and a caption instead of a spoken sentence.
      static let silentTools: Set<String> = ["minimize_all", "restore_windows", "scroll", "stop_scrolling", "media_control"]
      /// The assistant note for the Realtime conversation, e.g. "(Done on this Mac: minimize_all.)".
      static func conversationNote(toolName: String, spokenSentence: String) -> String
  }
  ```
  `conversationNote` returns `"I did that on this Mac: \(spokenSentence)"`. When `spokenSentence`
  is empty it returns `"I did that on this Mac (\(toolName))."`.
- **The decider closure:**
  1. `await localVoiceTurn?.finish()`. nil → return false.
  2. `LocalLane(matcher:, rung: nil).decide(transcript:, replyLanguageCode:, writingTarget: nil, budgetSeconds: 0)`.
  3. `.cloud` → return false.
  4. `.quickAction`:
     - log `talk: you said:`
     - parse, then `macActionRunner.perform`
     - a silent tool plays the sound and shows the caption; anything else speaks `spokenSentence`
     - `realtimeVoiceClient.addAssistantNote(conversationNote(...))`
     - return true
  5. `.chitChat(let reply)`: log, speak the reply, add the note `"(\(reply))"`, return true.
- **Speech permission:** `SFSpeechRecognizer.authorizationStatus()`.
  - `.notDetermined` on the first fast-voice press with the switch on → request it once, and skip
    the lane for that turn.
  - `.denied` / `.restricted` → skip, logged once per launch.

- [ ] **Step 1: Write the failing tests** in `struct FastVoiceLocalLaneTests`:
  - `runsOnlyWithEverythingInPlace`: `runs(true, true, true, true, true) == true`. Each single
    `false` gives `false`; write five `#expect` lines.
  - `silentToolsAreTheWindowAndPlaybackOnes`: `silentTools.contains("minimize_all")`, and
    `!silentTools.contains("open_app")`.
  - `noteCarriesTheOutcome`:
    `conversationNote(toolName: "open_app", spokenSentence: "Opened Safari.") == "I did that on this Mac: Opened Safari."`
  - `yesDuringAConfirmationGoesToTheCloud`: `LocalLane(rung: nil)` with the bundled vocabulary,
    `decide("yes")` → `.cloud`.

  Then in `LocalLaneWiringTests` add `rowNoLongerSaysFastVoiceIsExcluded`:
  `OnThisMacRow.detailShown(unavailableReason: nil, goesToRealtime: true)` does not contain
  "Not used while".
- [ ] **Step 2: Run TEST `FastVoiceLocalLaneTests`, then `LocalLaneWiringTests`.** Expected: FAIL.
- [ ] **Step 3: Implement** `FastVoiceLocalLane`, the CompanionManager wiring and the row change.
- [ ] **Step 4: Run TEST** for `FastVoiceLocalLaneTests`, `LocalLaneWiringTests`, `LocalLaneTests`
  and `PushToTalkTurnEndTests`. Expected: PASS.
- [ ] **Step 5: Run the whole suite** (TEST without `-only-testing`). Expected: every test passes
  except the 3 known failures on main (`DictationTakeControllerTests` silent-microphone ×2 and
  `OpenClickyUITestsLaunchTests.testLaunch`).
- [ ] **Step 6: Commit:** `git commit -am "Local voice: fast voice does simple commands on this Mac, and tells the conversation"`, adding new files first.

---

### Task 4: Measurement, docs, live check, PR

**Files:**
- Modify: `macos/OpenClicky/scripts/measure-actions.sh` (add a `voice:final` row from
  `local voice: final words in <ms> ms`, and a `voice:late` count from
  `no final words within`)
- Modify: `macos/OpenClicky/AGENTS.md` (`LocalLane/` row: add `LocalVoiceTurn` and
  `FastVoiceLocalLane`, and the client hook)
- Modify: `CHANGELOG.md` (Unreleased, Mac: "With your own OpenAI key, simple spoken commands are
  done on your Mac too: OpenAI isn't asked and nothing is sent.")

- [ ] **Step 1: Extend the script.** Check it against a hand-made log with two
  `local voice: final words in 90 ms (budget 150)` lines and one
  `local voice: no final words within 150 ms` line. Expected: `voice:final` p50 0.090 s, and
  `voice:late` 1.
- [ ] **Step 2: On-device speed check, with no key needed.** Run
  `--openclicky-smoke-transcribe <wav> offline` on three short `say`-generated commands ("minimize
  everything", "search for rotary engines", "open safari"). Record how long the final words take
  after the audio ends. If the median is over 150 ms, write it in the PR as **the open question
  for Prasanth**: raise the budget, or accept fewer local hits. Do not change the budget yourself.
- [ ] **Step 3: Live check with a real key.** This needs an OpenAI key in `shell.json`; there is
  none on this Mac since 2026-12-20. If none is available, mark it in the PR as owed: "hold ⌃⌥ on
  fast voice and say 'minimise everything'; expect `local voice: turn done on this Mac`, and no
  `input_audio_buffer.committed`."
- [ ] **Step 4: Commit, push the branch, `gh pr create`.** Include the speed numbers and the owed
  live check. Merge on green per the standing rule.

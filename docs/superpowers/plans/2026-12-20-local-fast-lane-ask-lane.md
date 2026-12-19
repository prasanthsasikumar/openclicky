# Local fast lane, part 1: the ⌃⌥ lane — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A simple ⌃⌥ request is done on the Mac with no cloud request, on every Mac. Every Mac
gets a plain-code matcher; Macs that have it also get Apple's model.

**Architecture:** The matcher is driven by a shared data file, `config/fast-lane-vocabulary.json`,
with a byte-identical copy bundled in the Mac app. A new `LocalLane` puts the matcher in front of
the existing `LocalAskRung` (Apple's model), so the ladder is: matcher → Apple's model (only when
the existing word gate passes) → cloud. `CompanionManager`'s ⌃⌥ path calls `LocalLane` instead of
`LocalAskRung`, and runs it even when Apple's model is missing.

**Tech Stack:** Swift 6, Swift Testing, `NSRegularExpression`, Node (the CI sync check).

**Spec:** `docs/superpowers/specs/2026-12-20-local-fast-lane-design.md`

**Scope:** this plan covers the ⌃⌥ lane (spec: "⌃⌥ lane first"). Two later plans cover the rest:
- Part 2: fast voice. Local transcription, the cut-in at push-to-talk release, the conversation
  note, and the local yes.
- Part 3: local pointing (screen results).

In this part, a screen result goes to the cloud.

## Global Constraints

- **Working copy:** worktree `/Users/prasanthsasikumar/Documents/GitHub/openclicky-local-lane`,
  branch `docs/local-fast-lane-design`. The main checkout is shared; never work there.
- **Wrong is worse than slow:** a match needs the whole utterance accounted for. Leftover words,
  "and", "then", a pronoun or a question opener mean a miss.
- **Every hit is validated:** it goes through `MacAction.parse(toolName:arguments:)` and must
  return `.action`. Anything else is a miss.
- **Questions:** on a mapping-only Mac a question waits at most 0.15 s longer than today. On an
  Apple-model Mac the existing rung budgets stay (`LocalAskRung.defaultBudgetSeconds` 2.0 s inside
  the pause).
- **The ⌃⌥ lane never presses Send** (commit 8e0e066). This part does no clicks at all.
- **Logging:** a local hit writes `talk: you said: <transcript>`, the same line fast voice writes.
  Stage lines start `local lane:` and carry the tier, the outcome and milliseconds.
- **No new network calls.**
- **The switch:** `DictationSettings.answerSimpleRequestsOnThisMac` ("Simple requests stay on this
  Mac") turns the whole local lane off. It is on by default.
- **Vocabulary file:** `config/fast-lane-vocabulary.json` is the source. The Mac copy at
  `macos/OpenClicky/OpenClicky/LocalLane/fast-lane-vocabulary.json` must be byte-identical, and
  `npm run check:fast-lane` enforces that in CI. Entries carry `platforms`, so Windows can add its
  own later.
- **Tests:**
  - Run with the default DerivedData and normal signing.
  - Swift Testing suites must be structs, or `-only-testing` matches nothing.
  - No wall-clock assertions in unit tests. Measure timing live from the log.
  - Kill an installed OpenClicky before `xcodebuild test`: `pkill -x OpenClicky || true`.
- **Test command (referred to as TEST below):**
  `cd macos/OpenClicky && pkill -x OpenClicky; xcodebuild test -project OpenClicky.xcodeproj -scheme OpenClicky -destination 'platform=macOS' -only-testing:OpenClickyTests/<Suite> 2>&1 | tail -20`
  - Expected on pass: `** TEST SUCCEEDED **`, and the suite name appears with a non-zero count.

## Review Focus

1. **A command wrapped in a question.** "Can you tell me how to open Terminal?" must miss: a
   question opener anywhere wins over the trigger. Test in Task 2.
2. **Two requests in one.** "Open Spotify and play Blinding Lights" and "minimise everything then
   open Safari" must miss, not do half. Test in Task 2.
3. **An app that isn't installed.** "Open Figma" on a Mac without it must miss, so the cloud says
   something sensible, not "Couldn't open Figma" from the Mac. Test in Task 2.
4. **Transcript punctuation and casing** from dictation engines: "Minimize everything." with a
   period, "Open Safari, please!" and curly quotes must match like the bare words. Test in Task 2.
5. **Switch off, or a guided-step continuation.** Nothing local runs; the path is byte-for-byte
   today's. Test in Task 4.

---

### Task 1: The vocabulary file, its loader, and the sync check

**Files:**
- Create: `config/fast-lane-vocabulary.json`
- Create: `macos/OpenClicky/OpenClicky/LocalLane/fast-lane-vocabulary.json` (identical copy; the
  folder is a synchronized group, so it is bundled automatically. Check that it appears in Copy
  Bundle Resources after a build.)
- Create: `macos/OpenClicky/OpenClicky/LocalLane/FastLaneVocabulary.swift`
- Create: `scripts/check-fast-lane-vocabulary.mjs`
- Modify: `package.json` (add `"check:fast-lane": "node scripts/check-fast-lane-vocabulary.mjs"`)
- Modify: `.github/workflows/test.yml` (add `- run: npm run check:fast-lane` next to `check:voices`, line 29)
- Test: `macos/OpenClicky/OpenClickyTests/FastLaneVocabularyTests.swift`

**Interfaces:**
- Produces:
  ```swift
  struct FastLaneVocabulary: Decodable, Equatable {
      struct Action: Decodable, Equatable {
          let tool: String                 // a MacAction tool name, e.g. "minimize_all"
          let platforms: [String]          // "mac", later "windows"
          let patterns: [String]           // ICU regex fragments, lowercase, with {slot} placeholders
          let slots: [String: String]      // slot name → tool argument key, e.g. ["app": "name"]
          let arguments: [String: String]  // fixed arguments, e.g. ["action": "pause"]
      }
      let version: Int
      let fillers: [String]        // stripped from the start and the end ("can you", "please")
      let neverLocal: [String]     // whole words or phrases that force a miss ("and", "then", "it")
      let questionOpeners: [String]
      let chitChat: [String: [String]]   // kind ("thanks", "goodbye") → whole-utterance phrasings
      let sites: [String: String]        // spoken site → WebSearchSite raw value ("youtube" → "youtube")
      let actions: [Action]
      static func bundled() -> FastLaneVocabulary?   // nil (and an AppLog line) when missing or bad
      static func decode(_ data: Data) throws -> FastLaneVocabulary
  }
  ```
- Slot kinds, which the matcher resolves in Task 2:
  - `app`, `keep`: through `resolveApp`
  - `folder`: through `MacActionLocation.named`
  - `site`: through `sites`
  - `level`: through `SpokenNumbers.digitize`, 0–100
  - `query`, `name`: as said
  - `direction`: one of `ScrollDirection`'s raw values

- [ ] **Step 1: Write the file.** Version 1, platforms `["mac"]` on every entry.

  **Actions:** at least `open_app`, `open_url`, `open_folder`, `web_search`, `set_volume`,
  `media_control` (play / pause / next / previous as separate entries with fixed `action`),
  `play_music`, `minimize_all`, `restore_windows`, `scroll`, `check_email`, `create_folder`. Write
  the patterns from the spec's replay examples:
  - "minimi[sz]e (all|everything)( (the |my )?windows)?"
  - "(bring|put) (back )?(all )?(the |my )?windows back"
  - "bring (it|them) all back"
  - "(search|google|look up)( for)? {query}( on {site})?"
  - "check (my )?(e-?mail|mail|inbox)"
  - "scroll( a (little|bit))? {direction}"
  - "open (my )?{folder}( folder)?"
  - "open {app}"
  - "play {query}"
  - "(pause|stop)( the)? (music|song|track)"
  - "(next|skip)( (the )?(song|track))?"
  - "play the next one"

  **The other lists:**
  - `fillers`: hey, hi, ok, okay, oh, so, now, um, uh, please, clicky, can you, could you, would
    you, will you, i want you to, just, for me, thanks, thank you
  - `neverLocal`: and, then, also, after that, it, that, this, them
  - `questionOpeners`: copy `LocalAskGate.questionOpeners`
  - `chitChat`: `thanks` → "thanks", "thank you", "that's all", "that's all i need"; `goodbye` →
    "bye", "goodbye", "see you", "see you later"
  - `sites`: youtube, wikipedia, maps, google maps → maps, amazon

  Copy the file byte-identically to the Mac folder.
- [ ] **Step 2: Write the failing tests** in `struct FastLaneVocabularyTests`:
  - `bundledFileLoads`: `#expect(FastLaneVocabulary.bundled() != nil)`
  - `everyActionNamesARealTool`: for each action, `MacAction.realtimeToolDefinitions` contains its
    `tool`
  - `everyPatternCompiles`: replace each `{slot}` with `(.+)`, then
    `try NSRegularExpression(pattern: "^" + p + "$")` succeeds
  - `everySlotMapsToAnArgument`: every `{slot}` in a pattern has a key in `slots`, or is in
    `["direction"]`, which maps to `direction`
  - `badJSONThrows`: `#expect(throws: (any Error).self) { try FastLaneVocabulary.decode(Data("{}".utf8)) }`
- [ ] **Step 3: Run TEST with `<Suite>` = `FastLaneVocabularyTests`.** Expected: FAIL, because
  `FastLaneVocabulary` is not defined.
- [ ] **Step 4: Implement `FastLaneVocabulary`** in `FastLaneVocabulary.swift`. `bundled()` reads
  `Bundle.main.url(forResource: "fast-lane-vocabulary", withExtension: "json")`, following
  `AccountVoices.swift:31`.
- [ ] **Step 5: Run TEST.** Expected: PASS.
- [ ] **Step 6: Write `scripts/check-fast-lane-vocabulary.mjs`,** following
  `check-account-voices.mjs`:
  - The source parses.
  - Each `APP_FOLDERS` copy (Mac only for now; Windows added in its own plan) is byte-identical.
  - Exit 1 with the list of problems.

  Run `npm run check:fast-lane`. Expected: no output, exit 0. Change one byte in the Mac copy,
  rerun, and expect exit 1. Revert.
- [ ] **Step 7: Commit:** `git add config/fast-lane-vocabulary.json macos/OpenClicky/OpenClicky/LocalLane scripts/check-fast-lane-vocabulary.mjs package.json .github/workflows/test.yml macos/OpenClicky/OpenClickyTests/FastLaneVocabularyTests.swift && git commit -m "Local lane: shared fast-lane vocabulary file, loader and CI sync check"`

---

### Task 2: The matcher

**Files:**
- Create: `macos/OpenClicky/OpenClicky/LocalLane/LocalCommandMatcher.swift`
- Create: `config/fast-lane-phrasings.json` (the shared fixture, for Windows later)
- Test: `macos/OpenClicky/OpenClickyTests/LocalCommandMatcherTests.swift`

**Interfaces:**
- Consumes: `FastLaneVocabulary` (Task 1); `MacAction.parse`; `MacActionLocation.named`;
  `SpokenNumbers.digitize`; `ScrollDirection`
- Produces:
  ```swift
  enum LocalCommandMatch: Equatable {
      case hit(toolName: String, arguments: [String: String])
      case screen                         // "click …", "press the … button", "send this …": needs the screen
      case chitChat(kind: String)         // a key of vocabulary.chitChat
      case miss(reason: String)           // reason for the log: "question", "two requests", "no app match", "no pattern", "fast lane refused", …
  }
  struct LocalCommandMatcher {
      let vocabulary: FastLaneVocabulary
      var resolveApp: (String) -> String?
      var platform: String = "mac"
      func match(_ transcript: String) -> LocalCommandMatch
      static func normalized(_ transcript: String, fillers: [String]) -> String   // lowercased, punctuation and curly quotes gone, fillers stripped from both ends, spaces collapsed
  }
  ```

**Order inside `match`:**
1. Normalise.
2. Empty → `miss("empty")`.
3. A question opener at the start, or anywhere after a filler → `miss("question")`.
4. Whole-utterance chit-chat → `chitChat`.
5. Starts with click / tap / press, or is "send this (email|message)" → `screen`.
6. A `neverLocal` word or phrase as a whole word → `miss("two requests")`. Pronouns use the same
   list and the same reason.
7. The first action whose anchored pattern matches the whole string. Resolve its slots; a slot that
   fails is `miss("no app match" / "no folder match" / "no site match" / "no level")`.
8. `MacAction.parse` must give `.action`, or `miss("fast lane refused")`.
9. Nothing matched → `miss("no pattern")`.

Action order in the file decides ties. `open_folder` comes before `open_app`.

- [ ] **Step 1: Write `config/fast-lane-phrasings.json`:** `[{ "say": String, "expect": "hit"|"screen"|"chitChat"|"miss", "tool"?: String, "arguments"?: {String:String} }]`.

  At least 40 entries, paraphrased from the spec's replay categories, never copied from app.log.
  It must include:
  - "Minimize everything." → minimize_all `{}`
  - "Bring back all the windows." → restore_windows `{}`
  - "Search for Skyline R34." → web_search `{query: "skyline r34"}`
  - "Search for lo-fi beats on YouTube" → web_search `{query: "lo-fi beats", site: "youtube"}`
  - "Can you check my email?" → check_email `{}`
  - "Scroll a little up." → scroll `{direction: "up"}`
  - "Open my Downloads folder" → open_folder `{location: "downloads"}`
  - "Open Safari, please!" → open_app `{name: "Safari"}`
  - "Turn the volume to thirty" → set_volume `{level: "30"}`
  - "Pause the music" → media_control `{action: "pause"}`
  - "Play Blinding Lights" → play_music `{query: "blinding lights"}`
  - "Click the first link" → screen
  - "Send this email" → screen
  - "Thanks, that's all" → chitChat thanks
  - "How do I check battery health?" → miss
  - "Can you tell me how to open Terminal?" → miss
  - "Open Spotify and play Blinding Lights" → miss
  - "Minimise everything then open Safari" → miss
  - "Open it" → miss
  - "Open Figma" → miss (not installed in the test resolver)
  - "Google Chrome." → miss
- [ ] **Step 2: Write the failing tests** in `struct LocalCommandMatcherTests`:
  - `fixtureCases`: a parameterised test over the fixture. Read it from
    `URL(fileURLWithPath: #filePath)`, up four folders to the repo root, then `config/`. Use
    `resolveApp` = `["safari": "Safari", "spotify": "Spotify", "terminal": "Terminal", "google chrome": "Google Chrome"]`
    looked up lowercased. Expect each case's kind, and for hits the tool and arguments.
  - `noFixtureMissBecomesAHit`: count fixture misses that matched as hits. `#expect(count == 0)`.
  - `normalizationStripsPunctuationAndFillers`:
    `#expect(LocalCommandMatcher.normalized("Hey, can you open Safari, please!", fillers: v.fillers) == "open safari")`
  - `curlyQuotesAndPeriodsDoNotMatter`: "Minimize everything." and "“Minimize everything”" both give
    `.hit("minimize_all", [:])`.
- [ ] **Step 3: Run TEST with `<Suite>` = `LocalCommandMatcherTests`.** Expected: FAIL, because
  `LocalCommandMatcher` is not defined.
- [ ] **Step 4: Implement `LocalCommandMatcher`** in `LocalCommandMatcher.swift`. Compile each
  pattern once in `init`: `{slot}` becomes `(?<slot>.+?)`, anchored `^…$`. Keep the compiled list
  in a stored array.
- [ ] **Step 5: Run TEST.** Expected: PASS. If a fixture case fails, fix the vocabulary file in
  both places, never the expectation, unless the expectation contradicts the spec's "wrong is worse
  than slow".
- [ ] **Step 6: Run `npm run check:fast-lane`.** Expected: exit 0.
- [ ] **Step 7: Commit:** `git add config/ macos/OpenClicky/OpenClicky/LocalLane macos/OpenClicky/OpenClickyTests/LocalCommandMatcherTests.swift && git commit -m "Local lane: plain-code matcher over the shared vocabulary, with a shared phrasings fixture"`

---

### Task 3: `LocalLane`, the ladder

**Files:**
- Create: `macos/OpenClicky/OpenClicky/LocalLane/LocalLane.swift`
- Modify: `macos/OpenClicky/OpenClicky/LocalAsk/LocalAskRung.swift`. Add
  `case chitChat(reply: String)` to `LocalAskDecision`. Nothing in the rung produces it.
- Test: `macos/OpenClicky/OpenClickyTests/LocalLaneTests.swift`

**Interfaces:**
- Consumes: `LocalCommandMatcher` (Task 2); `LocalAskRung` and `LocalAskRung.gate` (existing);
  `LocalAskDecision`
- Produces:
  ```swift
  struct LocalLane {
      let matcher: LocalCommandMatcher
      let rung: LocalAskRung?                    // nil on Macs without Apple's model
      var log: @Sendable (String) -> Void = { AppLog.append($0) }
      /// Tier 1 always; tier 2 only on a matcher miss whose text passes LocalAskRung.gate and when rung != nil.
      /// `.screen` is `.cloud(reason: "needs the screen")` in this part.
      func decide(transcript: String, replyLanguageCode: String, writingTarget: WritingTarget?, budgetSeconds: TimeInterval) async -> LocalAskDecision
      /// True when the matcher alone settled it: hit or chit-chat. The caller skips the pause.
      func matchesInstantly(_ transcript: String) -> Bool
      static let chitChatReplies: [String: String] = ["thanks": "You're welcome.", "goodbye": "Bye for now."]
  }
  ```
- **Log lines:**
  - `local lane: matcher <tool|chit-chat|screen|miss (reason)> in <ms> ms`
  - `local lane: model …` (the rung keeps its own `local rung:` lines)
  - `local lane: cloud (<reason>)`
- Non-English (`replyLanguageCode != "en"`) skips the matcher too, with
  `.cloud(reason: "not english")`. The vocabulary is English.

- [ ] **Step 1: Write the failing tests** in `struct LocalLaneTests`. Use a `FakeModel: LocalAskModel`
  that records whether `classify` was called and returns a set intent.
  - `matcherHitNeverAsksTheModel`: "minimize everything" → `.quickAction("minimize_all", [:])`,
    and `classify` is not called.
  - `chitChatGetsTheCannedReply`: "thanks that's all" → `.chitChat(reply: "You're welcome.")`.
  - `screenGoesToTheCloudInPartOne`: "click the first link" → `.cloud(reason: "needs the screen")`.
  - `missWithACommandWordAsksTheModel`: "launch the thing called notes app" (the matcher misses,
    the gate passes) → the model is called.
  - `missWithoutACommandWordSkipsTheModel`: "how does a jet engine work" → `.cloud`, model not
    called.
  - `noModelMeansMatcherOnly`: `rung: nil`, "how about opening my calendar" → `.cloud`.
  - `nonEnglishSkipsEverything`: `replyLanguageCode: "de"` → `.cloud(reason: "not english")`.
- [ ] **Step 2: Run TEST with `<Suite>` = `LocalLaneTests`.** Expected: FAIL, because `LocalLane`
  is not defined.
- [ ] **Step 3: Implement `LocalLane`.** Map `LocalCommandMatch` to `LocalAskDecision`:
  - `.hit` → `.quickAction`
  - `.chitChat` → `.chitChat`
  - `.screen` → `.cloud("needs the screen")`
  - `.miss` → tier 2 or `.cloud(reason)`

  Then make the existing `switch decision` sites compile: `performLocalDecision` in
  `CompanionManager.swift:2304` gets a `.chitChat(let reply)` case that sets `sentence = reply`,
  with analytics outcome `local_chit_chat`.
- [ ] **Step 4: Run TEST for `LocalLaneTests` and `LocalAskRungTests`.** Expected: PASS.
- [ ] **Step 5: Commit:** `git add macos/OpenClicky/OpenClicky/LocalLane/LocalLane.swift macos/OpenClicky/OpenClickyTests/LocalLaneTests.swift && git commit -am "Local lane: matcher before Apple's model, chit-chat replies"`

---

### Task 4: Wire it into the ⌃⌥ lane and the Settings row

**Files:**
- Modify: `macos/OpenClicky/OpenClicky/CompanionManager.swift`
  - `:396-412`: build `localLane` lazily from `FastLaneVocabulary.bundled()`, with
    `resolveApp: InstalledAppResolver.resolveOnThisMac` and `rung: localAskRung`. nil only when the
    vocabulary failed to load.
  - `:1913-1960`: the gate block.
- Modify: `macos/OpenClicky/OpenClicky/Dictation/UI/SettingsClickyPage.swift:381-400` (`OnThisMacRow`)
- Modify: `macos/OpenClicky/OpenClicky/Dictation/DictationSettings.swift:456` (doc comment only)
- Test: `macos/OpenClicky/OpenClickyTests/LocalLaneWiringTests.swift`, plus the existing
  `OnThisMacRow` tests wherever `detailShown` is tested today (`grep -rn detailShown OpenClickyTests`)

**Interfaces:**
- Consumes: `LocalLane.decide`, `LocalLane.matchesInstantly` (Task 3)
- Produces:
  ```swift
  extension CompanionManager {
      /// Pure: whether the local lane runs for this turn.
      nonisolated static func localLaneRuns(switchOn: Bool, isGuidedStepContinuation: Bool, laneExists: Bool) -> Bool
  }
  ```
  `OnThisMacRow.detailShown(unavailableReason: String?, goesToRealtime: Bool) -> String` keeps its
  signature, with new copy:
  - With Apple's model:
    "Opening apps, websites and folders, searches, volume, playback, window tidying and rewrites
    are understood on this Mac: no screenshot is sent and no answer credits are used."
  - Without it (`unavailableReason != nil`):
    "Opening apps, websites and folders, searches, volume, playback and window tidying are
    understood on this Mac. Rewrites need Apple Intelligence (\(unavailableReason))."
  - The `realtimeNote` stays until part 2.

**Behaviour of the new gate block:**
- `if localLaneRuns(...)`.
- When `matchesInstantly(transcript)`, call `decide` at once, with **no pause** and no caption, and
  go straight to `performLocalDecision`.
- Otherwise keep today's flow, with `localLane.decide` in place of `localAskRung.decide`. The pause
  runs alongside, exactly as now.
- On any non-cloud decision, log `talk: you said: \(transcript)` before `performLocalDecision`.
- The toggle is no longer `.disabled` when the model is missing.

- [ ] **Step 1: Write the failing tests:**
  - `struct LocalLaneWiringTests`:
    - `switchOffNeverRuns`: `localLaneRuns(switchOn: false, isGuidedStepContinuation: false, laneExists: true) == false`
    - `guidedStepNeverRuns`: `(true, true, true) == false`
    - `missingVocabularyNeverRuns`: `(true, false, false) == false`
    - `otherwiseRuns`: `(true, false, true) == true`
  - In the `OnThisMacRow` tests: `withoutAppleModelNamesWhatStillWorks`:
    `detailShown(unavailableReason: "needs macos 26", goesToRealtime: false)` contains
    "window tidying" and "Rewrites need Apple Intelligence (needs macos 26)".
- [ ] **Step 2: Run TEST with `LocalLaneWiringTests`, then with the row's suite.** Expected: FAIL.
- [ ] **Step 3: Implement** the static function, the lazy `localLane`, the new gate block and the
  row copy.
- [ ] **Step 4: Run TEST** for `LocalLaneWiringTests`, the row's suite, `LocalLaneTests` and
  `LocalAskRungTests`. Expected: PASS.
- [ ] **Step 5: Run the whole suite:** the TEST command without `-only-testing`. Expected:
  `** TEST SUCCEEDED **`. Note the case count in the commit message.
- [ ] **Step 6: Commit:** `git commit -am "Local lane: the ⌃⌥ lane tries the matcher first on every Mac; Settings row works without Apple Intelligence"`

---

### Task 5: Measurement, docs, and the live check

**Files:**
- Modify: `macos/OpenClicky/scripts/measure-actions.sh` (add `local lane:` rows: `lane:<tool>`,
  `lane:chit-chat`, `lane:miss`, with ms medians, following the `local_samples` block at lines 33–38)
- Modify: `macos/OpenClicky/AGENTS.md` (add a `LocalLane/` row near the `MacActions.swift` row)
- Modify: `CHANGELOG.md` (Unreleased: "Simple ⌃⌥ requests (open, search, minimise, volume,
  playback) are done on your Mac without the cloud, on every Mac, Intel included.")

- [ ] **Step 1: Extend `measure-actions.sh`.** Run `scripts/measure-actions.sh lane:minimize_all`
  against a log with a hand-made line,
  `2026-12-20 10:00:00.000 local lane: matcher minimize_all in 4 ms`. Expected: one row with
  median 4 ms.
- [ ] **Step 2: Live check on the installed build.**
  - Symlink `release.env` into the worktree, check that the first `▸` line says "Developer ID
    Application", then `scripts/release.sh --no-notarize`.
  - Through the debug ask flag, or by asking Prasanth to hold ⌃⌥, say: "minimise everything",
    "bring back all the windows", "search for rotary engines", "thanks, that's all", "how does a
    jet engine work".
  - Expected in app.log:
    - `local lane: matcher …` lines with single-digit to low-double-digit ms
    - no `ask: pausing` line before the four local ones
    - `talk: you said:` for each
    - the jet-engine question reaching the cloud as before
- [ ] **Step 3: Signed-out check.** In a fake home (`CFFIXED_USER_HOME`, see memory
  "live checks in a fake home") with no token: "minimise everything" works and no guest account is
  created. Check that there is no `/auth/guest` line in the log.
- [ ] **Step 4: Run `scripts/measure-actions.sh lane:`** and paste the medians into the PR
  description. Target from the spec: matched requests p50 ≤ 0.6 s key release → done.
- [ ] **Step 5: Commit and open a PR:** `git commit -am "Local lane: measurement rows, docs, changelog"`, push the branch, `gh pr create` with the medians and the five live lines. Per standing instruction, merge on green once tested.

# Local fast lane, part 3: local pointing — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On the ⌃⌥ lane, "click Accept all", "where's the share button" and (on macOS 27 with Apple's
model) "open the first link" are found on screen and pointed at or clicked on the Mac, with no
screenshot sent and no cloud request.

**Architecture:** The matcher's `.screen` result gains a payload (`ScreenRequest`: what to do, and
which thing). A new `LocalPointer` tries three local finders in order (Accessibility names, then
on-screen text read on the Mac, then, for ordinals only, Apple's model looking at a local
screenshot) and answers found / not sure / not found. `LocalLane.decide` turns "found" into a new
`LocalAskDecision.point`; anything else goes to the cloud exactly as today. `CompanionManager`
points, and clicks only when the request said to and the control commits nothing.

**Tech Stack:** Swift 6 (Swift 5 language mode), Swift Testing, ApplicationServices (AX), Vision
(via `ScreenTextLocator.recognize`), FoundationModels (macOS 27 SDK, `Transcript.ImageAttachment`).

**Spec:** `docs/superpowers/specs/2026-12-20-local-fast-lane-design.md` (Design → The ladder, step 3;
Safety; Anti-goals). Agreed changes since, 2026-12-20: "where is X / show me X" (show) is pointed at
locally as well as clicks (ask-vs-do rule); hands-free stays out.

## Global Constraints

- **A wrong action done quickly is worse than a right one done slowly.** Not sure → cloud. Two
  equally good matches → cloud, never a guess.
- **Never slower than today for real questions:** only requests the matcher calls `screen` reach
  the pointer; its total budget is **0.9 s** (AX ≤ 0.3 s, text read ≤ 0.4 s, model ≤ 1.2 s only for
  ordinals on macOS 27, all inside 0.9 s for named targets).
- **The ⌃⌥ lane never presses Send** (commit 8e0e066): a target that `ScreenNavigation.clickIsRisky`
  flags is pointed at, never clicked, and the reply says it is left to them.
- No new network calls; the local screenshot never leaves the Mac.
- Every click goes through `ScreenNavigation.click(atAppKitPoint:)` (own-window and screen-edge
  refusals included); every point through `CompanionManager.pointAt`.
- Settings → "Simple requests stay on this Mac" off → no local pointing.
- The vocabulary stays plain data, both copies identical (`npm run check:fast-lane`).
- Hands-free and fast voice: out of this round (screen requests there go on as today).
- Tests never read `~/Documents`; no wall-clock bounds under 10 s; `pkill -x OpenClicky` before
  `xcodebuild test`.

## Review Focus

1. **The same caption twice** ("Reply" on every message, "Edit" on each row): must be ambiguous →
   cloud, never the first one found. Test in Task 2.
2. **The target only in a window behind**, or on another display: not found → cloud. Test in Task 3
   (fake source returns nothing).
3. **A risky target said as "where is"** ("where's the delete button"): pointing is fine, no click.
   Test in Task 5.
4. **Accessibility not granted:** the AX finder returns nothing, the text finder still runs; no
   crash, no prompt. Test in Task 3 (source reports untrusted).
5. **Partial caption** ("click save" with buttons "Save" and "Save As…"): exact caption beats a
   prefix; two exact → ambiguous. Test in Task 2.

---

## File structure

- Modify `LocalLane/LocalCommandMatcher.swift` — `.screen(ScreenRequest)`, slot extraction.
- Create `LocalLane/ScreenRequest.swift` — the request type (pure).
- Modify `LocalLane/FastLaneVocabulary.swift` + both `fast-lane-vocabulary.json` copies +
  `scripts/check-fast-lane-vocabulary.mjs` — `screen` entries become objects.
- Create `LocalLane/ScreenTargetMatch.swift` — pure ranking of captions (AX or OCR) against a name.
- Create `LocalLane/LocalPointer.swift` — orders the finders under the budget; protocol-backed sources.
- Create `LocalLane/AppleScreenModel.swift` — macOS 27 ordinal finder (FoundationModels image input).
- Modify `LocalLane/LocalLane.swift`, `LocalAsk/LocalAskRung.swift` (`LocalAskDecision.point`).
- Modify `CompanionManager.swift` — `performLocalDecision` handles `.point`.
- Modify `AccessibleElementLocator.swift` — make the front-window walk reusable without a guess.
- Tests: `OpenClickyTests/ScreenRequestTests.swift`, `ScreenTargetMatchTests.swift`,
  `LocalPointerTests.swift`, existing `LocalCommandMatcherTests`/phrasings fixture, `LocalLaneTests`.

---

### Task 1: The matcher says what to find

**Files:** Create `LocalLane/ScreenRequest.swift`; modify `LocalCommandMatcher.swift`,
`FastLaneVocabulary.swift`, both vocabulary copies, `scripts/check-fast-lane-vocabulary.mjs`,
`config/fast-lane-phrasings.json`; test `ScreenRequestTests.swift` + the phrasings fixture test.

**Interfaces — Produces:**
```swift
nonisolated struct ScreenRequest: Equatable, Sendable {
    enum Intent: String, Sendable { case click, show }
    enum Target: Equatable, Sendable {
        case named(String)                      // "accept all", "share"
        case ordinal(index: Int, kind: String)  // 1-based; index -1 = last; kind "link", "video", …
    }
    let intent: Intent
    let target: Target
}
// LocalCommandMatch: case screen(ScreenRequest)  (replaces `case screen`)
// FastLaneVocabulary.ScreenPattern: Decodable { pattern: String; intent: String } ; screen: [ScreenPattern]
```

Vocabulary `screen` entries (both copies), slots `{target}` (named) and `{ordinal}`/`{kind}`:
- click: `(click|tap|press|select|double click)( on)? (the )?{target}( button| link| tab| menu)?`
- click: `send (this|the) (e-?mail|message|reply)` → target fixed `send` (entry field `"target": "send"`)
- click: `(play|open) the {ordinal} {kind}` with ordinals first…fifth, last, top(=1);
  kinds video|link|result|song|episode|clip|track|item|one
- show: `(where('s| is)|show me|find) (the )?{target}( button| link| tab| menu| icon)?`
- Trailing "button/link/tab/menu/icon" words are dropped from `{target}`; "the" too.

- [ ] **Step 1: Write the failing tests**
```swift
@Test func clickNamesItsTarget() {
    #expect(matcher.match("Click Accept all.") == .screen(.init(intent: .click, target: .named("accept all"))))
    #expect(matcher.match("Press the accept all button") == .screen(.init(intent: .click, target: .named("accept all"))))
}
@Test func whereIsShows() {
    #expect(matcher.match("Where's the share button?") == .screen(.init(intent: .show, target: .named("share"))))
}
@Test func ordinalsCarryIndexAndKind() {
    #expect(matcher.match("Open the first link") == .screen(.init(intent: .click, target: .ordinal(index: 1, kind: "link"))))
    #expect(matcher.match("Play the last video") == .screen(.init(intent: .click, target: .ordinal(index: -1, kind: "video"))))
}
@Test func sendThisEmailIsAClickOnSend() {
    #expect(matcher.match("Send this email") == .screen(.init(intent: .click, target: .named("send"))))
}
@Test func howDoIStaysACloudQuestion() {   // needs steps, not one control
    #expect(matcher.match("How do I turn on dark mode") != .screen(.init(intent: .show, target: .named("turn on dark mode"))))
    if case .screen = matcher.match("How do I turn on dark mode") { Issue.record("how-do-I went to the screen") }
}
@Test func clickWithLeftoverRequestIsAMiss() {    // the whole-utterance rule
    if case .screen = matcher.match("click send and then close the window") { Issue.record("compound request pointed") }
}
```
Fixture: existing `"expect": "screen"` entries gain `"intent"` and `"target"` (or `"ordinal"`,
`"kind"`); add "Where's the share button", "Show me the settings icon", "Open the first link",
misses "How do I turn on dark mode", "click send and then close the window".

- [ ] **Step 2:** Run `xcodebuild test … -only-testing:OpenClickyTests/ScreenRequestTests -only-testing:OpenClickyTests/LocalCommandMatcherTests` → FAIL (no `ScreenRequest`).
- [ ] **Step 3:** Implement; decoding accepts objects only (both copies change together).
  `check-fast-lane-vocabulary.mjs` validates each screen entry has `pattern` and `intent` ∈ {click, show}.
- [ ] **Step 4:** Same tests → PASS; `npm run check:fast-lane` → passes.
- [ ] **Step 5:** Commit "The matcher says what to find on screen".

### Task 2: Ranking captions against a name (pure)

**Files:** Create `LocalLane/ScreenTargetMatch.swift`; test `ScreenTargetMatchTests.swift`.

**Interfaces — Produces:**
```swift
nonisolated struct ScreenCaption: Equatable, Sendable {
    let text: String; let role: String?   // role nil for OCR text
    let center: CGPoint                  // AppKit screen points
}
nonisolated enum ScreenTargetMatch: Equatable, Sendable {
    case unique(ScreenCaption), ambiguous(count: Int), none
    static func find(_ name: String, in captions: [ScreenCaption], actionableOnly: Bool) -> ScreenTargetMatch
}
```
Rules: normalise (lowercase, strip punctuation, collapse spaces, drop trailing "…"). Exact equality
first; if none, a caption whose words start with all the name's words ("save" vs "save as…" is NOT
exact, so "save" picks "Save"). With `actionableOnly`, roles outside
`AccessibleElementLocator.actionableRoles` are ignored. Two or more at the best level → `.ambiguous`.
Captions within 4 pt of each other count once (AX often reports a button and its label).

- [ ] **Step 1: Failing tests:** `exactBeatsPrefix` ("save" with ["Save", "Save As…"] → unique Save);
  `twoExactAreAmbiguous` (two "Reply" far apart → `.ambiguous(count: 2)`);
  `aLabelOverItsButtonCountsOnce` (AXButton "Send" + AXStaticText "Send" 2 pt apart → unique);
  `staticTextIgnoredWhenActionableOnly`; `nothingMatchesIsNone`; `caseAndPunctuationIgnored`
  ("accept all" vs "Accept All").
- [ ] **Step 2:** Run → FAIL. **Step 3:** Implement. **Step 4:** Run → PASS. **Step 5:** Commit.

### Task 3: LocalPointer — the finders in order, under the budget

**Files:** Create `LocalLane/LocalPointer.swift`; modify `AccessibleElementLocator.swift` (new
`@MainActor static func frontWindowCaptions() -> [ScreenCaption]` sharing the existing walk, AppKit
coordinates, no capture needed); test `LocalPointerTests.swift`.

**Interfaces:**
- Consumes: `ScreenRequest` (Task 1), `ScreenTargetMatch` (Task 2).
- Produces:
```swift
protocol ScreenCaptionSource: Sendable {
    func accessibilityCaptions() async -> [ScreenCaption]?   // nil = not trusted
    func screenTextCaptions() async -> [ScreenCaption]       // OCR of the cursor screen, local only
}
protocol OrdinalFinder: Sendable { func find(index: Int, kind: String) async -> ScreenCaption? }
enum LocalPointResult: Equatable, Sendable {
    case found(ScreenCaption, via: String)   // via: "accessibility" | "screen text" | "apple model"
    case unsure(String)                      // reason for the log → cloud
}
struct LocalPointer: Sendable {
    let source: ScreenCaptionSource
    let ordinals: OrdinalFinder?            // nil before macOS 27 / without the model
    static let budgetSeconds: TimeInterval = 0.9
    func locate(_ request: ScreenRequest) async -> LocalPointResult
}
```
Order for `.named`: AX (`actionableOnly: true`) → unique → found; ambiguous → unsure (do not fall
to OCR: OCR sees even less); none or nil → OCR (`actionableOnly: false`) → unique → found, else
unsure. For `.ordinal`: `ordinals?.find` → found or unsure; nil finder → unsure("no on-device model").
Past the budget → unsure("too slow"). Live source: AX via `frontWindowCaptions`, OCR via
`CompanionScreenCaptureUtility` + `ScreenTextLocator.recognize`, mapped to AppKit points.

- [ ] **Step 1: Failing tests** with fake sources: `accessibilityFirst`; `ambiguousAccessibilityGoesToTheCloud`
  (OCR not consulted — fake records calls); `untrustedAccessibilityFallsToScreenText`;
  `nothingAnywhereIsUnsure`; `ordinalWithoutModelIsUnsure`; `ordinalUsesTheFinder`;
  `slowSourceRunsOutOfBudget` (fake sleeps 12 s, budget injected 0.05 s → unsure("too slow"),
  asserted on the result, not on elapsed time).
- [ ] **Step 2–4:** FAIL → implement → PASS. **Step 5:** Commit.

### Task 4: Apple's model finds "the first link" (macOS 27)

**Files:** Create `LocalLane/AppleScreenModel.swift` (`struct AppleScreenModel: OrdinalFinder`),
`#if canImport(FoundationModels)`, `@available(macOS 27, *)`; test
`AppleScreenModelTests.swift` (parse/validation only).

- `@Generable struct OrdinalAnswer { let found: Bool; let x: Int; let y: Int; let caption: String }`
  (x, y in screenshot pixels).
- Prompt: the screenshot as `Transcript.ImageAttachment`, plus "Find the \(ordinal) \(kind) in
  reading order (top to bottom, left to right), ignoring menus, toolbars and ads. If unsure, found =
  false."
- **Snap:** the model's point is accepted only if an OCR line or AX caption lies within 40 px
  (screenshot pixels) of it; the snapped centre is used (the 30–100 px error noted in memory
  "point_at accuracy"). Otherwise nil.
- Availability: `LocalAskModelAvailability` plus `SystemLanguageModel.default.supportsDataAttachmentType(.jpeg)` (or image support check in the SDK); else `LocalPointer.ordinals = nil`.
- Budget 1.2 s, cancellation via the pointer's budget.

- [ ] **Step 1: Failing tests:** `answerWithFoundFalseIsNil`; `pointFarFromAnyTextIsNil`;
  `pointNearTextSnapsToIt`; `pointsOutsideTheScreenshotAreNil`.
- [ ] **Step 2–4:** FAIL → implement → PASS.
- [ ] **Step 5:** Live smoke (Release build, `--no-notarize`): Safari on a search results page,
  "open the first link" → log `local lane: pointer apple model` and the right link. Record timing.
- [ ] **Step 6:** Commit.

### Task 5: The lane points, and clicks only what is safe

**Files:** Modify `LocalAsk/LocalAskRung.swift` (`case point(ScreenCaption, intent: ScreenRequest.Intent, via: String)`),
`LocalLane/LocalLane.swift` (`decide` calls the pointer for `.screen`; `matchesInstantly` true for
`.screen` when a pointer exists), `CompanionManager.swift` (`performLocalDecision`); tests
`LocalLaneTests.swift`, `MacActionsTests`-style pure helper for the spoken line.

**Interfaces — Produces:**
```swift
// LocalLane
let pointer: LocalPointer?   // nil when the switch is off
// CompanionManager (pure, static, tested)
static func localPointPlan(intent: ScreenRequest.Intent, caption: ScreenCaption) -> LocalPointPlan
enum LocalPointPlan: Equatable { case click(say: String), pointOnly(say: String) }
```
Plan rules (the ⌃⌥ never-Send rule):
- show → `.pointOnly(say: "Here it is.")`
- click, `ScreenNavigation.clickIsRisky(label: caption.text, text: caption.text)` →
  `.pointOnly(say: "Here's \(caption.text). I'll leave that one to you.")`
- click otherwise → `.click(say: "")` then the click result's sentence: clicked → silent "Tink" +
  caption (as silent tools), refusals → their existing sentences.
Log: `local lane: pointer <via> found "<caption>" in N ms` / `local lane: pointer unsure (<reason>)
→ cloud`, plus `talk: you said:` (already logged at turn start).

- [ ] **Step 1: Failing tests:** `showPointsOnly`; `aRiskyClickOnlyPoints` ("Send", "Delete",
  "Buy now"); `whereIsTheDeleteButtonPointsWithoutClicking`; `aSafeClickClicks` ("Accept all");
  `LocalLaneTests.screenFoundIsAPointDecision` and `screenUnsureGoesToTheCloud` (fake pointer);
  `switchOffMeansNoPointer`.
- [ ] **Step 2–4:** FAIL → implement → PASS.
- [ ] **Step 5:** Full suite (`xcodebuild test`), swiftlint from the repo root, `npm run check:fast-lane`.
- [ ] **Step 6:** Commit.

### Task 6: Docs, changelog, live check

- CHANGELOG Unreleased (Mac): "Click it or find it on your Mac" bullet; README fast-lane section;
  update `LocalLane.swift` header comment (part 3 done for ⌃⌥).
- Live check on a Release build (`release.sh --no-notarize`): "click accept all" on a cookie
  banner, "where's the share button" in Safari, "send this email" in Mail (points, does not send),
  "open the first link" on a results page; record `local lane:` timings against today's ⌃⌥ ~6.8 s.
- PR, CI green on every check (read each "pass"), merge, install, hand Prasanth a test list.

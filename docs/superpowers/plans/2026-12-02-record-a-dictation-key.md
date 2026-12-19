# Record a Dictation Key Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let anyone pick their own dictation key ("Record a key…") on Mac and Windows, so keyboards whose fn never reaches the OS can dictate.

**Architecture:** Each platform's `DictationHotkey` gains a `custom` case whose key code, flag and label come from one stored `CustomDictationKey`. The recogniser gets a keyDown/keyUp path for a custom non-modifier key that emits the same events as the modifier path. The OS key watcher swallows only that key: on the Mac the CGEvent tap moves to its own thread and becomes active only while a custom non-modifier key is chosen; on Windows the existing `swallowedKeys` table gets the VK.

**Tech Stack:** Swift/AppKit/SwiftUI + Swift Testing (Mac); C#/.NET 8/WPF + xUnit (Windows).

**Spec:** `docs/superpowers/specs/2026-11-30-record-a-dictation-key-design.md`

Base branch: `main` after `feature/voiceover-and-codex-prompt` merges (it also changes `CompanionShortcutRecognizer` and `GlobalPushToTalkShortcutMonitor`). Work branch: `feature/record-dictation-key`.

## Global Constraints

- Presets keep today's behaviour and today's listen-only Mac tap; only a custom non-modifier key makes the tap active.
- Modifiers are never swallowed on either platform.
- Mac refused keys: letters, digits, punctuation, space, return (36), keypad enter (76), tab (48), esc (53), delete (51), arrows (123–126), Caps Lock (57), both ⌃ (59, 62), Left ⌘ (55), Left ⇧ (56). fn (63) and the preset key codes select that preset instead.
- Mac allowed: F1–F20 (122,120,99,118,96,97,98,100,101,109,103,111,105,107,113,106,64,79,80,90), Home 115, End 119, Page Up 116, Page Down 121, Help/Insert 114, Forward Delete 117, keypad digits/operators except Enter, Right ⇧ 60, Left ⌥ 58.
- Windows refused: the same typing keys, both Win keys, Left Alt, Left Shift. Allowed: F1–F24, Insert/Home/End/Page Up/Page Down/Pause/Scroll Lock, Right Shift, Right Alt, plus the existing presets (selected as presets).
- No new permission prompt. If the Mac tap can't be made active, fall back to listen-only and show: "Your key also does its usual job until OpenClicky has Accessibility."
- Recording times out after 10 s with: "Nothing came through from your keyboard. Some keyboards keep fn and media keys to themselves; try an F-key or a key on the right of the space bar."
- Copy: picker item "Record a key…"; once recorded the picker shows the key's label and "Record a different key…". Sheet: "Press the key you want to hold to dictate. Esc cancels."
- CHANGELOG `## Unreleased` gets one bullet under `### Mac` and one under `### Windows`.

## Review Focus

1. Typing fast with a custom F-key chosen: no lag or dropped keys anywhere (tap thread never waits on the main thread). Test: Task 3 pins that the swallow decision is a pure function of key code + autorepeat.
2. Autorepeat while holding the custom key: one press, one release, no repeated `dictationPressed`. Test in Task 2.
3. The custom key's keyboard goes away (unplugged): Settings still reachable, picking a preset restores the listen-only tap. Test in Task 3 (switching to a preset turns swallowing off).
4. An old settings file (preset) loads unchanged, and a stored custom key whose code is now refused falls back to fn. Test in Task 1.
5. A key pressed during a custom-key hold behaves like today (`keyWasPressedDuringHold: true`) and ⌃ joining still makes an edit take. Test in Task 2.

---

### Task 1: Mac key model and catalogue

**Files:**
- Create: `macos/OpenClicky/OpenClicky/Dictation/CustomDictationKey.swift`
- Modify: `macos/OpenClicky/OpenClicky/Dictation/DictationHotkey.swift`, `Dictation/DictationSettings.swift`
- Test: `macos/OpenClicky/OpenClickyTests/CustomDictationKeyTests.swift`

**Interfaces:**
- Produces:
  - `struct CustomDictationKey: Codable, Equatable { let keyCode: UInt16; let isModifier: Bool; let label: String }`
  - `enum CustomDictationKeyChoice: Equatable { case key(CustomDictationKey), preset(DictationHotkey), refused(reason: String) }`
  - `static func CustomDictationKey.choice(forKeyCode: UInt16) -> CustomDictationKeyChoice`
  - `static var CustomDictationKey.stored: CustomDictationKey?` (UserDefaults key `dictationCustomKey`, JSON; test seam `CustomDictationKey.defaults: UserDefaults`)
  - `DictationHotkey.custom` (rawValue `"custom"`); its `keyCode`, `modifierFlag` (`[]` for non-modifiers, `.option` for Left ⌥, `.shift` for Right ⇧), `deviceBits` (Left ⌥ own 0x20 twin 0x40; Right ⇧ own 0x04 twin 0x02), `keycapLabel`, `displayName`, `settingsTitle` read `stored`.
  - `DictationHotkey.allCases` stays the four presets (custom is not listed by `ForEach`): add `static let presets: [DictationHotkey]`.

- [ ] **Step 1: Write the failing tests**
  - `fKeysAreAccepted`: `choice(forKeyCode: 105)` == `.key(CustomDictationKey(keyCode: 105, isModifier: false, label: "F13"))`
  - `typingKeysAreRefused`: codes 0 (A), 49 (space), 36, 48, 53, 51, 123 each give `.refused`
  - `capsLockIsRefusedWithAReason`: 57 → `.refused(reason:)` whose reason contains "Caps Lock"
  - `presetCodesSelectThePreset`: 63 → `.preset(.fn)`, 61 → `.preset(.rightOption)`, 54 → `.preset(.rightCommand)`, 62 → `.preset(.rightControl)`
  - `leftOptionIsAModifierKey`: 58 → `.key` with `isModifier == true`, label "Left ⌥"
  - `storedKeyRoundTrips` and `aStoredKeyThatIsNowRefusedLoadsAsFn` (store keyCode 0 by hand; `DictationSettings` loads `.fn`)
  - `presetSettingsLoadUnchanged`: stored `"rightOption"` loads `.rightOption`

- [ ] **Step 2: Run, expect compile failure** — `xcodebuild test -project macos/OpenClicky/OpenClicky.xcodeproj -scheme OpenClicky -destination 'platform=macOS' -only-testing:OpenClickyTests/CustomDictationKeyTests` (default DerivedData; never `-derivedDataPath` under ~/Documents).
- [ ] **Step 3: Implement** the types above; the catalogue is a `[UInt16: String]` of allowed codes → labels plus a refused set with reasons, from Global Constraints.
- [ ] **Step 4: Run, expect PASS.**
- [ ] **Step 5: Commit** `Mac: a recorded dictation key: model and allowed keys`

### Task 2: Mac recogniser path for a custom key

**Files:**
- Modify: `macos/OpenClicky/OpenClicky/CompanionShortcutRecognizer.swift`
- Test: `macos/OpenClicky/OpenClickyTests/CompanionShortcutRecognizerCustomKeyTests.swift`

**Interfaces:**
- Consumes: `DictationHotkey.custom`, `CustomDictationKey.stored` (tests set it through the `defaults` seam).
- Produces: `CompanionShortcutRecognizer.handle(_:keyCode:modifierFlags:at:)` unchanged in signature; for `.custom` with a non-modifier key, keyDown/keyUp of that key code drive the dictation state exactly like the modifier path; `var swallowsDictationKey: Bool { dictationKey == .custom && !(CustomDictationKey.stored?.isModifier ?? true) }`.

- [ ] **Step 1: Write the failing tests** (custom key F13 = 105)
  - `holdingF13DictatesAndReleasingEnds`: keyDown 105 at 0 → `[.dictationPressed]`; keyUp 105 at 1.0 → `[.dictationReleased(wasTap: false, keyWasPressedDuringHold: false)]`
  - `autorepeatIsOnePress`: keyDown 105 at 0, 0.1, 0.2 → only the first yields `.dictationPressed`
  - `tapThenTapIsATapTake`: down 0 / up 0.1 → `.dictationReleased(wasTap: true, …)`; second down/up within 0.45 s → `.dictationDoubleTapped` as for fn
  - `anotherKeyDuringTheHoldIsReported`: down 105, keyDown 0 (A), up 105 → released with `keyWasPressedDuringHold: true`
  - `controlJoiningMakesAnEdit`: down 105, flagsChanged with `.control` → `.dictationEditModifierJoined`
  - `escapeStillStops`: keyDown 53 during the hold → contains `.escapePressed`
  - `leftOptionCustomUsesTheModifierPath`: custom Left ⌥ (58) via flagsChanged with device bit 0x20 → `.dictationPressed`; ⌃⌥ talk with *right* ⌥ still talks
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement**: in `handle`, before the existing keyDown/keyUp handling, route the custom non-modifier key's events into the same held/tap bookkeeping the flagsChanged path uses (factor that bookkeeping into `private mutating func dictationKeyMoved(down: Bool, at: TimeInterval) -> [CompanionShortcutEvent]` and call it from both paths).
- [ ] **Step 4: Run the new tests and the whole existing `CompanionShortcutRecognizer*` suite; expect PASS** (presets must not change).
- [ ] **Step 5: Commit** `Mac: the recogniser understands a recorded dictation key`

### Task 3: Mac key watcher on its own thread, swallowing only the custom key

**Files:**
- Modify: `macos/OpenClicky/OpenClicky/GlobalPushToTalkShortcutMonitor.swift`
- Test: `macos/OpenClicky/OpenClickyTests/DictationKeySwallowTests.swift`

**Interfaces:**
- Produces: `struct DictationKeySwallow { static func shouldSwallow(eventType: CGEventType, keyCode: UInt16, swallowKeyCode: UInt16?, isLiveTyping: Bool) -> Bool }` (keyDown/keyUp of `swallowKeyCode` only, never live typing's own events; autorepeat swallowed too). The monitor keeps `swallowKeyCode` in an atomic (`Synchronization.Atomic<UInt32>`, 0 = none) set from the main actor whenever the dictation key changes.

- [ ] **Step 1: Failing tests** for `shouldSwallow`: F13 keyDown/keyUp → true; F13 flagsChanged → false; another key → false; live-typing event → false; `swallowKeyCode == nil` → false.
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement**: the tap and its run-loop source live on a dedicated `Thread` with its own `CFRunLoop` (name "OpenClicky key watcher", `.userInteractive`). `options` is `.defaultTap` when `swallowKeyCode != nil`, else `.listenOnly`; changing between them recreates the tap. The callback decides swallow with `shouldSwallow`, then hands the event's fields (type, key code, flags, uptime) to the main actor with `DispatchQueue.main.async` in order, where the recogniser runs as today. If `tapCreate` with `.defaultTap` returns nil, retry listen-only and publish `isSwallowUnavailable = true` for Task 4's notice. Keep `tapDisabledByTimeout` re-enable.
- [ ] **Step 4: Run all Mac tests; expect PASS.** Then live: install with `macos/OpenClicky/scripts/release.sh --no-notarize`, choose F13 via defaults (`defaults write org.openclicky.app dictationCustomKey …`), post F13 with Quartz (`CGEventCreateKeyboardEvent` keycode 105) and confirm a take starts and TextEdit (a test document) receives nothing; type 200 chars with Quartz into the test document and confirm all arrive.
- [ ] **Step 5: Commit** `Mac: the key watcher runs on its own thread and swallows only a recorded key`

### Task 4: Mac recording UI

**Files:**
- Create: `macos/OpenClicky/OpenClicky/Dictation/UI/RecordDictationKeySheet.swift`
- Modify: `Dictation/UI/SettingsKeyboardPage.swift` (picker), `Dictation/UI/KeyboardSketch.swift` ("Your key: F13"), `CHANGELOG.md`
- Test: `macos/OpenClicky/OpenClickyTests/RecordDictationKeyModelTests.swift`

**Interfaces:**
- Consumes: `CustomDictationKey.choice(forKeyCode:)`, the monitor's raw key stream (add `var onRawKeyDown: ((UInt16) -> Void)?` on `GlobalPushToTalkShortcutMonitor`, called on the main actor before the recogniser while recording).
- Produces: `@MainActor final class RecordDictationKeyModel: ObservableObject { @Published var message: String; func received(keyCode: UInt16) -> CustomDictationKeyChoice?; func timedOut() }`

- [ ] **Step 1: Failing tests**: refused key sets `message` to its reason and keeps recording; F13 returns `.key`; 63 returns `.preset(.fn)`; esc (53) cancels (returns nil and a `cancelled` flag); `timedOut()` sets the 10 s copy from Global Constraints.
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement** the model and a small sheet matching the Settings design; the picker gets a divider, "Record a key…" (or the recorded label + "Record a different key…"); the page subtitle and hint pill use `keycapLabel`; show the Accessibility notice when `isSwallowUnavailable`. CHANGELOG Mac bullet: "**Pick your own dictation key.** Settings → Dictation → Dictation key → *Record a key…*: press any F-key, Home/End-style key or right-hand modifier and hold it to dictate, for keyboards whose fn key never reaches the Mac."
- [ ] **Step 4: Run all Mac tests; PASS. Live**: open the island Settings, record F13 by Quartz key, screenshot the picker.
- [ ] **Step 5: Commit** `Mac: Record a key… in Settings`

### Task 5: Windows (whole half, one PR branch commit series)

**Files:**
- Modify: `windows/src/OpenClicky.Core/Shortcuts/DictationHotkey.cs`, `windows/src/OpenClicky.Core/Shortcuts/CompanionShortcutRecognizer.cs`, `windows/src/OpenClicky.Core/Dictation/DictationSettings.cs`, `windows/src/OpenClicky.Windows/Platform/GlobalKeyboardMonitor.cs`, `windows/src/OpenClicky.Windows/Companion/GlobalShortcutMonitor.cs`, `windows/src/OpenClicky.Core/Companion/CompanionManager.NoRightControl.cs`, `windows/src/OpenClicky.Core/Speech/RecordedVoice.cs`, the WPF Settings dictation page, `CHANGELOG.md`
- Create: `windows/src/OpenClicky.Core/Shortcuts/CustomDictationKey.cs`
- Test: `windows/tests/OpenClicky.Core.Tests/CustomDictationKeyTests.cs`, `…/CompanionShortcutRecognizerCustomKeyTests.cs`

**Interfaces:** mirror Tasks 1–4: `record CustomDictationKey(int VirtualKey, bool IsModifier, string Label)`, `CustomDictationKey.Choice(int vk)`, `DictationHotkey.Custom`. The monitor adds the custom VK to `swallowedKeys` only when it is not a modifier. Voice hint for Custom uses the generic recorded line; `NoRightControl` auto-switch does nothing when the key is Custom.

- [ ] **Step 1:** Failing tests mirroring Task 1 and Task 2's lists with Windows VKs (F13 = 0x7C; refused: 'A' 0x41, space 0x20, return 0x0D, tab 0x09, esc 0x1B, back 0x08, arrows 0x25–0x28, LWin 0x5B, RWin 0x5C, LMenu 0xA4, LShift 0xA0; presets RControl 0xA3, LControl 0xA2, RMenu 0xA5, RShift 0xA1, Capital 0x14 → preset).
- [ ] **Step 2:** `export PATH="$HOME/.dotnet:$PATH"; dotnet test windows/tests/OpenClicky.Core.Tests -c Release` → FAIL.
- [ ] **Step 3:** Implement; WPF recording dialog mirrors the Mac copy.
- [ ] **Step 4:** Tests PASS; `dotnet build windows/src/OpenClicky.Windows/OpenClicky.Windows.csproj -p:EnableWindowsTargeting=true` passes. Live on the PC (`ssh winpc`, GUI through `C:\oc-test\run-interactive.ps1`, screenshots with `shot.ps1`): build, run, record F13 with `SendInput`, confirm a take starts and Notepad gets nothing.
- [ ] **Step 5:** Commit `Windows: Record a key… for dictation`; CHANGELOG Windows bullet mirrors the Mac one.

### Task 6: Ship

- [ ] Push `feature/record-dictation-key`, open one PR (Mac + Windows), CI green, merge (authorised for today).
- [ ] Release waits for Prasanth (0.14.0, Mac + Windows on one tag).

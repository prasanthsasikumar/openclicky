# Record your own dictation key

2026-11-30. Mac and Windows.

## Why

On the Mac the dictation key is one of four fixed keys: fn, Right Option, Right Command, Right
Control (`macos/OpenClicky/OpenClicky/Dictation/DictationHotkey.swift`). Windows has five different
presets: Right Ctrl, Left Ctrl, Right Alt, Right Shift, Caps Lock
(`windows/src/OpenClicky.Core/Shortcuts/DictationHotkey.cs`); Caps Lock is already swallowed there. A user on a Gravastar external keyboard could not dictate at all. That keyboard
handles fn inside its own firmware, so macOS never sees it, and its right-hand keys may not send
the right-side modifier codes. Anyone whose keyboard can't produce one of the four keys is locked
out of the app's main feature.

## Goals

- In Settings → Dictation → *Dictation key*, a fifth choice, **Record a key…**, captures the next key
  pressed and makes it the dictation key.
- The recorded key behaves exactly like the built-in ones: hold to talk, tap to start and tap
  again to finish, ⌃ joining during a hold for edit, esc to stop, and the keyboard sketch or hint
  naming the key.
- A recorded non-modifier key (F5, F13, Caps Lock, Home…) does **only** dictation while it's the
  dictation key. It doesn't also type, change the volume or open Mission Control.
- The same choice on Windows (Mac + Windows ship together, per the "Windows is a constraint" decision).

## Non-goals

- Key combinations (⌥F5). One physical key only.
- Mouse buttons and handheld buttons (the handheld plugin has its own mapping).
- Changing the ⌃⌥ talk shortcut. It stays fixed.
- Linux.

## Anti-goals (failure even if it "works")

- Typing on the Mac freezes or drops keys because our key handler stalled. The active tap must
  never be what makes the Mac's keyboard unreliable.
- A key gets recorded that breaks normal typing (letters, digits, space, return, tab, esc,
  backspace, arrows). Those are refused when recording.
- The person can get stuck: if the recorded key stops arriving (keyboard unplugged), they must
  still be able to reach Settings and switch back (the island and menu stay reachable by pointer).
- A new permission prompt. Accessibility, which the app already needs, covers an active tap.

## Approaches considered

1. **Any modifier only** (left or right ⌥ ⌘ ⌃ ⇧). Fits the current flagsChanged recogniser and the
   listen-only tap, small. Rejected: left modifiers collide with everyday shortcuts, and it can't
   offer the F-key that suits keyboards like the Gravastar.
2. **Any allowed key, swallowed (chosen by Prasanth).** Modifiers plus F1–F20, Caps Lock, and
   navigation and keypad keys. The Mac tap becomes able to drop events, for that one key only. The
   Windows hook already swallows keys (`GlobalKeyboardMonitor.swallowedKeys`), so Windows is mostly
   recogniser and settings work.

## Design

### The key model (both platforms)

`DictationHotkey` stays for the four presets. A new stored value, **custom key**, holds:
platform key code (Mac virtual key code / Windows VK + extended bit), whether it is a modifier
(and its flag mask and device bit on the Mac), and a display label captured at record time
(e.g. "F13", "Caps Lock", "Left ⌥"). Settings store the preset id or `custom` plus the custom key.
Old settings load unchanged.

### Recording

- Choosing **Record a key…** shows a small sheet: "Press the key you want to hold to dictate. Esc
  cancels." The recording sheet takes the very next key down from the global tap (not the window),
  so keys that never reach a window, like F-keys mapped to system actions, still record.
- Refused keys (above) show why, inline, and keep listening.
- If the key arrives as fn (63) or one of the presets, the preset is selected instead.
- If no key arrives within 10 s, the sheet says "Nothing came through from your keyboard. Some
  keyboards keep fn and media keys to themselves; try an F-key or a key on the right of the space
  bar."

### Mac capture

- **The tap moves to its own thread** (my call, from the builder check): today its run-loop source
  is on the main run loop, and an active tap there would make every keystroke on the Mac wait for
  the main thread. A dedicated thread with its own run loop owns the tap; the swallow decision reads
  one atomic key code; events are forwarded to the main-actor recogniser asynchronously, in order
  (as Windows already does).
- `GlobalPushToTalkShortcutMonitor` creates the tap with `.defaultTap` instead of `.listenOnly`
  **only while a custom non-modifier key is selected**. Presets keep today's listen-only tap
  unchanged, so nothing about the default setup changes.
- In the callback, for keyDown/keyUp whose key code equals the custom key: return `nil` (swallow)
  and feed the recogniser as press/release. Autorepeat keyDowns (`keyboardEventAutorepeat`) are
  swallowed and ignored. Every other event passes through untouched, and the decision is a single
  integer compare with no allocation or locks.
- Media-style F-keys arrive as `NSSystemDefined` events, not keyDown. Recording reads the key code
  that actually arrives; if a press only ever produces a system-defined event, recording says so
  and asks for another key (v1 does not swallow system-defined events).
- Caps Lock is **refused on the Mac in v1** (my call): macOS sends one flagsChanged per toggle with
  no release, so hold-to-talk can't work. The recording sheet says so and suggests an F-key.
- Safety: `tapDisabledByTimeout` re-enables the tap (exists). If the tap can't be created as
  active (Accessibility missing), fall back to listen-only and show "Your key also does its usual
  job until OpenClicky has Accessibility".
- Live typing's own events (`liveTypingEventMarker`) are never swallowed.

### Which keys can be recorded (my call)

- Mac: F1–F20, Home/End/Page Up/Page Down/Help/Forward Delete, keypad keys except Enter,
  Right Shift, Left Option. Refused: letters, digits, punctuation, space, return, tab, esc,
  backspace, arrows, Caps Lock, both ⌃ (talk, edit and ⌃⌃ use them), Left ⌘ and Left ⇧ (constant
  shortcut and typing use).
- Windows: F1–F24, Insert/Home/End/Page Up/Page Down/Pause/Scroll Lock, Right Shift, Right Alt,
  plus today's presets. Refused: the same typing keys, both Win keys, and Left Alt and Left Shift.
- Modifiers are never swallowed on either platform; only non-modifier keys are.
- On Windows the swallow table is indexed by VK only, so a recorded navigation key also swallows
  its keypad twin. Accepted for v1 and noted in the hint ("also the keypad's Home").

### Recogniser

`CompanionShortcutRecognizer` gains a key-down/key-up path for a non-modifier dictation key that
produces the same events (`dictationPressed`, release, tap timing, `keyEventDuringDictationHold`)
as the modifier path. Other keys pressed during a hold keep today's behaviour. For a custom
*modifier* key the existing flagsChanged path is used with the recorded key code and flag mask.

### Windows

`DictationHotkey` gains the same custom value. `GlobalKeyboardMonitor.swallowedKeys` gets the
custom VK while it is selected, and the Windows recogniser gets the same non-modifier path.
Recording UI in the WPF Settings page mirrors the Mac's. The spoken hint for a custom key uses a
generic recorded line ("hold your dictation key") since there's no clip per key (my call), and the
Right Ctrl auto-switch in `CompanionManager.NoRightControl.cs` stands down when a custom key is set. The Windows half can be a follow-up PR
in the same release, done by us or Wei, but it ships in the same release as the Mac half.

### UI text

The picker gains a divider and "Record a key…"; once recorded, the picker shows the key's label
("F13") as the selected item plus "Record a different key…". The page subtitle ("Hold fn, speak…")
and the hint pill use the label. The keyboard sketch highlights nothing for a custom key and says
"Your key: F13".

## Testing

- Unit: recogniser tables for a non-modifier key (hold, tap-tap, autorepeat, other key during hold,
  ⌃ joining, esc), custom modifier keys, refused keys, settings migration.
- Live (Mac): F13 via the hardware keyboard, F5, Caps Lock, Left ⌥; an external keyboard if one is
  handy; type rapidly in TextEdit with the active tap on and confirm nothing lags or drops
  (use a test document, never the user's).
- Windows: unit tests in OpenClicky.Core.Tests; live check by Wei or on Prasanth's PC.

## Left to the builder

File layout, names, exact copy, the recording sheet's look (match the Settings design), and
whether the Windows half lands as one PR or two.

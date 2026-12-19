# Local fast lane: simple requests decided on the computer

Date: 2026-12-20. Status: draft for approval.

## Why

Most of what people say to OpenClicky is "open this, search that, minimise everything": one of a
fixed set of actions applied to a name. Today every one of those goes to the cloud. On fast voice,
the audio and a screenshot go to OpenAI Realtime, which transcribes the request, decides on a tool
call and speaks. The median time from releasing the key to the action being done is 1.8 s, with a
p90 of 4.2 s (app.log, Oct–Dec 2026). Each request also spends the person's key or account credits
and sends their screen out for something that needed neither.

Prasanth's 215 fast-voice requests since October, replayed through a one-hour regex prototype on
2026-12-20, broke down like this:

- 24 % plain actions (minimise all, bring windows back, search for X, check my email, play a song,
  scroll)
- 9 % clicks on something on screen ("send this email" ×5, "click the first link", "click Accept
  all")
- 11 % small talk or yes/no
- 47 % real questions
- 8 % noise

So roughly 40–45 % never needed the cloud. One user, many test sessions; real users will differ.

**What he asked for:**
- On recent Macs, use the Mac's own AI model to decide.
- On older (Intel) Macs, use a plain local mapping.
- Design so Windows can reuse the same mapping later, then add Windows-specific parts of its own.

## Who it serves (read this first)

`AccountCapabilities` decides who has which lane:

- **Free accounts** ("normal people", the large majority):
  - Have **no fast voice**: realtime is own-key only.
  - Use the **⌃⌥ lane**. Apple's on-device speech hears them (`hearsOnDevice`), and the cloud
    answers.
  - For them the words are already on the Mac at key release, and today every request still waits
    for the pre-send pause and a cloud round trip.
  - **This is the main audience of the local lane, and the ⌃⌥ lane is built first.**
- **Signed out:** offline dictation only today. The local lane can give them simple commands with no
  account and no network, because the words are heard on the Mac and the actions are local. My call:
  allow it.
- **Own keys** (OpenAI or Gemini), a small minority: get fast voice, which is built second. Their
  voice already streams to the vendor while the key is held. The local lane stops the reply and the
  charge on a hit; the audio has still gone up. Decided 2026-12-20: keep streaming, so questions are
  never slower.

## Goals

1. A plain action said on fast voice or on the ⌃⌥ lane is done **without any cloud request** when
   the local lane recognises it.
2. Speed target, measured with `scripts/measure-actions.sh`:
   - matched by the mapping: key release → action done **p50 ≤ 0.6 s**
   - via Apple's model: **p50 ≤ 1.4 s**
   - Today's fast voice is 1.8 s.
3. Works on **every Mac** OpenClicky supports, as a mapping-only tier on Intel and on Macs without
   Apple Intelligence.
4. The action vocabulary (phrasings, synonyms, site and folder names, rules) lives in **one data
   file** that the Windows client can load later.
5. On Macs that have it (macOS 27 Foundation Models with image input), "click the first link" or
   "send this email" can be found on screen **locally**.

## Non-goals (this round)

- **Windows.** Only the shared data file is designed for it. The C# port and any Windows-specific
  model (Phi Silica / Foundry Local) are later work.
- A downloaded tiny model such as FunctionGemma. We revisit it only if the misses log shows the
  mapping leaves a lot on the table.
- **Hands-free mode.** There the vendor replies on its own when speech ends
  (`respondsWithoutRequest`), so there is no moment to cut in before the reply. Push-to-talk and the
  ⌃⌥ lane only.
- New actions. The local lane uses the existing `MacAction` set (open_app, open_url, open_folder,
  reveal_in_finder, create_folder, web_search, set_volume, media_control, play_music,
  minimize_all, restore_windows, scroll, stop_scrolling, switch_tab, check_email, draft_email,
  find_files, find_on_page, press_key, type_text). "~500 things" means these kinds times their
  targets: installed apps, sites, folders.
- Answering questions locally.

## Anti-goals (a failure even if it works)

- **A wrong action done quickly is worse than a right one done slowly.** When unsure, go to the
  cloud. A miss costs today's latency; a false hit costs trust.
- **Never slower than today for real questions.** A question that goes to the cloud may wait at
  most **0.15 s** longer on a mapping-only Mac, and **0.9 s** longer on an Apple-model Mac. The
  0.9 s applies only when the word check says the request looks like a command.
- Nothing that commits (send, delete, buy, the send button) runs without the existing spoken yes.
  The local lane reuses the confirmation path that fast voice already has.
- No new network calls.
- Logging: the local lane writes the same "you said" line that fast voice writes today, because a
  local hit skips the cloud transcription that used to produce it. Decided 2026-12-20; it keeps the
  misses log useful.

## Constraints found in the code

- **Order of work:** ⌃⌥ lane (everyone) first, fast voice (own keys) second.
- **Fast voice cut-in point:** `RealtimeVoiceClient`, push-to-talk release (around line 977). It
  checks the audio length, attaches the screen, sends `input_audio_buffer.commit`, then
  `requestTurnResponse()`.
  - A local hit must happen **before** the screen is attached and before the commit.
  - On a hit, send `input_audio_buffer.clear`, so the audio is dropped and no reply is requested.
- **The conversation must still know what happened.** Otherwise the next "now bring it back" makes
  no sense to the Realtime model. Add a short assistant note with `conversation.item.create`, the
  same pattern Draw Stage uses (`DrawStageLesson.fastVoiceNote`).
- **The ⌃⌥ lane** already has a local rung (`LocalAsk/`): a word gate, then Apple's model filling a
  `@Generable` intent with 8 kinds, then `LocalAskIntentMapper`, then `MacAction.parse`. It runs
  inside the pre-send pause. Its gate skipped 84 of ~90 requests. The new lane **replaces its front
  end** and keeps its mapper and safety checks.
- **Local transcription:**
  - Parakeet (sherpa-onnx, runs on Intel CPUs) is an optional ~600 MB download
    (`ParakeetDictation.isInstalled`).
  - It unloads after 180 s idle, and a cold start took 1.9 s in the log.
  - Apple's on-device speech recognition (SpeechAnalyzer, macOS 26+) streams while the key is
    held, so the words are ready at release.
  - The fast voice audio is already captured as 16-bit PCM for Realtime, so the same buffer can be
    transcribed locally.
- **Apple's model:** ~0.9 s per decision warm on an M2 Pro. 8,192-token context. Image input and
  `OCRTool` arrive with macOS 27. Apple Silicon + Apple Intelligence only.
- **Spoken outcome:** each `MacAction` outcome already has `spokenSentence`, which the ⌃⌥ lane
  speaks through `makeAnswerSpeaker`.
- Every outcome goes through `MacAction.parse` and `MacActionRunner`, so typed-argument validation
  stays the last word.

## Approaches considered

- **A. Ladder: mapping, then Apple's model, then the cloud.** *Chosen.* Fastest for exactly the
  requests counted. Keeps them off the cloud. Mapping-only Macs still get most of the gain. Weak
  spot: a command-looking question waits up to 0.9 s for Apple's model on new Macs, bounded by the
  word check.
- **B. Apple's model decides everything on new Macs.** Every simple request pays ~0.9 s instead of
  ~10 ms, and every question pays 0.9 s. Slower at the thing we want fast.
- **C. Race the cloud and the local lane.** Never slower than today, but the voice and screenshot
  still go out every time, so cost and privacy don't improve, and cancelling an in-flight reply is
  fragile.

Prasanth picked A on 2026-12-20.

## Design

### The ladder

On push-to-talk release (fast voice) or ⌃⌥ release:

0. **Words.** Get the local transcript (see Transcription). With no local transcript within the
   budget, go straight to the cloud, exactly as today.
1. **Mapping** (`LocalCommandMatcher`, pure Swift, every Mac, target < 20 ms).
   - Normalise the text: strip fillers and politeness ("hey, can you, please, okay"), then lowercase.
   - Match it against the vocabulary file's patterns.
   - Resolve names: apps through `InstalledAppResolver`, sites and folders through the file's lists.
   - Validate through `MacAction.parse`.
   - The result is one of:
     - **hit** (tool and arguments, high confidence)
     - **screen** (needs something located on screen: "click the first link")
     - **chit-chat** (thanks/bye/yes/no outside a pending confirmation)
     - **miss**
2. **Apple's model**, only on a miss whose text passes the command word check, on Macs where
   `LocalAskModelAvailability` says it exists.
   - Generalise the existing `@Generable` intent from 8 kinds to the whole `MacAction` set.
   - Do not list 500 targets in the prompt. The matcher passes the ~20 likeliest candidates (fuzzy
     name matches) as context.
   - Keep `needsCloud` as a first-class answer and keep the existing mapper's refusals (pronouns,
     unnamed things, two requests at once).
3. **Local pointing**, for **screen** results on macOS 27 with the model available.
   - First ask Accessibility for an element whose title matches. This is exact and fast for named
     buttons like "Send" or "Accept all".
   - If that finds nothing, take a screenshot and ask Apple's model, with image input and
     `OCRTool`, for the target's box. "First link" and "second video" need the picture.
   - The click goes through the existing click path, including the spoken yes for anything that
     commits.
   - Without the model, screen results go to the cloud as today.
4. **Cloud.** Unchanged from today.

### What happens on a hit

- **Fast voice:**
  - Clear the input buffer.
  - Do the action through `MacActionRunner`.
  - Speak `spokenSentence`, or for silent actions (minimise, restore, scroll) give a short sound and
    an island caption with no voice. My call: a spoken "Done" after every minimise is slower and
    adds nothing.
  - Add a short assistant note to the Realtime conversation ("I minimised all windows locally.") so
    follow-ups make sense.
  - The Realtime socket stays as it is.
- **⌃⌥ lane:** the same, inside the existing local rung path. The pre-send pause and screenshot
  never happen, as today.
- **Chit-chat:** "thanks, that's all" ends the turn with a short local reply. "Yes" / "no" while a
  confirmation is pending go to that confirmation, which already exists. Anything else that only
  looks like chit-chat goes to the cloud.
- The island shows "this Mac" as the ⌃⌥ rung does today.

### Transcription

- **⌃⌥ lane:** use the words the person's chosen dictation engine already produced. For free
  accounts that is Apple on-device. Own-key users may have a cloud engine, which is accepted.
- **Fast voice:**

A small `LocalTranscriber` with three backends, tried in order:

1. **Apple on-device speech** (SpeechAnalyzer), streaming while the key is held. Ready at release.
2. **Parakeet**, when installed. During a fast voice session, keep it warm. My call: load it when
   the Realtime connection opens and unload with it, rather than after 180 s idle. Its memory cost
   is the price.
3. **None.** The local lane is skipped, and the island never waits on it.

- macOS 14/15: on-device `SFSpeechRecognizer` stands in for SpeechAnalyzer.
- Speech Recognition permission: asked the first time fast voice is used on a Mac that needs it.
  Approved 2026-12-20.
- The fast voice audio is already in the client's buffer, so no second microphone is needed. Which
backend wins on each kind of Mac is decided by measurement in step 1 of the plan, not here.

### The vocabulary file

- `shared/fast-lane/vocabulary.json`, plain data, versioned, read by the Mac now and by Windows
  later. It holds:
  - per action: trigger phrasings with slots ("open {app}", "minimi[sz]e (all|everything)",
    "search (for)? {query} (on {site})?")
  - filler words
  - synonyms ("bring back" means restore)
  - closed lists for sites and folders
  - phrases that must never match locally (pronouns, "and then", question openers)
- Platform-specific actions are marked per platform. Windows adds its own entries later without
  forking the file.
- **Tested from real phrasings:** a fixture of anonymised utterances, each with its expected result
  (hit / screen / chit-chat / miss, plus tool and arguments), runs in CI. It starts from the replay
  set. Prasanth's own words stay out of the repo unless he says otherwise; the fixture uses
  paraphrases.

### Safety

- Every hit goes through `MacAction.parse`, which already enforces closed enums, length limits and
  no control characters.
- **Confidence rule for the mapping:** a hit needs the whole utterance accounted for (trigger, slot,
  fillers). Leftover words such as "and", "then" or a second verb mean a miss. That is how "open
  Spotify and play the next song" goes to the cloud or to Apple's model instead of half-done.
- Settings → Clicky "Simple requests stay on this Mac" (exists, on by default) switches the whole
  local lane off.

### Logging and measurement

- `local lane:` lines: tier reached, outcome, milliseconds per stage.
- Plus the `talk: you said:` line for a local hit, as fast voice already logs it.
- Misses that the cloud then turned into a `mac action` are counted as "local miss, cloud acted",
  so the vocabulary can be improved from the log.
- `scripts/measure-actions.sh` gains a `local-lane:` mode.

## Decided by Prasanth

- Approach A (ladder).
- Log the words of a local hit, the same as today.
- One Speech Recognition prompt at first fast voice use is fine.
- Fast voice keeps streaming while the key is held (own-key users only).
- New Macs use the Mac's own AI model; older Macs use the plain mapping.
- Windows reuses the mapping later and gets its own platform-specific parts after.

## My calls (correct any)

- The ⌃⌥ lane first, fast voice second. Signed-out people get local simple commands too.
- Committing clicks ("send this email") on fast voice get a **local yes**: the Mac speaks "Send
  it?", a pending local action waits, a local transcript is checked with the existing `hasYes`,
  then the click.
- The ⌃⌥ lane keeps the rule that it never presses Send (commit 8e0e066). It can point or do
  clicks that don't commit.
- The ⌃⌥ rung keeps rewrites on Apple's model and its existing budget (up to 2.0 s inside the
  pause).
- Fast voice local lane on the OpenAI dialect first. Gemini push-to-talk skips the local lane until
  its dialect handles a cleared turn (`activityEnd`).
- The "Simple requests stay on this Mac" switch works on mapping-only Macs too, and covers fast
  voice.

- No FunctionGemma in this round.
- Push-to-talk and ⌃⌥ only; hands-free later.
- Silent actions get a sound and a caption, not a voice.
- Parakeet stays warm for the length of a fast voice session.
- Accessibility lookup before the vision model for local pointing.
- Budgets: 0.15 s extra at most for questions on mapping-only Macs, 0.9 s on Apple-model Macs.

## Left to the builder

- Matcher internals (regex vs a small grammar), as long as the vocabulary file stays plain data.
- How candidates are chosen for the model prompt.
- Which transcription backend wins on which Mac, by measurement.
- Exact island and caption copy, following existing patterns.

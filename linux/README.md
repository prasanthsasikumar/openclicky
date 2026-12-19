# OpenClicky for Linux

- **Dictate:** hold **left ctrl** (where fn is on a Mac), speak, let go: your words are typed where
  your cursor is, written the way the Mac app writes them (fillers out, spoken numbers as digits,
  your dictionary and spoken shortcuts, sentence case, and the model clean-up in the app's style).
  A small orb at the bottom of the screen shows each step.
- **Ask:** tap **left ctrl twice** and type, or hold **left ctrl + left alt** and say it. The orange
  pointer answers in a caption (and out loud) and flies to what it is talking about; a how-to is
  guided **one step at a time**. Quick actions ("open firefox", "make a folder…") happen at once;
  bigger tasks go to the **agent** (a Codex thread through the `openclicky` CLI) when it is installed.
- **Hey Clicky** (left ctrl + shift: "make it formal" rewrites the selection), words **typed as you
  speak** on a streaming engine, and **"rephrase this" written in place** (with Read text boxes on).
- **Fast voice** (OpenAI Realtime) and **hands-free**, the pointer flying to each step as it is said.
- **Your words:** a searchable history you can ask questions of, the dictionary, spoken shortcuts
  and the styles editor.
- **The island** at the top of the screen with its plugins; a choice of **voices**.
- **First-run setup, a welcome tour, the main window with Settings, a free account by email,
  updates, the tray icon.**
- **X11 and Wayland** (GNOME, KDE, Sway, Hyprland).

The user guide, with pictures, is [docs/linux.md](../docs/linux.md). This page is for building,
testing and reviewing it.

## Needs

- Python 3.10+, GTK 3 bindings and a recorder, from your distribution (no cairo bridge needed);
  on Wayland, GStreamer's PipeWire source for the screen (stock on Ubuntu and Fedora desktops):
  - Debian/Ubuntu: `sudo apt install python3-venv python3-gi gir1.2-gtk-3.0 pulseaudio-utils gstreamer1.0-pipewire gir1.2-gstreamer-1.0`
  - Fedora: `sudo dnf install python3-gobject gtk3 pulseaudio-utils pipewire-gstreamer`
- On **Wayland**: XWayland (on by default), and the keyboard rule (`inputaccess.py`: a udev rule).
  The `.deb` carries it and `install.sh` installs it; only a copy run from a checkout asks for it in
  the setup (`pkexec`).
- The speech engine (sherpa-onnx) is not a distribution package: a virtualenv copy has it in its
  virtualenv, a `.deb` copy installs it by itself into `~/.local/share/openclicky/engine` (`engine.py`).
- Keys or an account, set in the setup or **Settings**. They are saved in `~/.openclicky/shell.json`,
  the file the Mac app and the CLI read, and every other key in it is left alone:
  - dictation: the **offline engine** (Parakeet, downloaded in Settings), an **OpenAI key**, or the account
  - answers: the source picked in Settings → Clicky, else the first that works: an **Anthropic**,
    **OpenRouter**, **OpenAI**, **Gemini**, **xAI**, **Mistral** or **Groq** key, then **another
    provider or your own computer** (see "Local models" below), the **Claude Code** or **Codex** plan
    (when switched on), else the account
- Optional: `tesseract` (sharper pointing on fast voice), `spd-say` (this computer's voice).

## Local models (Ollama, llama.cpp, LM Studio)

OpenClicky can ask anything that speaks OpenAI's chat format (`/chat/completions`): Ollama, LM Studio,
llama.cpp's `llama-server`, Requesty, a company gateway. With a model on this computer, a
question and the picture of your screen that goes with it stay on it.

Set it in **Settings → Keys & Plans → Another provider or your own computer**, or in
`~/.openclicky/shell.json`:

| Field | What it is |
|---|---|
| `customOpenAIUrl` | The address. `http://localhost:11434/v1` for Ollama, `http://localhost:1234/v1` for LM Studio, `http://localhost:8080/v1` for `llama-server`. |
| `answerModels.customOpenAI` | Optional: the model's name, as the provider calls it. Left out, OpenClicky asks the address which models it has (`/models`) and takes the first whose name says it can see images (llava, vision, gemma3, moondream and the like), else the first. |
| `customOpenAIKey` | A key, only if the provider asks for one. Ollama, LM Studio and llama.cpp do not. |

For Ollama (`ollama pull llama3.2-vision` first), the address is enough:

```json
{
  "customOpenAIUrl": "http://localhost:11434/v1"
}
```

To name the model yourself, add `"answerModels": { "customOpenAI": "llama3.2-vision" }`.

- **The model must be able to see images.** Every question comes with a picture of your screen; a
  text-only model cannot answer about it.
- The address may be short: `localhost:11434` means `http://localhost:11434/v1/chat/completions`.
  Plain `http` works only for a computer on your network (localhost, a `.local` name, a private
  address); anything else needs `https`.
- With no model named, OpenClicky reads the list before each question. If the list is empty or cannot
  be read, it says so and asks you to name a model.
- "Automatic" tries this source after your own keys and before the Claude Code and Codex plans and
  the account. To use it even when a key is set, pick **Your OpenAI-compatible server** in Settings →
  Clicky → Answers come from (`"answerSource": "customOpenAI"`).
- Many local models refuse tool definitions. When one does, the question is asked once more without
  them: you get the answer, but not the quick actions (open an app, the volume) for that question.
- If nothing answers at the address, OpenClicky says so: check that the app (for example Ollama) is
  running. **Test** beside "Answers come from" asks the model about a red square.
- Dictation, fast voice and the clean-up of dictated words do not use this source.

## Run

```bash
sh install.sh                                    # for using it: the .deb where apt is there, else ~/.local/openclicky; then the setup
sh packaging/build-deb.sh                        # only the package: dist/openclicky_<version>_all.deb
# or, for working on it:
python3 -m venv --system-site-packages .venv     # system site packages: GTK comes from the distro
.venv/bin/pip install -U pip                     # Ubuntu 22.04's pip cannot install this in place
.venv/bin/pip install -e '.[test,offline]'
.venv/bin/openclicky-linux --check               # what it found: session, permission, recorder, routes
.venv/bin/openclicky-linux                       # setup on the first run; `setup` opens it again
```

Use the distribution's Python (`/usr/bin/python3`), not a conda or pyenv one: GTK comes with it.

## Tests

```bash
.venv/bin/python -m pytest
```

The X11 tests start their own Xvfb display (install `xvfb`; without root, `apt-get download xvfb
libxfont2 xserver-common` and `dpkg -x` work too), so no keystroke reaches your desktop; they are
skipped without it. They run the real app wiring end to end with XTEST pressing keys: a take lands
in a GTK text box; left ctrl twice opens the ask box, a typed question goes out with a real
screenshot to a stand-in model, and the pointer lands on the button it named; a guide moves on only
when the test clicks where the pointer points; Settings saves into shell.json; the first-run setup
walks every page and installs the launcher; the Words window searches the history and writes the
dictionary the Mac's way. **Wayland mode** runs on Xvfb too: kernel key events come through a pipe
standing in for `/dev/input`, the paste is shift+insert, and a stand-in compositor takes up the
clipboard as mutter does (and one that never does, to prove nothing stale is ever pasted).
`OPENCLICKY_SCREENSHOT_DIR=<folder>` keeps screenshots of each scenario.

`OPENCLICKY_LIVE=1` adds the tests that spend a real key (about six requests, all about test
windows on the private display). With the offline models downloaded, the real-engine tests run too.

## How it is put together

| File | Purpose |
|---|---|
| `__main__.py` | Start: one instance (`instance.py`), the session (`session.py`), Wayland's permission and virtual keyboard, the setup on the first run, then `wire_up` joins every part on the GTK main loop. `--check`, `settings`, `setup [--remove]`. |
| `session.py` | X11 or Wayland, and which part does what in each (the table in its docstring); the windows' name and class. |
| `x11.py` | X11: the window in front (`_NET_ACTIVE_WINDOW`, `WM_CLASS`), the paste keystroke (XTEST), the listen-only key and click watcher (RECORD), window shapes (SHAPE). |
| `evdev.py` | Wayland: keys, clicks and "the mouse moved" from `/dev/input`, pure Python (struct + ioctl), listen-only, hot-plug; the X11 watcher's callbacks. |
| `uinput.py` | Wayland: OpenClicky's virtual keyboard and its shift+insert. |
| `style.py`, `assets/` | The look every window shares, from the Mac's tokens (`DesignSystem.swift`): one stylesheet, see-through windows where the desktop composites, the pointer and mark as SVG, the app icon. |
| `engine.py` | Where the speech engine (sherpa-onnx) is installed and how the app and its helpers find it: the copy's own virtualenv, or `~/.local/share/openclicky/engine` for the `.deb`. |
| `packaging/build-deb.sh` | Builds `dist/openclicky_<version>_all.deb`: the package under `/usr/lib/python3/dist-packages`, the launcher, icons, dependencies and the udev rule. |
| `inputaccess.py` | Wayland's one-time permission: the udev rule (`uaccess` on keyboards, mice and `/dev/uinput`), through `pkexec`; `remove`. |
| `x_selection.py` | Wayland: the clipboard and primary selection owned through XWayland, so the paste waits until the compositor has taken the words up (sent earlier, an app pasted the clipboard from before). |
| `screencast.py` | Wayland: a question's picture through the ScreenCast portal, asked once (restore token), then about 0.1 s each, every monitor its own stream (GStreamer `pipewiresrc`). |
| `portal.py` | Wayland fallbacks: `grim` on wlroots, the Screenshot portal elsewhere (GNOME asks every time; kept from leaving files behind). |
| `screen.py` | The pictures: one per monitor, the one with the mouse (Wayland: the main monitor) first, each at most 1280 px and 1.15 MP, with its scale and place on the desktop. |
| `companion.py` | Asking, one question at a time: the ask box, the pause before the screen is sent, the picture (on Wayland taken off the main thread), the answer as it streams (the pointer flies once the tag is in, the caption grows, the voice starts on the first sentence), [UNSURE], the mouse's place and close-up, the prompt guard, the agent's progress; guided steps and the wrong-click check. Reaches the desktop only through `AskHost` and `PointerSurface`. |
| `ask_lane.py` | The Mac's `AskLaneControl`, `AskPointerContext`, `GuidedStepClickCheck` and `SystemPromptGuard`: the numbers and sentences, pure. |
| `answers.py` | Every answer source (Anthropic, OpenRouter, OpenAI, Gemini, xAI, Mistral, Groq, another provider or this computer at an address the person gives, the Claude Code and Codex plans, the account): the order, the requests, the address typed turned into the chat completions address, the streams (SSE), the plans' CLIs and `[ACTION:]` lines, the Test buttons' check. |
| `writing.py`, `accessibility.py` | "Rephrase this" written in place (the Mac's `WriteInPlace`), and what AT-SPI says about the focused text box (when the desktop's accessibility is on): focus followed from its events, short timeouts. |
| `skills.py` | App-teaching skills (`app-skills/`, shipped through the `app_skills` link) matched to the window in front, and the person's skill library; the prompt block with its budgets. |
| `realtime.py`, `grounding.py`, `websocket.py` | Fast voice (OpenAI Realtime): push to talk, hands-free, typed turns, its tools; `point_at` snapped to the element's text (Tesseract) or found by Claude; a standard-library WebSocket client. |
| `lanes.py` | Which lane a question goes down (the Mac's two-tier routing): the agent through the CLI's gate, else the ask lane, offering the quick actions where the agent does not run. |
| `ask.py` | The question + pictures to a model (own Anthropic key → Messages; OpenRouter; OpenAI; account → backend `POST /chat`), with tools; the Mac's ask prompt. |
| `actions.py` | The quick actions (the Mac's `MacActions`): open an app, a site, make or show a folder, volume, media; typed arguments only. |
| `agent.py` | The `openclicky` CLI: the gate, a Codex run with `--events`, resumed threads, cancel; the Mac's environment for it. |
| `guided.py` | Step by step guidance: the [NEXT] marker, which click or key finishes a step, the settle times. |
| `pointing.py` | The `[POINT:x,y:label:screenN]` tag, monitors mouse first, the flight's arc. |
| `pointer_view.py` | The pointer and its caption: two popup windows, click-through, sized before they show; follows the mouse on X11, rests at the top centre on Wayland and steps aside when the mouse moves. |
| `presence.py` | When the following pointer shows (X11): always, while moving, after a shake, while answering. |
| `controller.py` | One take at a time (idle → listening → finishing): the formatting and clean-up off the main thread, the paste, the history. Reaches the desktop only through `DictationHost`. |
| `gestures.py` | Hold, tap, double tap, esc and "a shortcut, not a take" from raw key downs and ups, with the Mac's timings. |
| `recorder.py` | 16 kHz mono PCM from `parecord` (30 ms fragments: at its default a short take came back empty) or `arecord`; the microphones; loudness. |
| `transcriber.py`, `offline.py`, `offline_helper.py`, `streaming.py` | The dictation engine: offline Parakeet (a helper process), own OpenAI key, Sarvam, the account, or AssemblyAI streaming while the key is held. |
| `live_typing.py` | Live typing (the Mac's `LiveTyping`): which words have settled, each phrase's formatting, the final transcript lined up against what was typed; X11 types through XTEST (`x11.LiveKeyboard`, any character), Wayland through the virtual keyboard and the layout's keymap. |
| `languages.py` | The languages, the region and the script. |
| `earcons.py`, `clipboard_history.py` | The tones around a take; the opt-in clipboard history. |
| `formatter.py`, `spoken_numbers.py`, `polish.py` | The Mac's `TakeFormatter` (local pass and the model pass's checks), `SpokenNumbers`, and the polishers (OpenAI, Claude Haiku, OpenRouter, the backend's `/v1/polish`) under a 3 s limit. |
| `space.py` | Styles by app (Mac bundle ids and Linux window classes), the dictionary and spoken shortcuts: `~/.openclicky/dictation`. |
| `history.py` | The takes in SQLite, the Mac's `TakeStore` schema. |
| `voice.py`, `voice_helper.py`, `speech_voices.py` | Spoken answers, a sentence at a time, in Kokoro's voice, a cloud voice (OpenAI, ElevenLabs, Google, Gemini, Polly with SigV4, Sarvam, the account) decoded by GStreamer, or speech-dispatcher; a failing voice hands over to the next; played with `paplay`, else `pw-play` or `aplay`, a player that fails passed over (Ubuntu 22.04 has `pw-play` but no PipeWire speakers); muted speakers said once; the Mac's recorded notices (`recorded_voice` links to its `RecordedVoice`). |
| `accounts.py`, `account_form.py` | The free account by email and 6-digit code, the session's refresh, sign out; the form the setup and Settings share. |
| `onboarding.py`, `tour.py`, `auto_download.py`, `updater.py` | The first-run setup window (a guest account when nothing else answers); the welcome and Settings tours; the models downloading by themselves; updates from GitHub Releases. |
| `island.py`, `island_plugins.py`, `result_card.py`, `farewell.py` | The island (handle, peek, busy strip, panel, side drawers, glass) and its plugins (system, MPRIS, coding agents with Claude's limits, shelf); the agent's result card; the line on quitting. |
| `windows.py`, `words_window.py`, `desktop.py` | The ask box, the main window (sidebar pages, search, keyboard sketch), the tray icon; Your words and How it writes (history, ask your takes, styles editor); the paste and the orb. |
| `config.py`, `preferences.py`, `applog.py`, `autostart.py`, `instance.py` | shell.json; the app's own state; the log; start at login and the applications menu; one instance. |

## For reviewers

**CI:** a `linux-client` job in `.github/workflows/test.yml` runs these tests on every pull request
(Ubuntu 24.04, GTK from apt, Xvfb), and `.github/workflows/linux-release.yml` attaches the Linux
package to a release when the maintainer runs it by hand.

**Where each piece comes from.** Most of the logic is a port of a Mac file, kept close to it on
purpose (the same names, numbers and sentences) so the two can be compared side by side and fixed
together:

| Linux | Mac counterpart | Kept the same |
|---|---|---|
| `controller.py` | `Dictation/DictationTakeController.swift` | take ids, hold/tap/double tap/esc, "a shortcut, not a take", the orb's sentences |
| `gestures.py` | `CompanionShortcutRecognizer.swift` | the 350 ms tap and 450 ms double-tap windows; left ctrl ×2 is ⌃ ×2, left ctrl held is fn, + left alt is ⌃⌥ |
| `formatter.py`, `spoken_numbers.py` | `Dictation/TakeFormatter.swift`, `SpokenNumbers.swift` | fillers, numbers (with the Mac's test cases), dictionary, shortcuts, sentence case, the clean-up prompt and its same-take checks |
| `polish.py` | `Dictation/TakePolishers.swift` | the order of polishers, the models, the 3 s limit, never for the offline engine unless allowed |
| `space.py`, `history.py` | `DictationSpace.swift`, `TakeStore.swift` | the five styles and their rules, the JSON files, the SQLite tables |
| `transcriber.py`, `ask.py`, `lanes.py` | `ProviderRoute.swift`, `ClaudeAPI.swift`, `CompanionManager` | own key straight to its vendor; the answer order; one picture per monitor; the gate, then the agent or the ask lane with quick actions |
| `actions.py` | `MacActions.swift` | the six actions, the closed set of folders, the sentences |
| `agent.py` | `OpenClickyAgentClient.swift`, `OpenClickyConfiguration.cliProcessEnvironment` | the CLI's arguments and `--events`, the environment |
| `accounts.py` | `OpenClickyAuthSession.swift`, `DeviceIdentity.swift` | `/auth/start`, `/auth/code`, `/auth/confirm`, the refresh 10 min early, the sentences, the device hash |
| `onboarding.py` | `FirstRunTour.swift`, `PermissionPrompt.swift` | the steps, one permission at a time, the wording |
| `guided.py` | `GuidedSteps.swift` | the [NEXT] marker, the settle times, 120 s idle, 15 steps |
| `offline.py`, `voice.py` | `Parakeet/`, `Kokoro/`, `Sherpa/ModelDownload.swift` | the models, URLs and SHA-256s, the helper processes |
| `presence.py` | `PointerPresence.swift` | the shake detector's numbers, the 3 s rest |
| `ask_lane.py`, `companion.py` | `AskLaneControl.swift`, `AskPointerContext.swift`, `SystemPromptGuard.swift`, `SpokenChunker.swift` | the 1.2 s pause and its caption, [UNSURE], the 480 px close-up, 180 s and 25 % for a repeated question, 120 px off target, the first sentence alone then 120 characters |
| `answers.py` | `AnswerProvider.swift`, `PlanCLIs.swift`, `PlanToolProtocol.swift`, `AnswerSourceCheck.swift` | the sources and their order, default models, the plans' flags, `[ACTION:]` parsing, the red-square test |
| `live_typing.py` | `LiveTyping.swift` | 0.3 s stable, one volatile word, 0.7 s pause, the alignment's runs and distances |
| `speech_voices.py` | `SpeechVoices.swift` | Automatic's order, each vendor's request and voice, SigV4 (AWS's own test vectors) |
| `realtime.py`, `grounding.py` | `RealtimeVoiceClient.swift`, `ScreenTextLocator.swift`, `ScreenElementGrounder.swift` | the session, the tools, the 0.4 s release tail, the empty-turn rule; 30 % and 10 % of the width, Haiku's prompt |
| `island.py`, `island_plugins.py` | `NotchHUD*.swift`, `IslandComponents.swift`, `Plugins/` | the states and status sentences, the components' order, the plugins' figures and parsers |
| `skills.py` | `SkillFile.swift`, `AppSkillMatcher.swift`, `SkillPromptBuilder.swift`, `SkillLibraryStore.swift` | the frontmatter, site before app, 4,000 and 6,000 characters, `activations.json` |

**Decisions worth a look:**

- *Wayland through the devices, with a one-time permission.* Wayland has no protocol for a global
  hold-to-talk key on GNOME 42 (GlobalShortcuts came in GNOME 48, and gives no held modifier alone),
  nor for typing into another app. Reading `/dev/input` and adding a uinput keyboard is what every
  Linux dictation tool does; the `uaccess` udev rule (as Steam's) limits it to the person at the
  seat, and needs no log-out. AT-SPI's key events were tried and do not arrive on GNOME 42 unless
  accessibility is switched on for the whole desktop.
- *XWayland for the windows.* Only X11 windows may place themselves and stay above others;
  override-redirect popups with an empty input shape do let clicks through on GNOME, as long as
  they do not move after mapping (measured: one that moves blocks clicks until it is mapped again).
- *The screen through a screen cast, not the screenshot portal:* GNOME 42 asks "share this
  screenshot?" for every picture; the screen cast asks once and then takes about 0.1 s.
- *The paste waits for the compositor.* Measured on GNOME 42: a keystroke sent right after setting
  the XWayland clipboard pasted the previous clipboard into a Wayland app. The selections are owned
  directly, and the compositor's TARGETS request is the signal; no signal, no keystroke.
- *Python + GTK 3, nothing compiled.* PyGObject comes from the distribution; the pip dependencies
  are `python-xlib` and, for the offline engine, `sherpa-onnx`.
- *`shell.json` is shared with the Mac app.* Settings writes only its own fields and keeps every
  other key, writes atomically with mode 600, and refuses to overwrite a file it cannot parse.

**Verified live** (Ubuntu 22.04, GNOME 42 on Wayland, 2026-10-23, driven with a uinput test keyboard
and mouse, a PipeWire virtual microphone fed with Kokoro speech, and screen-cast captures): the
setup (permission, screen, microphone, key, both models); dictation into a native Wayland GTK app
with the offline engine, a 1.3 s take included; esc cancels; ctrl+a is not a take; asking by typing
and by voice, the pointer on the right button; esc dismisses; a quick action; clicks through the
pointer; stepping aside; a second start opens Settings; the clipboard and primary selection put back.
On 2026-10-24, by hand with a real voice and microphone: dictation in a text editor, a browser and a
terminal; spoken answers; the Words window (history, search, edit, a dictionary word applied); a
guided how-to followed with touchpad taps. That last one needed two fixes: a touchpad never reports
tap-to-click as a button (libinput makes it up), so `evdev.TapDetector` finds taps itself; and a
touchpad's finger codes (`BTN_TOOL_FINGER`…) had been taken for key presses, which kept a guide
waiting for "typing" to stop and called a take held with ctrl a shortcut.

Then a fresh install with `install.sh` after `setup --remove` (which now also withdraws the device
access at once: udev applies a removed rule only to devices plugged in later): the whole setup,
a free account signed up and confirmed with a real email, dictation and a long guided how-to.

**Not yet verified:** KDE and wlroots desktops, more than one real monitor, a HiDPI or fractionally
scaled Wayland desktop, and the agent lane with a real Codex run.

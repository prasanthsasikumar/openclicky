# OpenClicky

**Ask your computer out loud. It shows you where.** A free, open-source voice and screen assistant for
Mac, Windows and Linux.

<p align="center">
  <a href="https://github.com/prasanthsasikumar/openclicky/releases/latest"><img alt="Download for macOS" src="https://img.shields.io/badge/Download_for_macOS-F0452B?style=for-the-badge&logo=apple&logoColor=white"></a>
  <a href="https://openclicky.org/download/windows/"><img alt="Windows (new)" src="https://img.shields.io/badge/Windows_(new)-22201C?style=for-the-badge&logo=windows&logoColor=white"></a>
  <a href="docs/linux.md"><img alt="Linux" src="https://img.shields.io/badge/Linux-22201C?style=for-the-badge&logo=linux&logoColor=white"></a>
  <a href="https://openclicky.org"><img alt="Website" src="https://img.shields.io/badge/Website-22201C?style=for-the-badge&logo=safari&logoColor=white"></a>
  <a href="https://discord.gg/zGGERnM5eq"><img alt="Join the Discord" src="https://img.shields.io/badge/Discord-5865F2?style=for-the-badge&logo=discord&logoColor=white"></a>
  <a href="docs/architecture.md"><img alt="How it works" src="https://img.shields.io/badge/How_it_works-5E5A52?style=for-the-badge"></a>
  <a href="CONTRIBUTING.md"><img alt="Contributing" src="https://img.shields.io/badge/Contributing-5E5A52?style=for-the-badge"></a>
</p>
<p align="center">Or with Homebrew: <code>brew install --cask flowsxr/tap/openclicky</code></p>
<p align="center">
  <a href="https://github.com/prasanthsasikumar/openclicky/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/prasanthsasikumar/openclicky?label=release&color=F0452B"></a>
  <img alt="macOS 14.2 or later" src="https://img.shields.io/badge/macOS-14.2%2B-22201C?logo=apple">
  <img alt="Apple Silicon and Intel, notarized" src="https://img.shields.io/badge/Apple_Silicon_%2B_Intel-notarized-22201C">
  <a href="docs/linux.md"><img alt="Linux, Wayland and X11" src="https://img.shields.io/badge/Linux-Wayland_%2B_X11-22201C?logo=linux&logoColor=white"></a>
  <a href="LICENSE"><img alt="MIT licence" src="https://img.shields.io/badge/licence-MIT-5E5A52"></a>
  <a href="https://www.opensourcealternatives.to"><img src="https://www.opensourcealternatives.to/badge-osa.svg" alt="As seen on Open Source Alternatives" height="20"></a>
</p>

<p align="center"><img src="docs/media/demo.gif" width="720" alt="Asking out loud where battery health is: the pointer flies to Battery in System Settings. Then holding fn and talking: the sentence is typed into TextEdit."></p>

Hold a shortcut and ask about anything on your screen: a pointer flies to the answer while it is spoken
to you. It can also click, scroll and open things when you tell it to, type what you dictate into any
app, draw an explanation, and hand longer jobs to a Codex agent. MIT licensed, with your own keys or a
free account.

[Compared with other voice and screen agents](#compared) · [Models](#models) ·
[What leaves your computer](#what-leaves-your-computer) · [Safety](#safety) · [FAQ](#faq)

### On the Mac

Hold ⌃ control + ⌥ option anywhere and ask out loud ("where do I
check battery health?"): a pointer flies out of the notch and lands on the answer on your screen. Hold
fn and talk, and your words are typed where your cursor is, cleaned up in the style of the app in front:
offline by default with Apple's on-device recogniser, eleven Indian languages with your Sarvam key. And
when it is more than a question, hand the task to a Codex agent.

### Try it in three steps

1. Open the dmg and click **Move to Applications** when OpenClicky offers (or drag it there). Grant
   Microphone and Accessibility when the walkthrough asks: the first hears you, the second pastes.
   Type your email when it offers a free account (no password, no key) and spoken answers and polished
   dictation work straight away; or skip it and keep everything on your Mac.
2. Hold **⌃ control + ⌥ option** anywhere and ask about what is on your screen ("where do I check
   battery health?"). The pointer flies out of the notch to the answer and tells you what to do.
3. Hold **fn** in any text box, say a sentence, let go. It is typed where your cursor is; the orb at
   the bottom of the screen shows every step. Tap fn to start a take and tap again to finish; two quick
   taps or esc discard it. Open OpenClicky (menu bar → open openclicky) for your history, the dictionary
   ("you say *aditya shatriya* → it writes **Aaditya Kshatriya**"), spoken shortcuts ("my sign-off"),
   and a style per app.

### Ask and get pointed at it

Hold **⌃ control + ⌥ option** and ask about anything on screen, tap **⌃ twice** to type instead, tap
**⌃⌥ twice** for hands-free (tap once or press esc to stop). The "do work" lane (files, commands, apps) additionally needs the
`openclicky` CLI and [Codex](https://github.com/openai/codex): see [Run the agent](docs/setup.md#run-the-agent).

[![Watch the OpenClicky demo](https://img.youtube.com/vi/bWsjCIrmoKA/maxresdefault.jpg)](https://youtu.be/bWsjCIrmoKA)

### Draw to explain (new)

<p align="center"><img src="docs/media/draw-to-explain.gif" width="600" alt="Clicky drawing a jet engine cut open, part by part, as it explains: fan, compressor, combustion, turbine"></p>

Ask "how does a jet engine work?", "what's inside this?" or "why is the sky blue?" and Clicky draws on
your screen while it talks: a hand-drawn diagram, or a turning 3D model built part by part, each part
drawn as its sentence is spoken. Ask again while the drawing is up and the answer builds on it; when it
is done it shrinks into a bubble beside the island. Only questions a picture really explains are drawn.
It works on the ask lane and on fast voice, on the Mac and on Windows, with whichever answer model you
use. The drawing stage, the see-through page both apps draw on, was written by
[darkworks](https://github.com/darkworks), who also brought the Windows app its 3D figures, own-model
answers (Ollama, LM Studio, any OpenAI-compatible server), voice control of keys and windows, and more.
Design notes: [docs/draw-stage.md](docs/draw-stage.md).

### Dictation that stays on your Mac

Nothing leaves your Mac until you choose an engine that needs the network (Settings → engine):
**Sarvam** with your own key (Saaras hears Hindi, Tamil, Telugu, Malayalam, Kannada, Bengali, Marathi,
Gujarati, Punjabi, Odia and English, with the words appearing while you speak), or the **OpenClicky** backend with a
free account or your OpenAI key. The same key or account polishes takes with a model (punctuation, "three
p.m." → "3 PM", your style's rules) and powers **Hey Clicky**: hold fn + ⌃, say "make it formal", and
the selected text is rewritten.

### On Linux too

A Linux client, started by [Maya Okonkwo](https://github.com/mayaokonkwo): ask about your screen
and the pointer points, step-by-step guides, dictation in each app's style with a history, quick
actions and the agent, offline dictation and spoken answers, a free account by email, with the same
keys and the same `~/.openclicky` files as the Mac. Python and GTK 3, on Wayland (GNOME, KDE, Sway,
Hyprland) and X11. `sh linux/install.sh` from a clone (or with the `.whl` from the
[latest release](https://github.com/prasanthsasikumar/openclicky/releases/latest)); see
[OpenClicky on Linux](docs/linux.md).

### On Windows too (new)

A native Windows port, written and maintained by [Tan Wei Jie (Justin)](https://github.com/weijietan97):
dictation, ask out loud with the pointer, the agent lane, skills, the island and every settings page, in C#
and WPF. Questions about the Windows app go to him: open an issue and mention `@weijietan97`. Its
drawing stage, 3D figures, own-model answers and voice control of keys and windows are by
[darkworks](https://github.com/darkworks).
Hold Ctrl + Win to talk and right Ctrl to dictate; private offline dictation is Parakeet. x64 and ARM64,
Windows 10 (2004 or later) and 11. [Download it for Windows](https://openclicky.org/download/windows/)
(the Setup.exe on the [latest release](https://github.com/prasanthsasikumar/openclicky/releases/latest); not
code-signed yet, so SmartScreen may warn), or build it from [`windows/`](windows/README.md).

### See it work

<table>
  <tr>
    <td width="50%" valign="top"><img src="docs/media/settings-dictation.png" width="420" alt="Settings, the Dictation page: the dictation key, who hears you (this Mac, Parakeet, OpenAI, AssemblyAI), language and clean-up"><br><b>dictation.</b> Pick who hears you: Apple's recogniser or Parakeet on this Mac, or a cloud engine; the language, and whether a model tidies your words.</td>
    <td width="50%" valign="top"><img src="docs/media/settings-clicky.png" width="420" alt="Settings, the Clicky page: the talk shortcut, the voice, language, where answers come from, draw to explain"><br><b>clicky.</b> The talk shortcut, the voice it answers in, where answers come from, and the switch for drawing to explain.</td>
  </tr>
  <tr>
    <td width="50%" valign="top"><img src="docs/media/your-words.png" width="420" alt="Your words: try dictation here, this week's count, every take grouped by day with a question box"><br><b>your words.</b> Every take with what you said and where it went; type a question and press Return to ask across them.</td>
    <td width="50%" valign="top"><img src="docs/media/settings-island.png" width="420" alt="Settings, the Island page: where it lives, what it shows first, the tiles and tools you can switch on"><br><b>island.</b> Where it lives, what the open island shows first, and the tiles and tools: now playing, calendar, weather, system, shelf, clipboard, notes, timer, mirror.</td>
  </tr>
</table>

The island hangs from the notch. Hover to peek, click to open: your week and today's events, what's
playing, and a button per tool.

<p align="center"><img src="docs/media/island-home.png" width="542" alt="The open island: the calendar week strip and today's events, with the tool buttons on the band"></p>
<p align="center"><img src="docs/media/island-now-playing.png" width="542" alt="The open island showing the track playing, with artwork, a scrubber and transport buttons"></p>

<p align="center"><img src="docs/media/dictation-orb.png" width="100" alt="The orb: a small dark pill with two dashes"></p>

The orb rests at the bottom of the screen and shows each take: bars while listening, "moving your
words", "moved to text box". The first run happens on the island under the notch: one card per permission, then a short tour that waits for you to try each thing (dictate, ask, hand over a task):

<p align="center"><img src="docs/media/dictation-onboarding.png" width="542" alt="The first-run tour on the island: you can ask me things too, with the control and option keycaps"></p>

### What dictation gives you

| | |
|---|---|
| **The orb** | a pill at the bottom of the screen: resting, listening with live bars, "moving your words", "moved to text box". Three looks, three themes, draggable, can hide when idle. |
| **Styles, app by app** | developer (code stays code), work messaging, personal messaging (lowercase, shorthand), email, other apps. Assign any app to any style; edit the rules the model reads. |
| **Dictionary & shortcuts** | names spelled your way, replaced inside any sentence; shortcuts that expand when you say exactly the trigger. Plain JSON under `~/.openclicky/dictation`. |
| **History** | every take with what you said and what was written, grouped by day, searchable, editable, on this Mac in SQLite. Incognito keeps takes out of it. |
| **Language & script** | auto-detect or pin a language; native script or roman letters for Indian languages. |
| **Installed like an app** | self-installs from the dmg, updates itself (Sparkle), opens at login if you want, frees the fn key from Emoji & Symbols with one click. |

The idea comes from Google DeepMind's [AI pointer](https://deepmind.google/blog/ai-pointer/)
("Reimagining the mouse pointer for the AI era", May 2026): a pointer that understands what is on
your screen and why it matters to you. OpenClicky is an independent, open-source take on it and is not
affiliated with Google. Parts of the Mac app's first version came from Farza's MIT-licensed
[Clicky](https://github.com/farzaa/clicky); HeyClicky is a separate product and this project is not
affiliated with it either. The dictation product shape follows
Sarvam's Kivi, studied in [docs/research/2026-10-06-kivi-reverse-engineering.md](docs/research/2026-10-06-kivi-reverse-engineering.md);
no Kivi code, art or fonts are used.

**Thank you.** To Adrien Baranes, Rob Marchant and the Google DeepMind team, whose AI pointer showed
what a pointer could become and is where OpenClicky began. To the [Sarvam AI](https://www.sarvam.ai) team
behind Kivi: the way it handles dictation (one key anywhere, a style per app, a history you can search,
an orb that shows every step) taught us how dictation on a Mac should feel, and much of OpenClicky's
dictation and settings is modelled on it. And to Farza, for open-sourcing Clicky.

## Compared

Facts as of 18 Dec 2026. The OpenClicky column is checked against this repository. The Freefall column
is what [its README](https://github.com/walidboulanouar/freefall) says. The Skydive column was checked on
18 Dec 2026 against OpenAI's [announcement](https://openai.com/index/meet-skydive/) and its help centre
article [Using Skydive on your Mac](https://help.openai.com/en/articles/20001745-using-skydive-on-your-mac);
"Not stated" means those pages do not say. Corrections are welcome: open an issue.

| | OpenClicky | OpenAI Skydive | Freefall |
|---|---|---|---|
| Open source | Yes, MIT | Not published | Yes, MIT |
| Models | Your choice: Claude, OpenAI, Gemini, OpenRouter, Groq, Mistral, Grok, DeepSeek, OpenCode Zen, a Claude or ChatGPT plan, or a free account ([Models](#models)) | OpenAI's | Your choice: OpenAI, Anthropic, Gemini, OpenRouter, DeepSeek, a ChatGPT plan, or a model on your own computer |
| Platforms | macOS 14.2 or later; Windows 10 (2004 or later) and 11, x64 and ARM64; Linux on Wayland and X11 | macOS 26 or later, in the ChatGPT desktop app; Windows not yet | macOS 14 or later; Windows and Linux in preview |
| Signed downloads | Mac: signed and notarized. Windows: not code-signed yet | Ships inside the ChatGPT app | Not signed yet on Mac or Windows |
| Intel Macs | Yes | Not stated | No, Apple silicon only |
| Install | dmg that updates itself, Homebrew, Windows Setup.exe, Linux `install.sh` or `.whl` | Inside the ChatGPT desktop app | dmg, a one-line installer, Windows MSI, Linux AppImage |
| Price | Free. Your own keys, or a free account while the grant lasts | Included with ChatGPT Pro and Business Premium; not with Plus. Pro outside the EEA, the UK and Switzerland | Free. You pay your model usage |
| Without the network | Dictation is offline by default; spoken answers with Kokoro; simple requests stay on Macs with Apple Intelligence | Not stated | Speech-to-text and spoken replies on your computer; local models |
| A model on your own computer | Windows since 0.11.0; on the Mac in the next release | Not stated | Yes (Ollama, LM Studio, vLLM) |
| Works in an app while your pointer stays put | No | Not stated | Yes, Background mode |
| Other agents can drive it (MCP server) | No | Not stated | Yes |
| Short commands with no model call | Simple requests, on Macs with Apple Intelligence only | Not stated | Yes |
| Published speed benchmarks | No | Not stated | Yes |
| Dictation into any app, with a style per app | Yes | Not stated | No dictation mode in its README |
| Draws to explain | Yes, diagrams and 3D models | Text, drawings and annotations over the screen | Circles, arrows and highlights in Guide mode |

## Models

Answers about your screen can come from any of these. On the Mac they are under Settings → Keys &
Account, and Settings → Clicky → *Answers come from* picks one when you have several.

| Source | What you need |
|---|---|
| Claude | an Anthropic key |
| OpenAI | an OpenAI key |
| Gemini | a Gemini key |
| OpenRouter | an OpenRouter key; type any model there that can see the screen |
| Groq, Mistral, Grok (xAI) | that vendor's key |
| DeepSeek | a DeepSeek key |
| OpenCode Zen | a Zen key |
| Claude Code | your Claude plan, through Claude Code signed in on this computer |
| Codex | your ChatGPT plan, through the Codex CLI signed in on this computer |
| A model on your own computer, or any server that speaks OpenAI's chat format (Ollama, LM Studio, llama.cpp) | its address. Windows since 0.11.0; on the Mac it is merged and comes with the next release |
| Free OpenClicky account | an email, no key |

A key you paste goes straight to its vendor. An OpenAI or Gemini key also makes replies faster (about
2 seconds instead of 7): the answer is spoken as it is written. There's nothing to switch on. The Linux client's sources are listed in [docs/linux.md](docs/linux.md).

## What leaves your computer

- **When you ask about your screen,** a picture of the screen and your question go to the answer source
  you picked: straight to the vendor with your own key, or through the OpenClicky backend with a free
  account. The island shows "sending your screen · esc to cancel" for about a second first; cancel and
  nothing is captured or sent.
- **Simple requests on Macs with Apple Intelligence (macOS 26)** such as "open Safari" or "set the
  volume to thirty" are understood on the Mac: no screenshot is sent.
- **Dictation** is offline by default (Apple's recogniser or Parakeet). Nothing leaves until you choose
  an engine that needs the network.
- **Your history, dictionary and settings** stay on your computer.
- **Without keys of your own,** first-run setup starts a guest account on the OpenClicky backend,
  identified by a device hash, with no email.
- **Downloads:** the optional offline models (Kokoro, Parakeet) and update checks against this
  repository's GitHub Releases.
- **No analytics from the apps.** The official builds carry no analytics key. The website
  openclicky.org uses PostHog for page analytics.

## Safety

- **Esc stops Clicky at any time**: while it listens, thinks, speaks or guides you. A stopped answer
  never carries out an action.
- **A moment before your screen is sent**, so you can cancel (Settings → Privacy turns the pause off).
- **"Not sure" instead of a confident wrong point.** When it cannot find what you asked about, the
  pointer stays put and it tells you what to look for. It also notices when you click somewhere other
  than where it pointed.
- **Email is never sent by voice.** "Draft an email" leaves the draft open for you to read and send.
- **It acts only when told to.** "How do I…" is answered by explaining and pointing; "open…", "click…"
  or "scroll down" is done for you.

Report a vulnerability privately: see [SECURITY.md](SECURITY.md).

## FAQ

**Do I need an API key?** No. Type your email during setup for a free account while places last, or
use it with your own key and no account at all.

**Does it work on an Intel Mac?** Yes. The Mac app runs on Apple Silicon and Intel, macOS 14.2 or later,
and is notarized.

**Windows and Linux?** Yes: a native Windows app (x64 and ARM64) and a Linux client (Wayland and X11).
See [On Windows too](#on-windows-too-new) and [On Linux too](#on-linux-too).

**Can it run without the network?** Dictation does, by default. Spoken answers can use the Kokoro voice
on your computer. Answers about your screen need a model: one on your own computer works on Windows
today and on the Mac from the next release.

**Will it take over my mouse?** It points. It clicks, scrolls or opens something only when you tell it
to, and Esc stops it.

**How is it different from OpenAI Skydive or Freefall?** See [Compared](#compared).

**Is this the only project with "Clicky" in its name?** No. This one is
`github.com/prasanthsasikumar/openclicky`, at [openclicky.org](https://openclicky.org); where its code
came from is said under [What dictation gives you](#what-dictation-gives-you) and
[License and contributing](#license-and-contributing).

## What is inside

Modeled on the HeyClicky idea, built as a **headless agent core plus a native shell**:

- **`macos/OpenClicky`** — the native app. `Dictation/` is the take loop (the key, the engines, the
  formatter, the paste, the store), the orb, the main window and onboarding; the rest is the shell
  (which started from Clicky's code): the cursor buddy, ScreenCaptureKit capture, the
  companion shortcuts, in-process OpenAI Realtime voice, and an **Agent mode** that hands "make /
  fix / run…" requests to a Codex thread.
- **`agent/`** — a TypeScript CLI that drives the **OpenAI Codex CLI** over JSON-RPC stdio (the "do
  work" lane), plus the ask lane, a cheap gate that routes between them, screenshots, push-to-talk
  voice, an always-on `talk` loop, and thread management.
- **`backend/`** — a **Hono** API that holds every provider key, verifies **Supabase** auth, proxies
  model calls, mints Realtime voice secrets, transcribes audio, and serves the skill library. Runs on
  Node or Cloudflare Workers unchanged.
- **Skills in three layers** — 15 built-in agent skills, 17 app-teaching skills matched to the app or
  site in front of you, and your own library in `~/.openclicky/skills` (folders dropped in by hand,
  switched on with the `openclicky skills` CLI). The active set reaches both the voice model and the
  agent. Missing your app? [Request a skill](https://github.com/prasanthsasikumar/openclicky/issues/new?template=request-a-skill.yml),
  or add one by pull request ([how](CONTRIBUTING.md#add-a-skill-for-an-app)).
- **Pointing from Realtime voice** — the voice model gets a `point_at` tool, so "where is the export
  button?" flies the buddy to it while the answer is spoken, one call per step for walkthroughs.

**Your own keys need no account.** Paste a key under Settings → Keys & Account (the list is under
[Models](#models)) and the app calls that vendor directly: OpenClicky's servers are not involved. For
the command-line tool, put `openaiApiKey` (and `anthropicApiKey` for the Claude lanes — an OpenAI key
alone does not cover those) in `~/.openclicky/shell.json` and leave `token` empty.
The hosted backend is only for people without keys, and the backend's own keys never leave it. See
[own keys or a free account](docs/setup.md#paying-for-model-calls-your-own-keys-or-a-free-account).

**Free accounts.** OpenClicky's hosted backend runs on a research grant, so anyone can use it for
free while the grant lasts: type your email during setup and it works at once, with a $1 starter
allowance per Mac; click the link in the email and it becomes $10 of use a month, to use as fast as you like. There are
no passwords: on another Mac you sign in with your email and a 6-digit code. Places are limited;
when they are full, use your own key instead — that never needs an account.

Not there yet: active-document reading, connectors (Composio app connections are switched off in
0.8.0 and return in a later release), cua-driver itself (only the wiring), HeyClicky's
skill approval queue and team-shared skills, a paywall, crash
reporting; on the dictation side, history sync between Macs, teams and a leaderboard, rich paste for
Notion / Sheets / Slack, and Wispr Flow import.

## Documentation

| Document | What |
|---|---|
| [How it works](docs/architecture.md) | the request flow end to end, repository layout, the three skill layers, following upstream HeyClicky |
| [Setup and running from source](docs/setup.md) | prerequisites, backend, CLI, macOS app, provider choices, own keys vs free accounts, auth flow, releases and the update feed |
| [Dictation design](docs/superpowers/specs/2026-10-06-dictation-kivi-port-design.md) | the take loop, engines, formatting, the space, the orb, installation — what was built and why |
| [Kivi, reverse-engineered](docs/research/2026-10-06-kivi-reverse-engineering.md) | the report the dictation product shape was taken from |
| [Dictation hand test](docs/dictation-hand-test.md) | what to try by hand after a build, step by step |
| [OpenClicky on Linux](docs/linux.md) | the Linux client: install, Wayland and X11, shortcuts, settings, privacy |
| [Skill authoring](docs/skills.md) | `SKILL.md` format, matching, budgets, activation |
| [`app-skills/`](app-skills/) | the 17 app-teaching skills and how to add one |
| [CONTRIBUTING.md](CONTRIBUTING.md) | setup, test commands, where help is welcome |

## Next

- Dictation: rich paste for Notion / Sheets / Slack, history sync between Macs, Wispr Flow import. The Windows client is in [`windows/`](windows/README.md).
- Shell (`macos/OpenClicky`): stream agent milestones onto the cursor bubble, Keychain token entry
  (upstream PR #80 is a good template), active-document reader.
- Voice: wake word, spoken task-finished summaries, Deepgram/Whisper STT fallback.
- Backend: `/agent/realtime/turn|warmup`, `/skills/activations/sync` (cross-machine activations), Composio session brokering.
- Skills: the approval queue + "My Skills" filter, team sharing, and more app skills (HeyClicky covers 89 apps).
- Agent: Composio + cua-driver end-to-end once those services are configured; barge-in/always-on voice.

## Code signing policy

Windows releases are not code-signed yet, so SmartScreen may warn on first run; the policy below is what
the signing will follow once the [SignPath Foundation](https://signpath.org) accepts the project into its
free open-source program (free code signing provided by [SignPath.io](https://about.signpath.io)). Only binaries built by this
repository's GitHub Actions workflow (`.github/workflows/windows-release.yml`) from its public source are
signed, and only OpenClicky's own files: the third-party libraries it ships keep their publishers'
signatures.

- Committers and reviewers: [contributors to this repository](https://github.com/prasanthsasikumar/openclicky/graphs/contributors)
- Approvers: [@prasanthsasikumar](https://github.com/prasanthsasikumar)

**Privacy.** OpenClicky reaches other networked systems only for what you use it for:

- the AI vendors whose keys you add (OpenAI, Anthropic and others), called directly with your key;
- the hosted OpenClicky backend when you use a free account (first-run setup without keys of your own
  starts a guest account, identified by a device hash, with no email);
- downloads of the optional offline models (Kokoro, Parakeet) and update checks against this
  repository's GitHub Releases.

Dictation with the offline engine, your history, dictionary and settings stay on your computer.
The apps send no analytics: the official builds carry no PostHog key, so the analytics code in them
never sends anything. The website openclicky.org uses PostHog for page analytics.

## License and contributing

MIT, see `LICENSE`. The Mac app under `macos/OpenClicky` is derived from Farza's MIT-licensed Clicky (its
licence is at `macos/OpenClicky/LICENSE`); HeyClicky is a separate, proprietary product not affiliated with
this project. Everything here runs on your own machine with your own keys; the hosted backend is only a
convenience, free while the grant lasts. `CONTRIBUTING.md` has the setup, the test commands, and where help is
welcome. Pull requests run the TypeScript and Swift test suites in CI.

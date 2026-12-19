# OpenClicky on Linux

The Linux client of OpenClicky. It runs against the same backend contract and reads the same
`~/.openclicky` files as the Mac app, but is its own program: Python and GTK 3, under
[`linux/`](../linux). It works on **Wayland** (GNOME, KDE, Sway, Hyprland) and on **X11**.

What it does: **ask about your screen** by typing or out loud (the pointer answers as it is written,
points and speaks), **fast voice** that talks back at once and **hands-free** listening,
**step by step guidance**, **"rephrase this"** written straight into your text box, **dictation**
typed where your cursor is (offline with Parakeet, or with a key or an account; typed as you speak
when nothing cleans it up), **Hey Clicky** edits of selected text, cleaned up **in the style of the
app** you are in, a searchable **history** you can ask questions of, your **dictionary**, **spoken
shortcuts** and **styles**, **quick actions** ("open firefox", "make a folder called trip") and the
**agent** for bigger tasks, a choice of **voices**, the **island** at the top of the screen with
its plugins, a **free account** by email, a **first-run setup** and **welcome tour**, the main
window with **Settings**, **updates**, and a **tray icon**.

## Install

One command. It asks for your password once, then OpenClicky starts and its setup opens:

```bash
curl -fsSL https://raw.githubusercontent.com/prasanthsasikumar/openclicky/main/linux/install.sh | sh
```

Or without a terminal on Ubuntu, Debian, Mint and Pop!_OS: download `openclicky_<version>_all.deb`
from the release, double-click it, press Install, and open OpenClicky from your applications.

- **Ubuntu, Debian and their family** get the `.deb`: OpenClicky, everything it needs from the
  distribution, its launcher and icon, and Wayland's keyboard rule (see [Wayland](#wayland)) in one
  package, so the setup has no password prompt of its own. Remove it with `sudo apt remove openclicky`.
- **Fedora, Arch, openSUSE and the rest** get OpenClicky for you alone (`~/.local/openclicky`, the
  command in `~/.local/bin`); the script installs the distribution's GTK and sound packages and, on
  Wayland, the same keyboard rule while the terminal can ask for the password.
- From a clone, `sh linux/install.sh` installs that copy the same way (a `.deb` built on the spot
  where apt is there). `OPENCLICKY_NO_START=1` installs without starting it.

The setup is about a minute, two things to allow where the Mac has four:

1. **hello**: the pointer shows what it does in a small picture.
2. **permissions**, all on one list; press **allow** once and each is asked for in turn and ticked off:
   - **your keys** (Wayland, and only when the installer could not set it up: a copy from a
     checkout): Linux asks for your password once, in the desktop's own dialog. That is the Mac's
     Accessibility permission; see [Wayland](#wayland) for exactly what it allows.
   - **your screen** (Wayland only): the desktop asks once whether OpenClicky may share your
     screen, with the screen already picked; choose **Share**. After that, a question's picture is taken in about a
     tenth of a second without asking again.
   - **your microphone**: say something; pick another one and press **test** if it heard nothing.
3. **answers**: nothing to do. You start on OpenClicky's free credits straight away; add your email
   to keep them (no password; an email that already has an account gets a 6-digit code), or paste
   your own Anthropic, OpenAI or OpenRouter key.
4. **all set**: the shortcuts, **start when I log in** (OpenClicky is in your applications menu
   either way), and **offline** dictation and spoken answers on this computer (Parakeet and Kokoro,
   about 840 MB on disk). The setup never waits for that download: it runs in the background once
   OpenClicky has started, Settings shows how far it is, and your account or key hears you until
   it is there. Untick it to use a key or the account only.

`openclicky-linux setup` opens it again. Starting OpenClicky while it runs opens its Settings.

## Ask about your screen

Tap **left ctrl twice**. A one-line box opens at the top of the screen:

![The ask box over a notes app, with "where do i save this?" typed in](media/linux/ask-box.png)

Press **Enter**. A picture of your screen goes with the question; the orange pointer says
"thinking…", then flies to what the answer is about and types the answer beside itself, and says
it out loud:

![The pointer on the notes app's Save button, with a caption saying the save button will do it](media/linux/ask-answer.png)

With more than one monitor, each goes as its own picture and the pointer flies to the right one. A
question that is not about the screen is answered without pointing. **Esc** dismisses an answer.
Follow-ups remember the last ten exchanges. Clicks go straight through the pointer and its caption.

**Out loud:** hold **left ctrl + left alt** (the Mac's control + option), ask, let go.

**You stay in charge:** after you ask, the pointer says "sending your screen · esc to cancel" for a
moment; esc then and nothing is captured or sent (Settings → Privacy & Security turns the pause
off). When the answer cannot find what you need on screen, it says what to look for instead of
pointing at a guess. It never points at a password or permission prompt (X11).

**"What is this?"** On X11 the question carries where your mouse is and a close-up around it, so
"this" is the thing under the pointer; asking the same thing again within three minutes tells the
model its first answer probably missed.

**Rephrase in place:** with **Read text boxes** on (Settings → Privacy & Security; it switches on
your desktop's accessibility, which screen readers use), ask "make this more polite" about the text
you highlighted, or about everything in the text box your cursor is in (an email you are writing),
and the new version replaces it; ctrl+z gets yours back, and your original is left on the clipboard.

**Fast voice:** with your own OpenAI key, asking out loud talks to OpenAI Realtime: the answer is
spoken as soon as it starts, and the pointer flies to each step as it is said (snapped onto the
element's text when `tesseract` is installed, else found by Claude). Tap **left ctrl twice while
holding left alt** for **hands-free**: just talk, no keys, until you do it again. Settings → Clicky
→ Fast voice switches it off.

**Quick actions:** "open firefox", "open github.com", "make a folder called trip in my documents",
"show me the trip folder", "volume to 30", "pause the music" are done at once (the Mac's fast lane):
the app, the site, the folder, the volume (PipeWire or PulseAudio), the player (MPRIS). So are the
Mac's "do things for me" requests: "search youtube for…", "open downloads", "find the tax return
file", "scroll down", "find refund on this page", "next tab", "hide everything" and "bring my windows
back", "check my email", "draft an email to ada@example.com saying…" (opened, never sent), "play
blinding lights" (Spotify). Two differences from the Mac: a tab is picked by position (next,
previous, first, last), not by its name, and windows are hidden all together. Only those, with typed
arguments: nothing a model says can turn into a command.

**The agent:** with the `openclicky` command-line tool and [Codex](https://github.com/openai/codex)
installed (`cd agent && npm ci && npm run build && npm link`, then `npm i -g @openai/codex`; see
[Run the agent](setup.md#run-the-agent)), "make a folder of today's screenshots and zip it" goes to
a Codex thread; the pointer shows what it is doing and says what it did. The next task continues
the same thread. Esc stops it. Settings → Agent switches it off.

## Step by step

Ask how to do something that takes several steps ("how do i turn on dark mode?") and you get one
step at a time: the pointer shows the first one and waits. Do it (a click, or Return or Tab after
typing) and a moment later OpenClicky looks again and shows the next step:

![A Photos settings dialog opened by the first step, with the pointer on its Dark mode checkbox and a caption saying to tick it](media/linux/guided-step.png)

Esc, a new question, two minutes without a click, or fifteen steps end the guide.

## Dictate

Hold **left ctrl** on its own, speak, let go: it is where fn is on a Mac keyboard. (Shortcuts such
as ctrl+C still work: dictation only starts once ctrl has been held alone for a third of a second.)
The orb at the bottom of the screen shows what is happening:

![A notes app with the orb at the bottom saying "listening · release to transcribe"](media/linux/dictation-listening.png)

Your words are written the way the Mac app writes them: fillers out ("um"), spoken numbers as
digits ("twenty five" → "25"), your dictionary and spoken shortcuts, and, when a key or the account
is set and **Clean up my words with AI** is on, one model pass in the **style of the app** you are
in (developer apps and terminals terse, Slack and Discord like a chat, Telegram and Signal casual
and lowercase, Thunderbird composed; your own rules from `~/.openclicky/dictation/styles.json`).
A clean-up that is slow (over 3 s) or answers instead of tidying is dropped for the local result.
Takes heard by the offline engine are cleaned up only if you allow it (Settings): its promise is
that nothing you say leaves the computer.

![The same app with "And two lemons" typed on a new line and the orb saying "moved to text box"](media/linux/dictation-done.png)

| Do | Get |
|---|---|
| Hold left ctrl, speak, let go | The words are typed where your cursor is |
| Hold left ctrl + left alt, speak, let go | A question for the pointer, nothing typed |
| Hold left ctrl + shift, say "make it formal", let go | **Hey Clicky**: the selected text is rewritten (or, with nothing selected, your last take) |
| Esc while it listens | Cancel |
| Left ctrl + another key | A shortcut, not dictation: nothing is typed |

Another dictation key (Settings → Hold to dictate: right ctrl, right alt, right super or the menu
key) listens at once, and can also be tapped to start and tapped again to finish.

**Typed as you speak:** on a streaming engine (AssemblyAI, through the account) and with no AI
clean-up to wait for, a tapped take types its words while you speak; the rest is typed when you
finish. Short tones mark a take's start and end, a tapped take ends by itself after three minutes
of quiet, and a take an engine could not finish keeps its recording so **Your words** can retry it.
Settings → Dictation also has the **language** (and, for Indian languages, native or roman
**script**; **Region** decides which are offered), **Sarvam** (your key) and **AssemblyAI** engines,
and **Paste my last take**. With **Read text boxes** on, a take outside any text box waits for you
to click into one, and a password box is never typed into.

The words are pasted and your own clipboard is put back afterwards. On X11 they go only into the
window that was in front when you pressed the key (otherwise "copied, press ctrl+v"), and terminals
get ctrl+shift+v. On Wayland the window in front cannot be told, so they go where the keyboard is
when they are ready; the paste is shift+insert, which pastes in terminals too.

## Your words

Tray icon → **Your words…** (a page of the main window): a box to **try it here**, this week's
words day by day, and every take with what was written, searchable, filterable (dictated, Hey
Clicky edits, copied, couldn't finish), editable, copyable, deletable, retryable, and a box to
**ask your takes** ("what did i say about the budget?"). Kept only on this computer, in
`~/.local/share/openclicky/dictation.sqlite`, the Mac's format; **Incognito** keeps takes out of it,
and **Keep what I copy** adds your copies. **How it writes**: your **dictionary** ("you say aditya
shatriya → it writes Aaditya Kshatriya"), **spoken shortcuts** ("my sign off" → your sign-off) and
the **styles** (the rules the clean-up reads for each kind of app, and which apps use each), the Mac
app's own files under `~/.openclicky/dictation`.

## The island

A small black handle at the top of the screen (Settings → General: or a drawer on the left or right
edge, or hidden). Hover to peek at what the pointer is doing; while OpenClicky listens, thinks,
speaks or guides, a strip says which, with a stop button; click it for the panel: the voice on or
off, **dock** (the pointer waits up here until an answer needs it), Settings, quit, and the
**Shortcuts**, **Transcript** and **Agent** views. Settings → Plugins adds **System** (CPU, memory,
disk, battery), **Now playing** (any MPRIS player, with its controls), **Coding agents** (what your
Claude Code and Codex sessions are doing, and your Claude plan's limits) and a **Shelf** (drop files,
links or text on the island; drag them out again). How far the black melts into glass is
Settings → General → Glass.

When an agent task finishes, a card in the top-right corner holds what it said and the files it
made, with Copy and **Follow up with the agent**.

## Voices

Settings → Voice → **Who speaks**: Automatic (your own voice keys first, then Kokoro once
downloaded, then the account's free voice, then this computer's voice), or OpenAI, ElevenLabs,
Google Cloud, Google Gemini, Amazon Polly or Sarvam on your key, Kokoro, or this computer's own voice
(speech-dispatcher). A voice that fails partway hands the rest to Kokoro or this computer's voice.
**Test** says a sentence; on the free voice it says how many characters are left this month. A few
failures ("i couldn't reach openclicky…") are said in OpenClicky's recorded voice.

## Settings

From the tray icon (**Settings…**), by starting OpenClicky again, or `openclicky-linux settings`.
One window with a sidebar, as on the Mac (General, Dictation, Clicky, Voice, Your words, How it
writes, The Orb, Plugins, Shortcuts, Keys & Plans, Account, Privacy & Security, About) and a search
over every setting:

![The Settings window: dictation key, language, show the pointer, and the keys](media/linux/settings.png)

The shortcuts for the key you picked, on a sketch of the keyboard; the microphone (with a **Test** that shows a level and says
whether it heard you); the dictation engine (Automatic: offline once downloaded, else your OpenAI
key, else the account); the clean-up, incognito; the voice; the pointer; your **account** (sign
in by email, confirm with the code, sign out); your own keys; the agent; start at login. **Save**
writes into `~/.openclicky/shell.json`, the file the Mac app and the CLI read, and leaves everything
else in it alone; the file stays readable by you only.

| You add | Answers come from | Dictation goes to (when Engine is Automatic and offline is not downloaded) |
|---|---|---|
| an Anthropic key | Anthropic (Claude Sonnet 4.6) | — |
| an OpenRouter key | OpenRouter (Claude Sonnet 4.6, or `answerModels.openrouter`) | — |
| an OpenAI key | OpenAI (GPT-4.1) | OpenAI (`gpt-4o-mini-transcribe`) |
| a Gemini, xAI, Mistral or Groq key | that company's model | — |
| an address under Settings → Keys & Plans → Another provider or your own computer | any service that speaks OpenAI's chat format: Ollama, LM Studio, llama.cpp, Requesty (`customOpenAIUrl`, and `answerModels.customOpenAI` to name a model) | — |
| Claude Code or Codex signed in (Settings → Clicky) | your Claude or ChatGPT plan | — |
| a free account | the OpenClicky backend (`/chat`) | the OpenClicky backend (`/agent/transcribe`) |

**Answers come from** (Settings → Clicky) picks one instead of the first that works, each with a
**Test**; the **Claude model** is Sonnet or Opus.

Your own keys go straight to their company and never to the OpenClicky backend. A key set in an
environment variable (`OPENCLICKY_OPENROUTER_KEY` and the like) wins over Settings while it is set.

## Wayland

Wayland keeps apps apart on purpose: one app may not see the keys typed into another, type into
it, read the screen, or know where the mouse is. OpenClicky gets each of those the sanctioned way:

| Needs | How on Wayland |
|---|---|
| the keys you hold, the clicks a guide waits for | the keyboard and mouse devices themselves (`/dev/input`), read-only, never grabbed |
| typing the paste | a virtual keyboard of OpenClicky's own (`/dev/uinput`), pressing shift+insert |
| the screen | a one-second screen cast through the desktop's portal (asked once; the "sharing" indicator shows while it looks) |
| its windows over yours | X11 windows through XWayland (on by default everywhere), the only kind that may place itself |

The first two need the **one-time permission**: a udev rule (`/etc/udev/rules.d/70-openclicky-input.rules`)
that gives the person sitting at this computer (never a remote login) access to keyboards, mice and
`/dev/uinput`, the way Steam's rule does for game controllers. Honestly said: while you are at the
computer, any program you run can then read the keyboard, as every program always could on X11.
OpenClicky acts only on its own keys and never stores or sends a keystroke. `openclicky-linux setup
--remove` takes the rule away.

Wayland never tells an app where the mouse is, so the pointer cannot follow it there: it rests out
of sight at the top centre of the screen (where the Mac's flies out of the notch), comes out to
answer, and goes back once you move the mouse after reading the answer.

## Tours and updates

Right after the setup, a **welcome tour** in a card under the island shows dictating, asking and
handing over a task, waiting for each to work; the first time Settings opens after it, a
one-minute **Settings tour** flies the pointer over the rows that matter. Both play again from
Settings → General, and the welcome from the tray. Esc ends either.

Once a day OpenClicky looks for a newer Linux package on the GitHub releases; Settings → General
says when one is ready and **Install and restart** installs it (its checksum checked first; a copy
installed from the `.deb` asks for your password, since it is a system package). A copy run from a
checkout updates with `git pull`. The offline models download by themselves once the
setup is done, unless you skipped or removed them (never on a metered network).

## Privacy

- A question sends a picture of **every monitor** to whoever answers it (at most two on a free
  account): keep anything private out of sight before you ask.
- Spoken answers are made on this computer with Kokoro or its own voice; a cloud voice (picked, or
  Automatic with a voice key) sends the answer's words to that company.
- Dictation with the offline engine sends nothing anywhere. With a key or an account, it sends only
  the audio recorded while you hold the key, and (with the clean-up on) its words.
- The history and your words stay on this computer.
- Nothing is recorded or sent otherwise: the key watcher only acts on OpenClicky's keys (and on
  clicks only while a guide waits), and the pointer only reads where your mouse is (X11).
- Keys and the account's session live in `~/.openclicky/shell.json`, readable by your user only.
- Your own pointer and captions are hidden while a picture is taken.
- **Read text boxes** is off until you switch it on; then OpenClicky reads the text box you are in
  when you ask or dictate (never a password box), and only sends it with a question about it.
- Settings → Privacy & Security lists every folder OpenClicky keeps things in, and deletes your
  history and kept recordings at once.

## When something does not work

| You see | Try |
|---|---|
| "openclicky may not read the keyboard yet" | `openclicky-linux setup` (Wayland's one-time permission). If it says so again after the password, log out and in once. |
| "needs xwayland" | Your Wayland desktop runs without XWayland; turn it on (it is on by default in GNOME, KDE and Sway). |
| "screen sharing was not allowed" | Ask again and choose **Share**, with every screen ticked. |
| "asking needs an anthropic, openrouter or openai key…" | Settings → Account (your email), or add a key. |
| "no microphone recorder found" | Install `pulseaudio-utils` (or `alsa-utils`). |
| "dictation needs an engine" | Settings → Dictation → Offline engine → Download, or add an OpenAI key, or sign in. |
| "didn't catch that" every time | Settings → Microphone → **Test**. "Heard nothing at all": pick another microphone or unmute it. |
| "couldn't paste. copied, press ctrl+v" | The desktop did not take the words in time: they are on the clipboard. |
| Answers are shown but not heard | "your sound is muted" in the orb: unmute in the top bar's menu. Otherwise `openclicky-linux --check` says whether the voice is downloaded and a player found; Settings → Voice → **Speak answers** switches it on. |
| The tray icon is missing | GNOME needs an AppIndicator extension (Ubuntu has one built in); start OpenClicky again to open Settings, or use the applications menu. |

`openclicky-linux --check` prints what it found: the session, the permission, the recorder, where
dictation and answers go. What happened, and how long it took, is in
`~/.local/state/openclicky/app.log` (never your words, questions, answers or keys).

## For developers

How it is built, which Mac file each part follows, and how to run the tests (they start their own
private X display, so they never touch yours): [`linux/README.md`](../linux/README.md). The pictures
on this page are made by `linux/scripts/make-doc-screenshots.sh`.

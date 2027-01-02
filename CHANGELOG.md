# Changelog

What each OpenClicky release changed, in the words the update dialog shows. One `## x.y.z` section
per version, newest first. The release script (`macos/OpenClicky/scripts/release.sh`) reads the
section for the version in `macos/OpenClicky/VERSION` and puts it in the Sparkle update dialog and
the GitHub release, so a publish refuses to run until this file has a section for that version.

Write for the person who sees the update prompt: what they can now do, in plain words, one bullet
per change with the gist in bold. Links, `code` and *italics* are fine; keep it to bullets and
short paragraphs.

Split a section by platform with `### All platforms`, `### Mac`, `### Windows` and `### Linux`
(leave out the ones with nothing new). The Mac update dialog shows All platforms and Mac; the GitHub
release page shows each platform under its own heading once that platform's files are attached
(`scripts/update-release-page.sh`, run by the Windows and Linux release workflows), followed by a
downloads table. Under a platform heading, don't start bullets with "Windows:" again.

## Unreleased

### All platforms

- **Kokoro and Parakeet download again.** Their makers replaced both files at the end of December, so a new download ended with "the download didn't match its checksum". A copy you already have keeps working.

### Mac

- **Long dictations with Parakeet are no longer lost.** A take of a quarter of an hour came back as a few words: the offline engine read the whole recording at once on release, which it cannot do past a few minutes. It now reads the take in half-minute pieces while you talk, cut where you pause, so release only reads the last bit, live words keep coming the whole way through, and a piece that fails is tried again.
- **A dictation that fails is kept to retry, whichever engine heard it.** Before, only a take heard over the network was kept; one that failed on this Mac (Parakeet, Apple's recogniser) was gone, and Parakeet could paste its last live words as if they were the whole take. Now the take is marked failed and its recording (up to an hour, was ten minutes) waits in Your words for a retry.
- **Hands-free ignores talk that wasn't meant for it.** A conversation in another language in the room, a single stray word, or Clicky's own words coming back through the speakers no longer become requests: they are dropped before any answer, and nothing they asked for is done.

### Windows

- **Simple requests happen at once, on your PC.** Type "open Notepad", "volume up", "search for rotary engines", "minimize everything" or "close this tab" (or say it holding Ctrl and Win with fast voice off) and it is done straight away: no wait, no picture of your screen, no AI. Anything else goes to Clicky as before. English only for now; Settings → Clicky → Simple requests stay on this PC turns it off.
- **Louder, quieter, tabs and flights.** Clicky can turn the volume up or down a step, close, open or reopen a browser tab, and search Google Flights.

## 0.16.0

### All platforms

- **A drawing on your ChatGPT plan starts while Codex is still writing it (Mac and Windows).** With Codex (your ChatGPT plan) answering, a drawing showed nothing until Codex had finished the whole thing, often twenty seconds or more. The first strokes now appear after about four seconds and the rest follows as it is written. Your own Codex tool servers and notify command are switched off for these answers.
- **Chemistry drawings come out right, and words stay on the card (Mac and Windows).** Asked to draw a compound, the drawing could be a few circles and lines placed by guesswork, with words running off the edge of the card. A structure is now drawn as its structural formula, the way a chemistry book writes it (bonds as lines, CH₃, OH and Cl written out, a circle in an aromatic ring), worked out from the compound itself. Words that would run off their card are moved back onto it, and written smaller when they are wider than it. Caffeine and other ring compounds with nitrogen or sulfur in the ring no longer get extra hydrogens in the 3D model.
- **Gemini 4 models answer.** A Gemini 4 model named in `shell.json` (`answerModels.gemini`, for example `gemini-4-hydrogen`) spent its whole answer thinking and often said nothing. Every Gemini model from 3 on is now asked to think briefly, as Gemini 3 already was.

### Mac

- **Arrange windows by voice.** "Put Premiere on the left and the terminal on the right", "tile my Chrome windows", "move the terminal to the right", "exit full screen", "make it bigger": Clicky moves the windows itself instead of telling you how.
- **Several things side by side.** "Find six videos about iPhone cases and show them side by side" or "show me six restaurants near me side by side" opens each in its own browser window, tiled across your screen.
- **Folders anywhere, videos by name.** "Open my Holiday Videos folder and make two folders in it called Premiere Pro Files and Exports" works wherever that folder is, and "play the Avengers Doomsday trailer" plays the video rather than showing search results.
- **Asks for Input Monitoring when it needs it.** If macOS stops letting OpenClicky hear the talk keys, it now asks for the Input Monitoring permission instead of silently doing nothing.
- **Fewer "I can't do that"s.** With fast replies, a request no quick action covers goes to the agent instead.
- **Simple requests happen on your Mac, at once, on every Mac.** Holding ⌃⌥ and saying "minimise everything", "bring the windows back", "search for rotary engines", "open my Downloads folder", "pause the music" or "check my email" is now understood on your Mac in a few milliseconds and done straight away: no pause, no screenshot sent, no answer credits used. It works on Intel Macs and on Macs without Apple Intelligence too. Anything else (a question, two requests in one, something on screen) goes to the cloud as before. Settings → Clicky → "Simple requests stay on this Mac" turns it off.
- **With your own OpenAI key, simple spoken commands are done on your Mac too.** On fast voice the same requests are heard by your Mac as you speak and done when you let go: OpenAI isn't asked and nothing is sent. Window and playback commands answer with a soft sound instead of a voice. The first time, macOS asks to allow Speech Recognition.
- **"Volume down" turns it down a step instead of muting.** Saying "volume down", "quieter", "louder" or "lower the volume" now moves the volume by a step from where it is; before, "volume down" could set it to 0. Silence only comes from asking for it ("mute", "volume to zero"). "Restore the window", "unminimise everything" and "show my windows again" now bring minimised windows back too.
- **No more "fast voice" switch.** With an OpenAI or Gemini key, replies are simply faster (about 2 seconds instead of 7), and Settings → Clicky says so in one line, "Fast replies". Without a key, the same line says what a key would give. If you had switched fast voice off, it is on again; switch "Fast replies" off to have your other answer source (a Claude plan, say) reply instead.
- **"Click Accept all" and "where's the share button?" are found on your Mac.** Holding ⌃⌥ and naming a button, link or tab now finds it on screen on your Mac, in under a second, with no screenshot sent: "click …" clicks it, "where's the … button" points at it. Anything that could send, buy or delete is pointed at and left to you ("Here's Send. I'll leave that one to you."). It only ever clicks inside the window in front, and never on a macOS permission prompt. When it isn't sure (two Reply buttons, say), it asks the cloud as before, and so do "open the first link" and "play the second video" for now.
- **Close, open or reopen a tab by voice.** "Close this tab", "new tab" and "reopen the last tab" work in the browser in front, done on your Mac at once. They never act in another app, so "close" can't close a window by mistake.
- **"Search for flights from New York to Singapore" opens Google Flights.** Done on your Mac, no cloud.
- **When Clicky can't do something you asked, it says so and shows you how.** Before, a request it had no way to do ("close this tab") was answered with talk alone.
- **Hands-free hears your first words after an answer.** For about a second after each answer it was deaf, so the start of what you said was lost and only the end was asked ("…from New York to Singapore"). It now listens straight away, and if you were already mid-sentence when it started listening, it waits for your next sentence instead of acting on half of one.
- **Tap ⌃⌥ twice for hands-free.** Clicky then keeps listening and answers whatever you say. Tap ⌃⌥ once or press esc to stop. Holding ⌃ and tapping fn twice still works. The double tap works on the first try even right after a question.
- **Fast voice hears the first thing you say.** Holding ⌃⌥ after Clicky had been quiet for a while could record nothing: macOS stopped the microphone a moment after it opened and Clicky never started it again, so only the second try worked. It now restarts by itself.
- **A chosen microphone keeps working when Bluetooth headphones connect.** With a microphone picked in Settings (a USB mic, say) and Bluetooth headphones connected, dictation, questions, hands-free and the microphone test heard nothing: the headphones took over as the Mac's sound output, and the chosen microphone could not run alongside them. A chosen microphone that is not the Mac's default is now recorded on its own, whatever is playing the sound.
- **Answers on your Claude or ChatGPT plan start about half a second sooner.** OpenClicky looked up where the Claude Code and Codex tools are before every answer and again before the follow-up questions. It now remembers the place for ten minutes.
- **Fast voice no longer waits three seconds over Spotify or a web page.** With an app like Spotify in front, or a browser with the page itself focused, every question waited 2.5 seconds for a text box that was not there. That wait now happens once, not before each question.
- **Saying yes to one of the day's jobs no longer blames the backend when the agent can't run.** Without the `openclicky` command-line tool on the Mac, OpenClicky now says so; when the agent itself fails, it says the details are in the log (where they now are) instead of "check the backend".
- **Clicky can carry out a task on screen, step by step.** Ask by voice for something that takes several steps in an app ("search for flights to Boston", "open settings and turn on dark mode") and Clicky does it itself: it clicks, types into the box and presses keys, looking at the screen again after every step. It never types into a password field or a terminal, takes at most 20 actions for one request, and esc stops it. Before, it could click a link but not type or press Return, and anything with several steps went to the agent, which works on files rather than app windows.
- **Send, Delete, Pay and the like are pressed once you say yes.** A button that sends, buys, deletes or confirms something used to be pointed at and left for you. Clicky now asks first ("Shall I press Send?") and presses it only when your next words say yes; the same goes for Return in a message or an email. Anything else you say leaves it alone.
- **After "Shall I press Send?", just answer.** With fast voice on the talk keys, the microphone opens by itself once Clicky has asked, so a yes no longer needs the keys held again. It sends your answer when you go quiet, and closes after five seconds if you say nothing.
- **Clicking finds the button on a wide screen or a long page.** "Click Send" in a Gmail draft could land far from the button, or be refused as not found, on a wide monitor or over a long inbox. Clicky now also asks the app which controls sit around its guess and in the window you are typing in, and "Send" beats "More send options" beside it.
- **Cards with a countdown ring close after 3 seconds.** Answers, follow-up questions and notices stayed for 8 to 30 seconds. They now all leave after 3; rest the pointer on a card to keep it open.
- **A first voice request no longer does nothing.** Right after signing in or switching fast voice on, the first request could be heard and then fail with "OpenClicky is not available", leaving the island on "looking at your screen". The voice session is now connected to the app before every turn.
- **Window screenshots work while OpenClicky is running.** Pressing ⇧⌘4, then space, and clicking a window saved an empty full-screen image instead of that window, because the screenshot tool picked OpenClicky's invisible overlay. It now picks the window you clicked.
- **A quick, wordless tap of the dictation key no longer types a stray word.** A tap that caught only a moment of room noise could be written down as "you" or "thank you" and pasted. A take in which the microphone heard no voice now pastes nothing, however short it was, and a tap that brief no longer tells you to check the microphone.
- **Models on your own computer, or any provider that speaks OpenAI's chat format, can answer.** Settings → Keys & Account has a new group, "Another provider or your own computer": type the address (for Ollama, `http://localhost:11434/v1`) and, if the service asks for one, a key. It works with Ollama, LM Studio, llama.cpp, Requesty and similar services; with a model on your own Mac, nothing about your question leaves it. Name a model, or leave it empty for the first one the service has that can see images (one that cannot see images cannot answer about your screen). Plain `http` is accepted only for a computer on your own network. The Windows app has had this since 0.11.0, under Settings → Clicky → Models; the names in `shell.json` are the same (`customOpenAIUrl`, `customOpenAIKey`, `answerModels.customOpenAI`).
- **Research jobs can reach the web, safely.** The agent's commands had no network, so research jobs from the day's offers came back saying they could not reach their sources. A job now gets one of two things, never both: the web with only its work folder (it cannot read your documents, projects or settings), or your folders with no internet. A web page can no longer talk the agent into reading your files and sending them somewhere.
- **Keys and browser data are closed to every job.** SSH keys, cloud credentials, `.env` files, browser profiles and OpenClicky's own keys cannot be read by anything the agent runs.
- **Finished Jobs in the menu bar.** The menu bar icon lists the jobs the agent has finished; choose one to see its result again, or open the folder its files are in.
- **A job you said yes to is not offered again.** The day's offers remember what you took and skipped for three weeks, not just yesterday.
- **Gemini Live no longer talks over a drawing.** With Fast voice on a Gemini key and Draw to explain on, a drawing question was answered by two voices at once: the drawing's own, and Gemini Live's. Gemini Live now steps aside for the drawing.
- **Answers in Italian and Portuguese.** Settings → Clicky → Language offers Italiano and Português.

### Windows

- **Captions set to Off also stops Teacher writing the reply out.** With Captions off and Teacher on, a quiet or muted PC still got the whole spoken reply as a handwritten note on screen. Off now means no note either; Teacher's lessons still appear.
- **Answers in Italian and Portuguese.** Settings → Clicky → Language offers Italiano and Português.
- **Dictation goes into web comment boxes.** YouTube's comment box, and other boxes a web page builds itself, were answered with "no text box. copied, press Ctrl+V". They are now recognised as text boxes.
- **Dictation on a PC whose user name has accented or non-Latin letters.** On-device dictation could fail with "the helper failed: Object reference not set to an instance of an object" when the speech engine could not open its model's files. It now reaches them by a name it can read, and if the model still will not load it says so in plain words.
- **A dictation that fails on this PC leaves its reason in the log.** "The helper failed" now comes with what went wrong and where in `app.log`, so a report can be acted on.

### Linux

- **One package to install.** A `.deb` brings everything OpenClicky needs, its launcher and icon, and Wayland's keyboard permission, so there is no dependency line to copy and no password prompt during setup. `install.sh` is one command: the `.deb` where apt is there, a virtualenv elsewhere.
- **Setup is two steps.** Screen and microphone, with free credits and nothing to fill in. The screen dialog names OpenClicky.
- **The Mac's look.** The island, pointer, captions, ask bar and setup card are drawn from the Mac's design, with see-through corners. The island has the Mac's notch shape, icon tabs, system rings, now-playing card and shelf, and is all black by default.
- **Settings like the Mac's.** Six pages in a sidebar, search that finds any row, a light/dark switch, and changes saved as you make them. Your words and How it writes are the Mac's pages: this week's bars, takes by day with copy, edit, retry and delete, and the dictionary, snippets and styles.
- **Clicky does more for you, as on the Mac.** "Search YouTube for…", "open downloads", "find the tax return file", "scroll down", "find refund on this page", "next tab", "hide everything" and "bring my windows back", "check my email", "draft an email to…" (opened, never sent) and "play blinding lights". A tab is picked by position, not by name.
- **The island no longer folds a moment after a touchpad click.** A tap, a resting finger and the scroll wheel were taken for the mouse moving away.
- **Models on your own computer, or any provider that speaks OpenAI's chat format, can answer**, the same as on the Mac: an address, an optional key and an optional model under Settings → Keys & Plans, or `customOpenAIUrl`, `customOpenAIKey` and `answerModels.customOpenAI` in `shell.json`. With Ollama or llama.cpp this gives answers with nothing leaving the computer.

## 0.15.2

### Mac

- **Nothing new on the Mac this time.** This release fixes an install problem on Windows 10.

### Windows

- **Parakeet and the offline voice install on Windows 10.** Their downloads ended in "it couldn't be unpacked: tar exited with 1", because Windows 10's own unpacker can't read the archive. When that happens the app now unpacks it itself. Nothing changes on a PC where the download already worked.

## 0.15.1

### All platforms

- **The free voice starts sooner.** It now plays while the sentence is still arriving instead of after it has downloaded, and the connection to our server opens while you are still talking. From India the first word now comes after about 1.1–1.2 s on Mac and Windows, instead of 1.6–3.4 s.

## 0.15.0

### All platforms

- **Pick the free voice.** Settings → Clicky → Voice now shows 16 free voices as tiles, each with a short sample: tap one to hear it, and answers use it from the next question. Picking one also makes the free voice the one that speaks.
- **A more natural free voice, and more of it.** The free voice now uses ElevenLabs' more natural model (Flash still reads Telugu, Bengali, Marathi, Kannada and Malayalam), and it lasts longer: 500,000 characters a month for an account and 60,000 before a guest confirms their email.
- **The free voice speaks instead of handing over to the local voice.** The server no longer checks the ElevenLabs plan before each answer, and the app now waits up to 4 seconds (was 2.5) for the first sentence. Before, an answer often started in the free voice's place with Kokoro or the system voice.

## 0.14.1

### Mac

- **Parakeet downloads again.** The offline Parakeet dictation model was replaced where we download it from on 7 November, so a fresh download stopped with "the download didn't match its checksum" and dictation stayed on Apple's recogniser. It installs again now; if it never finished for you, it downloads by itself after this update, or press *Download* in Settings → Dictation.

### Windows

- **Parakeet downloads again.** The offline Parakeet dictation model was replaced where we download it from on 7 November, so a fresh download stopped with "the download didn't match its checksum". It installs again now: press *Download* for Parakeet in Settings → Dictation. Thanks to Seneca57 for the report.

## 0.14.0

### Mac

- **Opening OpenClicky again opens its settings in the island.** From Spotlight, Finder or the Dock, while it is already running, you now get the settings dropping down from the notch instead of the older-looking window, which is still there behind *Open in window*.
- **Pick your talk keys.** Settings → Shortcuts → Talk to Clicky: ⌃⌥ (as before), ⌥⇧ or ⌃⇧. On Automatic, the default, it is ⌃⌥, or ⌥⇧ while VoiceOver is on, because ⌃⌥ is VoiceOver's own key. Pressing another key while holding the talk keys is now a keyboard shortcut, not a question, so a VoiceOver command or a ⌃⌥ shortcut in another app no longer starts Clicky listening. Thanks to u/linzjalinzj for spotting the clash.
- **VoiceOver reads the answers.** While VoiceOver is on, Clicky's answers and notices go to VoiceOver, in your own VoiceOver voice and speed, instead of a second voice talking over it (fast voice still answers in its own voice), and the pointer tells VoiceOver what it landed on ("pointing at save button"). Tapping ⌃ twice opens no text box while VoiceOver is on, since a ⌃ tap is how VoiceOver is silenced. Settings → General → VoiceOver reads answers.
- **Quicker answers on your ChatGPT plan.** Codex now answers with Clicky's own instructions in place of its coding-agent prompt, rather than on top of it: about 3,500 fewer tokens for every question. Thanks to u/cmon_io.
- **Pick your own dictation key.** Settings → Dictation → Dictation key → *Record a key…*: press any F-key, Home/End-style key, Left ⌥ or Right ⇧ and hold it to dictate, for keyboards whose fn key never reaches the Mac (many external ones keep it to themselves). While it is the dictation key, that key does nothing else.
- **Only one OpenClicky runs at a time.** Opening it again while it is already running brings the running one forward instead of starting a second copy that spoke every answer twice. macOS also no longer quits it for having no window open.
- **Choose any OpenRouter model.** Settings → Keys → OpenRouter → *Model*: type any OpenRouter model that can see the screen, or leave it empty for the default.

### Windows

- **Answers with your OpenCode Zen key.** Paste a key from [opencode.ai/zen](https://opencode.ai/zen) in Settings → Account → Your keys and Clicky answers through Zen, straight from your PC. It asks Kimi K3, which can see your screen; set another Zen model under `answerModels` → `openCode` in `%USERPROFILE%\.openclicky\shell.json`, as long as it reads images. Dictation clean-up on that key uses the quicker GLM 5.3 Flash.
- **Hands-free hears the rest of your sentence.** If you paused and then went on talking, the reply to the first half could block the reply to the rest, so Clicky answered only part of what you said. A reply that is still on its way is now dropped the moment you speak again.
- **Pick your own dictation key.** Settings → Dictation → Dictation key → *Record a key…*: press any F-key or Home/End-style key and hold it to dictate, for keyboards whose keys never reach the usual choices.
- **Choose any OpenRouter model.** Settings → Keys → OpenRouter → *Model*: type any OpenRouter model that can see the screen, or leave it empty for the default.

## 0.13.2

### Mac

- **Check Now no longer hides its answer.** Sparkle's windows ("You're up to date!", a new version, an error) now open above Settings and the island instead of underneath them, where the hidden alert made the app look frozen until its OK was found.
- **A DeepSeek key can answer.** Settings → Keys & Account → DeepSeek. The key goes straight to DeepSeek. Questions use `deepseek-flash`, which can see the screen, with thinking turned off so the spoken answer is not spent on it. Pick it under Clicky → Answers come from when another key is already set.
- **Dictation can be pinned to Chinese.** Settings → Dictation → Language → Pin one now includes Chinese. Apple's recogniser and the online engines hear it; Parakeet does not.
- **A follow-up changes the drawing that is up.** Ask "make the nucleus bigger", "colour the big gear red", "slow it down" or "hide the labels" and the drawing on screen changes, instead of being drawn again or drawn over.
- **Urdu and Arabic answers are spoken sentence by sentence.** The voice now starts at the first Urdu full stop (۔) or Arabic question mark (؟) instead of waiting for a long piece of the answer.
- **A safety filter is said plainly.** When the AI's safety filter stops a question or its answer, Clicky says so and offers to explain the ideas behind it, instead of "something went wrong". It remembers that, so "why?" next is answered knowing what happened.

### Windows

- **Dictation can be pinned to Chinese.** Settings → Dictation → Language → Pin one now includes Chinese. This PC's recogniser and the online engines hear it; Parakeet does not.

## 0.13.1

### Windows

- **Captions of what Clicky says.** The answer is written beside the pointer as it is spoken, for a noisy room, a laptop with the sound off, or anyone who reads along. By default they show when the answer can't be heard (you typed the question, or the sound is off or low); choose *Always* or *Off*, and the words' colour and glow, in Settings → Clicky → Talking → *Captions*.
- **Next questions.** After an answer, a card under the island offers up to three questions you might ask next; a tap asks one. They are made by your own key or model and never use the free credits. Switch it off in Settings → Clicky → Talking → *Next questions*.
- **A quiz on a drawing.** A finished drawing has a *Quiz me* button: a few questions on what was drawn, read aloud, answered by tapping, with the part each one is about swelling for a moment and a score at the end. Saying "quiz me" works too. Settings → Clicky → Drawings → *Quiz after a drawing* turns the button off, or asks after every drawing, for a child or a class.
- **A follow-up changes the drawing that is up.** Ask "make the nucleus bigger", "colour the big gear red", "slow it down" or "hide the labels" and the drawing on screen changes, instead of being drawn again or drawn over.
- **Play a drawing again.** *Play again* on a finished drawing, or saying "play it again", draws it once more with its own voice, without asking the question again.
- **Drawings follow the page when it scrolls.** A ring round a button, a highlight or an arrow to a line of code now moves with what it points at when that part of the screen scrolls, and fades when it scrolls out of sight. Cards, photos and 3D figures stay where they are.
- **The pointer and the island stay above a drawing.** A drawing used to hide the pointer pointing at it, its caption, the island and the orb.
- **Hear and speak with your own speech server.** Questions can be heard, and answers spoken, by models you run yourself on this PC or another one on your network: Ollama, Speaches or any server that speaks OpenAI's audio API. No account or key is needed, and nothing leaves your network. Set it up in Settings → Clicky → Your models → *Speech server*.
- **Clicky remembers how you want answers.** Say "use easier words", "keep it short" or "yes or no first" once and it stays that way. The three switches are in Settings → Clicky → *How it answers*.
- **The screens in Urdu.** With the screen language set to Urdu (Settings → Clicky → Talking → *Screen language*), the island, the first-run tour, the pointer's phrases, every notice, the tray menu, the Settings window, the island's plugins and the calendar are in Urdu, right to left, in a Nastaliq font.
- **Urdu and Arabic answers are spoken sentence by sentence.** The voice now starts at the first Urdu full stop (۔) or Arabic question mark (؟) instead of waiting for a long piece of the answer.
- **A safety filter is said plainly.** When the AI's safety filter stops a question or its answer, Clicky says so and offers to explain the ideas behind it, instead of "something went wrong". It remembers that, so "why?" next is answered knowing what happened.
- **An outage is said plainly, after one quiet retry.** When the AI that answers is down or overloaded, Clicky tries once more two seconds later, then says it is having trouble and to ask again in a minute, on your own key too.
- **Updates show as they happen.** When a new version has downloaded, a card under the island says it is ready, with *Restart now*, *Later* and *What's new*. Restart now shows the three steps, Download, Install and Open, and carries on into the new version. Later waits a day, and the update still goes in the next time OpenClicky starts.
- **Pick the pointer's colour and shape from tiles.** Settings → Clicky → Pointer shows each colour and shape as the pointer itself, instead of two lists.

## 0.13.0

### All platforms

- **The island is black by default.** The open island is now solid black like the notch, for everyone: this update switches the style to *Black* once, even if you had picked *Liquid Glass* or *Blend*. To have glass back, choose it again in Settings → Island → *Style*; your choice is kept from then on.

### Mac

- **The island's glow stays inside the island.** The coloured light at its bottom corners used to spill past the island and was cut off in a square; it now sits inside the black shape.
- **A drawing on its way now shows and says so.** Ask "how does a jet engine work?" and, while the drawing is being prepared, a pencil sketches beside the pointer with a short caption, and Clicky says "Let me work out how to show that" after about a second. Before, there could be many seconds of nothing, and it looked as if the question had been lost.
- **A handheld push-to-talk device can drive Clicky.** If you own a WhisPrompt handheld, switch on *Handheld devices* in Settings → Island → *More*. Its buttons then work without the maker's app running: by default the main key dictates (press to start and stop, or hold), pressed twice it opens the box to type a question, and the other two keys are Enter, Delete (hold it to keep deleting) and ⌘Z. Pressing the wheel opens a stack of your open windows: turn the wheel to choose one and press again to go to it. Pressing the wheel twice switches *tab cycling* on: the wheel then moves between the tabs of the app in front (Terminal, a browser), and pressing twice again ends it; it also ends by itself after 30 seconds. A *Handheld* page appears in Settings while the switch is on: choose what every press, double press and hold does, including a key or shortcut of your own. *See the device in 3D* on that page downloads a picture of the handheld (13 MB, once) to click its buttons on. *Use its microphone while it is connected* records everything Clicky listens to through the device, and Settings → Dictation then shows it as the microphone in use; pick another there to stop. The touch pad keeps working as a mouse, and so does the wheel outside those two modes. Everyone else sees one switch and nothing runs until it is on.
- **A microphone at a different sample rate is no longer silent.** Choosing a microphone that runs at another rate than the Mac's own (a 16 kHz USB microphone, for example) could record nothing at all, so every take ended in "didn't catch that". It is now recorded in its own format.
- **Clicky can say when a coding agent in a terminal is done.** With the *Coding agents* tool on, switch on *Tell me when a session finishes or needs me* (Settings → Island): the island says when Claude Code or Codex finishes, and when a session has sat on one step for a while and may be waiting for you. *Go to it* brings that terminal forward. The second notice is a guess from the session's log, which does not record a permission prompt.
- **Typed questions are drawn too.** With fast voice on, a question typed into the island (⌃ twice) such as *how does a depth camera work* was only answered in words; it is now drawn and explained like a spoken one.
- **The pointer moves with more life.** When Clicky points at something, the pointer leaves a short streak on a long flight, lands a touch small and fills out, and a ring opens where it arrives; while it stays there its glow breathes. Short hops are quicker (0.4 s instead of 0.6 s). Beside your mouse it follows a little more softly, bobs gently for a few seconds when you stop and while Clicky speaks, shows a soft halo around the bars while it listens, and three dots taking turns (instead of a spinner) while it thinks. With Reduce Motion on, in macOS or in Clicky's settings, none of this loops: flights go straight, and the halo, glow and dots hold still.
- **Drawings are drawn by a pen you can see, and hear.** When Clicky explains something by drawing, a small pen now flies to each mark and draws it: ink that presses in and lifts off like a real stroke, quicker over short marks and longer over long ones, each one starting as the last is finishing, and timed so a sentence's marks end as the sentence does. With *Sounds* on (Settings → Dictation), the pen makes a quiet hiss that rises and falls with its speed and a soft tick when a dot, a card or a photo lands; every sound is made by the app as it draws. With Reduce Motion on, marks simply appear in place, still in step with the voice.
- **Clicky offers to take jobs on.** Once a day Clicky can offer up to six jobs it could do by itself: a draft, some reading, a list, a check. The island says how many, and *Show me* deals them out of the notch as paper cards. Rest the pointer on one and its plan slides out from under it: the steps, about how long, and what you get back. *Go ahead* stamps the card and hands it to the agent, *Change it* lets you type what should be different first, and *Bin it* crumples it into the bin. Jobs you accept run one after another, and nothing is sent, posted or changed for you: you get drafts and reports. Afterwards Clicky asks once whether the set was worth offering, and tomorrow's follows your answer. Off until you switch it on in Settings → Clicky → *Offer to take jobs on*, because the cards are written from your calendar's next days, your notes pad and the titles of your recent Claude Code and Codex sessions, and that summary goes to whoever answers your questions. Needs your own key or plan. The menu bar's *What Could You Take On Today?* asks for a set any time.
- **The island moves as one piece.** Opening, closing and every card now reshape on the same quick curve, with the contents fading in as it opens. While Clicky listens, thinks, speaks or has an agent working, a soft light in that state's colour shows under the island's corners.
- **Rest the pointer on the notch to open the island.** Hold it there for a moment and the island opens, and closes when you move away; a click still keeps it open. Switch it off in Settings → Island → *Open when the pointer rests on it*.
- **A card when a job is done.** When an agent finishes, the island says so with an *Open* button, and the card goes away by itself (rest the pointer on it to keep it).
- **Typed questions get their answer in words too.** Ask with ⌃ twice and the island opens a reply card: a typing bubble that becomes the answer as it arrives, read aloud as before. Hand a job to the agent and the card shows its steps ticking off, then the result with an *Open* button. The card goes away by itself once you have had time to read it; rest the pointer on it to keep it.
- **Next questions.** After an answer the island offers up to three questions you might ask next; a click asks one. It costs one small extra request on your own key or plan and never uses the free credits. Switch it off in Settings → Clicky → *Next questions*.
- **The text box remembers.** What you typed and did not send is still there the next time you open it.
- **Settings drop down from the island.** The gear on the island, and *Settings…* in the menu bar, now unfold the island into your settings instead of opening a window: the same six pages, with search. A button at the top opens the same page in the window when you want more room.

## 0.12.2

### Windows

- **Dictation types into Command Prompt and PowerShell windows.** Words said in a classic console window were left on the clipboard, or "moved to text box" with nothing arriving. They are now typed at the prompt, on one line, so a take never presses Enter for you.
- **A quick tap of the dictation key does nothing.** With hold to talk, a tap (or Ctrl+C with a Ctrl key dictating) no longer beeps, flashes the orb or says "cancelled". The orb and the sound come once the key is held.
- **Windows speech listens in your speech language.** Where Windows has no speech pack for your region (English in Singapore, say), Windows speech now listens in your Windows speech language instead of whichever English came first.
- **Online speech is your switch to flip.** When Windows dictation needs online speech recognition, the card on the island now opens Settings, Privacy & security, Speech for you to turn it on, instead of changing the setting itself. The card goes away by itself once it is on.
- **"Later" hides only that card.** Saying later to the microphone card no longer hides the online speech card when Windows dictation first asks for it.

## 0.12.1

Fixes found in a tester's log.

### All platforms

- **3D drawings keep their arrows.** Some 3D drawings lost their arrows, because the arrows were written in a way a turning figure cannot draw. Clicky is now told to draw them on the figure itself.

### Mac

- **Hands-free hears the rest of your sentence.** If you paused and then went on talking, the reply to the first half could block the reply to the rest, so Clicky answered only part of what you said. A reply that is still on its way is now dropped the moment you speak again.
- **Clicky remembers what it drew.** After a drawing, the fast voice was never told one had been made, so a follow-up had nothing to go on. It is told now.
- **The first dictation after a quiet spell is tidied too.** On Macs that clean up dictation with Apple Intelligence, the model now wakes while you speak, instead of making the first take go in untidied because it took too long to load.
- **"Play a song" finds the song again.** Without a Spotify key of your own, asking for a song only opened Spotify's search, because the song lookup on our server was not set up. It is now, and this one needs no update.

## 0.12.0

With thanks to [darkworks](https://github.com/darkworks), who taught the drawing stage the new drawings below.

### All platforms

- **Molecules in 3D.** Ask "what is aspirin made of?" or "what does a water molecule look like?" and Clicky builds a ball-and-stick model with its real shape and the usual colours. Questions about what something is made of, a known chemical, or numbers over time are now drawn instead of only answered in words. By darkworks (PR #50).
- **Machines that work.** Gears that mesh, a bike chain, an engine's crank and piston, a pump jack: each part turns at the right speed and the right way. By darkworks (PR #51).
- **Biology, drawn.** DNA that pairs, unzips, copies and is read; animal, plant and bacterial cells cut open with their parts in place; blood going round the heart, lungs and body; a cell dividing, one phase per sentence. By darkworks (PRs #55, #57, #58, #59).
- **Graphs and timelines.** "How has the world's population grown?" or "the big moments in the history of computers" are drawn to scale, with labels kept clear of the lines. By darkworks (PR #49).
- **Labels that don't overlap.** A drawing's labels now move out of each other's way. By darkworks (PR #48).
- **"3D" alone no longer means a drawing.** "What's the best 3D printer?" gets a plain answer; "show me in 3D" still draws.
- **Ask first, sign up later.** With no key and no account, your first question starts the free trial the welcome tour offers and gets an answer, instead of being told to add your email. Add your email in Settings later to keep going.
- **No robotic voice for account notes.** Notes like "your sign-in has expired" or "you've used today's free allowance" are now recorded in Clicky's own voice, so they sound right even before there is a voice to answer in. A voice you picked yourself still says them.

### Mac

- **No crash after unplugging a headset.** Dictating after a headset or dock came off could take the whole app down: the microphone engine still described the headset while the Mac's own microphone runs at a different rate. The next take now starts a fresh engine whenever the input changed.
- **A closed lid no longer means a silent take.** A MacBook's own microphone is off in hardware while the lid is closed, yet macOS still falls back to it when a headset drops. With the microphone on Automatic, OpenClicky now records from another connected microphone instead (a USB receiver, an iPhone), and when there is none it says the lid is the reason rather than "check the microphone".
- **A clear note when your free trial ends.** If you tried OpenClicky without an email, it used to ask for "the code from the email" when your free days ran out, in a robotic voice, and then go quiet. It now says your trial has ended, opens Keys & Account so you can add your email, and shows the note beside the pointer every time you ask.
- **Hands-free works with the lid closed.** With the lid closed (or with a microphone you chose in Settings), hands-free failed to start at all. It now records from that microphone and finishes its answers: since only the Mac's own microphone can cancel Clicky's voice, the microphone pauses while Clicky speaks, so press esc to interrupt it there.
- **Account notes in your voice.** Notes about your free allowance now play in the voice you picked (Kokoro, or a key's voice) instead of the Mac's built-in voice.
- **Answers with your OpenCode Zen key.** Paste a key from [opencode.ai/zen](https://opencode.ai/zen) in Settings → Account → Your keys and Clicky answers through Zen, straight from your Mac. It asks Kimi K3, which can see your screen; set another Zen model under `answerModels` → `openCode` in `~/.openclicky/shell.json`, as long as it reads images. Dictation clean-up on that key uses the quicker GLM 5.3 Flash.
- **The Dock icon goes away again.** After the OpenClicky window had been opened once, its Dock icon stayed even after you closed the window. It now leaves with the window, as a menu-bar app should.

### Windows

- **Urdu (اردو).** Pick it under Settings → Clicky → Language and Clicky answers, speaks and draws in Urdu. With a Gemini key it also hears Urdu, which Windows' own speech engines can't. By darkworks (PR #46).
- **Gemini voices.** With a Gemini key, choose from all 30 Gemini voices under Talking; the fast voice uses the same one. By darkworks (PR #46).
- **One Explorer window for your saves.** Saving a drawing as a picture or video selects it in the Explorer window already open on its folder instead of opening a new one each time. By darkworks (PR #47).

## 0.11.0

With thanks to [darkworks](https://github.com/darkworks), who wrote the drawing stage both apps draw on and brought the Windows app its 3D figures, own-model answers, voice control and more, and to [Tan Wei Jie (Justin)](https://github.com/weijietan97), who maintains the Windows app.

### Mac

- **Draw to explain.** Ask "how does a jet engine work?", "what's inside this?" or "why is the sky blue?" and Clicky draws on your screen while it talks: a diagram or a turning 3D model built part by part, each part drawn as its sentence is spoken. When it is done the drawing shrinks into a bubble beside the island; click it to bring it back, and ask again while it is open to build on it. Only questions a picture really explains are drawn; everything else is answered in words as before. On by default: Settings → Clicky → Draw to explain. The drawing stage itself (`draw-stage/`) is shared with the Windows app and was written by darkworks for Windows PR #39.
- **Drawings on fast voice too.** With fast voice on, a question a picture explains is drawn and narrated by the answer voice while the fast voice steps aside, then it carries on with what was drawn in mind. Start talking over a drawing to stop it; it keeps what was drawn and goes to its bubble.
- **Mirror.** A quick look at yourself before a call: the camera button in the island's toolbar opens a live mirror where now playing sits, and closes it again. Nothing is recorded or sent anywhere. macOS asks for the camera the first time.
- **The Teacher is built in.** It is always on the island with one switch, on its row and under Settings → Island → Teacher, which turns lessons on and off; nothing to install. Off until you switch it on.
- **Now playing, Shelf, Timer and Mirror are on from the start.** Coding agents, Clipboard, Notes and System stay off until you switch them on under Settings → Island (Coding agents asks for your Keychain to show Claude's plan limits). Anyone who already chose their own set keeps it.
- **A sharper island.** The open island no longer shows a faint box behind it (its shadow was being cut off at the window's edge), the agents' running bar stays inside its row, and the busy strip's words cross-fade instead of jumping.

### Windows

- **Draw to explain.** Ask "how does a jet engine work?" and Clicky draws on your screen while it talks: a diagram or a turning 3D model built part by part. Ask again to build on it, drag or resize it, and save it as a picture or a video with its voice. To ask about one part of the screen, press Ctrl+Alt+M and circle it. On by default; the switch is on the island's Teacher row and in Settings. By darkworks (PR #39).
- **More by voice and mouse.** "Press tab three times", "copy that" and "minimize this window" work by voice, and you can talk by holding a mouse side button. By darkworks (PR #39).
- **Make it yours.** Give the assistant its own name, and pick the pointer's colour and shape under Settings → Clicky. By darkworks (PR #39).
- **Clicky's settings in sections.** Settings → Clicky opens in the sidebar into Talking, Hands-free, Pointer, Drawings, Your models and More, one section at a time. By darkworks (PR #42).
- **Answers from your own models.** Ollama, LM Studio or any OpenAI-compatible server (vLLM, llama.cpp, LocalAI…) can answer: give its address under Settings → Clicky → Your models, press Turn on to list what it serves, then pick it under Answers come from. No key needed; in Automatic they come after your own keys and before the plans. By darkworks (PR #41).

## 0.10.2

### Mac

- **A brighter icon, in the colour you pick.** The icon is now a white mark on a bright red tile. Settings → General → App icon switches the Dock to Ultraviolet, Sunset, Paper or Aqua; Finder and Launchpad keep the red one.
- **Settings in six pages.** Dictation, Clicky, Island, Keys & Account, Privacy and General, each with a header card and a search box above them. What you rarely change folds into "More" at the bottom of each page.
- **The island's home.** The open island shows now playing, your calendar, the weather and CPU and memory side by side, in liquid glass, blend or black. Timer, Notes and Clipboard join the Shelf as buttons in the island's band. Hovering the island grows it sideways along the menu bar, with downwards kept as a choice.
- **OpenClicky has its own address: [openclicky.org](https://openclicky.org).** The old address still works.

### Windows

- **Settings in six pages.** Dictation, Clicky, Island, Keys & Account, Privacy and General. What you rarely change folds into "More" at the bottom of each page. The orb, Your words, How it writes and Calendars open from a row with a back button, and the light/dark choice sits at the window's top right. The Region choice is gone: Sarvam and the Indian languages show when you already use them.
- **Pick the app icon's colour.** Settings → General → App icon: Signal, Ultraviolet, Sunset, Paper or Aqua, on the window, the taskbar and the tray.
- **The island's home.** The open island shows now playing, your calendar, the weather and CPU and memory side by side, in liquid glass, blend or black. Timer, Notes and Clipboard join the Shelf as round buttons in the island's band. Hovering the island grows it sideways along the top edge, with downwards kept as a choice.

## 0.10.1

### All platforms

- **Fast voice and hands-free with a Gemini key.** A Gemini key now runs the fast voice lane and hands-free, not only an OpenAI key. With both, Settings → Voice picks which; Automatic stays on OpenAI.

### Mac

- **Move around by voice.** "Click the first link" clicks it in the tab you're looking at ("open it in a new tab" for another); cookie banners' "Accept all" and videos work too ("stop the video" clicks it), while anything that sends, buys, deletes or confirms is only pointed at. "Switch to the YouTube tab", "next tab"; "scroll down", "scroll a little", "scroll to the top"; "scroll down slowly" glides a page so you can follow it, and "keep scrolling" moves at reading pace until you say stop or press esc. "Open my Downloads folder"; "look for my tax return" finds the file and selects it in Finder; "find price on this page" searches the page with its find bar.
- **Hands-free without a key.** With fast voice off, hands-free still listens on your Mac and Clicky answers once you stop talking. "That's all, thanks", "stop listening" or "ok bye" ends it.
- **The free voice speaks first.** Answers use your account's voice before Kokoro, and if it's slow or fails, the rest of that answer switches to the voice on your Mac instead of going quiet. Kokoro no longer downloads by itself.
- **Live facts are looked up.** "What's the weather outside?" is searched and read from the results instead of "I can't check".
- **"Show just the Terminal" brings back only the Terminal** after "minimize everything", and only windows Clicky minimized come back.
- **Fix: "play the first song in my favourites" no longer resumes a paused YouTube video.** Playback that names an app, song or list goes to Clicky, and play and pause go to the music player instead of the media key.
- **Dictated questions stay questions.** The clean-up no longer answers a question you dictated; it keeps your words.

### Windows

- **Island plugins.** Switch on System, Shelf, Coding agents, Now playing or Teacher under Settings → Plugins. The open island shows what's happening (your words while dictating, an agent's progress), and a small capsule flips between components. Drop files on the island to keep them on the Shelf; Now playing works with any player that reports to Windows.
- **Teacher: Clicky draws while it explains.** Ask "teach me how a rainbow forms" and the lesson is drawn in handwriting on your screen, stroke by stroke, while the pointer flies to each label; a real picture from Wikimedia Commons comes up when a drawing can't show it. If you typed the question or your sound is low, the answer is written on screen too. Esc, the ✕ or your next question clears it.
- **Do things by voice.** "Search YouTube for lo-fi", "minimize everything" and "bring them back", "play Blinding Lights" and "stop that song", "check my email", "draft an email to Ana saying I'll be late" (Gmail or Outlook on the web; never sent). Live facts like the weather are looked up and read from the page instead of "I can't check".
- **Hands-free without a key.** With fast voice off, hands-free still listens on your PC and Clicky answers once you stop talking. Say "okay, that's all I need for now" to end it, on fast voice too.
- **You stay in control.** Esc stops anything Clicky is doing: listening, thinking, speaking, or a guide waiting for your click. Clicky pauses a moment before sending your screen ("esc to cancel"; Settings → Privacy & Security turns it off), notices when you click somewhere other than where it pointed, and says what to look for when it isn't sure instead of pointing at the wrong thing.
- **Move around by voice.** "Click the first link" clicks it and says what opened, in the tab you're looking at ("open it in a new tab" for another); cookie banners' "Accept all" and videos work too, while anything that sends, buys, deletes or confirms is only pointed at. "Switch to the YouTube tab", "next tab"; "scroll down", "scroll a little", "scroll to the top"; "scroll down slowly" glides a page so you can follow it, and "keep scrolling" moves at reading pace until you say stop or press esc. "Open my Downloads folder"; "look for my tax return" finds the file and selects it in File Explorer; "find price on this page" searches the page with its find bar.
- **"What is this?" means what's under the mouse.** A close-up around the pointer goes with each question, and the pointer finds a window's close, minimize and maximize buttons exactly.
- **"Rephrase this" rewrites in place on the fast voice lane.** Highlighted text, or the box you're typing in, is replaced with the new version; Ctrl+V puts the original back.
- **The free voice speaks first.** Answers use your account's voice before Kokoro, and if it's slow or fails, the rest of that answer switches to the voice on your PC instead of going quiet. Kokoro no longer downloads by itself.
- **Dictated questions stay questions.** The clean-up no longer answers a question you dictated; it keeps your words.
- **No more docking the pointer in the island**, as on the Mac.
- **Fix: dictation into a web page you haven't clicked into** now asks you to click a box instead of pasting into the page.
- **Fix: right Alt works on laptops with no right Ctrl** even if you skipped the tour.
- **Fix: voices and speech models are used only once fully unpacked**, so a fresh install no longer speaks or listens with a half-downloaded model.

## 0.10.0

### All platforms

- **Fix: the Kokoro voice downloads again.** Its download failed its check after the archive was re-packed upstream.

### Mac

- **Tell the Mac what to do.** With hands-free on (or holding ⌃⌥), a command is done and confirmed in a few words instead of taught: "minimize everything" (and "bring them back"), "search for rotary engines" or "search YouTube for lo-fi", "check my email", "draft an email to Ana saying I'll be late", "play Blinding Lights", "stop that song". A question ("how do I minimize this?") still teaches and points.
- **Email is never sent by voice.** "Check my email" reads the unread senders and subjects from Apple Mail, or opens your Gmail inbox and reads what's on screen; "draft an email" opens a new message with the recipient and a short body filled in, for you to read and send yourself. Settings → Voice → Doing things picks the inbox (Automatic is Apple Mail when it's set up here, else Gmail).
- **Play a song in Spotify by name.** The song is looked up on OpenClicky's Spotify app (only the words leave your Mac) and the desktop app plays it; with your own Spotify client credentials in Keys & Plans the lookup goes straight to Spotify. If the lookup can't answer, Spotify's own search opens for you to pick. "Stop that song" pauses the player itself, so it can never start something by mistake.
- **It looks before it speaks.** After an action that changes the screen (a page opened, a search, Gmail), Clicky takes a fresh look and describes what's there now.
- **Simple requests are done on your Mac.** "Open Safari", "set the volume to thirty", "pause the music", and "make this shorter" with text in front of you are understood by Apple Intelligence on Macs that have it (macOS 26): no screenshot is sent, no credits are used, and the answer comes in about a second. Everything else goes to Clicky as before. Settings → Clicky → Simple requests stay on this Mac.
- **Say goodbye to end hands-free.** "That's all I need, thanks", "stop listening" or "ok bye" now ends hands-free: Clicky says goodbye, closes the microphone and goes back to push-to-talk. A plain "thank you" keeps it listening.
- **"Rephrase this" rewrites in place in Apple Mail too.** With the cursor in an email body and nothing highlighted, "rephrase this so it sounds professional" rewrote nothing, because Mail's message body reports no text to Accessibility. Clicky now reads the box from the screenshot and, when you ask for a rewrite, selects it and pastes the new text. ⌘V puts the original back.
- **The island is solid black again when it opens.** The black melting into glass was harder to read, and its Glass level slider is gone from Settings → General.
- **No more docking the pointer in the island.** Parking it in the notch added nothing: the pointer already rests out of sight and comes back when you shake the mouse or when Clicky needs it. The option is gone from Settings, the menu bar and the island, which also gives the island's shortcuts more room. If you had it docked, it now follows "The pointer shows" in Settings → Clicky like everyone's.
- **Fix: dictation that heard nothing on some Macs.** Since 0.8.1, on some Macs every take ended in "didn't catch that" and the microphone test stayed flat, though the microphone worked everywhere else. OpenClicky now leaves the Mac's default microphone alone, as it did before.
- **Fix: the pointer finds a window's close, minimize and zoom buttons exactly.** Asked how to minimize the Terminal, it pointed at the menu bar; the three buttons are too small for a screenshot to place, so macOS is asked where they are instead.
- **Fix: "this tab" means the window in front.** With a terminal in front of Chrome, "minimize this tab" sent the pointer to a Chrome tab behind it. A browser behind the front app is now only pointed at when you name the site ("my Reddit tab").
- **Fix: the hands-free shortcut works.** Holding ⌃ and tapping fn twice did nothing on Macs with a Globe key, because macOS sends an extra Globe key event after each fn tap that cut the double tap short. The island now shows the shortcut in the right order too: hold ⌃, tap fn twice.
- **Fix: your music stays at full volume while Clicky is idle.** With the fast voice lane, other apps' sound could stay turned down until you quit OpenClicky. The microphone is now opened only when you press the shortcut.

### Windows

- **Dictation works the moment it's installed.** A small English speech model (Moonshine) now comes with the app, so the first take is heard on your PC with no download and no "turn on online speech" prompt. Parakeet still downloads after the tour and takes over; Windows speech recognition stays a choice in Settings → Dictation. If you already picked Windows speech, you stay on it. A take that starts with a long pause no longer ends in "didn't catch that" after the words showed live.
- **Works on laptops with no right Ctrl.** The tour's first step says "hold right ctrl or right alt", and right Alt (just right of the space bar) works from its very first press and stays the dictation key. Left Ctrl is left alone for copy, paste and selecting: holding it on that step points you at right Alt instead. With a key other than right Ctrl dictating, the shortcuts, cards and tour voice say "Ctrl + Win" for talking to Clicky, and either Ctrl works for it.
- **Dictate into a terminal.** Windows Terminal, PowerShell and Command Prompt count as a place to type, so holding the key there no longer says "no text box"; the words are pasted at the prompt.
- **The tour keeps one voice.** Whichever dictation key you have, the tour's lines are spoken in the same recorded voice as the rest, instead of switching to the PC's own voice for "hand me a task" and the other lines that name keys.
- **No robotic voice while Kokoro downloads.** A voice that can't speak yet (Kokoro still downloading, a key that's missing) hands over to your account's free voice rather than this PC's built-in one.
- **Hovering the island only peeks.** The pointer over the island grows it a little and shows "click to open"; a click opens the panel, as on the Mac.

## 0.9.3

- **Teacher: Clicky draws while it explains.** Ask "teach me how Pythagoras works", "how does a rotary engine work compared to a normal engine" or "explain refraction" and the lesson is drawn in handwriting in the emptiest part of your screen (ink on a white page, chalk on a dark one, a paper sheet when there's no room), stroke by stroke, with labels and arrows, while the pointer flies to each label. When a drawing can't show it well, a real picture from Wikimedia Commons comes up instead. Esc, the ✕ beside the drawing, or your next question clears it. Switch it on under Settings → Plugins → Teacher.
- **"Solve this" writes out the working.** With a problem on screen, "solve this" or "work this out step by step" puts the worked solution next to it, one step per line, the answer in red.
- **Answers you can read when you can't listen.** If you typed the question, your sound is muted or the volume is low, the answer is written on screen too.
- **Works without an OpenAI key.** Lessons are drawn by whatever you have: an OpenAI or Anthropic key, another API key, or a free OpenClicky account (about 3–5 seconds). The fast voice lane still needs your own OpenAI key.
- **"Rephrase this" rewrites in place on the fast voice lane too.** With your own OpenAI key, highlighting text (a Gmail draft, say) and asking to rephrase, shorten or polish it replaces the text instead of reading a new version out. Asking *how* to rephrase it is still answered in words. ⌘Z gets yours back.
- **Fix: dictation with no text box selected no longer loses your words.** In Chrome with nothing clicked, the page itself counted as a text box, so the words were pasted into nothing and your clipboard put back. Now Clicky asks you to click into a box, waits for it, and pastes there, or leaves the words on the clipboard for ⌘V.

## 0.9.2

- **Esc stops Clicky at any time.** While it listens, thinks, speaks or guides you, Esc (or a click on the island) stops it. A stopped answer never carries out an action, and the island can now stop the first step of a guide too. Esc during a dictation take still only cancels the take.
- **A moment before your screen is sent.** After you ask, the island shows "sending your screen · esc to cancel" for about a second; cancel and nothing is captured or sent. The next steps of a guide don't pause again. Switch it off under Settings → Privacy ("Pause before sending my screen").
- **"That wasn't the spot I pointed at."** In a step-by-step guide, a click well away from where the pointer pointed is noticed, and Clicky looks again and points you back.
- **"Not sure" instead of a confident wrong point.** When Clicky can't find what you asked about, the pointer stays put, it tells you what to look for, and the island reads "not sure · tell me what you see".
- **A new island.** Black melting into glass with notch-shaped corners; hovering peeks and a click opens the panel. Optional plugins, all off until you switch them on under Settings → Plugins: System (CPU, memory, disk and battery), Shelf (drop files on the island, drag them back out), Coding agents (what a Claude Code or Codex session is doing) and Now playing (Music and Spotify, with controls).

## 0.9.1

- **"Rephrase this" works in Gmail, Chrome and Electron apps.** Chrome, Edge, Brave, Arc and Electron apps keep their accessibility tree switched off until an assistive app wakes it, so OpenClicky found nothing to write over and only read a rewrite out. It now wakes the tree, and where a highlight still cannot be read it copies the highlight itself (your clipboard is put back) and replaces it in place. With nothing highlighted, it asks you to highlight the text instead of reading a rewrite out. Mac and Windows.
- **Parakeet on every Mac.** Offline dictation with Parakeet downloads on its own once the tour is done, on macOS 26 as well. "Clean up my words with AI" is on from a fresh install; switch it off for live typing.
- **Permissions, announced.** The first setup card says four permissions are coming and names them, with a tick under the cards as each one lands.
- **"What is this?" means the pointer.** The question now carries where the mouse is, with a close-up, so asking about a desktop item answers about that item rather than the window in front. Asking the same thing again within three minutes tells the model its first answer probably missed.
- **Windows: right Ctrl dictates, right Ctrl + Win asks.** Hold right Ctrl to dictate and let go to paste, as on the Mac ("Tap to keep listening" in Settings → Dictation brings the tap-toggle back). Win joining a held right Ctrl asks instead. The tour says the Windows keys in the app's own voice.
- **Windows fixes.** A dictation that ended with nothing pasted and a busy microphone after the first take; an error logged on every quit; online speech recognition can be switched on from the island in one click; spoken numbers in a folder name become digits.

## 0.9.0

- **OpenClicky for Windows.** A native Windows app for Windows 10 (2004 or later) and 11, x64 and ARM64, contributed by [Tan Wei Jie (Justin)](https://github.com/weijietan97). Hold **Ctrl + Win** to ask and the pointer shows you where; hold **right Ctrl** to dictate. It has the island, the tours, every settings page, skills, offline dictation (Parakeet) and voice (Kokoro). Download `OpenClicky.Windows-win-Setup.exe` (x64) or the `arm64` one from the release, or go to [openclicky.flowsxr.com/download/windows](https://openclicky.flowsxr.com/download/windows/). It is not code-signed yet, so SmartScreen may warn: choose *More info*, then *Run anyway*. After that it updates itself.
- **Skills arrive by pull request.** App skills are written as files and reviewed on GitHub. There's a "Request a skill" form for people who'd rather not write one. Drafting a skill inside the app is gone.

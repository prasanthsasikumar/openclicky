# Discoverability: repo description, topics and listings — December 2026

Why: on 2026-12-18 a search for OpenClicky by anything but its domain found other projects, and none of
the "open-source alternative" lists that appeared after OpenAI Skydive launched (2026-12-14) include it.
The repository description, the README's first line and the site all said "for macOS", and search
engines and forks repeat that. Nothing below has been done yet; every item needs Prasanth's go.

Rules for all of it: say only what the README and CHANGELOG back; no "#1" or "best"; say where others
lead (Freefall has a Background mode, an MCP server, model-free instant commands and published
benchmarks). Official links only: openclicky.org and the GitHub repo.

## Repository description (proposed)

Now:

> Free, open-source voice assistant for macOS: ask about your screen and a pointer shows you where,
> dictate anywhere (offline by default), hand tasks to a Codex agent. Your own key or a free account. MIT.

Proposed:

> Free, open-source voice and screen assistant for Mac, Windows and Linux: ask out loud and a pointer
> shows you where, it clicks and scrolls when told, dictates anywhere (offline by default) and draws to
> explain. Any model, your own key or a free account. MIT.

"Any model" is shorthand for the list under Models in the README; drop it if that reads as too much.

## Topics (proposed)

GitHub allows 20. Now (18): accessibility, ai-agent, ai-assistant, anthropic, codex, dictation, llm,
macos, macos-app, menubar-app, open-source, openai, openai-realtime, productivity, speech-to-text,
swift, voice-assistant, voice-control.

Add (8): windows, linux, computer-use, screen-agent, desktop-agent, gemini, ollama, skydive-alternative.

Drop (6) to stay at 20: macos-app, menubar-app, openai-realtime, swift, llm, productivity.

Result (20): accessibility, ai-agent, ai-assistant, anthropic, codex, computer-use, desktop-agent,
dictation, gemini, linux, macos, ollama, open-source, openai, screen-agent, skydive-alternative,
speech-to-text, voice-assistant, voice-control, windows.

`ollama` is true on Windows today and on the Mac only from the next release; hold it until then if that
matters. `skydive-alternative` is the topic the star-ranked roundups are built from.

## Blurb to paste

Short:

> OpenClicky is a free, open-source (MIT) voice and screen assistant for Mac, Windows and Linux. Hold a
> shortcut and ask out loud: a pointer flies to the answer on your screen while it is spoken, and it can
> click, scroll, dictate into any app and draw an explanation. It works with your own key (Claude,
> OpenAI, Gemini, OpenRouter and others, or a Claude or ChatGPT plan) or a free account; the Mac app is
> notarized and runs on Intel as well as Apple Silicon.

One line:

> Free, open-source voice and screen assistant for Mac, Windows and Linux: ask out loud, a pointer shows
> you where.

## Where to list

| Place | How | State |
|---|---|---|
| opensourcealternatives.to | "Submit your project" form at `/submit`; list as an alternative to OpenAI Skydive | submitted 2026-12-20 (free tier); badge added to the README and the site footer 2026-12-20 (his go); they review within 72 hours of that |
| AlternativeTo | add the app and its alternatives | submitted 2026-12-20 as alternativeto.net/software/openclicky (alternatives: Wispr Flow, Siri AI, Talon, ChatGPT; no Skydive entry exists there); free queue is very slow, paid review $25/$35 declined |
| Product Hunt | in the 2026-09-09 launch plan, never done; needs the demo video and a maker comment | not done |
| macaiapps | "Submit App" behind an emailed sign-in link; listings free, reviewed by hand | submitted 2026-12-20 (alternatives: HeyClicky, Wispr Flow) |
| openalternative.co | form behind sign-in (Prasanth signed in 2026-12-20); rule: 250+ stars if the repo is under 6 months old, else 50+ | held: repo created 2026-09-03 with 78 stars, submit on or after 2027-03-03, rival: OpenAI Skydive |
| awesome-mac, awesome-ai-agents | one pull request each, one line, in the list's own format | opened 2026-12-20: jaywcjlove/awesome-mac#6274, e2b-dev/awesome-ai-agents#2422 |
| homebrew-cask | a cask in the main tap, next to our own `flowsxr/tap`; check its notability rule first (it may refuse a repo under its star threshold) | not done |
| essamamdani.com roundup of Skydive alternatives | built from a GitHub search ranked by stars; the description and the `skydive-alternative` topic get a project in. Contact: hi@essamamdani.com | not done |
| AlphaSignal | editorial@alphasignal.ai | not done |
| Hacker News | Show HN repost: see `2026-11-04-show-hn-repost.md`; small projects in this category got 36 to 176 points this week | waiting on that plan |
| r/macapps | next slot is 2027-01-12 (see `2026-12-13-reddit-macapps-update.md`) | not before then |

Not checked: whether each form is still open, and the homebrew-cask threshold. The addresses and forms
come from a search on 2026-12-18.

## Before any of it goes out

- Confirm a new person can make a free account: no account was created between 2026-12-13 and
  2026-12-18, and the README promises "it works at once".
- The README's Skydive column is from public descriptions of the launch, not OpenAI's own pages. Check
  it against openai.com before quoting it elsewhere.
- The site (openclicky.org) still says Mac in its title, description and `llms.txt`; change those in
  the same week so the listing, the repository and the site agree.

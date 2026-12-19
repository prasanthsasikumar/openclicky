# Next launches after the December listings: video, Product Hunt, Hacker News, r/macapps

Written 2026-12-20, after the directory and Instagram round in `2026-12-18-discoverability.md`. Nothing
here has been posted. Each step is Prasanth's to send; the drafts are ready to paste.

## The 30-second curator video (done)

`~/Downloads/OpenClicky-curator-video-2026-12-20/OpenClicky-vertical-30s.mp4`: 1080×1920, 30 s, original
score, for Instagram, TikTok, YouTube Shorts and anyone who asks after the Instagram DMs. Made only from
real takes: the October battery-health pointer (`s2_ask`, account name blurred), the November jet-engine
and 3D-printer drawings. Edit script `compose_vertical.py` in the same folder, built on the October
compositor; `python3 compose_vertical.py && python3 music.py timeline.json score.wav`, then mux.

Sequence: "Ask your computer out loud. It shows you where." → ⌃⌥ "Where can I check my battery health?",
the pointer lands on Battery, "It points." → "How does a jet engine work?", the drawing, "It draws." →
"How does a 3D printer work?" → "Free and open source. Mac · Windows · Linux. Your own AI key, or a free
account." → icon, openclicky.org, the GitHub path.

For 16:9 places (Product Hunt, YouTube), the November teaser
`~/Downloads/OpenClicky-promo-0.11/OpenClicky-0.11-teaser.mp4` (1920×1080, 30 s) still fits; it has no
pointer shot. A 16:9 version of the vertical edit is one constant change in the script if wanted.

## Product Hunt

When: not in the Christmas–New Year weeks. A Tuesday to Thursday in January, 12:01 am Pacific (PH days
start then), and not the same day as the Show HN. Suggested: Wednesday 2027-01-13, the day after the
r/macapps slot opens, or the week after.

Needs, from Prasanth: the PH account (maker), the YouTube upload of the video (PH takes a YouTube link),
and being around that day to answer comments.

- **Name:** OpenClicky
- **Tagline** (60 max): `Ask your computer out loud. It shows you where.` (47)
- **Description** (260 max): `Free, open-source voice and screen assistant for Mac, Windows and Linux.
  Hold a shortcut and ask: a pointer flies to the answer on your screen while it's spoken. It clicks,
  scrolls, dictates into any app and draws to explain. Your own AI key or a free account.` (≈255)
- **Topics:** Productivity, Artificial Intelligence, Open Source, Mac
- **Links:** https://openclicky.org (main), https://github.com/prasanthsasikumar/openclicky
- **Gallery:** the video (YouTube), then `docs/media/point-at.jpg`, `answer-bubble.jpg`, `hud-home.jpg`,
  `settings.jpg`; first image 1270×760 works best, so crop `point-at.jpg` to that before uploading.
- **Pricing:** Free

Maker comment:

> Hi Product Hunt! I'm Prasanth, and I build OpenClicky.
>
> It started from a simple annoyance: I knew what I wanted to do on my computer but not where the
> setting was, and assistants that only talk can't show you. So OpenClicky points. Hold a shortcut, ask
> "where do I check battery health?", and a little pointer flies to it while the answer is spoken. Ask
> "how does a jet engine work?" and it draws the explanation on your screen. It can also click, scroll
> and type when you tell it to, and dictate into any app, offline by default.
>
> It's MIT-licensed and runs on Mac, Windows and Linux. Use your own key (Claude, OpenAI, Gemini,
> OpenRouter and others, sent straight to the provider), a ChatGPT or Claude plan you already have, or
> a free account.
>
> Honest rough edges: the Windows build isn't code-signed yet so SmartScreen warns, and the pointer can
> still miss very small icons. I'd love to hear what you'd ask it, and what it gets wrong.

## Hacker News

The moderator email went on 2026-11-04 from prasanth@ahlab.org. If no reply has come, a short follow-up
in the same thread (same address, reply to the sent mail so they see the history):

> Hi again,
>
> Just following up on my note from 4 November about reposting OpenClicky as a Show HN
> (old post: https://news.ycombinator.com/item?id=50003527, 1 point, no comments). Since then it has
> also gained drawing explanations on screen and a free account option. I'd like to repost it in early
> January unless you'd prefer the second-chance pool. Either is fine.
>
> Thanks,
> Prasanth (im_psk)

Then follow `2026-11-04-show-hn-repost.md` as written: Tuesday to Thursday, 8–10 am ET, first week back
(2027-01-05 to 01-07), title 1, first comment updated against the release that is current that day.
Not the same day as Product Hunt.

## r/macapps, from 2027-01-12

The December update post (see `2026-12-13-reddit-macapps-update.md`) was **removed by Reddit's
site-wide spam filter**, not by the subreddit's moderators: the post page says "Sorry, this post was
removed by Reddit's filters." Before anything else, message the r/macapps moderators asking them to
approve it (they can override the filter):

> Hi mods, my post "[OS] OpenClicky, one month on: what I changed after your comments here..." from
> about a week ago was removed by Reddit's spam filters, not by you. It's an update to my November
> OpenClicky post that got 41 comments here, and it follows the four-label format. Could you take a look
> and approve it if it's OK? Happy to edit or remove links if that helps. Thanks!

If they do not approve it, the next post goes up no earlier than 2027-01-12, with these changes so the
filter has less to catch:

- **Rule 7 first:** get post approval through the sidebar's "Get Post Approval Here" before posting.
- **One link in the body:** the GitHub repo only. openclicky.org goes in the first comment.
- **No LinkedIn link.** (At 78 stars the repo is still under the sub's 100-star line, so the Trust line
  says that plainly instead of linking a profile.)
- The video: upload `OpenClicky-vertical-30s.mp4` natively, not a YouTube link.
- Same four labels (Problem, Comparison, Pricing, Trust), title starting `[OS]`, flair Free, two
  non-Apple rivals named in Comparison with where each is better.

Body, updated from the December draft (rewrite the first paragraph in your own words before posting):

```
I posted OpenClicky here in November: hold two keys, ask about what's on your screen, and a pointer flies
out of the notch to the thing you asked about. A lot changed since, mostly because of what people here
and on GitHub told me.

What changed:

- VoiceOver reads the answers in your own VoiceOver voice
- You can pick the talk keys, and record any key for dictation if your fn key never reaches the Mac
- 16 free voices, and the voice starts while the sentence is still arriving
- It draws: ask how something works and it sketches the explanation on your screen
- More answer sources: DeepSeek, OpenCode Zen, any OpenRouter model, and local models (Ollama, LM Studio)

Problem: you know what you want on screen but not where it is, and an assistant that only talks can't
show you.

Comparison: HeyClicky does the same pointing and drawing and is more polished; OpenClicky is open source,
has no paid plan, sends your own API key straight to the vendor, and also runs on Windows and Linux.
ChatGPT's Mac app is the better general assistant, with stronger answers and memory across chats;
OpenClicky is better at showing you where something is, because it points at it instead of describing it.

Pricing: free, no paid tier. Your own key (OpenAI, Anthropic, Gemini and others), your ChatGPT or Claude
plan, or a free account with an email.

Trust: MIT, notarized, <N> stars, source at https://github.com/prasanthsasikumar/openclicky

It's also going to ACM IUI 2027 as a demo in February. Tell me what still annoys you.
```

First comment, right after posting: `Site and downloads: https://openclicky.org`

Before posting: check every "What changed" line against the release that is current that day (Ollama
and LM Studio on the Mac landed in PR #128; confirm it shipped), fill in the star count.

## Check-ins

- Around 2026-12-27: Instagram replies (githubsignals, githubprojects, index.opensource, git.mate,
  top.github), awesome-mac#6274, awesome-ai-agents#2422, macaiapps and github_dev reviews,
  opensourcealternatives.to listing (reviewed within 72 hours of the badge going up on 2026-12-20).
- A usage snapshot the same day, against the 2026-12-19 one, to see whether any of it moved sign-ups or
  site visits.

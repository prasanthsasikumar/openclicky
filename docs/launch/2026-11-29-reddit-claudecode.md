# r/ClaudeCode post: physical Clicky (November 2026)

Video: `~/Downloads/OpenClicky-handheld-settings-2026-11-29/physical-clicky-video.mp4` (52 s, captions burned in),
uploaded natively, not as a YouTube link.

## r/ClaudeCode rules that apply (read 2026-11-29 from Prasanth's screenshot)

| Rule | What it means for this post |
|---|---|
| 1 Stay on topic: posts must be about Claude Code | The angle is driving Claude Code sessions and building the plugin with Claude Code, not "my voice app" |
| 2 Use the right flair | Pick the "Built with Claude Code" / showcase flair from the picker |
| 4 No spam or low-effort promotion: no referral links, disguised ads, repeated promotion | Only openclicky.org and the GitHub repo; first post there; says plainly it's my project |
| 5 Projects & showcases: simple sharing goes in the weekly showcase thread; standalone Built with Claude Code posts must be detailed and explain **what you built, how Claude Code was used, and what you learned** | The body has those three sections, with real detail |
| 6 Use megathreads when required | Not a usage-limit/outage topic, so a standalone post is fine |
| Sidebar: no link-only or disguised self-promotion | Text post with video, the links are a footnote |
| 7 Be respectful, 8 Follow Reddit's rules (no vote manipulation) | Nobody asked to upvote, the link is shared nowhere to gather votes |

Fallback if the mods think it's too promotional: post a short version in the weekly showcase thread.

## Title

Pick one:

- `I built a plugin with Claude Code so I can drive my Claude Code sessions from a handheld`
- `Built with Claude Code: whispering prompts to my agents from a handheld, and what I learned decoding the device`

## Body

```
I usually have three or four Claude Code sessions going in different terminal tabs. I got tired of reaching for the keyboard just to type "yes go ahead" or "check the log and fix it", so I got a small push-to-talk handheld and spent a day with Claude Code making it work with OpenClicky, the open source voice assistant I work on.

**What I built**

A plugin that makes the handheld drive the terminal. In the video:

- press a key and whisper the prompt. The mic picks up a whisper, so this works in a shared office
- the words get cleaned up and typed into whichever terminal is in front, another key sends it
- double press the scroll wheel and it goes through the terminal tabs, so I can check on each agent
- single press the wheel to switch windows (terminal, Chrome)
- one key deletes, double press undoes
- the island tells me when a session finishes or looks like it's waiting on me

Every key has a press, a double press and a hold, and a settings page with a 3D model of the device where you click a button to change what it does.

To be clear about the hardware: the handheld is a WhisPrompt, I didn't make it. I wrote the plugin.

**How Claude Code was used**

Pretty much all of it, over about a day and 20 small commits.

- Decoding the device. There's no documentation for its buttons. I quit the maker's app, Claude Code wrote a small listener that logged raw HID reports, and I pressed each button in turn while it read the logs. It worked out the layout from that: one report per event, one byte for which key, one for the gesture (down, single, double, hold start, hold end).
- It planned the work as a plugin that's off by default, so nobody without the device runs any of it, and kept the hardware behind a protocol so everything above it is tested with a fake device.
- The tab cycling, the window switcher, the microphone handling and the 3D settings page (three.js inside a web view) were each a separate session with tests first.
- It kept a hand-test checklist of everything it couldn't check itself, because it can't press a button.

**What I learned**

- Claude Code is good at reverse engineering when you give it a tight loop. "I press B twice, you read the log" was enough to get the whole report format.
- Hardware needs a human in the loop. The microphone recorded pure silence at first. It runs at 16 kHz and we were asking it for the Mac's rate. Claude only found that because I told it every take came back empty. Also its second channel is about 8x louder than the first, which you'd never guess.
- Don't take over the user's input without a way out. The wheel is just a scroll wheel to macOS, so tab mode grabs every scroll event. Claude added an exit on everything: the same button, 30 seconds idle, unplugging, sleep. Otherwise a bug means you lose your scroll wheel.
- Keep big files out of the app. The 3D model is 13 MB and only owners of the device need it, so it downloads when you ask for it, checked against a pinned hash.

Mac app, free and MIT. Code and app links in the comments if anyone wants to look at how the device decoding or the tab cycling works.
```

## First comment (post right after)

```
Links:
- App (free, notarised, Mac): https://openclicky.org
- Code (MIT): https://github.com/prasanthsasikumar/openclicky
  The plugin is in macos/OpenClicky/OpenClicky/Plugins/Handheld, and the report layout is written up at the top of Devices/WhisPromptHandheld.swift

No device? The same things work from the keyboard (fn to dictate). You can use your own API key (it goes straight to the vendor) or a free account.
```

## Notes

- Written in Prasanth's voice: no em dashes, no marketing words. Reddit's filter flags AI-sounding text,
  so change a few phrases into your own words before posting.
- Check the claims are how you remember it (the button-pressing loop, the silent mic). They come from the
  commit history and code comments of 2026-11-27.
- Do not post the same text in r/SideProject; write that one fresh.
- r/macapps opens again on 2026-12-05 (last post 2026-11-05, 11K views, 41 comments).
- Afterwards: answer every comment, say nothing is paid, credit WhisPrompt again if someone asks where to buy it.

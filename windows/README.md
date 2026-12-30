# OpenClicky for Windows

Written and maintained by [Tan Wei Jie (Justin)](https://github.com/weijietan97), who answers Windows
questions (open an issue and mention `@weijietan97`).

The Windows port of the macOS app (`../macos/OpenClicky`): dictation into any app, the pointer buddy that
answers questions about your screen and points at things, Realtime voice, the agent lane through the
`openclicky` CLI. C# / .NET 8 / WPF. How the port is organised and what maps to what: [PORTING.md](PORTING.md).

## Build and run

Needs the .NET 8 SDK (`C:\Program Files\dotnet`) on Windows 10 2004 or later (x64 or ARM64).

```powershell
cd windows
dotnet build OpenClicky.Windows.sln
dotnet test tests/OpenClicky.Core.Tests
dotnet run --project src/OpenClicky.Windows          # or bin\Debug\...\OpenClicky.exe
```

OpenClicky has no main window: it lives in the tray and the island at the top of the screen. Launch it a
second time (or pick "Open OpenClicky" in the tray menu) to open its window.

| Shortcut | What |
|---|---|
| hold **Right Ctrl** (Settings → Shortcuts) | dictate into the app in front |
| hold **Right Ctrl + Win** | ask about your screen (spoken answer, pointing) |
| tap **Ctrl** twice | type a question in the island |
| tap the dictation key + **Ctrl** twice | hands-free (Realtime, always listening) |

## Configuration and files

- `%USERPROFILE%\.openclicky\shell.json` — keys, account token, backend URL, CLI command, workspace
  (the same file the Mac app and the CLI use; watched while the app runs).
- `%LOCALAPPDATA%\OpenClicky\` — `preferences.json`, `dictation.sqlite`, downloaded models (Kokoro, Parakeet; the built-in
  Moonshine lives next to the exe in `Assets\Models`, put there by `scripts\fetch-speech-model.ps1` before a release build, from this repository's `models` prerelease, a hash-pinned mirror of sherpa-onnx's archive),
  `Logs\app.log` (truncated past 2 MB at launch; read it first when something misbehaves).
- Your own speech server (Ollama, Speaches, LocalAI…) can hear questions and speak answers: Settings → Clicky → Your
  models → Speech server. How to set one up: [docs/local-speech.md](../docs/local-speech.md).

## Debug flags

| Flag | What |
|---|---|
| `--openclicky-capturable-windows` (or `OPENCLICKY_CAPTURABLE_WINDOWS=1`) | let screenshots see the island, overlay and orb (normally excluded from every capture) |
| `--openclicky-ui-demo [--shots <folder>]` | walks the floating UI through its states, saving screenshots |
| `--openclicky-window-demo [--shots <folder>] [--page <page>] [--tour]` | the window over a seeded throwaway data folder |
| `--openclicky-platform-smoke` | exercises the OS layer on this PC and prints the results |
| `--openclicky-smoke-run "<text>"` | the agent gate + a Codex run through the `openclicky` CLI |
| `--openclicky-smoke-transcribe <wav> [moonshine\|offline\|parakeet\|sarvam\|openclicky\|assemblyai]` | one dictation engine on a recording |
| `--openclicky-voice-smoke <voice>` | renders two sentences in one voice (`openai`, `kokoro`, `mac`…) |
| `--openclicky-check-source <source>` | Settings' Test button for one answer source (`anthropic`, `openai`…) |
| `--openclicky-ask "<text>" ["<text>"…] [--spoken]` | starts the app, asks each text as if typed into its box (`--spoken`: as if said with the talk keys and fast voice off), 5 seconds each, and quits; read `app.log` |
| `--openclicky-local-smoke "<text>" ["<text>"…]` | what the local lane would do with each request on this PC, without doing it |
| `--openclicky-answer-smoke` | one real question (a red square) through the answer route |
| `--openclicky-drawstage-smoke [program.js \| reply:<file> \| lesson:<question>] [--speech] [--voice] [--shot <png>]` | streams a drawing program, or a whole drawing answer, onto the drawing stage on the cursor's screen ([docs/draw-stage.md](../docs/draw-stage.md)) |

The smoke flags write to the console they were started from and exit with 0 on success. The
`--openclicky-kokoro-helper` / `--openclicky-parakeet-helper` / `--openclicky-moonshine-helper` flags are the app's own helper processes.

## Release

Releases are built, signed (SignPath Foundation) and attached to a release by
`.github/workflows/windows-release.yml`, run by hand with that release's `vX.Y.Z` tag: a Mac release never
ships Windows on its own, the same as Linux. Setup and details in [docs/code-signing.md](docs/code-signing.md).

**A Windows-only release must never become GitHub's "latest".** Every Mac checks for updates at
`releases/latest/download/appcast.xml`, so a latest release without Mac files makes every Mac show
"Update Error" (v0.13.1, 27–30 Nov 2026). The workflow now creates a missing release with latest off
before uploading, and checks the Mac feed afterwards. The hourly `mac-feed-watch` workflow also repairs
the feed and fails loudly if anything else breaks it. To check it by hand, run `scripts/keep-mac-latest.sh --check`.
A Windows-only version number can't be reused by a later Mac release, so the next Mac release skips it.
`build-release.ps1` makes the same packages locally, unsigned:

```powershell
cd windows\installer
.\build-release.ps1                                    # win-x64 + win-arm64, version from Directory.Build.props
.\build-release.ps1 -Runtimes win-arm64 -Version 0.1.1 # one architecture
.\build-release.ps1 -Version 0.2.0 -Publish            # with deltas, uploaded as a draft GitHub release
```

The script publishes self-contained builds, packs them with Velopack (`vpk`, installed as a global dotnet tool
when missing) into `windows\Releases\<rid>\` (`OpenClicky.Windows-<rid>-Setup.exe`, the full package and a
portable zip; a delta too when an earlier release was fetched), and with `-Publish` uploads them to the
releases of https://github.com/prasanthsasikumar/openclicky (`-GitHubToken` or `$env:GITHUB_TOKEN`; add
`-PublishAsFinal` to publish instead of leaving a draft). x64 uses Velopack's `win` channel, ARM64 `win-arm64`.
The installed app checks those releases at launch and daily (Settings → General → Updates), downloads in
the background and applies the update when it quits; "Check now" applies it at once.

// The headless checks (OpenClickyApp.swift's launch flags), each printing to the console it was
// started from and exiting with a code:
//
//   --openclicky-platform-smoke                    the OS layer on this PC (Platform/PlatformSmoke)
//   --openclicky-smoke-run "<text>"                gate + agent run through the openclicky CLI
//   --openclicky-smoke-transcribe <wav> [engine]   one dictation engine on a recording (moonshine, offline, parakeet, sarvam, openclicky, assemblyai)
//   --openclicky-voice-smoke <voice> [--play]      two sentences rendered in one voice (SpeechVoiceChoice raw value); --play plays them
//   --openclicky-mic-smoke <seconds> [engine]      records the microphone, prints its level, saves a WAV and transcribes it
//   --openclicky-check-source <source>             Settings' Test button for one answer source
//   --openclicky-answer-smoke                      one real question (a red square) through ClaudeAPI
//   --openclicky-free-voice-smoke [--stop-after <s>] [--record <wav>] [--out <txt>]
//                                                  a three-sentence answer in the account's free voice, streamed and
//                                                  played as the app plays it; times the first sound, optionally stops
//                                                  mid-answer and records what the PC played (WASAPI loopback)
//   --openclicky-reveal-smoke <file> [<file>…]     selects each file in Explorer in turn, in the window already on its folder
//   --openclicky-teacher-smoke [sketch | picture:<words> | lesson:<question>] [--shot <png>]
//                                                  draws a Teacher lesson on the cursor's screen (Plugins/Teacher/TeacherSmoke)
//   --openclicky-drawstage-smoke [program.js | reply:<file> | lesson:<question>] [--speech] [--voice] [--shot <png>]
//                                                  streams a drawing program onto the drawing stage (Plugins/DrawStage/DrawStageSmoke)
//   --openclicky-action-smoke <tool> [<json>] [--after <seconds>]
//                                                  one fast action through the real executor, e.g. scroll {"direction":"down"}
//   --openclicky-local-smoke "<text>" ["<text>"…]  what the local lane would do with each request here, without doing it

using System.Diagnostics;
using System.IO;
using NAudio.CoreAudioApi;
using NAudio.Wave;
using NAudio.Wave.SampleProviders;
using OpenClicky.Core.Agent;
using OpenClicky.Core.Answers;
using OpenClicky.Core.Configuration;
using OpenClicky.Core.Dictation;
using OpenClicky.Core.Platform;
using OpenClicky.Core.Providers;
using OpenClicky.Core.Speech;
using OpenClicky.Windows.Platform;

namespace OpenClicky.Windows;

internal static class SmokeCommands
{
    public static int? TryRun(string[] args)
    {
        string? Argument(string flag, int offset = 1)
        {
            var index = Array.IndexOf(args, flag);
            return index >= 0 && index + offset < args.Length ? args[index + offset] : null;
        }

        if (args.Contains(PlatformSmoke.Flag))
        {
            ConsoleAttachment.Attach();
            return PlatformSmoke.RunAsync(Console.Out).GetAwaiter().GetResult();
        }
        if (Argument("--openclicky-smoke-run") is { } transcript)
        {
            ConsoleAttachment.Attach();
            return Task.Run(() => SmokeRunAsync(transcript)).GetAwaiter().GetResult();
        }
        if (Argument("--openclicky-smoke-transcribe") is { } wavPath)
        {
            ConsoleAttachment.Attach();
            var engineName = Argument("--openclicky-smoke-transcribe", 2) ?? "offline";
            return Task.Run(() => TranscribeAsync(wavPath, engineName)).GetAwaiter().GetResult();
        }
        if (Argument("--openclicky-smoke-handsfree-file") is { } handsFreeWavPath)
        {
            ConsoleAttachment.Attach();
            // Optional: a volume to scale the recording by (a quiet microphone), and --as-recorded to skip raising quiet turns.
            var volume = double.TryParse(Argument("--openclicky-smoke-handsfree-file", 2), System.Globalization.NumberStyles.Float,
                System.Globalization.CultureInfo.InvariantCulture, out var parsed) ? parsed : 1;
            return Task.Run(() => HandsFreeFileAsync(handsFreeWavPath, volume, !args.Contains("--as-recorded"))).GetAwaiter().GetResult();
        }
        if (Argument("--openclicky-voice-smoke") is { } voiceName)
        {
            ConsoleAttachment.Attach();
            var play = args.Contains("--play");
            return Task.Run(() => VoiceSmokeAsync(voiceName, play)).GetAwaiter().GetResult();
        }
        if (Argument("--openclicky-mic-smoke") is { } secondsText)
        {
            ConsoleAttachment.Attach();
            var engineName = Argument("--openclicky-mic-smoke", 2) ?? "parakeet";
            return Task.Run(() => MicSmokeAsync(double.Parse(secondsText, System.Globalization.CultureInfo.InvariantCulture), engineName)).GetAwaiter().GetResult();
        }
        if (Argument("--openclicky-check-source") is { } sourceName)
        {
            ConsoleAttachment.Attach();
            return Task.Run(() => CheckSourceAsync(sourceName)).GetAwaiter().GetResult();
        }
        if (Argument("--openclicky-reveal-smoke") is not null)
        {
            ConsoleAttachment.Attach();
            // Each file in turn, from a pool thread like a save: files in one folder share one Explorer window.
            var paths = args.SkipWhile(argument => argument != "--openclicky-reveal-smoke").Skip(1).ToList();
            return Task.Run(async () =>
            {
                var failed = 0;
                foreach (var path in paths)
                {
                    var shown = ExplorerReveal.Select(path);
                    Console.WriteLine($"smoke: reveal {Path.GetFileName(path)}: {(shown ? "shown" : "not shown")}");
                    if (!shown) failed++;
                    await Task.Delay(TimeSpan.FromSeconds(2));
                }
                return failed == 0 ? 0 : 1;
            }).GetAwaiter().GetResult();
        }
        if (args.Contains("--openclicky-free-voice-smoke"))
        {
            ConsoleAttachment.Attach();
            var stopAfter = double.TryParse(Argument("--stop-after"), System.Globalization.NumberStyles.Float,
                System.Globalization.CultureInfo.InvariantCulture, out var stopSeconds) ? stopSeconds : (double?)null;
            return Task.Run(() => FreeVoiceSmokeAsync(stopAfter, Argument("--record"), Argument("--out"))).GetAwaiter().GetResult();
        }
        if (args.Contains("--openclicky-answer-smoke"))
        {
            ConsoleAttachment.Attach();
            return Task.Run(AnswerSmokeAsync).GetAwaiter().GetResult();
        }
        if (args.Contains(Plugins.Teacher.TeacherSmoke.Flag)) return Plugins.Teacher.TeacherSmoke.Run(args);
        if (args.Contains(Plugins.DrawStage.DrawStageSmoke.Flag)) return Plugins.DrawStage.DrawStageSmoke.Run(args);
        if (args.Contains(Overlay.ScreenMarkerSmoke.Flag)) return Overlay.ScreenMarkerSmoke.Run();
        if (args.Contains(Overlay.CaptionLooksSmoke.Flag)) return Overlay.CaptionLooksSmoke.Run(args);
        // The update flow's cards (ready, the update window's steps, updated), drawn offscreen to PNGs: no update needed.
        if (Argument("--openclicky-update-demo") is { } updateDemoFolder)
        {
            ConsoleAttachment.Attach();
            foreach (var path in Companion.UpdateCards.SaveDemo(updateDemoFolder, Argument("--openclicky-update-demo", 2) ?? "0.12.3")) Console.WriteLine($"smoke: {path}");
            return 0;
        }
        // The next-questions card, drawn offscreen to a PNG.
        if (Argument("--openclicky-next-questions-demo") is { } nextQuestionsPng)
        {
            ConsoleAttachment.Attach();
            Console.WriteLine("smoke: " + Companion.NextQuestionsWindow.SaveDemo(nextQuestionsPng,
                ["Why is the sky red at sunset?", "What color is the sky on Mars?", "Why are clouds white?"]));
            return 0;
        }
        if (Argument("--openclicky-action-smoke") is { } toolName)
        {
            ConsoleAttachment.Attach();
            var argumentsJson = Argument("--openclicky-action-smoke", 2) ?? "{}";
            var delaySeconds = double.TryParse(Argument("--after"), System.Globalization.NumberStyles.Float, System.Globalization.CultureInfo.InvariantCulture, out var after) ? after : 0;
            return Task.Run(() => ActionSmokeAsync(toolName, argumentsJson, delaySeconds)).GetAwaiter().GetResult();
        }
        if (Argument("--openclicky-local-smoke") is not null)
        {
            ConsoleAttachment.Attach();
            var requests = args.SkipWhile(argument => argument != "--openclicky-local-smoke").Skip(1).ToList();
            return Task.Run(() => LocalSmoke(requests)).GetAwaiter().GetResult();
        }
        return null;
    }

    /// <summary>
    /// One fast action (open_folder, find_files, scroll, find_on_page…) through the app's runner and
    /// the real executor, after <paramref name="delaySeconds"/> (time to bring a window to the front).
    /// Prints the three texts; the console is the person's own, so file names may show there.
    /// </summary>
    private static async Task<int> ActionSmokeAsync(string toolName, string argumentsJson, double delaySeconds)
    {
        NativeMethods.SetProcessDpiAwarenessContext(NativeMethods.DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
        if (delaySeconds > 0) await Task.Delay(TimeSpan.FromSeconds(delaySeconds));
        var clipboard = new Win32Clipboard();
        var executor = new DesktopActionExecutor(new FrontAppTextInserter(clipboard), new FocusedElementReader());
        var arguments = System.Text.Json.Nodes.JsonNode.Parse(argumentsJson) as System.Text.Json.Nodes.JsonObject ?? [];
        var stopwatch = Stopwatch.StartNew();
        var outcome = await Core.Actions.DesktopActionRunner.Live(executor).PerformToolCallAsync(toolName, arguments);
        if (outcome is null)
        {
            Console.WriteLine($"{toolName} is not a fast action");
            return 2;
        }
        Console.WriteLine($"outcome: {outcome.GetType().Name} in {stopwatch.ElapsedMilliseconds} ms");
        Console.WriteLine($"spoken: {outcome.SpokenSentence}");
        Console.WriteLine($"model: {outcome.ToolOutput}");
        Console.WriteLine($"log: {outcome.LogDescription}");
        return outcome.DidSomething ? 0 : 1;
    }

    /// <summary>Each request against the shared vocabulary and the apps of this PC; nothing is performed or sent.</summary>
    private static int LocalSmoke(IReadOnlyList<string> requests)
    {
        if (Core.LocalLane.FastLaneVocabulary.Bundled() is not { } vocabulary) return 2;
        var executor = new DesktopActionExecutor();
        var stopwatch = Stopwatch.StartNew();
        var names = Core.LocalLane.SpokenAppNames.Openable(executor.InstalledApplicationNames());
        var browser = executor.DefaultBrowserName();
        Console.WriteLine($"{names.Count} apps in {stopwatch.ElapsedMilliseconds} ms, default browser {browser ?? "-"}");
        var matcher = new Core.LocalLane.LocalCommandMatcher(vocabulary, spoken => Core.LocalLane.SpokenAppNames.Resolve(spoken, names, browser));
        foreach (var request in requests)
        {
            stopwatch.Restart();
            var match = matcher.Match(request);
            var milliseconds = stopwatch.Elapsed.TotalMilliseconds;
            Console.WriteLine(FormattableString.Invariant($"{request} → {(match is Core.LocalLane.LocalCommandMatch.Hit hit ? hit.Action.ToString() : match.ToString())} ({milliseconds:0.0} ms)"));
        }
        return 0;
    }

    private static async Task<int> SmokeRunAsync(string transcript)
    {
        var agentClient = new OpenClickyAgentClient(new ProcessRunner());
        var lane = await agentClient.ClassifyLaneAsync(transcript);
        Console.WriteLine($"smoke: lane={lane}");
        if (lane != "agent") return 0;
        try
        {
            var result = await agentClient.RunAgentAsync(transcript, null, null, milestone => Console.WriteLine($"smoke: ▸ {milestone}"));
            Console.WriteLine($"smoke: status={result.Status} thread={result.ThreadId ?? "-"}");
            Console.WriteLine($"smoke: text={result.Text}");
            Console.WriteLine($"smoke: artifacts=[{string.Join(", ", result.Artifacts)}]");
            return result.Status == "completed" ? 0 : 2;
        }
        catch (Exception error)
        {
            Console.WriteLine($"smoke: error={error.Message}");
            return 1;
        }
    }

    /// <summary>Any audio file as 16 kHz mono float samples.</summary>
    private static float[] LoadMono16k(string path)
    {
        using var reader = new AudioFileReader(path);
        ISampleProvider samples = reader;
        if (samples.WaveFormat.Channels > 1) samples = new StereoToMonoSampleProvider(samples);
        if (samples.WaveFormat.SampleRate != 16_000) samples = new WdlResamplingSampleProvider(samples, 16_000);
        var all = new List<float>();
        var buffer = new float[16_000];
        int read;
        while ((read = samples.Read(buffer, 0, buffer.Length)) > 0) all.AddRange(buffer.AsSpan(0, read).ToArray());
        return all.ToArray();
    }

    /// <summary>A recording through standard hands-free's own detector and the on-device hearing a free account uses,
    /// the way CompanionManager.StandardHandsFree asks each turn (the Mac's --openclicky-smoke-handsfree-file).</summary>
    private static async Task<int> HandsFreeFileAsync(string wavPath, double volume, bool raisesQuietTurns)
    {
        var platform = new HeadlessPlatform();
        var provider = new OnDeviceHearingProvider(platform.OfflineSpeech);
        Console.WriteLine($"hands-free: {provider.DisplayName} on {Path.GetFileName(wavPath)} at ×{volume}, {(raisesQuietTurns ? "raising quiet turns" : "as recorded")}");
        // A quieter microphone, simulated.
        var samples = LoadMono16k(wavPath).Select(sample => (float)(sample * volume)).ToArray();
        var detector = new UtteranceDetector();
        var turns = 0;
        var heardAny = false;
        for (var offset = 0; offset + UtteranceDetector.FrameLength <= samples.Length; offset += UtteranceDetector.FrameLength)
        {
            var detected = detector.Process(samples.AsSpan(offset, UtteranceDetector.FrameLength).ToArray());
            switch (detected)
            {
                case UtteranceDetector.Event.Started:
                    Console.WriteLine($"hands-free: speech started at {offset / (double)UtteranceDetector.SampleRate:0.00} s");
                    break;
                case UtteranceDetector.Event.Discarded:
                    Console.WriteLine("hands-free: discarded (too short)");
                    break;
                case UtteranceDetector.Event.Finished finished:
                    turns++;
                    var stopwatch = Stopwatch.StartNew();
                    try
                    {
                        var gain = 1f;
                        var turnSamples = raisesQuietTurns ? UtteranceDetector.Normalized(finished.Samples, out gain) : finished.Samples;
                        var heard = await RecordedAudioTranscription.TranscribeAsync(UtteranceDetector.Pcm16(turnSamples), provider, keyterms: []);
                        heardAny |= heard.Trim().Length > 0;
                        Console.WriteLine($"hands-free: turn {turns} ({finished.Samples.Length / (double)UtteranceDetector.SampleRate:0.0} s, peak {UtteranceDetector.PeakDecibels(finished.Samples):0} dBFS, gain ×{gain:0.0}) heard \"{heard}\" in {stopwatch.Elapsed.TotalSeconds:0.0} s; sign-off {HandsFreeSignOff.IsSignOff(heard)}");
                    }
                    catch (Exception error)
                    {
                        Console.WriteLine($"hands-free: turn {turns} failed: {error.GetType().Name}: {error.Message}");
                    }
                    break;
            }
        }
        if (turns == 0) Console.WriteLine("hands-free: no turn found");
        return heardAny ? 0 : 2;
    }

    private static async Task<int> TranscribeAsync(string wavPath, string engineName)
    {
        if (DictationEngineChoices.FromRawValue(engineName) is not { } engine)
        {
            Console.WriteLine($"transcribe: unknown engine {engineName}");
            return 1;
        }
        var platform = new HeadlessPlatform();
        var settings = DictationSettings.Shared;
        if (engine == DictationEngineChoice.Parakeet && !ParakeetDictation.IsInstalled)
        {
            Console.WriteLine("transcribe: parakeet isn't downloaded; downloading it first");
            var parakeet = ParakeetDictation.Shared!;
            parakeet.Download();
            while (parakeet.State is not (ModelInstallState.InstalledState or ModelInstallState.FailedState)) await Task.Delay(500);
            if (parakeet.State is ModelInstallState.FailedState failed)
            {
                Console.WriteLine($"transcribe: download failed: {failed.Message}");
                return 1;
            }
        }
        var provider = DictationEngineResolver.MakeProvider(engine, settings, new DictationProviderFactory(platform.OfflineSpeech));
        Console.WriteLine($"transcribe: {provider.DisplayName} on {Path.GetFileName(wavPath)}");
        if (provider.UnavailableExplanation is { } explanation)
        {
            Console.WriteLine($"transcribe: unavailable: {explanation}");
            return 1;
        }
        var samples = LoadMono16k(wavPath);
        var finalWords = new TaskCompletionSource<string>(TaskCreationOptions.RunContinuationsAsynchronously);
        var stopwatch = Stopwatch.StartNew();
        var session = await provider.StartStreamingSessionAsync([],
            partial => Console.WriteLine($"transcribe: … {partial}"),
            words => finalWords.TrySetResult(words),
            error => finalWords.TrySetException(error));
        const int chunk = 1_600;
        for (var offset = 0; offset < samples.Length; offset += chunk)
        {
            var slice = samples.AsSpan(offset, Math.Min(chunk, samples.Length - offset)).ToArray();
            session.AppendAudio(new AudioFrame(slice, BuddyPCM16AudioConverter.FloatToPcm16(slice), 16_000, 0.1f));
            await Task.Delay(20);
        }
        session.RequestFinalTranscript();
        var finished = await Task.WhenAny(finalWords.Task, Task.Delay(TimeSpan.FromSeconds(30)));
        if (finished != finalWords.Task)
        {
            Console.WriteLine("transcribe: no final words after 30 s");
            session.Cancel();
            return 1;
        }
        string raw;
        try { raw = await finalWords.Task; }
        catch (Exception error)
        {
            Console.WriteLine($"transcribe: error: {error.Message}");
            return 1;
        }
        var context = new TakeFormattingContext { Style = DictationStyle.Seeded()[0], Language = settings.Language };
        Console.WriteLine($"transcribe: raw \"{raw}\" in {stopwatch.Elapsed.TotalSeconds:0.0} s");
        Console.WriteLine($"transcribe: formatted \"{TakeFormatter.FormatLocally(raw, context).Text}\"");
        return raw.Trim().Length > 0 ? 0 : 2;
    }

    /// <summary>The free voice end to end as an answer speaks it: AnswerVoiceSession → SpeechQueue → the real player.</summary>
    private static async Task<int> FreeVoiceSmokeAsync(double? stopAfterSeconds, string? recordPath, string? outPath)
    {
        void Say(string line)
        {
            Console.WriteLine($"free-voice-smoke: {line}");
            if (outPath is not null) File.AppendAllText(outPath, $"{line}{Environment.NewLine}");
        }
        _ = new HeadlessPlatform();
        var player = new AnswerVoicePlayer(new AudioPlayer(), () => $"{OpenClickyConfiguration.BackendBaseUrl}/tts")
        {
            CurrentVoice = () => SpeechVoiceChoice.Account,
        };
        player.WarmUpConnection();
        await Task.Delay(1500); // the warm-up has opened the connection, as it does while the person talks
        WasapiLoopbackCapture? capture = null;
        WaveFileWriter? recording = null;
        if (recordPath is not null)
        {
            capture = new WasapiLoopbackCapture();
            recording = new WaveFileWriter(recordPath, capture.WaveFormat);
            capture.DataAvailable += (_, e) => recording.Write(e.Buffer, 0, e.BytesRecorded);
            capture.StartRecording();
        }
        var session = player.MakeAnswerSession();
        var queue = new SpeechQueue(session.AudioAsync, (audio, token) => player.PlayToCompletionAsync(audio, token));
        var clock = Stopwatch.StartNew();
        foreach (var sentence in new[]
                 {
                     "Sure, here is how to change the size of the text on your screen.",
                     "Open Settings, then choose Display on the left, and look for the Scale option.",
                     "Pick a bigger number, and everything on the screen grows right away.",
                 })
        {
            queue.Enqueue(sentence);
        }
        queue.Finish();
        using var cancellation = new CancellationTokenSource();
        var run = queue.RunAsync(() => Say($"first sound after {clock.Elapsed.TotalSeconds:0.00} s"), cancellation.Token);
        var exitCode = 0;
        if (stopAfterSeconds is { } stopAfter)
        {
            await Task.Delay(TimeSpan.FromSeconds(stopAfter));
            var stopAt = clock.Elapsed;
            queue.Cancel();
            player.StopPlayback();
            cancellation.Cancel();
            while (player.IsPlaying && clock.Elapsed - stopAt < TimeSpan.FromSeconds(5)) await Task.Delay(10);
            Say($"stopped at {stopAt.TotalSeconds:0.00} s; playing ended {(clock.Elapsed - stopAt).TotalMilliseconds:0} ms later (IsPlaying={player.IsPlaying})");
        }
        try
        {
            await run;
            Say($"done in {clock.Elapsed.TotalSeconds:0.00} s");
        }
        catch (OperationCanceledException)
        {
            Say("the answer was stopped");
        }
        catch (SpeechQueueFailure failure)
        {
            Say($"fell back: {failure.UnspokenText.Count} pieces unsaid ({failure.UnderlyingError.GetType().Name}: {failure.UnderlyingError.Message})");
            exitCode = 1;
        }
        await Task.Delay(1000);
        capture?.StopRecording();
        await Task.Delay(300);
        recording?.Dispose();
        capture?.Dispose();
        return exitCode;
    }

    private static async Task<int> VoiceSmokeAsync(string voiceName, bool play)
    {
        _ = new HeadlessPlatform();
        var voice = SpeechVoiceChoices.FromStored(voiceName);
        if (voice == SpeechVoiceChoice.Kokoro && !KokoroVoice.IsInstalled)
        {
            var kokoro = KokoroVoice.Shared!;
            kokoro.Download();
            var lastTenth = -1;
            while (kokoro.State is not (ModelInstallState.InstalledState or ModelInstallState.FailedState))
            {
                if (kokoro.State is ModelInstallState.DownloadingState downloading && (int)(downloading.Fraction * 10) != lastTenth)
                {
                    lastTenth = (int)(downloading.Fraction * 10);
                    Console.WriteLine($"voice-smoke: kokoro downloading {lastTenth * 10}%");
                }
                await Task.Delay(500);
            }
            if (kokoro.State is ModelInstallState.FailedState failed)
            {
                Console.WriteLine($"voice-smoke: kokoro download failed: {failed.Message}");
                return 1;
            }
            Console.WriteLine("voice-smoke: kokoro installed");
        }
        foreach (var sentence in new[] { "see that blue button up top? click it to start.", "then choose save as from the file menu, and pick your desktop." })
        {
            var stopwatch = Stopwatch.StartNew();
            try
            {
                var audio = await CloudVoiceSpeaker.AudioAsync(sentence, voice);
                Console.WriteLine($"voice-smoke: {voice.RawValue()} rendered {audio.Length / 1024} KB ({AudioSeconds(audio):0.0} s of audio) in {stopwatch.Elapsed.TotalSeconds:0.00} s");
                if (play)
                {
                    var playing = Stopwatch.StartNew();
                    await new AudioPlayer().PlayToCompletionAsync(audio);
                    Console.WriteLine($"voice-smoke: played in {playing.Elapsed.TotalSeconds:0.0} s");
                }
            }
            catch (Exception error)
            {
                Console.WriteLine($"voice-smoke: {voice.RawValue()} error {error.Message}");
                return 1;
            }
        }
        return 0;
    }

    /// <summary>Records the default microphone through the app's own capture path, then runs one engine on it.</summary>
    private static async Task<int> MicSmokeAsync(double seconds, string engineName)
    {
        var capture = new AudioCapture();
        var samples = new List<float>();
        var peakLevel = 0f;
        capture.FramesAvailable += frame =>
        {
            lock (samples) samples.AddRange(frame.Samples);
            if (frame.Level > peakLevel) peakLevel = frame.Level;
        };
        var started = await capture.StartAsync(new AudioCaptureOptions { SampleRate = 16_000 });
        Console.WriteLine($"mic-smoke: {started.Description}; recording {seconds:0} s — speak now");
        for (var elapsed = 0.0; elapsed < seconds; elapsed += 0.5)
        {
            await Task.Delay(500);
            Console.WriteLine($"mic-smoke: {elapsed + 0.5:0.0} s level {capture.CurrentLevel:0.000}");
        }
        capture.Stop();
        float[] recorded;
        lock (samples) recorded = samples.ToArray();
        var wavPath = Path.Combine(Path.GetTempPath(), "openclicky-mic-smoke.wav");
        using (var writer = new WaveFileWriter(wavPath, WaveFormat.CreateIeeeFloatWaveFormat(16_000, 1))) writer.WriteSamples(recorded, 0, recorded.Length);
        var rootMeanSquare = recorded.Length == 0 ? 0 : Math.Sqrt(recorded.Average(sample => (double)sample * sample));
        Console.WriteLine($"mic-smoke: {recorded.Length / 16_000.0:0.0} s recorded, peak level {peakLevel:0.000}, rms {rootMeanSquare:0.0000}, saved {wavPath}");
        return await TranscribeAsync(wavPath, engineName);
    }

    /// <summary>How long a WAV or MP3 plays, when NAudio can read it.</summary>
    private static double AudioSeconds(byte[] audio)
    {
        try
        {
            using var stream = new MemoryStream(audio);
            using WaveStream reader = audio.Length > 4 && audio[0] == 'R' && audio[1] == 'I' ? new WaveFileReader(stream) : new Mp3FileReader(stream);
            return reader.TotalTime.TotalSeconds;
        }
        catch (Exception)
        {
            return 0;
        }
    }

    private static async Task<int> CheckSourceAsync(string sourceName)
    {
        if (AnswerSources.FromRawValue(sourceName) is not { } source)
        {
            Console.WriteLine("check-source: unknown source");
            return 1;
        }
        var outcome = await AnswerSourceCheck.RunAsync(source, ProviderRouter.CurrentCredentials(), OpenClickyConfiguration.Settings.AnswerModels ?? new Dictionary<string, string>());
        Console.WriteLine($"check-source: {sourceName}: {outcome.Sentence}");
        return outcome is AnswerSourceCheck.Outcome.Works ? 0 : 1;
    }

    private static async Task<int> AnswerSmokeAsync()
    {
        var route = ProviderRouter.Current(ProviderCapability.Claude);
        Console.WriteLine($"answer-smoke: route {route.LogName}");
        var api = new ClaudeAPI(() => $"{OpenClickyConfiguration.BackendBaseUrl}/chat");
        var chunks = 0;
        try
        {
            var (text, toolCalls, duration) = await api.AnalyzeImageStreamingAsync(
                [(AnswerSourceCheck.RedSquarePng(), "a test image")], "answer in lowercase, one word.", null,
                "what color is this square?", null, _ => Interlocked.Increment(ref chunks));
            Console.WriteLine($"answer-smoke: \"{text}\" in {duration.TotalSeconds:0.0} s, {chunks} chunk updates, {toolCalls.Count} tool calls");
            return text.Contains("red", StringComparison.OrdinalIgnoreCase) ? 0 : 2;
        }
        catch (Exception error)
        {
            Console.WriteLine($"answer-smoke: error {error.Message}");
            return 1;
        }
    }

    /// <summary>The few services the headless checks need, with the local voices registered as in the app.</summary>
    private sealed class HeadlessPlatform
    {
        public IOfflineSpeechRecognizer OfflineSpeech { get; } = new WindowsSpeechRecognizer();

        public HeadlessPlatform()
        {
            AppComposition.RegisterLocalModels(new ProcessRunner(), new Platform.NetworkReachability(), Preferences.Shared, mainThread: null);
            SpeechVoiceServices.Current = SpeechVoiceServices.ForThisPC(new WindowsSystemVoice());
        }
    }
}

// Port of macos/OpenClicky/OpenClicky/LocalLane/LocalLane.swift
//
// Decides whether a request is done here, without the AI: the matcher over the shared vocabulary and the names of the
// apps on this PC. Nothing is captured, sent or asked of a model; a miss costs a few milliseconds and the request goes on
// exactly as before.
//
// Reading the names of the apps can take seconds on Windows (the packaged apps come through the shell), so it is done
// off the UI thread at start and again when they are old. Until the first read ends, "open Notepad" is simply a miss.

using System.Diagnostics;
using OpenClicky.Core.Actions;
using OpenClicky.Core.Configuration;
using OpenClicky.Core.Platform;

namespace OpenClicky.Core.LocalLane;

public abstract record LocalDecision
{
    private LocalDecision() { }

    /// <param name="IsQuiet">What happened is there to see or hear (a scroll, a pause), so nothing is said about it.</param>
    public sealed record Perform(string ToolName, DesktopAction Action, bool IsQuiet) : LocalDecision;
    /// <summary>"Thanks": a fixed sentence.</summary>
    public sealed record Reply(string Sentence) : LocalDecision;
}

public sealed class LocalLane
{
    private static readonly TimeSpan AppNamesStayFresh = TimeSpan.FromMinutes(10);

    private static readonly Dictionary<string, string> ChitChatReplies = new(StringComparer.Ordinal)
    {
        ["thanks"] = "You're welcome.",
        ["goodbye"] = "Bye for now.",
    };

    /// <summary>The Mac's FastVoiceLocalLane.silentTools.</summary>
    private static readonly HashSet<string> QuietTools = new(StringComparer.Ordinal)
    {
        DesktopAction.MinimizeAllToolName, DesktopAction.RestoreWindowsToolName, DesktopAction.ScrollToolName,
        DesktopAction.StopScrollingToolName, DesktopAction.MediaControlToolName, DesktopAction.BrowserTabToolName,
    };

    private sealed record AppNames(IReadOnlyList<string> Names, string? DefaultBrowser, DateTimeOffset ReadAt);

    private readonly IDesktopActionExecutor executor;
    private readonly Func<string> replyLanguage;
    private readonly Func<string?> assistantName;
    private readonly LocalCommandMatcher? matcher;
    private volatile AppNames appNames = new([], null, DateTimeOffset.MinValue);
    private int isReadingAppNames;

    /// <param name="replyLanguage">The language Clicky answers in: the vocabulary is English, so any other goes to the AI.</param>
    public LocalLane(IDesktopActionExecutor executor, Func<string> replyLanguage, Func<string?> assistantName, FastLaneVocabulary? vocabulary)
    {
        this.executor = executor;
        this.replyLanguage = replyLanguage;
        this.assistantName = assistantName;
        if (vocabulary is null) return;
        try
        {
            matcher = new LocalCommandMatcher(vocabulary, spoken => SpokenAppNames.Resolve(spoken, appNames.Names, appNames.DefaultBrowser));
        }
        catch (ArgumentException error)
        {
            // A pattern that is no regex: off, rather than half a vocabulary.
            AppLog.Write($"local lane: a pattern does not compile ({error.Message})");
        }
    }

    /// <summary>Reads the names of the apps in the background, unless a read is running.</summary>
    public Task RefreshAppNames()
    {
        if (matcher is null || Interlocked.Exchange(ref isReadingAppNames, 1) == 1) return Task.CompletedTask;
        return Task.Run(() =>
        {
            try
            {
                var stopwatch = Stopwatch.StartNew();
                var names = SpokenAppNames.Openable(executor.InstalledApplicationNames());
                appNames = new AppNames(names, executor.DefaultBrowserName(), DateTimeOffset.UtcNow);
                // The first match compiles the matcher; better here than in someone's first request.
                matcher.Match("open the first match");
                AppLog.Write($"local lane: {names.Count} apps known ({stopwatch.ElapsedMilliseconds} ms)");
            }
            catch (Exception error)
            {
                AppLog.Write($"local lane: the apps could not be read ({error.GetType().Name})");
            }
            finally
            {
                Interlocked.Exchange(ref isReadingAppNames, 0);
            }
        });
    }

    /// <summary>What to do here, or null when the AI should have it. The log gets the outcome, never the words.</summary>
    public LocalDecision? Decide(string transcript)
    {
        if (matcher is null || replyLanguage() != "en") return null;
        if (DateTimeOffset.UtcNow - appNames.ReadAt > AppNamesStayFresh) _ = RefreshAppNames();
        var stopwatch = Stopwatch.StartNew();
        var match = matcher.Match(transcript, assistantName());
        var milliseconds = stopwatch.Elapsed.TotalMilliseconds;
        LocalDecision? decision = null;
        string found;
        switch (match)
        {
            // Without Spotify the AI can still offer something else to play it with.
            case LocalCommandMatch.Hit { ToolName: DesktopAction.PlayMusicToolName } when !appNames.Names.Contains("Spotify", StringComparer.OrdinalIgnoreCase):
                found = "miss (no Spotify)";
                break;
            case LocalCommandMatch.Hit hit:
                decision = new LocalDecision.Perform(hit.ToolName, hit.Action, QuietTools.Contains(hit.ToolName));
                found = hit.ToolName;
                break;
            case LocalCommandMatch.ChitChat chitChat when ChitChatReplies.TryGetValue(chitChat.Kind, out var reply):
                decision = new LocalDecision.Reply(reply);
                found = chitChat.Kind;
                break;
            case LocalCommandMatch.Miss miss:
                found = $"miss ({miss.Reason})";
                break;
            default:
                found = "miss (needs the screen)";
                break;
        }
        AppLog.Write(FormattableString.Invariant($"local lane: {found} in {milliseconds:0.0} ms"));
        return decision;
    }
}

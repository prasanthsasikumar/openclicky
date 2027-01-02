// Mirrors macos/OpenClicky/OpenClickyTests/LocalCommandMatcherTests.swift and FastLaneVocabularyTests.swift: the local
// lane's plain-code matcher against the phrasings both clients share (config/fast-lane-phrasings.json), then what only
// Windows has (typed requests, the Start menu's names). Wrong is worse than slow: no phrase that must miss may be a hit.

using System.Diagnostics;
using System.Reflection;
using System.Text.Json;
using OpenClicky.Core.Actions;
using OpenClicky.Core.LocalLane;
using OpenClicky.Core.Platform;

namespace OpenClicky.Core.Tests.LocalLane;

public class LocalCommandMatcherTests
{
    public sealed record Phrasing(string Say, string Expect, string? Tool, Dictionary<string, string>? Arguments, string? Kind, string? Intent, string? Target, int? Ordinal);

    private static readonly IReadOnlyList<Phrasing> Phrasings = JsonSerializer.Deserialize<List<Phrasing>>(
        File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "fast-lane-phrasings.json")), new JsonSerializerOptions(JsonSerializerDefaults.Web))!;

    private static readonly FastLaneVocabulary Vocabulary = FastLaneVocabulary.Bundled()!;

    /// <summary>The apps the shared phrasings count on.</summary>
    private static readonly Dictionary<string, string> FixtureApps = new(StringComparer.OrdinalIgnoreCase)
    {
        ["safari"] = "Safari", ["spotify"] = "Spotify", ["terminal"] = "Terminal", ["google chrome"] = "Google Chrome",
    };

    private static readonly LocalCommandMatcher Shared = new(Vocabulary, spoken => FixtureApps.GetValueOrDefault(spoken));

    /// <summary>A Windows PC's Start menu, documents and near-names included.</summary>
    private static readonly IReadOnlyList<string> WindowsApps = SpokenAppNames.Openable(
    [
        "Notepad", "Notepad++", "Calculator", "File Explorer", "Settings", "Microsoft Edge", "Google Chrome", "Google Chrome", "Word", "Excel",
        "Visual Studio Code", "Visual Studio 2022", "Terminal", "Spotify", "Paint", "paint.net", "Phone Link", "Snipping Tool", "Microsoft Teams",
        "Windows PowerShell", "PowerShell", "Git Bash", "Git FAQs", "Git Release Notes", "Uninstall Git", "Blender 4.2 Manual", "Messages", "Music Maker",
        "Total Commander", "Far Commander",
    ]);

    private static readonly LocalCommandMatcher Windows = new(Vocabulary, spoken => SpokenAppNames.Resolve(spoken, WindowsApps, "Google Chrome"));

    public static TheoryData<int> Cases()
    {
        var data = new TheoryData<int>();
        for (var index = 0; index < Phrasings.Count; index++) data.Add(index);
        return data;
    }

    [Theory]
    [MemberData(nameof(Cases))]
    public void EverySharedPhrasingGivesWhatItSays(int index)
    {
        var phrasing = Phrasings[index];
        var match = Shared.Match(phrasing.Say);
        switch (phrasing.Expect)
        {
            case "hit":
                var hit = Assert.IsType<LocalCommandMatch.Hit>(match);
                Assert.Equal(phrasing.Tool, hit.ToolName);
                Assert.Equal(phrasing.Arguments!.OrderBy(pair => pair.Key, StringComparer.Ordinal), hit.Arguments.OrderBy(pair => pair.Key, StringComparer.Ordinal));
                break;
            case "screen":
                var intent = phrasing.Intent == "show" ? ScreenRequestIntent.Show : ScreenRequestIntent.Click;
                var expected = phrasing.Ordinal is { } ordinal ? new ScreenRequest(intent, null, ordinal, phrasing.Kind) : new ScreenRequest(intent, phrasing.Target);
                Assert.Equal(new LocalCommandMatch.Screen(expected), match);
                break;
            case "chitChat":
                Assert.Equal(new LocalCommandMatch.ChitChat(phrasing.Kind!), match);
                break;
            default:
                Assert.IsType<LocalCommandMatch.Miss>(match);
                break;
        }
    }

    [Fact]
    public void TheSharedPhrasingsAreAllThere() => Assert.True(Phrasings.Count >= 114, $"{Phrasings.Count} phrasings");

    [Theory]
    [InlineData("open notepad", "Notepad")]
    [InlineData("Open the Notepad app", "Notepad")]
    [InlineData("launch file explorer", "File Explorer")]
    [InlineData("open explorer", "File Explorer")]
    [InlineData("open edge", "Microsoft Edge")]
    [InlineData("open chrome please", "Google Chrome")]
    [InlineData("open my browser", "Google Chrome")]
    [InlineData("open settings", "Settings")]
    [InlineData("open windows settings", "Settings")]
    [InlineData("start vs code", "Visual Studio Code")]
    [InlineData("open teams", "Microsoft Teams")]
    [InlineData("open powershell", "PowerShell")]
    [InlineData("open paint.net", "paint.net")]
    [InlineData("can you open the calculator?", "Calculator")]
    public void WindowsAppsOpenByTheNamesPeopleUse(string request, string app)
    {
        var hit = Assert.IsType<LocalCommandMatch.Hit>(Windows.Match(request));
        Assert.Equal(new DesktopAction.OpenApp(app), hit.Action);
    }

    [Theory]
    [InlineData("open the message")]
    [InlineData("open the notes")]
    [InlineData("open release notes")]
    [InlineData("open the manual")]
    [InlineData("open music")]
    [InlineData("open music videos")]
    [InlineData("open visual studio")]
    [InlineData("open the link")]
    [InlineData("open commander")]
    [InlineData("open uninstall git")]
    [InlineData("start over")]
    [InlineData("start the game")]
    public void AThingThatIsNotAnAppIsLeftToTheAI(string request) => Assert.IsNotType<LocalCommandMatch.Hit>(Windows.Match(request));

    [Theory]
    [InlineData("search for C++")]
    [InlineData("search for .NET 8")]
    [InlineData("search for C# records")]
    [InlineData("search for AT&T")]
    [InlineData("search for 50% off shoes")]
    [InlineData("search for me@example.com")]
    [InlineData("search for -20 degrees")]
    [InlineData("open notepad++")]
    [InlineData("open C:\\Windows")]
    [InlineData("open setup.exe")]
    [InlineData("open youtube.com/feed")]
    [InlineData("open notepad\nopen calculator")]
    [InlineData("open notepad & calculator")]
    [InlineData("search for cats (not dogs)")]
    public void WhatTypingAddsAndCleaningWouldLoseIsLeftToTheAI(string request) => Assert.IsType<LocalCommandMatch.Miss>(Windows.Match(request));

    [Fact]
    public void ALongTextIsNeverACommand() =>
        Assert.Equal(new LocalCommandMatch.Miss("long"), Windows.Match("search for " + new string('a', LocalCommandMatcher.LongestCommand)));

    [Theory]
    [InlineData("volume up", DesktopAction.VolumeStep)]
    [InlineData("turn the volume down", -DesktopAction.VolumeStep)]
    public void LouderAndQuieterAreASteps(string request, int step) =>
        Assert.Equal(new DesktopAction.ChangeVolume(step), Assert.IsType<LocalCommandMatch.Hit>(Windows.Match(request)).Action);

    [Fact]
    public void APercentSignIsALevel() =>
        Assert.Equal(new DesktopAction.SetVolume(50), Assert.IsType<LocalCommandMatch.Hit>(Windows.Match("set the volume to 50%")).Action);

    [Fact]
    public void TheNameTheyGaveTheAssistantIsAFiller()
    {
        Assert.Equal(new DesktopAction.OpenApp("Notepad"), Assert.IsType<LocalCommandMatch.Hit>(Windows.Match("Dyna, open notepad", "Dyna")).Action);
        Assert.IsType<LocalCommandMatch.Miss>(Windows.Match("Dyna, open notepad"));
    }

    [Fact]
    public void CurlyQuotesAndPeriodsDoNotMatter()
    {
        Assert.IsType<LocalCommandMatch.Hit>(Shared.Match("Minimize everything."));
        Assert.IsType<LocalCommandMatch.Hit>(Shared.Match("“Minimize everything”"));
        Assert.Equal("open Safari", LocalCommandMatcher.Cleaned("Hey, can you open Safari, please!", Vocabulary.Fillers));
    }

    [Fact]
    public void AMatchTakesNoTimeAnyoneNotices()
    {
        foreach (var phrasing in Phrasings) Windows.Match(phrasing.Say);
        var slowest = TimeSpan.Zero;
        foreach (var phrasing in Phrasings)
        {
            // The best of three: a busy test machine is not the matcher being slow.
            var best = Enumerable.Range(0, 3).Min(_ =>
            {
                var stopwatch = Stopwatch.StartNew();
                Windows.Match(phrasing.Say);
                return stopwatch.Elapsed;
            });
            if (best > slowest) slowest = best;
        }
        Assert.True(slowest < TimeSpan.FromMilliseconds(20), $"{slowest.TotalMilliseconds:0.0} ms");
    }

    // MARK: - The vocabulary

    [Fact]
    public void EveryToolIsRealAndEverySlotIsMapped()
    {
        Assert.NotEmpty(Vocabulary.Actions);
        foreach (var action in Vocabulary.Actions.Where(action => action.Platforms.Contains(LocalCommandMatcher.Platform)))
        {
            Assert.Contains(action.Tool, DesktopAction.ToolNames);
            foreach (var pattern in action.Patterns)
            {
                foreach (System.Text.RegularExpressions.Match slot in System.Text.RegularExpressions.Regex.Matches(pattern, @"\{([a-z]+)\}"))
                {
                    Assert.True(action.Slots.ContainsKey(slot.Groups[1].Value), $"{action.Tool}: {pattern}");
                }
            }
        }
        Assert.All(Vocabulary.Sites.Values, site => Assert.NotNull(WebSearchSites.Named(site)));
    }

    [Theory]
    [InlineData("{}")]
    [InlineData("not json")]
    [InlineData("""{"version":1,"fillers":[]}""")]
    public void ABrokenVocabularyIsRefused(string json) => Assert.Throws<JsonException>(() => FastLaneVocabulary.Decode(json));
}

public class LocalLaneTests
{
    /// <summary>Knows its apps; anything else asked of it would be an action, which deciding must never perform.</summary>
    public class AppsOnly : DispatchProxy
    {
        public string[] Names = ["Notepad"];

        protected override object? Invoke(MethodInfo? method, object?[]? arguments) => method!.Name switch
        {
            nameof(IDesktopActionExecutor.InstalledApplicationNames) => Names,
            nameof(IDesktopActionExecutor.DefaultBrowserName) => null,
            _ => throw new InvalidOperationException($"{method.Name} was called while deciding"),
        };
    }

    private static async Task<Core.LocalLane.LocalLane> Lane(string language = "en", params string[] apps)
    {
        var executor = DispatchProxy.Create<IDesktopActionExecutor, AppsOnly>();
        ((AppsOnly)(object)executor).Names = apps;
        var lane = new Core.LocalLane.LocalLane(executor, () => language, () => "OpenClicky", FastLaneVocabulary.Bundled());
        await lane.RefreshAppNames();
        return lane;
    }

    [Fact]
    public async Task ACommandIsPerformedAndSaidUnlessItShowsByItself()
    {
        var lane = await Lane("en", "Notepad");
        Assert.Equal(new LocalDecision.Perform("open_app", new DesktopAction.OpenApp("Notepad"), IsQuiet: false), lane.Decide("open notepad"));
        Assert.True(Assert.IsType<LocalDecision.Perform>(lane.Decide("minimize everything")).IsQuiet);
        Assert.True(Assert.IsType<LocalDecision.Perform>(lane.Decide("close this tab")).IsQuiet);
        Assert.Equal(new LocalDecision.Reply("You're welcome."), lane.Decide("thank you"));
    }

    [Fact]
    public async Task QuestionsAndScreenRequestsGoToTheAI()
    {
        var lane = await Lane("en", "Notepad");
        Assert.Null(lane.Decide("how do I open notepad?"));
        Assert.Null(lane.Decide("click accept all"));
        Assert.Null(lane.Decide("open figma"));
    }

    [Fact]
    public async Task AnotherReplyLanguageGoesToTheAI() => Assert.Null((await Lane("ur", "Notepad")).Decide("open notepad"));

    [Fact]
    public async Task MusicIsPlayedHereOnlyWithSpotify()
    {
        Assert.Null((await Lane("en", "Notepad")).Decide("play blinding lights"));
        Assert.IsType<LocalDecision.Perform>((await Lane("en", "Spotify")).Decide("play blinding lights"));
    }
}

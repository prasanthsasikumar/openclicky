// Ports Dictation/UI/SettingsLayout.swift: where every setting lives, in one table. Six pages in the
// sidebar (Dictation, Clicky, Island, Keys & Account, Privacy, General) and the pages they open (The
// orb, Calendars, Your words, How it writes). The rows are built in SettingsCatalog and drawn by the
// window's Settings*Page.cs files; this file only decides their page, their group and their order.
//
// Each page puts what people come for above the fold and folds what is rarely changed into one
// group at the bottom ("More"), which opens in place. Search ignores the fold. A page with sections
// (Clicky, PagesWithSections) shows one group at a time instead: the sidebar opens it into its groups,
// each a section with a line on what it holds, and "More" is shown open there. The Mac-only rows (the
// fn key, haptics, the macOS permissions, answering on this Mac) have no Windows twin and aren't
// listed; the Windows-only ones (tap to keep listening, the tray icon) sit where their Mac
// neighbours do.

using OpenClicky.Core.Localization;

namespace OpenClicky.Core.Settings;

public static class SettingsLayout
{
    /// <summary>One group of rows on a page, in the order they are drawn.</summary>
    public sealed record Group(DictationSettingsPage Page, string? Title, IReadOnlyList<string> ItemIds)
    {
        // Title: the label above the group; empty for a page's unlabelled first group. Null keeps
        // the section the row's builder gave it (one group per calendar account).

        /// <summary>The page's folded group at the bottom.</summary>
        public bool IsAdvanced { get; init; }

        /// <summary>False for rows only search finds.</summary>
        public bool ShowsOnPage { get; init; } = true;

        /// <summary>A section's line on what it holds (pages with sections), under its title.</summary>
        public string? Intro { get; init; }
    }

    private static readonly IReadOnlyList<Group> DictationGroups =
    [
        new(DictationSettingsPage.Dictation, "", ["keyboard.dictationKey", "keyboard.tapKeepsListening", "dictation.engine.*", "dictation.language", "dictation.cleanUp"]),
        new(DictationSettingsPage.Dictation, L.T("Your writing"), ["dictation.openWords", "dictation.openWriting"]),
        new(DictationSettingsPage.Dictation, L.T("Microphone"), ["dictation.input", "dictation.micTest"]),
        new(DictationSettingsPage.Dictation, L.T("More"),
            ["dictation.script", "dictation.inactivityTimeout", "keyboard.edit", "keyboard.cancel", "dictation.pasteLast",
             "dictation.sounds", "orb.visible", "dictation.openOrb"]) { IsAdvanced = true },
        new(DictationSettingsPage.Orb, L.T("Look"), ["orb.look", "orb.theme", "orb.size"]),
        new(DictationSettingsPage.Orb, L.T("When it appears"),
            ["orb.hidesWhenIdle", "orb.restsExpanded", "orb.opensBoxWhenPasteUnverified", "orb.isDraggable", "orb.tooltips"]),
    ];

    // Clicky's groups are its sections (PagesWithSections): each one shows on its own, under its own title.
    private static readonly IReadOnlyList<Group> ClickyGroups =
    [
        new(DictationSettingsPage.Clicky, L.T("Talking"), ["keyboard.talk", "keyboard.mouseTalk", "clicky.assistantName", "clicky.responseInstructions", "clicky.speechVoice", "clicky.captions", "clicky.captionColor", "clicky.captionGlow", "clicky.language", "clicky.screenLanguage", "clicky.answerSource", "clicky.nextQuestions"])
            { Intro = L.T("How you ask, and who answers in which voice.") },
        new(DictationSettingsPage.Clicky, "How it answers", ["clicky.answerSimpler", "clicky.answerShorter", "clicky.answerYesNoFirst"])
            { Intro = "Ask Clicky for easier words, shorter answers or yes or no first, and it remembers. Switch them off here." },
        new(DictationSettingsPage.Clicky, L.T("Hands-free"), ["clicky.fastVoice", "clicky.realtimeProvider", "clicky.fastVoiceNeedsKey", "clicky.alwaysListening"])
            { Intro = L.T("Talking back instantly, and listening without the keys.") },
        new(DictationSettingsPage.Clicky, L.T("Pointer"), ["clicky.pointer", "clicky.pointerColor", "clicky.pointerStyle"])
            { Intro = L.T("The pointer that flies to what Clicky means.") },
        new(DictationSettingsPage.Clicky, L.T("Drawings"),
            ["plugins.teacher", "clicky.drawingSource", "clicky.drawingDetail", "clicky.drawingQuiz", "clicky.pieceMaker", "clicky.drawingInstructions", "clicky.drawingScriptFont", "clicky.markerShortcut"])
            { Intro = L.T("Answers drawn on your screen while Clicky explains them, in 2D and 3D.") },
        new(DictationSettingsPage.Clicky, L.T("Your models"), ["models.ollama", "models.lmStudio", "models.custom", "models.speech"])
            { Intro = L.T("Models you run yourself, on this PC or another one on your network.") },
        new(DictationSettingsPage.Clicky, L.T("More"),
            ["keyboard.type", "keyboard.handsFree", "clicky.model", "clicky.emailApp", "clicky.emailNeverSent",
             "clicky.agentMode", "clicky.workspace"]) { IsAdvanced = true, Intro = L.T("What is rarely changed.") },
    ];

    private static readonly IReadOnlyList<Group> IslandGroups =
    [
        new(DictationSettingsPage.Island, "", ["general.hudPlacement", "appearance.peekDirection", "plugins.islandDefault"]),
        new(DictationSettingsPage.Island, L.T("Tiles"), ["plugins.media", "calendar.enabled", "weather.enabled", "plugins.system"]),
        new(DictationSettingsPage.Island, L.T("Tools"), ["plugins.shelf", "plugins.clipboard", "plugins.notes", "plugins.timer", "plugins.agents"]),
        new(DictationSettingsPage.Island, L.T("More"),
            ["appearance.style", "plugins.islandOrder", "calendar.quickAdd", "island.openCalendars", "weather.unit", "weather.location",
             "timer.focusMinutes", "timer.breakMinutes", "timer.longBreakMinutes"]) { IsAdvanced = true },
        new(DictationSettingsPage.Calendars, null, ["calendar.calendars", "calendar.calendar.*"]),
    ];

    private static readonly IReadOnlyList<Group> AccountGroups =
    [
        new(DictationSettingsPage.Account, "", ["account.profile", "account.plan", "account.usage.backend"]),
        new(DictationSettingsPage.Account, L.T("Your keys"), ["account.keys", "account.keysNote"]),
        new(DictationSettingsPage.Account, L.T("Plans"), ["account.claudeCodePlan", "account.codexPlan", "account.plansNote"]),
        new(DictationSettingsPage.Account, L.T("Advanced"), ["account.usage.sarvam", "account.backendHost", "account.backendToken"]) { IsAdvanced = true },
    ];

    private static readonly IReadOnlyList<Group> PrivacyGroups =
    [
        new(DictationSettingsPage.Privacy, L.T("Permissions"), ["privacy.microphone", "calendar.access"]),
        new(DictationSettingsPage.Privacy, L.T("Your screen"), ["privacy.readNearbyText", "privacy.pauseBeforeSendingScreen"]),
        new(DictationSettingsPage.Privacy, L.T("What it keeps"),
            ["privacy.memoryOnThisMac", "privacy.clipboardHistory", "privacy.retryFailedTakes", "privacy.deleteTakes", "privacy.summary"]),
        // Incognito's switch is in the sidebar's foot; search still finds it here.
        new(DictationSettingsPage.Privacy, L.T("Sidebar"), ["privacy.incognito"]) { ShowsOnPage = false },
        new(DictationSettingsPage.Privacy, L.T("Where things live"), ["privacy.whereHistory", "privacy.whereSpace", "privacy.whereKeys"]) { IsAdvanced = true },
    ];

    private static readonly IReadOnlyList<Group> GeneralGroups =
    [
        new(DictationSettingsPage.General, "", ["general.openAtLogin", "general.trayIcon", "general.reduceMotion", "general.appIcon"]),
        // Appearance is the title bar's button; search still finds it here.
        new(DictationSettingsPage.General, L.T("Window"), ["general.appearance"]) { ShowsOnPage = false },
        new(DictationSettingsPage.General, L.T("Tours"), ["general.walkthrough", "general.settingsTour"]),
        new(DictationSettingsPage.General, L.T("Updates"), ["about.autoUpdate", "about.app"]),
        new(DictationSettingsPage.General, L.T("Help"), ["about.source", "about.reportBug"]),
    ];

    public static IReadOnlyList<Group> Groups { get; } =
        [.. DictationGroups, .. ClickyGroups, .. IslandGroups, .. AccountGroups, .. PrivacyGroups, .. GeneralGroups];

    /// <summary>The pages shown one section at a time: the sidebar opens them into their groups (Clicky had grown to some
    /// thirty rows on one page).</summary>
    public static IReadOnlyList<DictationSettingsPage> PagesWithSections { get; } = [DictationSettingsPage.Clicky];

    /// <summary>A page's sections, in order (its groups on the page, the folded one last); none for a page without.</summary>
    public static IReadOnlyList<Group> SectionsOf(DictationSettingsPage page) =>
        PagesWithSections.Contains(page)
            ? [.. Groups.Where(group => group.Page == page && group.ShowsOnPage && !string.IsNullOrEmpty(group.Title))]
            : [];

    /// <summary>Where the row <paramref name="itemId"/> shows: its section of a page with sections, else its page (the tour
    /// goes there before pointing at it).</summary>
    public static DictationDestination DestinationOf(string itemId)
    {
        var group = Groups.FirstOrDefault(group => group.ItemIds.Any(pattern => PatternMatches(pattern, itemId)));
        if (group is null) return DictationDestination.Of(DictationSettingsPage.Dictation);
        return PagesWithSections.Contains(group.Page) && !string.IsNullOrEmpty(group.Title)
            ? DictationDestination.Of(group.Page, group.Title)
            : DictationDestination.Of(group.Page);
    }

    /// <summary>Whether <paramref name="itemId"/> is one the pattern names ("dictation.engine.*" names every engine row).</summary>
    public static bool PatternMatches(string pattern, string itemId) =>
        pattern.EndsWith('*') ? itemId.StartsWith(pattern[..^1], StringComparison.Ordinal) : itemId == pattern;

    /// <summary>
    /// The rows in layout order, each given its page, group and fold. A row the table doesn't name
    /// is not drawn: a new row has to be placed here to appear.
    /// </summary>
    public static IReadOnlyList<SettingsItem> Arrange(IReadOnlyList<SettingsItem> unplacedItems)
    {
        var arrangedItems = new List<SettingsItem>();
        foreach (var group in Groups)
        {
            foreach (var itemPattern in group.ItemIds)
            {
                foreach (var item in unplacedItems.Where(item => PatternMatches(itemPattern, item.Id)))
                {
                    arrangedItems.Add(item with
                    {
                        Page = group.Page,
                        Section = group.Title ?? item.Section,
                        IsAdvanced = group.IsAdvanced,
                        ShowsOnPage = group.ShowsOnPage,
                    });
                }
            }
        }
#if DEBUG
        var forgottenIds = unplacedItems.Select(item => item.Id)
            .Where(itemId => !Groups.Any(group => group.ItemIds.Any(pattern => PatternMatches(pattern, itemId)))).ToList();
        if (forgottenIds.Count > 0) System.Diagnostics.Debug.WriteLine($"SettingsLayout: rows with no place, not drawn: {string.Join(", ", forgottenIds)}");
#endif
        return arrangedItems;
    }
}

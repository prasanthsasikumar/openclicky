// Port of LocalCommandMatcher.strictAppResolver (macos/OpenClicky/OpenClicky/LocalLane/LocalCommandMatcher.swift)
//
// Which installed app the words name outright. IDesktopActionExecutor.FindApplication also takes a name that only starts
// with or contains the words, which is right for a model that already decided an app was meant; here "open the message"
// must not open Messages.
//
// Windows differences: the Start menu also lists documents ("Release Notes", "Git FAQs", "Uninstall …"), so those names
// are left out, and the last word of a name ("chrome") counts only when one app ends with it.

namespace OpenClicky.Core.LocalLane;

public static class SpokenAppNames
{
    /// <summary>What people call an app, mapped to its name. "browser" is the default browser.</summary>
    private static readonly Dictionary<string, string[]> Aliases = new(StringComparer.OrdinalIgnoreCase)
    {
        ["explorer"] = ["File Explorer"],
        ["windows explorer"] = ["File Explorer"],
        ["windows settings"] = ["Settings"],
        ["system settings"] = ["Settings"],
        ["pc settings"] = ["Settings"],
        ["vs code"] = ["Visual Studio Code"],
        ["vscode"] = ["Visual Studio Code"],
        ["windows terminal"] = ["Terminal"],
        ["terminal"] = ["Terminal", "Windows Terminal"],
    };

    /// <summary>A Start-menu entry whose name ends in one of these is something to read, not an app to open.</summary>
    private static readonly HashSet<string> DocumentWords = new(StringComparer.OrdinalIgnoreCase)
    {
        "notes", "readme", "help", "manual", "manuals", "documentation", "docs", "guide", "faq", "faqs", "website", "site", "page",
        "license", "licence", "changelog", "changes", "news", "samples", "examples", "tutorial", "support", "feedback", "updates",
    };

    /// <summary>The words that say "start an app" around its name ("the Spotify app").</summary>
    private static readonly HashSet<string> LeadingWords = new(StringComparer.OrdinalIgnoreCase) { "the", "my" };
    private static readonly HashSet<string> TrailingWords = new(StringComparer.OrdinalIgnoreCase) { "app", "application" };

    /// <summary>The names worth matching: no uninstallers and no documents, each once.</summary>
    public static IReadOnlyList<string> Openable(IEnumerable<string> names) => names
        .Where(name => name.Trim().Length > 0 && !name.Contains("uninstall", StringComparison.OrdinalIgnoreCase))
        .Where(name => Words(name) is not { Length: > 1 } words || !DocumentWords.Contains(words[^1]))
        .Distinct(StringComparer.OrdinalIgnoreCase)
        .ToList();

    /// <summary>
    /// The installed app <paramref name="spoken"/> names: its whole name, an alias, or the last word of one longer name.
    /// Null when nothing, or more than one app, answers to it.
    /// </summary>
    public static string? Resolve(string spoken, IReadOnlyList<string> installedNames, string? defaultBrowserName)
    {
        var words = Words(spoken).ToList();
        if (Find(string.Join(' ', words), byLastWord: true) is { } whole) return whole;
        // "The link" is a thing on the screen, not Phone Link; "the link app" is.
        var isCalledAnApp = words.Count > 1 && TrailingWords.Contains(words[^1]);
        while (words.Count > 1 && LeadingWords.Contains(words[0])) words.RemoveAt(0);
        while (words.Count > 1 && TrailingWords.Contains(words[^1])) words.RemoveAt(words.Count - 1);
        return Find(string.Join(' ', words), isCalledAnApp);

        string? Installed(string wanted) => installedNames.FirstOrDefault(name => string.Equals(name, wanted, StringComparison.OrdinalIgnoreCase));

        string? Find(string said, bool byLastWord)
        {
            if (said.Length == 0) return null;
            if (said.ToLowerInvariant() is "browser" or "web browser") return defaultBrowserName is null ? null : Installed(defaultBrowserName);
            if (Installed(said) is { } exact) return exact;
            if (Aliases.TryGetValue(said, out var candidates) && candidates.Select(Installed).FirstOrDefault(name => name is not null) is { } aliased) return aliased;
            if (!byLastWord || said.Contains(' ')) return null;
            var endingWithIt = installedNames
                .Where(name => Words(name) is { Length: > 1 } parts && parts[^1].Equals(said, StringComparison.OrdinalIgnoreCase))
                .Take(2).ToList();
            return endingWithIt.Count == 1 ? endingWithIt[0] : null;
        }
    }

    private static string[] Words(string text) => text.Split([' ', '\t', '\u00a0'], StringSplitOptions.RemoveEmptyEntries);
}

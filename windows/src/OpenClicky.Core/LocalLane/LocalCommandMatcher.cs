// Port of macos/OpenClicky/OpenClicky/LocalLane/LocalCommandMatcher.swift (and ScreenRequest.swift)
//
// The local fast lane: plain code, no model, a few milliseconds. A request is matched against the shared vocabulary
// (FastLaneVocabulary); only a pattern that accounts for the whole utterance counts, every slot must resolve (an
// installed app, a known folder or site, a level in 0–100), and the result must pass DesktopAction.Parse. Wrong is worse
// than slow, so anything in doubt is a miss and the AI answers as before.
//
// Windows differences: typed requests are matched too, and typing carries what speech does not. Cleaning would drop the
// "++" of "search for C++", so a request with symbols in it is a miss, as is a long one, and a new line is a new request.

using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;
using OpenClicky.Core.Actions;
using OpenClicky.Core.Dictation;

namespace OpenClicky.Core.LocalLane;

public enum ScreenRequestIntent
{
    Click,
    Show,
}

/// <summary>Something to find on screen: by its caption (<see cref="Name"/>, lowercased, without a trailing "button"),
/// or by position (<see cref="Ordinal"/>, 1-based in reading order, -1 the last, of a <see cref="Kind"/>).</summary>
public sealed record ScreenRequest(ScreenRequestIntent Intent, string? Name, int? Ordinal = null, string? Kind = null);

public abstract record LocalCommandMatch
{
    private LocalCommandMatch() { }

    public sealed record Hit(string ToolName, IReadOnlyDictionary<string, string> Arguments, DesktopAction Action) : LocalCommandMatch;
    /// <summary>Needs something found on screen ("click accept all", "the first link").</summary>
    public sealed record Screen(ScreenRequest Request) : LocalCommandMatch;
    /// <summary>A key of the vocabulary's chitChat ("thanks", "goodbye").</summary>
    public sealed record ChitChat(string Kind) : LocalCommandMatch;
    /// <summary>The reason is for the log: "question", "two requests", "no app match", "no pattern", …</summary>
    public sealed record Miss(string Reason) : LocalCommandMatch;
}

public sealed partial class LocalCommandMatcher
{
    public const string Platform = "windows";
    /// <summary>A command is a short sentence; anything longer is a question or a pasted text.</summary>
    public const int LongestCommand = 160;

    private sealed record CompiledPattern(FastLaneVocabulary.ActionEntry Action, Regex Expression, IReadOnlyList<string> SlotNames, IReadOnlyList<Regex> Avoid);

    private readonly FastLaneVocabulary vocabulary;
    private readonly Func<string, string?> resolveApp;
    private readonly IReadOnlyList<CompiledPattern> patterns;
    private readonly IReadOnlyList<(FastLaneVocabulary.ScreenPattern Entry, Regex Expression)> screenPatterns;

    /// <param name="resolveApp">The installed app the words name outright, or null (SpokenAppNames.Resolve).</param>
    public LocalCommandMatcher(FastLaneVocabulary vocabulary, Func<string, string?> resolveApp)
    {
        this.vocabulary = vocabulary;
        this.resolveApp = resolveApp;
        patterns = vocabulary.Actions
            .Where(action => action.Platforms.Contains(Platform))
            .SelectMany(action => action.Patterns.Select(pattern => new CompiledPattern(
                action,
                Anchored(Slot().Replace(pattern, "(?<$1>.+?)")),
                Slot().Matches(pattern).Select(match => match.Groups[1].Value).ToList(),
                (action.Avoid ?? []).Select(Compiled).ToList())))
            .ToList();
        screenPatterns = vocabulary.Screen.Patterns.Select(entry => (entry, Anchored(entry.Pattern.Replace("{target}", "(?<target>.+?)")))).ToList();
    }

    [GeneratedRegex(@"\{([a-z]+)\}")]
    private static partial Regex Slot();

    private static Regex Compiled(string pattern) => new(pattern, RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);

    private static Regex Anchored(string pattern) => Compiled(@"\A(?:" + pattern + @")\z");

    // MARK: - Matching

    /// <param name="assistantName">What the person calls the assistant ("Dyna"), ignored at either end as "clicky" is.</param>
    public LocalCommandMatch Match(string transcript, string? assistantName = null)
    {
        transcript = transcript.Trim();
        if (transcript.Length > LongestCommand) return new LocalCommandMatch.Miss("long");
        var name = string.IsNullOrWhiteSpace(assistantName) ? null : assistantName.Trim().ToLowerInvariant();
        IReadOnlyList<string> fillers = name is null ? vocabulary.Fillers : [.. vocabulary.Fillers, name];
        IReadOnlyList<string> trailing = vocabulary.TrailingFillers is not { } some ? fillers : name is null ? some : [.. some, name];

        var bare = Cleaned(transcript, []);
        var leadingStripped = Cleaned(transcript, fillers, fromTheEndToo: false);
        var cleaned = Cleaned(transcript, fillers, trailingFillers: trailing);
        var lower = cleaned.ToLowerInvariant();

        // Before the empty check: "Thank you." is all filler.
        if ((ChitChatKind(bare) ?? ChitChatKind(leadingStripped) ?? ChitChatKind(cleaned)) is { } kind) return new LocalCommandMatch.ChitChat(kind);
        if (lower.Length == 0) return new LocalCommandMatch.Miss("empty");
        if (HasSymbolsThatMatter(transcript)) return new LocalCommandMatch.Miss("symbols");
        // "Search for cats, open Safari": a second clause is a second request, even without "and".
        if (ClauseCount(transcript, fillers) > 1) return new LocalCommandMatch.Miss("two requests");
        // Before the question check: "where's the share button" is a request to be shown it.
        if (ScreenRequestIn(cleaned) is { } request) return new LocalCommandMatch.Screen(request);
        if (vocabulary.QuestionOpeners.Any(opener => lower == opener || lower.StartsWith(opener + " ", StringComparison.Ordinal))) return new LocalCommandMatch.Miss("question");
        // A bare app name ("Google Chrome.") is a mishearing or a fragment, not a request.
        if (string.Equals(resolveApp(cleaned), cleaned, StringComparison.OrdinalIgnoreCase)) return new LocalCommandMatch.Miss("only an app name");

        string? firstFailure = null;
        foreach (var pattern in patterns)
        {
            var found = pattern.Expression.Match(cleaned);
            if (!found.Success) continue;
            var values = pattern.SlotNames.ToDictionary(slot => slot, slot => found.Groups[slot].Value.Trim(), StringComparer.Ordinal);
            if (values.Values.Any(value => pattern.Avoid.Any(avoid => avoid.IsMatch(value))))
            {
                firstFailure ??= "avoided";
                continue;
            }
            // "50%" is a level; "50% off shoes" would lose its sign.
            if (transcript.Contains('%') && !values.ContainsKey("level"))
            {
                firstFailure ??= "symbols";
                continue;
            }
            if (Arguments(pattern.Action, values, out var failure) is { } arguments)
            {
                if (DesktopAction.Parse(pattern.Action.Tool, arguments) is DesktopActionParseResult.Action action)
                {
                    return new LocalCommandMatch.Hit(pattern.Action.Tool, arguments, action.Value);
                }
                failure = "fast lane refused";
            }
            firstFailure ??= failure;
        }
        return new LocalCommandMatch.Miss(firstFailure ?? "no pattern");
    }

    /// <summary>The first screen pattern that accounts for the whole utterance and leaves a usable target: no pronoun or
    /// second request in it, a control word where the pattern needs one, a position where it needs one.</summary>
    private ScreenRequest? ScreenRequestIn(string text)
    {
        var screen = vocabulary.Screen;
        foreach (var (entry, expression) in screenPatterns)
        {
            var found = expression.Match(text);
            if (!found.Success) continue;
            var intent = entry.Intent == "show" ? ScreenRequestIntent.Show : ScreenRequestIntent.Click;
            if (entry.Target is { } fixedTarget) return new ScreenRequest(intent, fixedTarget);
            var words = NotInAWord().Split(found.Groups["target"].Value.ToLowerInvariant()).Where(word => word.Length > 0).ToList();
            if (words.Count == 0 || ContainsNeverLocal(string.Join(' ', words))) continue;
            // "The first link": "link" is a kind here, not a control word to drop.
            if (words.Count == 2 && screen.Ordinals.TryGetValue(words[0], out var index) && screen.OrdinalKinds.Contains(words[1]))
            {
                return new ScreenRequest(intent, null, index, words[1]);
            }
            if (entry.OrdinalOnly) continue;
            var endsInControlWord = words.Count > 1 && screen.ControlWords.Contains(words[^1]);
            if (entry.NeedsControlWord && !endsInControlWord) continue;
            if (endsInControlWord) words.RemoveAt(words.Count - 1);
            return new ScreenRequest(intent, string.Join(' ', words));
        }
        return null;
    }

    [GeneratedRegex(@"[^\p{L}\p{N}']+")]
    private static partial Regex NotInAWord();

    /// <summary>The tool's arguments from the fixed ones and the resolved slots.</summary>
    private Dictionary<string, string>? Arguments(FastLaneVocabulary.ActionEntry action, IReadOnlyDictionary<string, string> slotValues, out string? failure)
    {
        var arguments = new Dictionary<string, string>(action.Arguments, StringComparer.Ordinal);
        foreach (var (slot, raw) in slotValues)
        {
            // Two requests or a pronoun hiding inside a slot: "open spotify and play…", "open it".
            if (ContainsNeverLocal(raw.ToLowerInvariant()))
            {
                failure = "two requests";
                return null;
            }
            if (!action.Slots.TryGetValue(slot, out var key)) continue;
            if (Resolve(slot, raw) is not { } value)
            {
                failure = $"no {slot} match";
                return null;
            }
            arguments[key] = value;
        }
        failure = null;
        return arguments;
    }

    private string? Resolve(string slot, string raw)
    {
        var lower = raw.ToLowerInvariant();
        switch (slot)
        {
            case "app" or "keep":
                return resolveApp(raw);
            case "folder":
                return DesktopActionLocations.Named(lower)?.RawValue();
            case "site":
                return vocabulary.Sites.GetValueOrDefault(lower);
            case "level":
            {
                // Only a level by itself: "up by 10" or "3 notches higher" is a change, not a level.
                var digits = SpokenNumbers.Digitize(lower).Replace("%", "").Trim();
                return digits.Length is > 0 and <= 3 && digits.All(char.IsAsciiDigit)
                    && int.Parse(digits, CultureInfo.InvariantCulture) is >= 0 and <= 100 and var level
                    ? level.ToString(CultureInfo.InvariantCulture) : null;
            }
            case "direction":
                return ScreenNavigation.Direction(lower)?.RawValue();
            case "url":
                // An app can have a dot in its name (paint.net).
                return resolveApp(raw) is null ? WebsiteUrl(lower) : null;
            default:
                return raw.Length == 0 ? null : raw;
        }
    }

    /// <summary>Endings that make "open report.pdf" a file, even where one is a real top-level domain (.md, .zip).</summary>
    private static readonly HashSet<string> FileExtensions =
    [
        "txt", "pdf", "md", "doc", "docx", "rtf", "pages", "key", "numbers", "xls", "xlsx", "csv", "ppt", "pptx", "png", "jpg", "jpeg", "gif",
        "heic", "mov", "mp4", "mp3", "wav", "zip", "dmg", "swift", "py", "js", "ts", "json", "html", "sh",
        "exe", "msi", "bat", "cmd", "ps1", "lnk", "cs", "log", "ini", "dll", "iso", "rar", "psd", "svg", "webp", "xml", "sql", "php",
    ];

    /// <summary>"youtube.com" as an https address; null unless it is shaped like a host.</summary>
    private static string? WebsiteUrl(string spoken)
    {
        var labels = spoken.Split('.');
        if (labels.Length < 2 || labels.Any(label => label.Length == 0 || !label.All(character => char.IsLetterOrDigit(character) || character == '-'))) return null;
        // "2.5" is a number and "readme.md" a file.
        if (labels[^1].Length < 2 || !labels[^1].All(char.IsLetter) || FileExtensions.Contains(labels[^1])) return null;
        return "https://" + spoken;
    }

    // MARK: - Reading the words

    /// <summary>Clauses with words in them once fillers are gone: "Open Safari, please!" is one.</summary>
    private int ClauseCount(string transcript, IReadOnlyList<string> fillers)
    {
        var clauses = new List<string>();
        var current = new StringBuilder();
        for (var index = 0; index < transcript.Length; index++)
        {
            var character = transcript[index];
            // A dot inside a word ("youtube.com", "2.5") does not end a clause.
            var breaks = character is ',' or ';' or '!' or '?' or '\n' or '\r'
                || (character == '.' && !(index + 1 < transcript.Length && char.IsLetterOrDigit(transcript[index + 1])));
            if (!breaks)
            {
                current.Append(character);
                continue;
            }
            clauses.Add(current.ToString());
            current.Clear();
        }
        clauses.Add(current.ToString());
        return clauses.Select(clause => Cleaned(clause, fillers)).Count(clause => clause.Length > 0 && ChitChatKind(clause) is null);
    }

    /// <summary>Whether cleaning would drop something that changes what was asked: "C++", ".NET", "me@example.com", a path.
    /// Sentence punctuation, quotes and a percent sign are fine.</summary>
    private static bool HasSymbolsThatMatter(string transcript)
    {
        for (var index = 0; index < transcript.Length; index++)
        {
            var character = transcript[index];
            if (char.IsLetterOrDigit(character) || char.IsWhiteSpace(character)) continue;
            var endsAWord = index + 1 == transcript.Length || char.IsWhiteSpace(transcript[index + 1]);
            var startsAWord = !endsAWord && (index == 0 || char.IsWhiteSpace(transcript[index - 1]));
            var isPunctuation = character switch
            {
                ',' or '!' or '?' or ';' or '\'' or '"' or '\u2018' or '\u2019' or '\u201c' or '\u201d' or '\u2026' or '\u2013' or '\u2014' or '%' => true,
                '.' or '-' => !startsAWord,
                ':' => endsAWord,
                _ => false,
            };
            if (!isPunctuation) return true;
        }
        return false;
    }

    private string? ChitChatKind(string text)
    {
        if (text.Length == 0) return null;
        var lower = text.ToLowerInvariant();
        return vocabulary.ChitChat.Where(entry => entry.Value.Contains(lower)).Select(entry => entry.Key).Order(StringComparer.Ordinal).FirstOrDefault();
    }

    private bool ContainsNeverLocal(string lowerText)
    {
        var padded = $" {lowerText} ";
        return vocabulary.NeverLocal.Any(word => padded.Contains($" {word} ", StringComparison.Ordinal));
    }

    /// <summary>
    /// Punctuation and curly quotes gone, fillers stripped from both ends, spaces collapsed; the person's capitals are kept
    /// so a slot ("Skyline R34", a folder name) reads as said. <paramref name="fromTheEndToo"/> false keeps a trailing
    /// filler: "bye for now" must not lose its "now".
    /// </summary>
    public static string Cleaned(string transcript, IReadOnlyList<string> fillers, bool fromTheEndToo = true, IReadOnlyList<string>? trailingFillers = null)
    {
        var characters = transcript.Replace('\u2019', '\'').Replace('\u2018', '\'');
        var kept = new StringBuilder(characters.Length);
        for (var index = 0; index < characters.Length; index++)
        {
            var character = characters[index];
            // Dots, hyphens and apostrophes only inside a word: "youtube.com", "lo-fi", "that's".
            var insideAWord = index > 0 && index + 1 < characters.Length && char.IsLetterOrDigit(characters[index - 1]) && char.IsLetterOrDigit(characters[index + 1]);
            kept.Append(char.IsLetterOrDigit(character) || (insideAWord && character is '.' or '-' or '\'') ? character : ' ');
        }
        var words = kept.ToString().Split(' ', StringSplitOptions.RemoveEmptyEntries).ToList();
        var fillerWords = fillers.Select(filler => filler.Split(' ', StringSplitOptions.RemoveEmptyEntries)).Where(filler => filler.Length > 0)
            .OrderByDescending(filler => filler.Length).ToList();
        var trailing = (trailingFillers ?? fillers).ToHashSet(StringComparer.Ordinal);
        bool Matches(int start, string[] filler) =>
            !filler.Where((word, offset) => !words[start + offset].Equals(word, StringComparison.OrdinalIgnoreCase)).Any();
        var stripped = true;
        while (stripped && words.Count > 0)
        {
            stripped = false;
            foreach (var filler in fillerWords)
            {
                if (words.Count >= filler.Length && Matches(0, filler))
                {
                    words.RemoveRange(0, filler.Length);
                    stripped = true;
                }
                else if (fromTheEndToo && trailing.Contains(string.Join(' ', filler)) && words.Count > filler.Length + 1 && Matches(words.Count - filler.Length, filler))
                {
                    words.RemoveRange(words.Count - filler.Length, filler.Length);
                    stripped = true;
                }
            }
        }
        return string.Join(' ', words);
    }
}

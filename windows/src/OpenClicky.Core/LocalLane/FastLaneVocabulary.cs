// Port of macos/OpenClicky/OpenClicky/LocalLane/FastLaneVocabulary.swift
//
// The local fast lane's words, as data (design: docs/superpowers/specs/2026-12-20-local-fast-lane-design.md).
// config/fast-lane-vocabulary.json is embedded here as it is, so there is no Windows copy to keep in step. Patterns are
// regex fragments in lowercase with {slot} placeholders; LocalCommandMatcher anchors them and resolves the slots.

using System.Text.Json;
using OpenClicky.Core.Configuration;

namespace OpenClicky.Core.LocalLane;

/// <param name="TrailingFillers">The fillers that may also be stripped from the end ("please"); "now" at the end can be
/// part of a name ("play Right Now").</param>
/// <param name="NeverLocal">Whole words or phrases that mean more than one request, or a pronoun: always a miss.</param>
/// <param name="ChitChat">Kind ("thanks", "goodbye") → whole-utterance phrasings.</param>
/// <param name="Sites">Spoken site → WebSearchSite's schema value.</param>
public sealed record FastLaneVocabulary(
    int Version,
    IReadOnlyList<string> Fillers,
    IReadOnlyList<string>? TrailingFillers,
    IReadOnlyList<string> NeverLocal,
    IReadOnlyList<string> QuestionOpeners,
    IReadOnlyDictionary<string, IReadOnlyList<string>> ChitChat,
    FastLaneVocabulary.ScreenWords Screen,
    IReadOnlyDictionary<string, string> Sites,
    IReadOnlyList<FastLaneVocabulary.ActionEntry> Actions)
{
    /// <param name="Slots">Slot name → tool argument key ("app" → "name").</param>
    /// <param name="Arguments">Fixed arguments ("action" → "pause").</param>
    /// <param name="Avoid">Regex fragments that must not be found in any slot value ("play the video" is not music).</param>
    public sealed record ActionEntry(
        string Tool,
        IReadOnlyList<string> Platforms,
        IReadOnlyList<string> Patterns,
        IReadOnlyDictionary<string, string> Slots,
        IReadOnlyDictionary<string, string> Arguments,
        IReadOnlyList<string>? Avoid);

    /// <summary>Requests that need something found on screen ("click accept all", "the first link").</summary>
    public sealed record ScreenWords(
        IReadOnlyList<string> ControlWords,
        IReadOnlyDictionary<string, int> Ordinals,
        IReadOnlyList<string> OrdinalKinds,
        IReadOnlyList<ScreenPattern> Patterns);

    /// <param name="Intent">"click" or "show".</param>
    /// <param name="Target">A fixed target for a pattern without {target} ("send this email" → "send").</param>
    /// <param name="OrdinalOnly">Only a position counts: "open the downloads folder" is an action.</param>
    /// <param name="NeedsControlWord">The target must end in a control word: "where is my resume" is a question.</param>
    public sealed record ScreenPattern(string Intent, string Pattern, string? Target = null, bool OrdinalOnly = false, bool NeedsControlWord = false);

    private static readonly JsonSerializerOptions Options = new() { PropertyNamingPolicy = JsonNamingPolicy.CamelCase };

    public static FastLaneVocabulary Decode(string json)
    {
        var vocabulary = JsonSerializer.Deserialize<FastLaneVocabulary>(json, Options);
        // A missing key arrives as null rather than as an error.
        if (vocabulary is not { Fillers: not null, NeverLocal: not null, QuestionOpeners: not null, ChitChat: not null, Sites: not null, Actions: not null }
            || vocabulary.Screen is not { ControlWords: not null, Ordinals: not null, OrdinalKinds: not null, Patterns: not null }
            || vocabulary.Actions.Any(action => action is not { Tool: not null, Platforms: not null, Patterns: not null, Slots: not null, Arguments: not null }))
        {
            throw new JsonException("the fast-lane vocabulary is missing a part");
        }
        return vocabulary;
    }

    /// <summary>The app's own; null (with a log line) when it is missing or does not parse, which turns the local lane
    /// off rather than guessing.</summary>
    public static FastLaneVocabulary? Bundled()
    {
        try
        {
            using var stream = typeof(FastLaneVocabulary).Assembly.GetManifestResourceStream("fast-lane-vocabulary.json");
            if (stream is null)
            {
                AppLog.Write("local lane: fast-lane-vocabulary.json is missing from the app");
                return null;
            }
            using var reader = new StreamReader(stream);
            return Decode(reader.ReadToEnd());
        }
        catch (JsonException error)
        {
            AppLog.Write($"local lane: fast-lane-vocabulary.json does not parse: {error.Message}");
            return null;
        }
    }
}

// Port of AnswerModelOverrides in macos/OpenClicky/OpenClicky/AnswerProviderFactory.swift
//
// shell.json's `answerModels`: one model id per source, keyed by AnswerSource's raw value ("openRouter").
// Settings → Keys writes the OpenRouter one; a hand-written file may spell the key in another case
// ("openrouter"), which is read the same.

using OpenClicky.Core.Localization;
using OpenClicky.Core.Providers;

namespace OpenClicky.Core.Answers;

public static class AnswerModelOverrides
{
    /// <summary>The caption under Settings → Keys → OpenRouter → Model.</summary>
    public static string OpenRouterModelCaption =>
        L.T("Any OpenRouter model that can see images, e.g. openai/gpt-4.1-mini. Leave empty for the default.");

    /// <summary>The model named for this source, trimmed; null when none is (empty means the default).</summary>
    public static string? Model(AnswerSource source, IReadOnlyDictionary<string, string>? overrides)
    {
        if (overrides is null) return null;
        if (!overrides.TryGetValue(source.Id(), out var named))
        {
            named = overrides.FirstOrDefault(pair => string.Equals(pair.Key, source.Id(), StringComparison.OrdinalIgnoreCase)).Value;
        }
        var trimmed = (named ?? "").Trim();
        return trimmed.Length == 0 ? null : trimmed;
    }

    /// <summary>The overrides with this source's model set to <paramref name="model"/> (trimmed), or removed when it is
    /// empty, along with any other spelling of its key; null when nothing is left.</summary>
    public static Dictionary<string, string>? Setting(string? model, AnswerSource source, IReadOnlyDictionary<string, string>? overrides)
    {
        var updated = (overrides ?? new Dictionary<string, string>())
            .Where(pair => !string.Equals(pair.Key, source.Id(), StringComparison.OrdinalIgnoreCase))
            .ToDictionary(pair => pair.Key, pair => pair.Value);
        var trimmed = (model ?? "").Trim();
        if (trimmed.Length > 0) updated[source.Id()] = trimmed;
        return updated.Count == 0 ? null : updated;
    }
}

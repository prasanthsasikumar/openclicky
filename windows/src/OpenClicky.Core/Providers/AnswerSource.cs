// Ports the AnswerSource enum of AnswerProvider.swift: the services that can answer a question,
// as the router and Settings name them. It lives here because ProviderRouter decides on it; the
// providers themselves (OpenClicky.Core.Answers) use this type.

using OpenClicky.Core.Configuration;
using OpenClicky.Core.Localization;

namespace OpenClicky.Core.Providers;

public enum AnswerSource
{
    Anthropic,
    OpenAI,
    OpenRouter,
    Gemini,
    Groq,
    Mistral,
    Xai,
    /// <summary>OpenCode Zen (opencode.ai/zen): Kimi, GLM, DeepSeek and more on one key. Not OpenCode Go, whose
    /// endpoint is meant for coding agents only.</summary>
    OpenCode,
    /// <summary>Models on this PC or the person's own server (OpenAI-compatible, no key needed): Ollama, LM Studio,
    /// and any other endpoint the person sets up.</summary>
    Ollama,
    [RawValue("lmStudio")] LMStudio,
    [RawValue("customOpenAI")] CustomOpenAI,
    ClaudeCodePlan,
    CodexPlan,
    OpenClickyAccount,
}

public static class AnswerSources
{
    public static IReadOnlyList<AnswerSource> AllCases { get; } = Enum.GetValues<AnswerSource>();

    /// <summary>shell.json's `answerSource` value: "anthropic", "openAI", … "openClickyAccount".</summary>
    public static string Id(this AnswerSource source) => source.RawValue();

    /// <summary>Swift's `AnswerSource(rawValue:)`.</summary>
    public static AnswerSource? FromRawValue(string? raw) => RawValues.FromRawValue<AnswerSource>(raw);

    /// <summary>The few words the island shows next to "speaking".</summary>
    public static string ShortName(this AnswerSource source) => source switch
    {
        AnswerSource.Anthropic => "Claude",
        AnswerSource.OpenAI => "OpenAI",
        AnswerSource.OpenRouter => "OpenRouter",
        AnswerSource.Gemini => "Gemini",
        AnswerSource.Groq => "Groq",
        AnswerSource.Mistral => "Mistral",
        AnswerSource.Xai => "Grok",
        AnswerSource.OpenCode => "OpenCode",
        AnswerSource.Ollama => "Ollama",
        AnswerSource.LMStudio => "LM Studio",
        AnswerSource.CustomOpenAI => "your server",
        AnswerSource.ClaudeCodePlan => "Claude Code",
        AnswerSource.CodexPlan => "Codex",
        AnswerSource.OpenClickyAccount => "free credits",
        _ => source.ToString(),
    };

    public static string DisplayName(this AnswerSource source) => source switch
    {
        AnswerSource.Anthropic => L.T("Claude (Anthropic key)"),
        AnswerSource.OpenAI => "OpenAI",
        AnswerSource.OpenRouter => "OpenRouter",
        AnswerSource.Gemini => "Google Gemini",
        AnswerSource.Groq => "Groq",
        AnswerSource.Mistral => "Mistral",
        AnswerSource.Xai => "xAI (Grok)",
        AnswerSource.OpenCode => "OpenCode Zen",
        AnswerSource.Ollama => L.T("Ollama (on this PC)"),
        AnswerSource.LMStudio => L.T("LM Studio (on this PC)"),
        AnswerSource.CustomOpenAI => L.T("Your OpenAI-compatible server"),
        AnswerSource.ClaudeCodePlan => L.T("Claude Code (your Claude plan)"),
        AnswerSource.CodexPlan => L.T("Codex (your ChatGPT plan)"),
        AnswerSource.OpenClickyAccount => L.T("OpenClicky free credits"),
        _ => source.ToString(),
    };

    /// <summary>The model asked when shell.json's `answerModels` names none. Each one sees images.</summary>
    public static string? DefaultModel(this AnswerSource source) => source switch
    {
        AnswerSource.Anthropic => null, // ClaudeAPI's own model (Settings → Clicky → Model)
        AnswerSource.OpenAI => "gpt-4.1",
        AnswerSource.OpenRouter => "anthropic/claude-sonnet-4.6",
        AnswerSource.Gemini => "gemini-3.8-flash",
        AnswerSource.Groq => "meta-llama/llama-4-scout-17b-16e-instruct",
        AnswerSource.Mistral => "mistral-medium-latest",
        AnswerSource.Xai => "grok-4",
        // Kimi K3 reads screenshots on Zen's chat completions endpoint; K2.5 and K2.6 answered
        // "Model access is disabled" on 2026-11-05.
        AnswerSource.OpenCode => "kimi-k3",
        _ => null, // the CLI's or backend's own; a local source's is the first model it serves (LocalModels)
    };

    /// <summary>Sources reached at a URL the person sets (no fixed vendor host), answering in OpenAI's format.</summary>
    public static bool IsSelfHosted(this AnswerSource source) =>
        source is AnswerSource.Ollama or AnswerSource.LMStudio or AnswerSource.CustomOpenAI;

    /// <summary>Where a self-hosted source listens when the person turns it on without changing the address.</summary>
    public static string? DefaultBaseUrl(this AnswerSource source) => source switch
    {
        AnswerSource.Ollama => "http://localhost:11434",
        AnswerSource.LMStudio => "http://localhost:1234",
        _ => null,
    };

    /// <summary>The OpenAI-compatible chat completions endpoint, for the sources that speak it.</summary>
    public static Uri? ChatCompletionsUrl(this AnswerSource source) => source switch
    {
        AnswerSource.OpenAI => new Uri("https://api.openai.com/v1/chat/completions"),
        AnswerSource.OpenRouter => new Uri("https://openrouter.ai/api/v1/chat/completions"),
        AnswerSource.Groq => new Uri("https://api.groq.com/openai/v1/chat/completions"),
        AnswerSource.Mistral => new Uri("https://api.mistral.ai/v1/chat/completions"),
        AnswerSource.Xai => new Uri("https://api.x.ai/v1/chat/completions"),
        AnswerSource.OpenCode => new Uri("https://opencode.ai/inference/openai/v1/chat/completions"),
        _ => null,
    };
}

// Which agent does the work Clicky hands over (Windows only): Codex through the openclicky CLI (OpenClickyAgentClient),
// or the person's own Claude Code or Antigravity, run directly (CommandLineAgentClient). Settings → Clicky → More picks
// the usual one (shell.json's `agentTool`); naming another picks it for that task ("ask Claude Code to…").

using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using OpenClicky.Core.Configuration;

namespace OpenClicky.Core.Agent;

/// <summary>Raw values ("codex", "claudeCode", "antigravity") are what shell.json and the send_to_agent tool carry.</summary>
public enum AgentTool
{
    Codex,
    ClaudeCode,
    Antigravity,
}

public static class AgentTools
{
    /// <summary>The tool the answering model calls to hand work over, on the fast voice and on the ask lane.</summary>
    public const string SendToolName = "send_to_agent";

    public static string DisplayName(this AgentTool tool) => tool switch
    {
        AgentTool.ClaudeCode => "Claude Code",
        AgentTool.Antigravity => "Antigravity",
        _ => "Codex",
    };

    /// <summary>The one picked in Settings; Codex until one is.</summary>
    public static AgentTool Picked => RawValues.FromRawValue<AgentTool>(OpenClickyConfiguration.Settings.AgentTool) ?? AgentTool.Codex;

    // MARK: - Named out loud

    private const string ClaudeCodeName = @"(?<ClaudeCode>(?:claude|cloud|claud|clod)[ -]?code)";
    private const string AntigravityName = @"(?<Antigravity>anti[ -]?gravity)";
    private const string CodexName = @"(?<Codex>codex|codecs|code x)";
    private const string AnyName = $"(?:{ClaudeCodeName}|{AntigravityName}|{CodexName})";

    /// <summary>Where a request starts: the beginning, after a pause, or after "please", "can you", "let's"…</summary>
    private const string RequestStart = @"(?:^|[.,;:!?]\s*|\b(?:please|and|then|now|just|let['’]?s|you to|you|clicky|okay|ok|hey|so)\s+)";

    /// <summary>"ask Claude Code to…", "use Antigravity for…", "give this to Codex", with the names as speech is often heard
    /// ("cloud code", "anti gravity", "codecs").</summary>
    private static readonly Regex HandedToAnAgent =
        new($@"{RequestStart}(?:(?:ask|tell|have|get|let|use)\s+|(?:give|hand|send|pass|assign|delegate)\b.{{0,80}}?\bto\s+){AnyName}\b",
            RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);

    /// <summary>"what is Codex", "how do I use Claude Code": about an agent, not for one.</summary>
    private static readonly Regex AsksAboutSomething =
        new(@"^\W*(?:what|who|why|how|when|where|which|is|are|do|does|did|was|has|should|explain|define)\b", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);

    /// <summary>The agent the person told Clicky to hand this to, or null when they named none.</summary>
    public static AgentTool? NamedIn(string transcript)
    {
        if (AsksAboutSomething.IsMatch(transcript)) return null;
        var match = HandedToAnAgent.Match(transcript);
        if (!match.Success) return null;
        return Enum.GetValues<AgentTool>().First(tool => match.Groups[tool.ToString()].Success);
    }

    // MARK: - The send_to_agent tool

    /// <summary>The tool's `agent` argument; null (the picked one) when it is missing or unknown.</summary>
    public static AgentTool? FromArgument(string? argument) => RawValues.FromRawValue<AgentTool>(argument?.Trim());

    /// <summary>The parameters, shared by both lanes' definitions.</summary>
    public static JsonObject ParametersSchema() => new()
    {
        ["type"] = "object",
        ["properties"] = new JsonObject
        {
            ["task"] = new JsonObject { ["type"] = "string", ["description"] = "A clear, self-contained description of what to do." },
            ["agent"] = new JsonObject
            {
                ["type"] = "string",
                ["enum"] = new JsonArray(Enum.GetValues<AgentTool>().Select(tool => (JsonNode)tool.RawValue()).ToArray()),
                ["description"] = "Only when the user names who should do it: Codex, Claude Code or Antigravity.",
            },
        },
        ["required"] = new JsonArray("task"),
    };

    public static JsonObject AnthropicToolDefinition() => new()
    {
        ["name"] = SendToolName,
        ["description"] = "Hand a task that requires doing work (files, code, commands, research) to the user's agent. It works on its own and Clicky then says what it did.",
        ["input_schema"] = ParametersSchema(),
    };

    /// <summary>Added to the ask prompt when the tool is offered.</summary>
    public const string PromptInstruction =
        "You also have an agent that does real work on this PC. For anything bigger than your other tools (creating or editing files or code, running commands, "
        + "research, multi-step tasks), say one short sentence that you are handing it over, then call send_to_agent with a clear, self-contained task. "
        + "Never pretend the work is done: the agent's own result is said when it finishes. Quick questions you still answer yourself.";
}

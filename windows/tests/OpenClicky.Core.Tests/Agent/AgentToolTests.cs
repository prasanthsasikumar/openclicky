// Which agent a spoken request is for, and the send_to_agent tool both lanes offer.

using OpenClicky.Core.Agent;
using OpenClicky.Core.Configuration;

namespace OpenClicky.Core.Tests.Agent;

public class AgentToolTests
{
    [Theory]
    [InlineData("ask Claude Code to fix the login test", AgentTool.ClaudeCode)]
    [InlineData("Ask cloud code to fix the login test.", AgentTool.ClaudeCode)]
    [InlineData("Okay, can you tell ClaudeCode to make a readme?", AgentTool.ClaudeCode)]
    [InlineData("have anti-gravity build a landing page", AgentTool.Antigravity)]
    [InlineData("let's use Antigravity for this one", AgentTool.Antigravity)]
    [InlineData("This is broken. Get codecs to look at it", AgentTool.Codex)]
    [InlineData("please give this bug to Codex", AgentTool.Codex)]
    [InlineData("hand the report I have open over to anti gravity", AgentTool.Antigravity)]
    [InlineData("I want you to ask claude code to write a prompt for codex", AgentTool.ClaudeCode)]
    public void TheNamedAgentGetsTheWork(string transcript, AgentTool expected) => Assert.Equal(expected, AgentTools.NamedIn(transcript));

    [Theory]
    [InlineData("what is Claude Code?")]
    [InlineData("how do I use Antigravity on this page")]
    [InlineData("do you have codex installed")]
    [InlineData("I have codex installed on this machine")]
    [InlineData("open the Claude Code docs")]
    [InlineData("make a folder on my desktop")]
    [InlineData("ask me again in a minute")]
    [InlineData("")]
    public void TalkingAboutAnAgentHandsNothingOver(string transcript) => Assert.Null(AgentTools.NamedIn(transcript));

    [Fact]
    public void ThePickedAgentIsStoredByItsRawValue()
    {
        Assert.Equal("claudeCode", AgentTool.ClaudeCode.RawValue());
        var settings = OpenClickyShellSettings.Decode("""{"agentTool":"antigravity"}""");
        Assert.Equal(AgentTool.Antigravity, RawValues.FromRawValue<AgentTool>(settings.AgentTool));
        Assert.Contains("\"agentTool\":\"antigravity\"", settings.Encode());
        Assert.Null(OpenClickyShellSettings.Decode("{}").AgentTool);
    }

    [Fact]
    public void TheToolNamesEveryAgentAndAnUnknownOneIsThePickedOne()
    {
        var agent = AgentTools.AnthropicToolDefinition()["input_schema"]!["properties"]!["agent"]!;
        Assert.Equal(["codex", "claudeCode", "antigravity"], agent["enum"]!.AsArray().Select(name => name!.GetValue<string>()));
        Assert.Equal(AgentTool.ClaudeCode, AgentTools.FromArgument("claudeCode"));
        Assert.Null(AgentTools.FromArgument(null));
        Assert.Null(AgentTools.FromArgument("gemini"));
    }
}

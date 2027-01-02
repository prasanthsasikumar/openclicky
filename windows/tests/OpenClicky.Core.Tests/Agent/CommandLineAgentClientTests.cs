// Claude Code and Antigravity as Clicky's agent: the command lines, the stream-json events (Claude Code's as 2.1.330 prints
// them, Antigravity's as its headless docs show them), sessions, and what is said when a run fails. No process is started.

using System.Text;
using System.Text.Json.Nodes;
using OpenClicky.Core.Agent;
using OpenClicky.Core.Answers;
using OpenClicky.Core.Tests.Answers;

namespace OpenClicky.Core.Tests.Agent;

public sealed class CommandLineAgentClientTests : IDisposable
{
    private readonly string folder = Directory.CreateTempSubdirectory("openclicky-agent-test").FullName;

    public void Dispose() => Directory.Delete(folder, recursive: true);

    private string Workspace => Path.Combine(folder, "workspace");

    private CommandLineAgentClient Client(IPlanCliProcessRunner runner, string? path = @"C:\fake\bin\agent.exe") =>
        new(runner, _ => Task.FromResult(path), () => Workspace);

    private string Screenshot()
    {
        var path = Path.Combine(folder, "openclicky-shot.jpg");
        File.WriteAllBytes(path, [0xFF, 0xD8, 0xFF]);
        return path;
    }

    private const string ClaudeRun = """
        {"type":"system","subtype":"init","permissionMode":"auto","session_id":"s-1"}
        {"type":"assistant","session_id":"s-1","message":{"content":[{"type":"tool_use","id":"t1","name":"Write","input":{"file_path":"C:\\work\\hello.txt","content":"hi"}}]}}
        {"type":"user","session_id":"s-1","message":{"content":[{"type":"tool_result","tool_use_id":"t1","content":"ok"}]}}
        {"type":"assistant","session_id":"s-1","message":{"content":[{"type":"tool_use","id":"t2","name":"Write","input":{"file_path":"C:\\Windows\\no.txt","content":"hi"}}]}}
        {"type":"user","session_id":"s-1","message":{"content":[{"type":"tool_result","tool_use_id":"t2","is_error":true,"content":"denied"}]}}
        {"type":"assistant","session_id":"s-1","message":{"content":[{"type":"tool_use","id":"t3","name":"PowerShell","input":{"command":"Get-Content hello.txt","description":"Print hello.txt"}}]}}
        {"type":"assistant","session_id":"s-1","message":{"content":[{"type":"text","text":"I made the file."}]}}
        {"type":"result","subtype":"success","is_error":false,"result":"I made the file.","session_id":"s-1","permission_denials":[]}

        """;

    [Fact]
    public async Task ClaudeCodeWorksInTheWorkspaceAndItsStepsAndFilesAreReported()
    {
        // Split mid-line, as a pipe hands it over.
        var runner = new FakePlanCliProcessRunner([ClaudeRun[..200], ClaudeRun[200..]]);
        var steps = new List<string>();
        var result = await Client(runner).RunAsync(AgentTool.ClaudeCode, "make a hello file", Screenshot(), null, steps.Add);

        Assert.Equal(("completed", "I made the file.", "s-1"), (result.Status, result.Text, result.ThreadId));
        Assert.Equal([@"C:\work\hello.txt"], result.Artifacts);
        Assert.Equal(["writing hello.txt", "writing no.txt", "Print hello.txt"], steps);

        var call = Assert.Single(runner.Calls);
        Assert.Equal(Workspace, call.WorkingDirectory);
        Assert.True(runner.SawWorkingDirectoryDuringRun);
        Assert.Equal(["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
            "--permission-mode", "auto", "--permission-prompts", "none", "--append-system-prompt", CommandLineAgentClient.SpokenTaskInstruction], call.Arguments);
        var content = JsonNode.Parse(Encoding.UTF8.GetString(call.StandardInput!))!["message"]!["content"]!.AsArray();
        Assert.Equal(["text", "image", "text"], content.Select(block => block!["type"]!.GetValue<string>()));
        Assert.Equal("make a hello file", content[2]!["text"]!.GetValue<string>());
    }

    [Fact]
    public async Task AFollowUpContinuesTheSession()
    {
        var runner = new FakePlanCliProcessRunner([ClaudeRun]);
        await Client(runner).RunAsync(AgentTool.ClaudeCode, "now make it longer", null, "s-1", null);
        Assert.Equal(["--resume", "s-1"], runner.Calls.Single().Arguments.TakeLast(2));
        Assert.DoesNotContain(runner.Calls.Single().Arguments, argument => argument.Contains("dangerously") || argument == "bypassPermissions");
    }

    /// <summary>Answers each run with the next canned output.</summary>
    private sealed class SequenceRunner(params FakePlanCliProcessRunner[] runs) : IPlanCliProcessRunner
    {
        private int next;
        public Task<PlanCliProcessOutput> RunAsync(string executablePath, IReadOnlyList<string> arguments, byte[]? standardInput, string workingDirectory,
            IReadOnlyDictionary<string, string> environment, double timeoutSeconds, Action<byte[]>? onStandardOutputChunk, CancellationToken cancellationToken = default) =>
            runs[next++].RunAsync(executablePath, arguments, standardInput, workingDirectory, environment, timeoutSeconds, onStandardOutputChunk, cancellationToken);
    }

    [Fact]
    public async Task ASessionThatIsGoneStartsANewOne()
    {
        var gone = new FakePlanCliProcessRunner(["""{"type":"result","subtype":"error_during_execution","is_error":true,"errors":["No conversation found with session ID: old"],"session_id":"old"}"""],
            standardError: "No conversation found with session ID: old", exitStatus: 1);
        var fresh = new FakePlanCliProcessRunner([ClaudeRun]);
        var result = await Client(new SequenceRunner(gone, fresh)).RunAsync(AgentTool.ClaudeCode, "x", null, "old", null);
        Assert.Equal(("completed", "s-1"), (result.Status, result.ThreadId));
        Assert.DoesNotContain("--resume", fresh.Calls.Single().Arguments);
    }

    private const string AntigravityRun = """
        {"event":"init","conversation_id":"c-9"}
        {"event":"step_update","step_update":{"step_type":"tool","state":"ACTIVE","tool_name":"write_to_file"}}
        {"event":"step_update","step_update":{"step_type":"tool","state":"DONE","tool_name":"write_to_file"}}
        {"event":"step_update","step_update":{"step_type":"agent_response","state":"ACTIVE","text_delta":"The page"}}
        {"event":"result","result":{"conversation_id":"c-9","status":"SUCCESS","response":"The page is ready."}}
        """;

    [Fact]
    public async Task AntigravityGetsTheTaskAndAFolderWithOnlyTheScreenshot()
    {
        var runner = new FakePlanCliProcessRunner([AntigravityRun]);
        var steps = new List<string>();
        var result = await Client(runner).RunAsync(AgentTool.Antigravity, "build a landing page", Screenshot(), "c-9", steps.Add);
        Assert.Equal(("completed", "The page is ready.", "c-9"), (result.Status, result.Text, result.ThreadId));
        Assert.Equal(["using write to file"], steps);

        var call = runner.Calls.Single();
        Assert.Null(call.StandardInput);
        Assert.Equal("-p", call.Arguments[0]);
        Assert.EndsWith("The task: build a landing page", call.Arguments[1]);
        var screenshotFolder = call.Arguments[5];
        Assert.Equal(["--output-format", "stream-json", "--add-dir", screenshotFolder, "--conversation", "c-9"], call.Arguments.Skip(2));
        Assert.Contains(Path.Combine(screenshotFolder, "screen.jpg"), call.Arguments[1]);
        Assert.False(Directory.Exists(screenshotFolder), "the screenshot's folder is removed after the run");
    }

    [Theory]
    [InlineData(AgentTool.ClaudeCode, "Not logged in · Please run /login", "Claude Code is signed out")]
    [InlineData(AgentTool.Antigravity, "Error: authentication required", "Antigravity is signed out")]
    [InlineData(AgentTool.Antigravity, "model quota reached", "Antigravity couldn't do it: model quota reached")]
    [InlineData(AgentTool.Antigravity, "", "exit status 1")]
    public async Task AFailedRunSaysWhy(AgentTool tool, string standardError, string expected)
    {
        var result = await Client(new FakePlanCliProcessRunner(standardError: standardError, exitStatus: 1)).RunAsync(tool, "x", null, null, null);
        Assert.Equal("failed", result.Status);
        Assert.Contains(expected, result.Text);
    }

    [Fact]
    public async Task AFailureInTheStreamIsNotAnAnswer()
    {
        var claude = new FakePlanCliProcessRunner(["""{"type":"result","subtype":"error_max_turns","is_error":true,"errors":["too many turns"],"session_id":"s-1"}"""]);
        var result = await Client(claude).RunAsync(AgentTool.ClaudeCode, "x", null, null, null);
        Assert.Equal(("failed", "Claude Code couldn't answer: too many turns", "s-1"), (result.Status, result.Text, result.ThreadId));

        var antigravity = new FakePlanCliProcessRunner(["""{"event":"result","result":{"conversation_id":"c","status":"WAITING"}}"""]);
        Assert.Equal("Antigravity couldn't do it: it ended as waiting", (await Client(antigravity).RunAsync(AgentTool.Antigravity, "x", null, null, null)).Text);
    }

    [Fact]
    public async Task ATimeoutAndAMissingToolAreSaidPlainly()
    {
        var timedOut = await Client(new FakePlanCliProcessRunner(timedOut: true)).RunAsync(AgentTool.ClaudeCode, "x", null, null, null);
        Assert.Contains("still working after 30 minutes", timedOut.Text);

        var runner = new FakePlanCliProcessRunner();
        var missing = await Client(runner, path: null).RunAsync(AgentTool.Antigravity, "x", null, null, null);
        Assert.Equal(CommandLineAgentClient.MissingSentence(AgentTool.Antigravity), missing.Text);
        Assert.Empty(runner.Calls);
    }

    /// <summary>Runs until it is cancelled.</summary>
    private sealed class EndlessRunner : IPlanCliProcessRunner
    {
        public TaskCompletionSource Started { get; } = new();
        public async Task<PlanCliProcessOutput> RunAsync(string executablePath, IReadOnlyList<string> arguments, byte[]? standardInput, string workingDirectory,
            IReadOnlyDictionary<string, string> environment, double timeoutSeconds, Action<byte[]>? onStandardOutputChunk, CancellationToken cancellationToken = default)
        {
            Started.SetResult();
            await Task.Delay(Timeout.Infinite, cancellationToken);
            throw new InvalidOperationException();
        }
    }

    [Fact]
    public async Task ANewQuestionEndsTheRun()
    {
        var runner = new EndlessRunner();
        var client = Client(runner);
        var run = client.RunAsync(AgentTool.ClaudeCode, "x", null, null, null);
        await runner.Started.Task;
        client.Cancel();
        await Assert.ThrowsAnyAsync<OperationCanceledException>(() => run);
    }
}

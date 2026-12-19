// Port of macos/OpenClicky/OpenClickyTests/CodexStreamedAnswerTests.swift
//
// A drawing on a ChatGPT plan arrives in pieces (issue #86): the conversation with
// `codex app-server`, what is switched off from the person's own config, and falling back to
// `codex exec` when the streamed way gives nothing. A scripted app-server, no Codex. (The Mac's
// live test is not here: this project has no way to skip a test by default.)

using System.Text.Json.Nodes;
using System.Threading.Channels;
using OpenClicky.Core.Answers;
using OpenClicky.Core.Providers;

namespace OpenClicky.Core.Tests.Answers;

/// <summary>An app-server that answers each request with the lines scripted for its method.</summary>
internal sealed class ScriptedCodexAppServer : ICodexAppServerLauncher
{
    /// <summary>In place of a line: the server ends without another word.</summary>
    public const string End = "<end>";

    private readonly object gate = new();
    private readonly List<JsonObject> received = [];
    private readonly List<IReadOnlyList<string>> launchArguments = [];
    private readonly List<IReadOnlyDictionary<string, string>> launchEnvironments = [];
    private int closedCount;
    private readonly IReadOnlyDictionary<string, string[]> replies;
    private readonly bool failsToLaunch;

    /// <param name="replies">For a method we send, the lines the server says next. `{id}` is the request's id.</param>
    public ScriptedCodexAppServer(IReadOnlyDictionary<string, string[]>? replies = null, bool failsToLaunch = false)
    {
        this.replies = replies ?? new Dictionary<string, string[]>();
        this.failsToLaunch = failsToLaunch;
    }

    public IReadOnlyList<JsonObject> Messages { get { lock (gate) return received.ToList(); } }
    public IReadOnlyList<IReadOnlyList<string>> Arguments { get { lock (gate) return launchArguments.ToList(); } }
    public IReadOnlyList<IReadOnlyDictionary<string, string>> Environments { get { lock (gate) return launchEnvironments.ToList(); } }
    public int TimesClosed { get { lock (gate) return closedCount; } }
    public JsonObject? Sent(string method) => Messages.FirstOrDefault(message => (string?)message["method"] == method);

    public ICodexAppServerLink Launch(string executablePath, IReadOnlyList<string> arguments, string workingDirectory,
                                      IReadOnlyDictionary<string, string> environment)
    {
        lock (gate)
        {
            launchArguments.Add(arguments);
            launchEnvironments.Add(environment);
        }
        if (failsToLaunch) throw new IOException("couldn't start codex");
        return new Link(this);
    }

    private sealed class Link(ScriptedCodexAppServer server) : ICodexAppServerLink
    {
        private readonly Channel<string> lines = Channel.CreateUnbounded<string>();

        public void Send(string line)
        {
            if (JsonNode.Parse(line) is not JsonObject message) return;
            lock (server.gate) server.received.Add(message);
            if ((string?)message["method"] is not { } method) return;
            var id = message["id"]?.ToJsonString() ?? "0";
            foreach (var reply in server.replies.GetValueOrDefault(method) ?? [])
            {
                if (reply == End) lines.Writer.TryComplete();
                else lines.Writer.TryWrite(reply.Replace("{id}", id));
            }
        }

        public IAsyncEnumerable<string> ReadLinesAsync(CancellationToken cancellationToken = default) => lines.Reader.ReadAllAsync(cancellationToken);

        public void Close()
        {
            lock (server.gate) server.closedCount++;
            lines.Writer.TryComplete();
        }
    }

    public static Dictionary<string, string[]> Handshake() => new()
    {
        ["initialize"] = ["""{"id":{id},"result":{"userAgent":"codex"}}"""],
        ["thread/start"] = ["""{"method":"thread/started","params":{}}""", """{"id":{id},"result":{"thread":{"id":"th_1"}}}"""],
    };

    public static ScriptedCodexAppServer Answering(params string[] turnLines)
    {
        var replies = Handshake();
        replies["turn/start"] = ["""{"id":{id},"result":{"turn":{"id":"tu_1"}}}""", .. turnLines];
        return new ScriptedCodexAppServer(replies);
    }
}

public class CodexStreamedAnswerTests
{
    private const string FakeCodex = @"C:\fake\bin\codex.exe";
    private const string TurnCompleted = """{"method":"turn/completed","params":{"turn":{"id":"tu_1","status":"completed"}}}""";
    private const string TurnFailedWithBoom = """{"method":"turn/completed","params":{"turn":{"status":"failed","error":{"message":"boom"}}}}""";

    private static AnswerRequest Drawing(AnswerRequest.Tool[]? tools = null, AnswerPurpose purpose = AnswerPurpose.Drawing, double? timeoutSeconds = null) =>
        new([new AnswerRequest.Image([1, 2, 3], "display 1", "image/png")], "you draw.", [], "draw a jet engine", tools ?? [])
        {
            Purpose = purpose,
            TimeoutSeconds = timeoutSeconds,
        };

    private static string Delta(string text) => new JsonObject
    {
        ["method"] = "item/agentMessage/delta",
        ["params"] = new JsonObject { ["delta"] = text, ["itemId"] = "i", ["threadId"] = "th_1", ["turnId"] = "tu_1" },
    }.ToJsonString();

    /// <summary>`codex exec`, answering through its last-message file.</summary>
    private static FakePlanCliProcessRunner Exec(string answer) => new(lastMessageFileContents: answer);

    private static CodexAnswerProvider Provider(ScriptedCodexAppServer server, FakePlanCliProcessRunner exec, string? model = null,
                                                string[]? mcpServerNames = null, double timeoutSeconds = 120) =>
        new(FakeCodex, model, exec, timeoutSeconds, server, () => mcpServerNames ?? []);

    [Fact]
    public async Task ADrawingArrivesInPiecesAndNeverRunsExec()
    {
        var server = ScriptedCodexAppServer.Answering(Delta("step(1); "), Delta("say(\"hi\")\n"), Delta("card(1, 2, 3, 4)"), TurnCompleted);
        var exec = Exec("from exec");
        var provider = Provider(server, exec, "gpt-5.5", ["github", "\"my.server\""]);
        var pieces = new ChunkCollector();

        var result = await provider.AnswerAsync(Drawing(), pieces.Append);

        Assert.Equal(["step(1); ", "say(\"hi\")\n", "card(1, 2, 3, 4)"], pieces.Chunks);
        Assert.Equal(new AnswerResult("step(1); say(\"hi\")\ncard(1, 2, 3, 4)", []), result);
        Assert.Empty(exec.Calls);
        Assert.True(server.TimesClosed >= 1);

        // The person's own tool servers and notify command are off, and so are the agent's features.
        var arguments = Assert.Single(server.Arguments);
        Assert.Equal("app-server", arguments[0]);
        Assert.Contains("mcp_servers.github.enabled=false", arguments);
        Assert.Contains("mcp_servers.\"my.server\".enabled=false", arguments);
        Assert.Contains("notify=[]", arguments);
        Assert.Contains("web_search=\"disabled\"", arguments);
        Assert.Contains("model_reasoning_effort=\"low\"", arguments);
        foreach (var feature in CodexAnswerProvider.DisabledFeatures)
        {
            Assert.Contains(arguments.Zip(arguments.Skip(1)), pair => pair is ("--disable", var name) && name == feature);
        }
        // On the person's own Codex sign-in, like `exec`.
        var environment = Assert.Single(server.Environments);
        Assert.False(environment.ContainsKey("CODEX_HOME"));
        Assert.False(environment.ContainsKey("OPENAI_API_KEY"));

        // The conversation: read-only, on the ChatGPT sign-in, the system prompt in place of Codex's own.
        var initialize = server.Sent("initialize")!;
        Assert.Equal(1, (int)initialize["id"]!);
        Assert.True((bool)initialize["params"]!["capabilities"]!["experimentalApi"]!);
        Assert.Equal("openclicky", (string?)initialize["params"]!["clientInfo"]!["name"]);
        var threadStart = server.Sent("thread/start")!["params"]!;
        Assert.Equal("read-only", (string?)threadStart["sandbox"]);
        Assert.Equal("never", (string?)threadStart["approvalPolicy"]);
        Assert.True((bool)threadStart["ephemeral"]!);
        Assert.Equal("openai", (string?)threadStart["modelProvider"]);
        Assert.Equal("you draw.", (string?)threadStart["baseInstructions"]);
        Assert.Equal("gpt-5.5", (string?)threadStart["model"]);
        Assert.StartsWith(Path.GetTempPath(), (string?)threadStart["cwd"]);
        var turnStart = server.Sent("turn/start")!["params"]!;
        Assert.Equal("th_1", (string?)turnStart["threadId"]);
        var input = turnStart["input"]!.AsArray();
        Assert.Equal(2, input.Count);
        Assert.Equal("text", (string?)input[0]!["type"]);
        Assert.Contains("draw a jet engine", (string?)input[0]!["text"]);
        Assert.Equal("localImage", (string?)input[1]!["type"]);
        Assert.EndsWith("image-1.png", (string?)input[1]!["path"]);
        var initialized = server.Sent("initialized")!;
        Assert.Null(initialized["id"]);
        // In order: the handshake, the conversation, the turn.
        Assert.Equal(["initialize", "initialized", "thread/start", "turn/start"], server.Messages.Select(message => (string?)message["method"]));
    }

    [Fact]
    public async Task OnlyADrawingWithoutToolsIsStreamed()
    {
        var tool = new AnswerRequest.Tool("open_app", "opens", "{}");
        Assert.True(CodexAnswerProvider.Streams(Drawing()));
        Assert.False(CodexAnswerProvider.Streams(Drawing(purpose: AnswerPurpose.Answer)));
        Assert.False(CodexAnswerProvider.Streams(Drawing([tool])));
        // A copy of a drawing is still a drawing.
        Assert.True(CodexAnswerProvider.Streams(Drawing(timeoutSeconds: 7).Copy()));
        Assert.Equal(7, Drawing(timeoutSeconds: 7).Copy().TimeoutSeconds);

        var server = ScriptedCodexAppServer.Answering(Delta("x"), TurnCompleted);
        var exec = Exec("a spoken answer");
        var result = await Provider(server, exec).AnswerAsync(Drawing(purpose: AnswerPurpose.Answer), _ => { });

        Assert.Equal("a spoken answer", result.Text);
        Assert.Empty(server.Arguments);
        Assert.Single(exec.Calls);
    }

    public static TheoryData<string> WaysTheStreamedWayGivesNothing => new() { "no launch", "ends at once", "refuses initialize", "turn fails" };

    [Theory]
    [MemberData(nameof(WaysTheStreamedWayGivesNothing))]
    public async Task WhenTheStreamedWayGivesNothingTheOldWayIsAsked(string way)
    {
        var server = way switch
        {
            "no launch" => new ScriptedCodexAppServer(failsToLaunch: true),
            // An older Codex without the app-server: it ends without a word.
            "ends at once" => new ScriptedCodexAppServer(new Dictionary<string, string[]> { ["initialize"] = [ScriptedCodexAppServer.End] }),
            "refuses initialize" => new ScriptedCodexAppServer(new Dictionary<string, string[]>
            {
                ["initialize"] = ["""{"id":{id},"error":{"code":-32600,"message":"unknown method"}}"""],
            }),
            _ => ScriptedCodexAppServer.Answering(TurnFailedWithBoom),
        };
        var exec = Exec("step(1)");
        var pieces = new ChunkCollector();

        var result = await Provider(server, exec).AnswerAsync(Drawing(), pieces.Append);

        Assert.Equal("step(1)", result.Text);
        var call = Assert.Single(exec.Calls);
        Assert.Equal("exec", call.Arguments[0]);
        Assert.Equal(["step(1)"], pieces.Chunks);
        Assert.Single(server.Arguments);
        // A server that did start is closed before the old way is asked.
        Assert.Equal(way == "no launch" ? 0 : 1, Math.Min(server.TimesClosed, 1));
    }

    [Fact]
    public async Task AFailureAfterTextHasArrivedIsNotAskedAgain()
    {
        var server = ScriptedCodexAppServer.Answering(Delta("step(1); "),
            """{"method":"turn/completed","params":{"turn":{"status":"failed","error":{"message":"You've hit your usage limit"}}}}""");
        var exec = Exec("second copy");

        var error = await Assert.ThrowsAsync<AnswerProviderException>(() => Provider(server, exec).AnswerAsync(Drawing(), _ => { }));

        Assert.Equal(new AnswerProviderException(AnswerSource.CodexPlan, 0, "Your ChatGPT plan has hit its Codex usage limit for now."), error);
        Assert.Empty(exec.Calls);
        Assert.True(server.TimesClosed >= 1);
    }

    [Fact]
    public async Task ARequestFromTheServerIsRefusedAndAnAnswerWithoutPiecesIsHandedOverWhole()
    {
        var server = ScriptedCodexAppServer.Answering(
            """{"id":77,"method":"item/commandExecution/requestApproval","params":{"command":"ls"}}""",
            """{"method":"item/completed","params":{"item":{"type":"agentMessage","text":"card(1, 2, 3, 4)"}}}""",
            TurnCompleted);
        var exec = Exec("x");
        var pieces = new ChunkCollector();

        var result = await Provider(server, exec).AnswerAsync(Drawing(), pieces.Append);

        Assert.Equal("card(1, 2, 3, 4)", result.Text);
        Assert.Equal(["card(1, 2, 3, 4)"], pieces.Chunks);
        Assert.Empty(exec.Calls);
        var refusal = Assert.Single(server.Messages, message => message["id"]?.ToJsonString() == "77");
        Assert.NotNull(refusal["error"]);
        Assert.Null(refusal["result"]);
        Assert.Null(refusal["method"]);
    }

    [Fact]
    public async Task AnErrorCodexWillRetryIsNotTheEndAndOneItWillNotIs()
    {
        var retried = ScriptedCodexAppServer.Answering(
            """{"method":"error","params":{"error":{"message":"stream dropped"},"willRetry":true}}""", Delta("card()"), TurnCompleted);
        Assert.Equal("card()", (await Provider(retried, Exec("x")).AnswerAsync(Drawing(), _ => { })).Text);

        // Signed out, after a piece: the usual sentence, and the old way is not asked.
        var signedOut = ScriptedCodexAppServer.Answering(Delta("card()"), """{"method":"error","params":{"error":{"message":"401 Unauthorized"},"willRetry":false}}""");
        var exec = Exec("x");
        var error = await Assert.ThrowsAsync<AnswerProviderException>(() => Provider(signedOut, exec).AnswerAsync(Drawing(), _ => { }));
        Assert.Equal("Codex is signed out. Open a terminal, run codex login, and sign in with ChatGPT.", error.VendorMessage);
        Assert.Empty(exec.Calls);
    }

    [Fact]
    public async Task AServerThatGoesQuietIsClosedAtTheRequestsOwnTimeout()
    {
        // The turn starts and nothing more is said.
        var server = ScriptedCodexAppServer.Answering(Delta("step(1); "));
        var exec = Exec("x");

        var error = await Assert.ThrowsAsync<AnswerProviderException>(
            () => Provider(server, exec, timeoutSeconds: 600).AnswerAsync(Drawing(timeoutSeconds: 0.2), _ => { }));

        Assert.Equal(new AnswerProviderException(AnswerSource.CodexPlan, 0, "Codex took longer than 0 seconds to answer."), error);
        Assert.True(server.TimesClosed >= 1);
        Assert.Empty(exec.Calls);
    }

    [Fact]
    public async Task StoppingTheAnswerClosesTheServerAndAsksNobodyElse()
    {
        var server = ScriptedCodexAppServer.Answering(Delta("step(1); "));
        var exec = Exec("x");
        using var stop = new CancellationTokenSource();
        var firstPiece = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);

        var answer = Provider(server, exec).AnswerAsync(Drawing(), _ => firstPiece.TrySetResult(), stop.Token);
        await firstPiece.Task;
        stop.Cancel();

        await Assert.ThrowsAnyAsync<OperationCanceledException>(() => answer);
        Assert.True(server.TimesClosed >= 1);
        Assert.Empty(exec.Calls);
    }

    [Fact]
    public void TheServersNamedInACodexConfigAreFound()
    {
        const string config = """
            notify = ["say", "done"]
            [features]
            hooks = true
            [mcp_servers.github]
            command = "npx"
            [mcp_servers.github.env]
            TOKEN = "x"
            [mcp_servers."my.server"]
            url = "https://example.com"
              [mcp_servers.spaced_one]
            [plugins.something]
            mcp_servers.fake = 1
            """;
        Assert.Equal(["github", "\"my.server\"", "spaced_one"], CodexStreamedAnswer.McpServerNames(config));
        // The same file as a Windows editor saves it.
        Assert.Equal(["github", "\"my.server\"", "spaced_one"], CodexStreamedAnswer.McpServerNames(config.ReplaceLineEndings("\r\n")));
        Assert.Equal(["alpha", "gamma"], CodexStreamedAnswer.McpServerNames(
            "[mcp_servers]\nalpha = { command = \"a\" }\n# beta = 1\ngamma = { url = \"g\" }\n[other]\nx = 1"));
        Assert.Empty(CodexStreamedAnswer.McpServerNames(""));
        Assert.Empty(CodexStreamedAnswer.McpServerNamesInUserConfig(Path.Combine(Path.GetTempPath(), "nowhere-at-all-" + Guid.NewGuid())));
    }

    [Fact]
    public void TheNamesAreReadFromTheConfigInThePersonsCodexHome()
    {
        var home = Path.Combine(Path.GetTempPath(), "openclicky-codex-home-" + Guid.NewGuid());
        Directory.CreateDirectory(Path.Combine(home, ".codex"));
        try
        {
            File.WriteAllText(Path.Combine(home, ".codex", "config.toml"), "[mcp_servers.files]\ncommand = \"x\"\n");
            Assert.Equal(["files"], CodexStreamedAnswer.McpServerNamesInUserConfig(home));
        }
        finally
        {
            Directory.Delete(home, recursive: true);
        }
    }

    [Fact]
    public void TheCommandLineSwitchesOffTheFeaturesTheNotifyCommandAndEachServer()
    {
        var arguments = CodexStreamedAnswer.CommandLineArguments(["github", "\"my.server\""]);
        var expected = new List<string> { "app-server" };
        foreach (var feature in CodexAnswerProvider.DisabledFeatures) expected.AddRange(["--disable", feature]);
        expected.AddRange([
            "-c", "web_search=\"disabled\"", "-c", "model_reasoning_effort=\"low\"", "-c", "notify=[]",
            "-c", "mcp_servers.github.enabled=false", "-c", "mcp_servers.\"my.server\".enabled=false",
        ]);
        Assert.Equal(expected, arguments);
    }

    [Fact]
    public void ABlankSystemPromptAndNoModelAreLeftOutOfTheConversation()
    {
        var parameters = CodexStreamedAnswer.ThreadStartParams("  \n", " ", @"C:\w");
        Assert.Null(parameters["baseInstructions"]);
        Assert.Null(parameters["model"]);
        Assert.Equal(@"C:\w", (string?)parameters["cwd"]);
        Assert.Equal("""{"method":"initialized"}""", CodexStreamedAnswer.Line(null, "initialized", null));
    }
}

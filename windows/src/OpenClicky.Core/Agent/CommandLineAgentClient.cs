// Runs the person's own Claude Code or Antigravity as Clicky's agent (Windows only): one headless run per task, in the
// workspace, resumed across tasks, its stream-json events read into the same result the openclicky CLI's Codex runs give.
//
//   claude -p --input-format stream-json --output-format stream-json --verbose --permission-mode auto
//          --permission-prompts none --append-system-prompt <SpokenTaskInstruction> [--resume <session>]
//   agy    -p <SpokenTaskInstruction + task> --output-format stream-json [--conversation <id>] [--add-dir <screenshot folder>]
//
// Both keep the person's own sign-in, settings and permission rules. Nobody is there to answer a permission prompt, so
// Claude Code decides by itself in its `auto` mode and denies what would still ask; Antigravity does the same by default.
// Neither is ever started with its skip-all-permissions flag. Claude Code verified with 2.1.330 on 2026-12-27; Antigravity
// written from https://antigravity.google/docs/cli/headless.

using System.Text;
using System.Text.Json.Nodes;
using OpenClicky.Core.Answers;
using OpenClicky.Core.Configuration;

namespace OpenClicky.Core.Agent;

public sealed class CommandLineAgentClient
{
    /// <summary>Real work takes minutes; a run this long is stuck.</summary>
    public const double TimeoutSeconds = 30 * 60;

    public const string SpokenTaskInstruction =
        "Clicky, a voice assistant on this Windows PC, handed you this task; when the task names an agent, that is you. It was spoken and transcribed, so a word may be misheard. "
        + "The screenshot is the person's screen when they asked. Nobody can answer a question while you work: do what you can, then say what is left. "
        + "Your last message is read aloud: one to three short, plain sentences, with no markdown, code or file paths.";

    private readonly IPlanCliProcessRunner processRunner;
    private readonly Func<AgentTool, Task<string?>> locate;
    private readonly Func<string> workspacePath;
    private readonly object runLock = new();
    private CancellationTokenSource? runningCancellation;

    /// <summary>The live client; the optional parts replace the process runner, the lookup and shell.json's workspace (tests).</summary>
    public CommandLineAgentClient(IPlanCliProcessRunner? processRunner = null, Func<AgentTool, Task<string?>>? locate = null, Func<string>? workspacePath = null)
    {
        this.processRunner = processRunner ?? new PlanCliProcessRunner();
        this.locate = locate ?? (tool => tool == AgentTool.ClaudeCode ? PlanCLIs.ClaudeCodePathAsync() : Task.Run(() => PathOf(tool)));
        this.workspacePath = workspacePath ?? (() => OpenClickyConfiguration.WorkspacePath);
    }

    /// <summary>Where the agent's command is on this PC, or null. Antigravity's installer has a folder of its own.</summary>
    private static string? PathOf(AgentTool tool)
    {
        if (tool == AgentTool.ClaudeCode) return PlanCLIs.LocateExecutable("claude");
        if (PlanCLIs.LocateExecutable("agy") is { } onPath) return onPath;
        var installed = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "agy", "bin", "agy.exe");
        return File.Exists(installed) ? installed : null;
    }

    public static bool IsInstalled(AgentTool tool) => PathOf(tool) is not null;

    /// <summary>What to say (and show in Settings) when it isn't.</summary>
    public static string MissingSentence(AgentTool tool) => tool == AgentTool.ClaudeCode
        ? "Claude Code isn't on this PC. Install it, run claude once in a terminal and sign in."
        : "Antigravity's command-line tool, agy, isn't on this PC. Install it, run agy once in a terminal and sign in.";

    /// <summary>Runs one task to its end. A failure comes back as a result whose text says why; only cancelling throws.</summary>
    /// <param name="threadId">The session to continue, or null for a new one.</param>
    /// <param name="onEvent">Gets each step ("reading notes.txt") on a background thread.</param>
    public async Task<OpenClickyAgentRunResult> RunAsync(AgentTool tool, string task, string? screenshotPath, string? threadId,
                                                         Action<string>? onEvent, CancellationToken cancellationToken = default)
    {
        if (await locate(tool).ConfigureAwait(false) is not { } executablePath) return Failed(MissingSentence(tool), threadId: null);
        using var cancellation = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
        lock (runLock) runningCancellation = cancellation;
        try
        {
            var result = await RunOnceAsync(tool, executablePath, task, screenshotPath, threadId, onEvent, cancellation.Token).ConfigureAwait(false);
            if (threadId is null || !IsMissingThread(result)) return result;
            // The session is gone (cleaned up, or the workspace changed): the task still runs, in a new one.
            AppLog.Write($"agent: {tool.DisplayName()} no longer has that session; starting a new one");
            return await RunOnceAsync(tool, executablePath, task, screenshotPath, null, onEvent, cancellation.Token).ConfigureAwait(false);
        }
        finally
        {
            lock (runLock)
            {
                if (runningCancellation == cancellation) runningCancellation = null;
            }
        }
    }

    /// <summary>Ends the run in progress (the person asked something else).</summary>
    public void Cancel()
    {
        lock (runLock) runningCancellation?.Cancel();
    }

    private async Task<OpenClickyAgentRunResult> RunOnceAsync(AgentTool tool, string executablePath, string task, string? screenshotPath, string? threadId,
                                                              Action<string>? onEvent, CancellationToken cancellationToken)
    {
        // Antigravity reads the screenshot itself, so it is given a folder with nothing else in it.
        string? screenshotFolder = null;
        try
        {
            if (tool == AgentTool.Antigravity && screenshotPath is not null)
            {
                screenshotFolder = PlanCLIs.MakeScratchWorkingDirectory();
                File.Copy(screenshotPath, Path.Combine(screenshotFolder, "screen.jpg"));
            }
            var workspace = workspacePath();
            Directory.CreateDirectory(workspace);
            var stream = new CommandLineAgentStream(tool, onEvent);
            var output = await processRunner.RunAsync(
                executablePath,
                tool == AgentTool.ClaudeCode ? ClaudeCodeArguments(threadId) : AntigravityArguments(task, screenshotFolder, threadId),
                tool == AgentTool.ClaudeCode ? ClaudeCodeStandardInput(task, screenshotPath) : null,
                workspace,
                PlanCLIs.ProcessEnvironment(executablePath),
                TimeoutSeconds,
                stream.Consume,
                cancellationToken).ConfigureAwait(false);
            cancellationToken.ThrowIfCancellationRequested();
            return stream.Finish(output);
        }
        catch (Exception error) when (error is not OperationCanceledException)
        {
            AppLog.Write($"agent: {tool.DisplayName()} didn't start ({error.GetType().Name}: {error.Message})");
            return Failed($"{tool.DisplayName()} couldn't be started.", threadId);
        }
        finally
        {
            if (screenshotFolder is not null) PlanCLIs.RemoveScratchWorkingDirectory(screenshotFolder);
        }
    }

    internal static OpenClickyAgentRunResult Failed(string sentence, string? threadId) =>
        new() { Status = "failed", Text = sentence, ErrorMessage = sentence, ThreadId = threadId };

    private static bool IsMissingThread(OpenClickyAgentRunResult result) =>
        result.Status == "failed" && result.ErrorMessage is { } message && message.Contains("conversation", StringComparison.OrdinalIgnoreCase)
        && (message.Contains("not found", StringComparison.OrdinalIgnoreCase) || message.Contains("no conversation found", StringComparison.OrdinalIgnoreCase));

    // MARK: - The command lines

    public static IReadOnlyList<string> ClaudeCodeArguments(string? threadId)
    {
        var arguments = new List<string>
        {
            "-p",
            "--input-format", "stream-json",
            "--output-format", "stream-json",
            // stream-json output requires --verbose in print mode.
            "--verbose",
            "--permission-mode", "auto",
            "--permission-prompts", "none",
            "--append-system-prompt", SpokenTaskInstruction,
        };
        if (threadId is not null) arguments.AddRange(["--resume", threadId]);
        return arguments;
    }

    /// <summary>The task as one user message, the screenshot in it as an image.</summary>
    public static byte[] ClaudeCodeStandardInput(string task, string? screenshotPath)
    {
        var images = screenshotPath is null
            ? Array.Empty<AnswerRequest.Image>()
            : [new AnswerRequest.Image(File.ReadAllBytes(screenshotPath), "The person's screen when they asked:", "image/jpeg")];
        return ClaudeCodeAnswerProvider.StandardInputMessage(new AnswerRequest(images, "", [], task, []));
    }

    public static IReadOnlyList<string> AntigravityArguments(string task, string? screenshotFolder, string? threadId)
    {
        var prompt = new StringBuilder(SpokenTaskInstruction);
        if (screenshotFolder is not null) prompt.Append($"\n\nThe screenshot: {Path.Combine(screenshotFolder, "screen.jpg")}");
        prompt.Append($"\n\nThe task: {task}");
        var arguments = new List<string> { "-p", prompt.ToString(), "--output-format", "stream-json" };
        if (screenshotFolder is not null) arguments.AddRange(["--add-dir", screenshotFolder]);
        if (threadId is not null) arguments.AddRange(["--conversation", threadId]);
        return arguments;
    }
}

/// <summary>Reads one run's stream-json: the steps as they happen, then the result. Fed from the runner's reader thread.</summary>
public sealed class CommandLineAgentStream(AgentTool tool, Action<string>? onEvent = null)
{
    private readonly object gate = new();
    private readonly List<byte> bufferedBytes = [];
    /// <summary>Files Claude Code asked to create, by tool call, until the call succeeds.</summary>
    private readonly Dictionary<string, string> filesBeingWritten = [];
    private readonly List<string> artifacts = [];
    private string? threadId;
    private string? finalText;
    private string? failureText;

    public void Consume(byte[] chunk)
    {
        lock (gate)
        {
            bufferedBytes.AddRange(chunk);
            int newlineIndex;
            while ((newlineIndex = bufferedBytes.IndexOf((byte)'\n')) >= 0)
            {
                var line = bufferedBytes.GetRange(0, newlineIndex).ToArray();
                bufferedBytes.RemoveRange(0, newlineIndex + 1);
                HandleLine(line);
            }
        }
    }

    /// <summary>The process ended: what it did, or a sentence saying why it didn't.</summary>
    public OpenClickyAgentRunResult Finish(PlanCliProcessOutput output)
    {
        lock (gate)
        {
            if (bufferedBytes.Count > 0) HandleLine(bufferedBytes.ToArray());
            bufferedBytes.Clear();
            if (output.TimedOut) return CommandLineAgentClient.Failed($"{tool.DisplayName()} was still working after {CommandLineAgentClient.TimeoutSeconds / 60:0} minutes, so i stopped it.", threadId);
            if (failureText is null && finalText is null)
            {
                failureText = PlanCLIs.LastNonEmptyLine(output.StandardErrorText) ?? $"it ended with exit status {output.ExitStatus} and said nothing";
            }
            if (failureText is not null) return CommandLineAgentClient.Failed(HumanSentence(failureText), threadId);
            return new OpenClickyAgentRunResult { Status = "completed", Text = finalText ?? "", ThreadId = threadId, Artifacts = artifacts.Distinct().ToList() };
        }
    }

    private string HumanSentence(string failure)
    {
        if (tool == AgentTool.ClaudeCode) return ClaudeCodeAnswerProvider.HumanSentence(failure);
        var isSignedOut = new[] { "sign in", "log in", "login", "authenticat" }.Any(word => failure.Contains(word, StringComparison.OrdinalIgnoreCase));
        return isSignedOut
            ? "Antigravity is signed out. Open a terminal, run agy, and sign in."
            : $"Antigravity couldn't do it: {failure.Trim()}";
    }

    private void HandleLine(byte[] line)
    {
        if (JsonHelpers.TryParse(line) is not JsonObject json) return;
        if (tool == AgentTool.ClaudeCode) HandleClaudeCode(json);
        else HandleAntigravity(json);
    }

    private void HandleClaudeCode(JsonObject json)
    {
        if (JsonHelpers.String(json["session_id"]) is { Length: > 0 } sessionId) threadId = sessionId;
        switch (JsonHelpers.String(json["type"]))
        {
            case "assistant":
                foreach (var block in ContentBlocks(json))
                {
                    if (JsonHelpers.String(block["type"]) != "tool_use" || JsonHelpers.String(block["name"]) is not { } name) continue;
                    var input = block["input"] as JsonObject ?? [];
                    if (name == "Write" && JsonHelpers.String(input["file_path"]) is { } path && JsonHelpers.String(block["id"]) is { } callId) filesBeingWritten[callId] = path;
                    onEvent?.Invoke(ClaudeCodeStep(name, input));
                }
                break;
            case "user":
                foreach (var block in ContentBlocks(json))
                {
                    if (JsonHelpers.String(block["tool_use_id"]) is { } callId && filesBeingWritten.Remove(callId, out var path)
                        && JsonHelpers.Bool(block["is_error"]) != true) artifacts.Add(path);
                }
                break;
            case "result":
                var text = JsonHelpers.String(json["result"]);
                var subtype = JsonHelpers.String(json["subtype"]) ?? "";
                if (JsonHelpers.Bool(json["is_error"]) == true || subtype.StartsWith("error", StringComparison.Ordinal))
                {
                    var errors = string.Join(" ", (json["errors"] as JsonArray ?? []).Select(JsonHelpers.String).OfType<string>());
                    failureText = new[] { text, errors, subtype }.First(reason => !string.IsNullOrEmpty(reason) || reason == subtype);
                }
                else
                {
                    finalText = text ?? "";
                }
                break;
        }
    }

    private static IEnumerable<JsonObject> ContentBlocks(JsonObject json) =>
        ((json["message"] as JsonObject)?["content"] as JsonArray ?? []).OfType<JsonObject>();

    private static string ClaudeCodeStep(string name, JsonObject input)
    {
        string? Input(string key) => JsonHelpers.String(input[key]) is { Length: > 0 } value ? value : null;
        var fileName = Path.GetFileName(Input("file_path") ?? Input("notebook_path")) is { Length: > 0 } named ? named : "a file";
        return name switch
        {
            "Write" or "Edit" or "NotebookEdit" => $"writing {fileName}",
            "Read" => $"reading {fileName}",
            "Glob" or "Grep" => "looking through files",
            "WebSearch" => $"searching for {Input("query") ?? "it"}",
            "WebFetch" => "reading a web page",
            // Commands and subagents say what they are for.
            _ => Input("description") ?? $"using {name}",
        };
    }

    private void HandleAntigravity(JsonObject json)
    {
        switch (JsonHelpers.String(json["event"]))
        {
            case "init":
                threadId = JsonHelpers.String(json["conversation_id"]) ?? threadId;
                break;
            case "step_update" when json["step_update"] is JsonObject step:
                if (JsonHelpers.String(step["tool_name"]) is { Length: > 0 } toolName && JsonHelpers.String(step["state"]) == "ACTIVE")
                {
                    onEvent?.Invoke($"using {toolName.Replace('_', ' ')}");
                }
                break;
            case "result" when json["result"] is JsonObject result:
                threadId = JsonHelpers.String(result["conversation_id"]) ?? threadId;
                var status = JsonHelpers.String(result["status"]) ?? "";
                if (status == "SUCCESS") finalText = JsonHelpers.String(result["response"]) ?? "";
                else failureText = JsonHelpers.String(result["error"]) is { Length: > 0 } reason ? reason : $"it ended as {status.ToLowerInvariant()}";
                break;
        }
    }
}

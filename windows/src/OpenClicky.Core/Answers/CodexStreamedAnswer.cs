// Port of macos/OpenClicky/OpenClicky/CodexStreamedAnswer.swift
//
// A Codex answer that arrives while it is being written (issue #86). `codex exec` hands over the
// whole answer at the end, so a drawing on a ChatGPT plan showed nothing until the last line of
// its program was written. `codex app-server` speaks JSON-RPC over stdio, one JSON object a line,
// and sends each piece of the answer as an `item/agentMessage/delta` notification:
//
//   → initialize, ← its result, → initialized
//   → thread/start {ephemeral, sandbox: read-only, approvalPolicy: never, baseInstructions, …}
//   ← its result (the thread's id)
//   → turn/start {threadId, input: [text, localImage…]}
//   ← item/agentMessage/delta … ← turn/completed
//
// Measured on the Mac with codex-cli 0.152.1 (2026-12-13), the drawing prompt and "draw a jet
// engine": the first piece at 4.3 s, the last at 23.6 s; `codex exec` gave nothing until about 24 s.
//
// What `codex exec --ignore-user-config` did for free has to be done by hand here, because the
// app-server has no such flag and reads the person's %USERPROFILE%\.codex\config.toml:
//   - every MCP server named there is switched off for this run (`mcp_servers.<name>.enabled=false`),
//     so an answer can never call the person's own tools;
//   - `notify=[]`, so their notify command does not run after each answer;
//   - the same features are disabled as for `exec`, the sandbox is read-only, and any request
//     the server makes of us (an approval) is declined.
// Only drawings take this path (CodexAnswerProvider): everything else stays on `exec`, which is
// the better-fenced of the two.
//
// Windows: the app-server is started the way `exec` is (PlanCliLaunch: an .exe directly, an npm
// `.cmd` shim through its Node script, anything else through cmd.exe), and closing it ends the
// whole process tree, a shim's node child included.

using System.ComponentModel;
using System.Diagnostics;
using System.Text;
using System.Text.Json.Nodes;
using System.Threading.Channels;

namespace OpenClicky.Core.Answers;

/// <summary>A running `codex app-server`: lines written to its stdin, lines read from its stdout.</summary>
public interface ICodexAppServerLink
{
    /// <summary>Writes one line to the server. Throws when the server has gone.</summary>
    void Send(string line);

    /// <summary>Each line the server says, as it arrives; ends when the server does or the link is closed.</summary>
    IAsyncEnumerable<string> ReadLinesAsync(CancellationToken cancellationToken = default);

    /// <summary>Ends the server and the lines. Safe to call more than once, from any thread.</summary>
    void Close();
}

/// <summary>Starts the app-server. Injected so tests script the conversation without Codex.</summary>
public interface ICodexAppServerLauncher
{
    /// <summary>Throws when the server cannot be started.</summary>
    ICodexAppServerLink Launch(string executablePath, IReadOnlyList<string> arguments, string workingDirectory,
                               IReadOnlyDictionary<string, string> environment);
}

/// <summary>The real thing: a child process with pipes, its stdout cut into lines as it arrives.</summary>
public sealed class CodexAppServerProcessLauncher : ICodexAppServerLauncher
{
    public ICodexAppServerLink Launch(string executablePath, IReadOnlyList<string> arguments, string workingDirectory,
                                      IReadOnlyDictionary<string, string> environment)
    {
        var launch = PlanCliLaunch.Resolve(executablePath, arguments, environment);
        var utf8WithoutByteOrderMark = new UTF8Encoding(encoderShouldEmitUTF8Identifier: false);
        var startInfo = new ProcessStartInfo
        {
            FileName = launch.FileName,
            WorkingDirectory = workingDirectory,
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardInput = true,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            // A byte order mark in front of the first line would not be JSON.
            StandardInputEncoding = utf8WithoutByteOrderMark,
            StandardOutputEncoding = utf8WithoutByteOrderMark,
        };
        if (launch.RawArguments is { } rawArguments) startInfo.Arguments = rawArguments;
        else foreach (var argument in launch.ArgumentList) startInfo.ArgumentList.Add(argument);
        startInfo.Environment.Clear();
        foreach (var (name, value) in environment) startInfo.Environment[name] = value;

        var process = new Process { StartInfo = startInfo };
        try
        {
            process.Start();
        }
        catch (Win32Exception error)
        {
            process.Dispose();
            throw new IOException($"couldn't start {executablePath}: {error.Message}", error);
        }
        return new ProcessLink(process);
    }

    private sealed class ProcessLink : ICodexAppServerLink
    {
        private readonly Process process;
        private readonly Channel<string> lines = Channel.CreateUnbounded<string>(new UnboundedChannelOptions { SingleWriter = true });
        private readonly object gate = new();
        private bool closed;

        public ProcessLink(Process process)
        {
            this.process = process;
            var standardOutputTask = Task.Run(async () =>
            {
                try
                {
                    while (await process.StandardOutput.ReadLineAsync().ConfigureAwait(false) is { } line) lines.Writer.TryWrite(line);
                }
                catch (Exception) { /* the pipe broke: the server was closed or died */ }
                finally
                {
                    lines.Writer.TryComplete();
                }
            });
            // Nobody reads what Codex logs, but a full pipe would stall it.
            var standardErrorTask = Task.Run(async () =>
            {
                try { await process.StandardError.BaseStream.CopyToAsync(Stream.Null).ConfigureAwait(false); }
                catch (Exception) { }
            });
            // Both pipes reach their end once the process has; only then is it let go.
            Task.WhenAll(standardOutputTask, standardErrorTask).ContinueWith(_ =>
            {
                lock (gate) closed = true;
                try { process.Dispose(); } catch (Exception) { }
            }, TaskScheduler.Default);
        }

        public void Send(string line)
        {
            lock (gate)
            {
                if (closed) throw new IOException("codex app-server is closed");
                try
                {
                    process.StandardInput.Write(line + "\n");
                    process.StandardInput.Flush();
                }
                catch (Exception error) when (error is not IOException)
                {
                    throw new IOException("codex app-server has gone", error);
                }
            }
        }

        public IAsyncEnumerable<string> ReadLinesAsync(CancellationToken cancellationToken = default) =>
            lines.Reader.ReadAllAsync(cancellationToken);

        public void Close()
        {
            lock (gate)
            {
                if (closed) return;
                closed = true;
                try { process.StandardInput.Close(); } catch (Exception) { }
                // The whole tree: through an npm shim the server is a child of node (or of cmd.exe).
                try { process.Kill(entireProcessTree: true); } catch (Exception) { /* it ended on its own meanwhile */ }
            }
            lines.Writer.TryComplete();
        }
    }
}

/// <summary>
/// Why the streamed way did not work. `BeforeAnyText` says nothing was handed on yet, so the
/// provider can still ask the old way.
/// </summary>
public sealed class CodexStreamedAnswerFailure(string message, bool beforeAnyText) : Exception(message)
{
    public bool BeforeAnyText { get; } = beforeAnyText;
}

public static class CodexStreamedAnswer
{
    // MARK: the command line

    /// <summary>
    /// `codex app-server …`: the features an answer has no use for off, and from the person's own
    /// config their notify command and every MCP server.
    /// </summary>
    public static IReadOnlyList<string> CommandLineArguments(IReadOnlyList<string> mcpServerNames)
    {
        var arguments = new List<string> { "app-server" };
        foreach (var featureName in CodexAnswerProvider.DisabledFeatures) arguments.AddRange(["--disable", featureName]);
        arguments.AddRange([
            "-c", "web_search=\"disabled\"",
            "-c", "model_reasoning_effort=\"low\"",
            "-c", "notify=[]",
        ]);
        foreach (var serverName in mcpServerNames) arguments.AddRange(["-c", $"mcp_servers.{serverName}.enabled=false"]);
        return arguments;
    }

    /// <summary>
    /// The MCP servers a Codex config names: the first part of each `[mcp_servers.&lt;name&gt;…]` table
    /// header, as it is written (a quoted name keeps its quotes, which is how `-c` wants it), and
    /// the keys of an inline `[mcp_servers]` table. Each once, in the file's order.
    /// </summary>
    public static IReadOnlyList<string> McpServerNames(string configToml)
    {
        const string tablePrefix = "mcp_servers.";
        var names = new List<string>();
        void Note(string name)
        {
            if (name.Length > 0 && !names.Contains(name)) names.Add(name);
        }
        var insideServersTable = false;
        foreach (var rawLine in configToml.Split('\n', '\r'))
        {
            var line = rawLine.Trim(' ', '\t');
            if (line.Length == 0) continue;
            if (line.StartsWith('['))
            {
                insideServersTable = line == "[mcp_servers]";
                var header = line.TrimStart('[');
                if (header.StartsWith(tablePrefix, StringComparison.Ordinal)) Note(FirstKey(header[tablePrefix.Length..]));
            }
            else if (insideServersTable && !line.StartsWith('#') && line.Contains('='))
            {
                Note(FirstKey(line));
            }
        }
        return names;
    }

    /// <summary>The first key of a dotted TOML path: bare (`name`) or quoted (`"a.b"`, `'a.b'`).</summary>
    private static string FirstKey(string path)
    {
        if (path.Length == 0) return "";
        var first = path[0];
        if (first is '"' or '\'')
        {
            var closing = path.IndexOf(first, 1);
            return closing < 0 ? "" : path[..(closing + 1)];
        }
        var length = 0;
        while (length < path.Length && (char.IsLetterOrDigit(path[length]) || path[length] is '_' or '-')) length++;
        return path[..length];
    }

    /// <summary>
    /// The names in the person's own config (%USERPROFILE%\.codex\config.toml, the home Codex uses
    /// once CODEX_HOME is out of its environment); none when there is no file.
    /// </summary>
    public static IReadOnlyList<string> McpServerNamesInUserConfig(string? homeDirectory = null)
    {
        var configPath = Path.Combine(homeDirectory ?? PlanCLIs.RealHomeDirectory, ".codex", "config.toml");
        try { return McpServerNames(File.ReadAllText(configPath, Encoding.UTF8)); }
        catch (Exception) { return []; }
    }

    // MARK: the messages

    public static string Line(int? id, string method, JsonObject? parameters)
    {
        var message = new JsonObject { ["method"] = method };
        if (id is { } requestId) message["id"] = requestId;
        if (parameters is not null) message["params"] = parameters;
        return message.ToJsonString();
    }

    public static JsonObject ThreadStartParams(string systemPrompt, string? model, string workingDirectoryPath)
    {
        var parameters = new JsonObject
        {
            ["ephemeral"] = true,
            ["sandbox"] = "read-only",
            ["approvalPolicy"] = "never",
            ["cwd"] = workingDirectoryPath,
            // The ChatGPT sign-in, whatever provider the person's config makes the default.
            ["modelProvider"] = "openai",
        };
        // Replaces Codex's own coding-agent prompt, as `developer_instructions` adds to it for `exec`.
        if (systemPrompt.Trim().Length > 0) parameters["baseInstructions"] = systemPrompt;
        if (model?.Trim() is { Length: > 0 } trimmedModel) parameters["model"] = trimmedModel;
        return parameters;
    }

    public static JsonObject TurnStartParams(string threadId, string promptText, IReadOnlyList<string> imageFilePaths)
    {
        var input = new JsonArray { new JsonObject { ["type"] = "text", ["text"] = promptText } };
        foreach (var imageFilePath in imageFilePaths) input.Add(new JsonObject { ["type"] = "localImage", ["path"] = imageFilePath });
        return new JsonObject { ["threadId"] = threadId, ["input"] = input };
    }

    // MARK: the conversation

    /// <summary>
    /// Runs one turn over `link` and hands back the whole answer; `onTextChunk` gets each piece as
    /// it arrives. Throws CodexStreamedAnswerFailure (or OperationCanceledException). The caller
    /// closes the link.
    /// </summary>
    public static async Task<string> RunAsync(ICodexAppServerLink link, string systemPrompt, string promptText,
                                              IReadOnlyList<string> imageFilePaths, string? model, string workingDirectoryPath,
                                              Action<string> onTextChunk, CancellationToken cancellationToken = default)
    {
        var answerSoFar = new StringBuilder();
        string? completedMessage = null;
        CodexStreamedAnswerFailure Failure(string message) => new(message, beforeAnyText: answerSoFar.Length == 0);
        CodexStreamedAnswerFailure FailureFrom(JsonObject? error) =>
            Failure(CodexAnswerProvider.HumanSentence(JsonHelpers.String(error?["message"]) ?? ""));

        try
        {
            cancellationToken.ThrowIfCancellationRequested();
            link.Send(Line(1, "initialize", new JsonObject
            {
                ["clientInfo"] = new JsonObject { ["name"] = "openclicky", ["title"] = "OpenClicky", ["version"] = "1" },
                ["capabilities"] = new JsonObject { ["experimentalApi"] = true },
            }));
            await foreach (var rawLine in link.ReadLinesAsync(cancellationToken).ConfigureAwait(false))
            {
                cancellationToken.ThrowIfCancellationRequested();
                if (JsonHelpers.TryParse(rawLine) is not JsonObject message) continue;
                var method = JsonHelpers.String(message["method"]);
                var parameters = message["params"] as JsonObject ?? [];

                // An answer to one of our three requests.
                if (method is null && JsonHelpers.Int(message["id"]) is { } answeredId)
                {
                    if (message["error"] is JsonObject requestError) throw FailureFrom(requestError);
                    switch (answeredId)
                    {
                        case 1:
                            link.Send(Line(null, "initialized", null));
                            link.Send(Line(2, "thread/start", ThreadStartParams(systemPrompt, model, workingDirectoryPath)));
                            break;
                        case 2:
                            if (JsonHelpers.String((message["result"] as JsonObject)?["thread"]?["id"]) is not { } threadId)
                            {
                                throw Failure("Codex didn't start a conversation.");
                            }
                            link.Send(Line(3, "turn/start", TurnStartParams(threadId, promptText, imageFilePaths)));
                            break;
                    }
                    continue;
                }

                // The server asking us for something (an approval): never, in an answer.
                if (method is not null && message["id"] is { } serverRequestId)
                {
                    link.Send(new JsonObject
                    {
                        ["id"] = serverRequestId.DeepClone(),
                        ["error"] = new JsonObject { ["code"] = -32601, ["message"] = $"OpenClicky answers only: {method} is refused" },
                    }.ToJsonString());
                    continue;
                }

                switch (method)
                {
                    case "item/agentMessage/delta":
                        if (JsonHelpers.String(parameters["delta"]) is { Length: > 0 } delta)
                        {
                            answerSoFar.Append(delta);
                            onTextChunk(delta);
                        }
                        break;
                    case "item/completed":
                        if (parameters["item"] is JsonObject item && JsonHelpers.String(item["type"]) == "agentMessage"
                            && JsonHelpers.String(item["text"]) is { Length: > 0 } text)
                        {
                            completedMessage = text;
                        }
                        break;
                    case "error":
                        // A failure Codex will retry by itself is not the end.
                        if (JsonHelpers.Bool(parameters["willRetry"]) == true) break;
                        throw FailureFrom(parameters["error"] as JsonObject ?? parameters);
                    case "turn/completed":
                        var turn = parameters["turn"] as JsonObject;
                        if (JsonHelpers.String(turn?["status"]) == "failed") throw FailureFrom(turn?["error"] as JsonObject);
                        // The pieces are the answer. A reply that came with no pieces at all (an older
                        // Codex) is handed over whole.
                        if (answerSoFar.Length == 0 && completedMessage is not null)
                        {
                            answerSoFar.Append(completedMessage);
                            onTextChunk(completedMessage);
                        }
                        var answer = answerSoFar.ToString();
                        if (answer.Trim().Length == 0) throw Failure("Codex finished without an answer.");
                        return answer;
                }
            }
        }
        catch (CodexStreamedAnswerFailure)
        {
            throw;
        }
        catch (OperationCanceledException)
        {
            throw;
        }
        catch (Exception)
        {
            // A line that could not be sent, a pipe that broke. Closed on purpose is a cancellation.
            cancellationToken.ThrowIfCancellationRequested();
            throw Failure("Codex stopped before it finished.");
        }
        cancellationToken.ThrowIfCancellationRequested();
        throw Failure("Codex stopped before it finished.");
    }
}

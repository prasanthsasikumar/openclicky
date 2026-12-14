// OpenBot's opt-in local scripts API: it lets a same-user desktop app send a task to named OpenBot
// agents without scraping its UI. The API is loopback-only and exists only while an agent has
// enabled Local scripts in OpenBot. Its bearer token is read from disk and never logged or exposed.

using System.Net.Http.Headers;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace OpenClicky.Core.Agent;

public sealed record OpenBotLocalAgent(string Id, string Name);

public sealed class OpenBotLocalScriptsClient
{
    public const string ToolName = "send_to_openbot";
    private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(12) };

    private static string AutomationDirectory => Environment.GetEnvironmentVariable("OPENBOT_AUTOMATION_DIR")
        ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "OpenBot", "automation");

    public static JsonObject RealtimeToolDefinition() => new()
    {
        ["type"] = "function",
        ["name"] = ToolName,
        ["description"] = "Send a task to one or more named OpenBot agents only when the user explicitly asks to use OpenBot or names its agents. For parallel independent work, list up to five agents separated by commas. Give each the full task. This queues the task in OpenBot; it does not approve any OpenBot permission request.",
        ["parameters"] = new JsonObject
        {
            ["type"] = "object",
            ["properties"] = new JsonObject
            {
                ["agents"] = new JsonObject { ["type"] = "string", ["description"] = "Exact OpenBot agent names or IDs, separated by commas; one to five." },
                ["task"] = new JsonObject { ["type"] = "string", ["description"] = "The user's complete task, preserved faithfully." },
            },
            ["required"] = new JsonArray("agents", "task"),
        },
    };

    public static JsonObject AnthropicToolDefinition()
    {
        var realtime = RealtimeToolDefinition();
        return new JsonObject
        {
            ["name"] = ToolName,
            ["description"] = realtime["description"]!.GetValue<string>(),
            ["input_schema"] = realtime["parameters"]!.DeepClone(),
        };
    }

    /// <summary>Lists agents for whom the OpenBot owner has enabled Local scripts.</summary>
    public async Task<IReadOnlyList<OpenBotLocalAgent>> ListAgentsAsync(CancellationToken cancellationToken = default)
    {
        var (baseUri, token) = ReadConnection();
        using var request = NewRequest(HttpMethod.Get, new Uri(baseUri, "v1/agents"), token);
        using var response = await Http.SendAsync(request, cancellationToken).ConfigureAwait(false);
        var body = await response.Content.ReadAsStringAsync(cancellationToken).ConfigureAwait(false);
        response.EnsureSuccessStatusCode();
        using var document = JsonDocument.Parse(body);
        return document.RootElement.EnumerateArray()
            .Select(agent => new OpenBotLocalAgent(agent.GetProperty("id").GetString() ?? "", agent.GetProperty("name").GetString() ?? ""))
            .Where(agent => agent.Id.Length > 0 && agent.Name.Length > 0)
            .ToList();
    }

    /// <summary>Queues the same user-requested task to up to five exact agent names in parallel.</summary>
    public async Task<string> SendAsync(string agentNames, string task, CancellationToken cancellationToken = default)
    {
        if (string.IsNullOrWhiteSpace(task)) return "OpenBot needs a task to run.";
        var requested = agentNames.Split([',', ';', '\n'], StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
            .Distinct(StringComparer.OrdinalIgnoreCase).Take(5).ToList();
        if (requested.Count == 0) return "Name one or more OpenBot agents.";
        var agents = await ListAgentsAsync(cancellationToken).ConfigureAwait(false);
        var matched = new List<OpenBotLocalAgent>();
        var unknown = new List<string>();
        foreach (var name in requested)
        {
            var found = agents.FirstOrDefault(agent => string.Equals(agent.Id, name, StringComparison.OrdinalIgnoreCase)
                || string.Equals(agent.Name, name, StringComparison.OrdinalIgnoreCase));
            if (found is null) unknown.Add(name);
            else if (matched.All(agent => agent.Id != found.Id)) matched.Add(found);
        }
        if (matched.Count == 0)
        {
            var available = agents.Count == 0 ? "No OpenBot agents have Local scripts enabled." : "Available: " + string.Join(", ", agents.Select(agent => agent.Name)) + ".";
            return $"I couldn't match {string.Join(", ", unknown)} in OpenBot. {available}";
        }

        var (baseUri, token) = ReadConnection();
        var results = await Task.WhenAll(matched.Select(agent => QueueAsync(baseUri, token, agent, task, cancellationToken))).ConfigureAwait(false);
        var queued = results.Where(result => result.Queued).Select(result => result.Agent.Name).ToList();
        var failed = results.Where(result => !result.Queued).Select(result => result.Agent.Name).ToList();
        var sentence = queued.Count == 0 ? "OpenBot didn't accept the task." : $"Queued the task with {string.Join(", ", queued)} in OpenBot.";
        if (failed.Count > 0) sentence += $" Could not queue it with {string.Join(", ", failed)}.";
        if (unknown.Count > 0) sentence += $" I couldn't find {string.Join(", ", unknown)}.";
        return sentence;
    }

    private static async Task<(OpenBotLocalAgent Agent, bool Queued)> QueueAsync(Uri baseUri, string token, OpenBotLocalAgent agent,
                                                                                 string task, CancellationToken cancellationToken)
    {
        var message = new JsonObject { ["text"] = task, ["clientMessageId"] = Guid.NewGuid().ToString("N") };
        using var request = NewRequest(HttpMethod.Post, new Uri(baseUri, $"v1/agents/{Uri.EscapeDataString(agent.Id)}/messages"), token);
        request.Content = new StringContent(message.ToJsonString(), Encoding.UTF8, "application/json");
        try
        {
            using var response = await Http.SendAsync(request, cancellationToken).ConfigureAwait(false);
            return (agent, response.IsSuccessStatusCode);
        }
        catch (HttpRequestException) { return (agent, false); }
        catch (TaskCanceledException) when (!cancellationToken.IsCancellationRequested) { return (agent, false); }
    }

    private static (Uri BaseUri, string Token) ReadConnection()
    {
        var root = AutomationDirectory;
        var raw = File.ReadAllText(Path.Combine(root, "url")).Trim();
        var token = File.ReadAllText(Path.Combine(root, "token")).Trim();
        if (!Uri.TryCreate(raw.EndsWith('/') ? raw : raw + "/", UriKind.Absolute, out var uri)
            || uri.Scheme != Uri.UriSchemeHttp || !uri.IsLoopback || uri.Port is < 1 or > 65535 || token.Length < 16)
            throw new InvalidOperationException("OpenBot's local scripts connection is missing or is not a loopback address. Enable Local scripts for an agent in OpenBot.");
        return (uri, token);
    }

    private static HttpRequestMessage NewRequest(HttpMethod method, Uri uri, string token)
    {
        var request = new HttpRequestMessage(method, uri);
        request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", token);
        return request;
    }
}

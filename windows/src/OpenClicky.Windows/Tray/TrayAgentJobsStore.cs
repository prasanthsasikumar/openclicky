using System.IO;
using System.Windows.Threading;
using OpenClicky.Core.Agent;
using OpenClicky.Core.Companion;
using OpenClicky.Core.Configuration;
using OpenClicky.Core.Platform;

namespace OpenClicky.Windows.Tray;

/// <summary>Recent agent threads that were run from OpenClicky's configured work folder.</summary>
public sealed class TrayAgentJobsStore : IDisposable
{
    private const int MaximumRows = 10;
    private readonly CompanionManager companion;
    private readonly Dispatcher dispatcher;
    private readonly OpenClickyAgentClient agentClient;
    private bool isRefreshing;

    public IReadOnlyList<OpenClickyThreadSummary> Jobs { get; private set; } = [];

    public TrayAgentJobsStore(CompanionManager companion, IProcessRunner processes, Dispatcher dispatcher)
    {
        this.companion = companion;
        this.dispatcher = dispatcher;
        agentClient = new OpenClickyAgentClient(processes);
        companion.PropertyChanged += OnCompanionPropertyChanged;
        Refresh();
    }

    public void Refresh()
    {
        if (isRefreshing || !agentClient.IsToolInstalled) return;
        isRefreshing = true;
        _ = RefreshAsync();
    }

    private async Task RefreshAsync()
    {
        IReadOnlyList<OpenClickyThreadSummary>? threads = null;
        try
        {
            threads = await agentClient.ListThreadsAsync(MaximumRows * 3).ConfigureAwait(false);
        }
        catch (Exception error)
        {
            AppLog.Write($"tray: couldn't refresh agent jobs ({error.GetType().Name})");
        }

        _ = dispatcher.BeginInvoke(() =>
        {
            isRefreshing = false;
            if (threads is not null) Jobs = TrayAgentJobs.Filter(threads, OpenClickyConfiguration.WorkspacePath);
        });
    }

    private void OnCompanionPropertyChanged(object? sender, System.ComponentModel.PropertyChangedEventArgs args)
    {
        if (args.PropertyName == nameof(CompanionManager.LastAgentResult)) Refresh();
    }

    public void Dispose() => companion.PropertyChanged -= OnCompanionPropertyChanged;
}

public static class TrayAgentJobs
{
    public static IReadOnlyList<OpenClickyThreadSummary> Filter(IEnumerable<OpenClickyThreadSummary> threads, string workspace)
    {
        var folder = NormalizePath(workspace);
        return threads
            .Where(thread => string.Equals(NormalizePath(thread.Cwd), folder, StringComparison.OrdinalIgnoreCase))
            .OrderByDescending(thread => thread.UpdatedAt)
            .Take(10)
            .ToList();
    }

    private static string NormalizePath(string path)
    {
        try { return Path.TrimEndingDirectorySeparator(Path.GetFullPath(path)); }
        catch (Exception error) when (error is ArgumentException or IOException or UnauthorizedAccessException or NotSupportedException)
        {
            return path.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        }
    }
}

public static class AgentJobTitle
{
    private const int MaximumLength = 64;

    public static string Row(OpenClickyThreadSummary job) => $"{Title(job.Preview)}  ·  {When(job.UpdatedDate)}";

    private static string Title(string preview)
    {
        var line = preview.Split(['\r', '\n'], StringSplitOptions.RemoveEmptyEntries).FirstOrDefault()?.Trim() ?? "";
        if (line.StartsWith("Goal:", StringComparison.OrdinalIgnoreCase)) line = line[5..].Trim();
        if (line.Length == 0) return "A job";
        line = char.ToUpperInvariant(line[0]) + line[1..];
        if (line.Length <= MaximumLength) return line;
        var cut = line[..MaximumLength];
        var boundary = cut.LastIndexOf(' ');
        if (boundary > 0) cut = cut[..boundary];
        return cut.TrimEnd(' ', '.', ',', ';', ':', '!', '?') + "…";
    }

    private static string When(DateTimeOffset updatedAt)
    {
        var local = updatedAt.ToLocalTime();
        var today = DateTimeOffset.Now.Date;
        if (local.Date == today) return local.ToString("HH:mm");
        if (local.Date == today.AddDays(-1)) return "Yesterday";
        return local.ToString("d MMM");
    }
}

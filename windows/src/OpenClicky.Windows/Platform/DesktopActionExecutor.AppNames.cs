// The names the local lane matches "open Notepad" against (Core/LocalLane), and the keys for "close this tab".

using System.IO;
using Microsoft.Win32;
using OpenClicky.Core.Actions;
using OpenClicky.Core.Platform;
using static OpenClicky.Windows.Platform.NativeMethods;

namespace OpenClicky.Windows.Platform;

public sealed partial class DesktopActionExecutor
{
    /// <summary>The apps found by the last <see cref="InstalledApplicationNames"/>, by name. An exact name is taken from
    /// here first: a Start-menu shortcut that merely contains "Settings" is found before the packaged Settings app is
    /// even looked for.</summary>
    private volatile IReadOnlyDictionary<string, DesktopAppTarget> knownApplications = new Dictionary<string, DesktopAppTarget>();

    public IReadOnlyList<string> InstalledApplicationNames()
    {
        var found = new Dictionary<string, DesktopAppTarget>(StringComparer.OrdinalIgnoreCase);
        foreach (var application in StartMenuShortcuts().Concat(PackagedApps(wait: TimeSpan.FromSeconds(30)))) found.TryAdd(application.DisplayName, application);
        knownApplications = found;
        return found.Keys.ToList();
    }

    private DesktopAppTarget? KnownApplication(string name) =>
        knownApplications.TryGetValue(name, out var application) && (application.Kind == DesktopAppTargetKind.PackagedApp || File.Exists(application.Target))
            ? application
            : null;

    /// <summary>The name in the default browser's registration, the one its Start-menu entry has ("Brave").</summary>
    public string? DefaultBrowserName()
    {
        using var choice = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\Shell\Associations\UrlAssociations\https\UserChoice");
        if (choice?.GetValue("ProgId") is not string { Length: > 0 } programId) return null;
        using var application = Registry.ClassesRoot.OpenSubKey(programId + @"\Application");
        return application?.GetValue("ApplicationName") as string;
    }

    public KeyInputResult PressBrowserTabShortcut(BrowserTabCommand command)
    {
        // Ctrl+W anywhere else closes a document, so only a browser that is in front gets it.
        var window = GetForegroundWindow();
        if (window == 0 || !BrowserProcesses.IsBrowser(ProcessDescriber.ImageName(ProcessIdOf(window)))) return KeyInputResult.NoWindow;
        return PressKeys([command.Shortcut()], 1);
    }
}

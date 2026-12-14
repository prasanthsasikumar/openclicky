// The composition root (CompanionAppDelegate.applicationDidFinishLaunching): every OS service, the
// configuration watcher and the sign-in, the local voices, the floating UI, CompanionManager, the
// one window, the tray icon, the updater and the login item, wired together once.

using System.IO;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Threading;
using Microsoft.Win32;
using OpenClicky.Core.Companion;
using OpenClicky.Core.Configuration;
using OpenClicky.Core.Dictation;
using OpenClicky.Core.Platform;
using OpenClicky.Core.Plugins.DrawStage;
using OpenClicky.Core.Plugins.Teacher;
using OpenClicky.Core.Pointing;
using OpenClicky.Core.Providers;
using OpenClicky.Core.Shortcuts;
using OpenClicky.Core.Settings;
using OpenClicky.Core.Speech;
using OpenClicky.Windows.AppWindow;
using OpenClicky.Windows.Companion;
using OpenClicky.Windows.Dictation;
using OpenClicky.Windows.Island;
using OpenClicky.Windows.Overlay;
using OpenClicky.Windows.Platform;
using OpenClicky.Windows.Plugins.DrawStage;
using OpenClicky.Windows.Plugins.Teacher;
using OpenClicky.Windows.Tray;

namespace OpenClicky.Windows;

public sealed class AppComposition : ICompanionHost, IDisposable
{
    private readonly Application application;
    private readonly ISingleInstance singleInstance;
    private readonly Dispatcher dispatcher;
    private readonly PlatformServices platform;
    private readonly Preferences preferences;
    private readonly DictationSettings dictationSettings;
    private readonly DictationSpaceStore spaceStore;
    private readonly TakeStore? takeStore;
    private readonly CompanionUi companionUi;
    private readonly GlobalShortcutMonitor shortcuts;
    private readonly MouseTalkMonitor mouseTalk;
    private readonly Overlay.ScreenMarkerWindow screenMarker;
    private readonly IDisposable mouseTalkObservation;
    private readonly IDisposable[] markerKeyObservations;
    private readonly Action refreshMarkerKeys;
    private readonly IDisposable pointerColorObservation;
    private readonly IDisposable pointerStyleObservation;
    private readonly IDisposable captionColorObservation;
    private readonly IDisposable captionGlowObservation;
    private readonly GuidedStepInputSource guidedStepInput;
    private readonly VelopackAppUpdater updater;
    private readonly UpdateWindows updateWindows;
    /// <summary>Started by Restart now from the version before (UpdateFlow.RestartedArgument).</summary>
    private readonly bool restartedAfterUpdate;
    private readonly NextQuestionsWindow nextQuestionsWindow;
    private readonly TrayIcon trayIcon;
    private readonly TrayAgentJobsStore trayAgentJobs;
    private readonly DispatcherTimer memoryWatch;
    private readonly nint lowMemoryNotification;
    private DictationWindow? dictationWindow;
    private MainWindowServices? mainWindowServices;
    private bool isDisposed;

    public CompanionManager Companion { get; }

    public AppComposition(Application application, ISingleInstance singleInstance, IReadOnlyList<string> args)
    {
        this.application = application;
        this.singleInstance = singleInstance;
        dispatcher = application.Dispatcher;
        platform = new PlatformServices(dispatcher);
        preferences = Preferences.Shared;
        // The screens' language, before any window is built: their words and fonts are read as they are made.
        Core.Localization.L.SetLanguage(Core.Localization.AppLanguage.Resolve(
            preferences.GetString(Core.Localization.AppLanguage.PreferenceKey), ReplyLanguage.CurrentCode));
        AppLog.Write($"launch: screens in {Core.Localization.L.Language}");
        dictationSettings = DictationSettings.Shared;

        OpenClickyConfiguration.EnsureSettingsFileExists();
        OpenClickyConfiguration.StartWatchingSettingsFile(SynchronizationContext.Current);
        OpenClickyConfiguration.SettingsFileUnreadable += reason => AppLog.Write($"settings: shell.json unreadable: {reason}");
        OpenClickyAuthSession.Shared.Start(SynchronizationContext.Current);

        RegisterLocalModels(platform.Processes, platform.Network, preferences, platform.MainThread, dictationSettings);
        SpeechVoiceServices.Current = SpeechVoiceServices.ForThisPC(platform.SystemVoice);
        if (KokoroVoice.Shared is { } kokoro) kokoro.IsCurrentVoice = () => SpeechVoiceChoices.Current() == SpeechVoiceChoice.Kokoro;

        spaceStore = new DictationSpaceStore();
        try { takeStore = new TakeStore(OpenClickyPaths.DictationDatabaseFile); }
        catch (Exception error) { AppLog.Write($"take store unavailable: {error.Message}"); }

        companionUi = new CompanionUi(platform.Screens, preferences);
        shortcuts = new GlobalShortcutMonitor(platform.KeyboardMonitor, platform.MainThread);
        // Holding a mouse button to talk (Settings → Clicky); the hook is only installed while a button is chosen.
        mouseTalk = new MouseTalkMonitor(shortcuts.PublishMouseTalk);
        void ApplyMouseTalk() => mouseTalk.Button = MouseTalkButtons.FromRawValue(preferences.GetString(MouseTalkButtons.PreferenceKey));
        ApplyMouseTalk();
        mouseTalkObservation = preferences.Observe(MouseTalkButtons.PreferenceKey, () => platform.MainThread.Post(ApplyMouseTalk));
        // The pointer's colour and shape (Settings → Clicky → Pointer), applied now and whenever they change.
        void ApplyPointerLook() => Overlay.PointerTriangleView.ApplyLook(
            Theme.DS.Hex(PointerLook.HexFor(preferences.GetString(PointerLook.ColorPreferenceKey))),
            PointerLook.StyleFrom(preferences.GetString(PointerLook.StylePreferenceKey)));
        ApplyPointerLook();
        pointerColorObservation = preferences.Observe(PointerLook.ColorPreferenceKey, () => platform.MainThread.Post(ApplyPointerLook));
        pointerStyleObservation = preferences.Observe(PointerLook.StylePreferenceKey, () => platform.MainThread.Post(ApplyPointerLook));
        // The caption's colour and glow (Settings → Clicky → Talking), the same way.
        void ApplyCaptionLook() => Overlay.OverlayWindow.ApplyCaptionLook(
            CaptionLook.HexFor(preferences.GetString(CaptionLook.ColorPreferenceKey)),
            CaptionLook.GlowFrom(preferences.GetString(CaptionLook.GlowPreferenceKey)));
        ApplyCaptionLook();
        captionColorObservation = preferences.Observe(CaptionLook.ColorPreferenceKey, () => platform.MainThread.Post(ApplyCaptionLook));
        captionGlowObservation = preferences.Observe(CaptionLook.GlowPreferenceKey, () => platform.MainThread.Post(ApplyCaptionLook));
        guidedStepInput = new GuidedStepInputSource(platform.KeyboardMonitor);
        var services = new CompanionServices
        {
            MainThread = platform.MainThread,
            Preferences = preferences,
            DictationSettings = dictationSettings,
            Screens = platform.Screens,
            ScreenCapture = platform.ScreenCapture,
            TextRecognizer = platform.TextRecognizer,
            FocusedElements = platform.FocusedElements,
            FrontmostApp = platform.FrontmostApp,
            WindowList = platform.WindowList,
            BrowserTabs = new BrowserTabSource(platform.BrowserTabs, platform.WindowList),
            WriteInPlace = new WriteInPlaceHost(platform.FocusedElements, platform.TextInserter),
            DesktopActions = platform.DesktopActions,
            Processes = platform.Processes,
            MicrophonePermission = platform.MicrophonePermission,
            Microphones = platform.Microphones,
            OfflineSpeech = platform.OfflineSpeech,
            SystemVoice = platform.SystemVoice,
            Earcons = platform.Earcons,
            LoginItem = platform.LoginItem,
            Shortcuts = shortcuts,
            GuidedStepInput = guidedStepInput,
            CreateAudioCapture = platform.CreateAudioCapture,
            CreateAudioPlayer = () => new AudioPlayer(),
            CreateStreamingPlayer = () => platform.CreateStreamingPlayer(),
            CreateDictationTakeController = orb => WindowsDictationHost.CreateTakeController(platform, dictationSettings, spaceStore, takeStore, orb),
        };
        // The Teacher plugin's board windows (its state is Core's TeacherBoard).
        TeacherBoard.Shared.Surface = new TeacherBoardWindows(platform.Screens);
        // The drawing stage's window (its state is Core's DrawStageController); WebView2 starts the first time it is shown.
        // Its drawings are saved to Videos\OpenClicky as a picture and a video.
        var drawStageWindow = new DrawStageWindow();
        DrawStageController.Shared.Surface = drawStageWindow;
        // The stage covers the whole screen and comes up over our floating windows; the pointer and the island stay above it.
        drawStageWindow.CameToFront += companionUi.BringAboveDrawings;
        DrawStageController.Shared.Saver = new DrawingRecorder(drawStageWindow, DrawStageController.Shared);
        // Marking part of the screen to ask about (the island's marker button, Ctrl+Alt+M); its state is Core's ScreenMarker.
        // Its shortcut is held only while drawn answers are on, and follows the Teacher's switch, the drawing switch and Settings.
        screenMarker = new Overlay.ScreenMarkerWindow(platform.Screens, () => MarkerShortcuts.Wanted(
            OpenClickyConfiguration.Settings.MarkerShortcut, DrawStageLesson.IsEnabled(preferences, TeacherPlugin.IsEnabled)));
        ScreenMarker.Shared.Surface = screenMarker;
        refreshMarkerKeys = () => platform.MainThread.Post(screenMarker.RefreshHotkey);
        markerKeyObservations =
        [
            preferences.Observe(TeacherPlugin.LessonsKey, refreshMarkerKeys),
            preferences.Observe(DrawStageLesson.PreferenceKey, refreshMarkerKeys),
        ];
        OpenClickyConfiguration.SettingsChanged += refreshMarkerKeys;
        Companion = new CompanionManager(services,
            new CompanionModels(companionUi.Overlay, companionUi.Island, companionUi.Orb, companionUi.AgentCard), this);
        // Questions to ask next are top-of-screen cards and are also mirrored in the Island panel.
        nextQuestionsWindow = new NextQuestionsWindow(dispatcher);
        Companion.NextQuestionsOffered += questions =>
        {
            companionUi.Island.SetNextSteps(questions);
            nextQuestionsWindow.Show(questions, Companion.AskNextQuestion, Companion.WithdrawNextQuestions);
        };
        Companion.NextQuestionsWithdrawn += () =>
        {
            companionUi.Island.SetNextSteps([]);
            nextQuestionsWindow.Hide();
        };

        updateWindows = new UpdateWindows(dispatcher);
        updater = new VelopackAppUpdater(preferences, new UpdatePromptSheets(dispatcher, dictationSettings), updateWindows);
        restartedAfterUpdate = args.Contains(Core.Updates.UpdateFlow.RestartedArgument);
        // An update downloaded in the background: the card says it is ready, unless Later was pressed for it today.
        updater.UpdateReady += version => dispatcher.BeginInvoke(() =>
        {
            var laterAt = DateTimeOffset.TryParse(preferences.GetString(Core.Updates.UpdateFlow.LaterAtKey), System.Globalization.CultureInfo.InvariantCulture,
                System.Globalization.DateTimeStyles.None, out var at) ? at : (DateTimeOffset?)null;
            if (!Core.Updates.UpdateReadyCard.ShouldShow(version, preferences.GetString(Core.Updates.UpdateFlow.LaterVersionKey), laterAt, DateTimeOffset.UtcNow)) return;
            updateWindows.ShowReadyCard(version, updater.RestartToUpdate, () =>
            {
                AppLog.Write($"updates: {version} later");
                preferences.Set(Core.Updates.UpdateFlow.LaterVersionKey, version);
                preferences.Set(Core.Updates.UpdateFlow.LaterAtKey, DateTimeOffset.UtcNow.ToString("O", System.Globalization.CultureInfo.InvariantCulture));
            }, () => AppWindow.Ui.OpenExternal(Core.Updates.UpdateFlow.ReleaseNotesUrl(VelopackAppUpdater.RepositoryUrl, version)));
        });
        trayAgentJobs = new TrayAgentJobsStore(Companion, platform.Processes, dispatcher);
        trayIcon = new TrayIcon(ReadTrayState);
        WireTray();

        singleInstance.ArgumentsReceived += _ => dispatcher.BeginInvoke(() => Companion.ShowDictationWindow());
        SystemEvents.PowerModeChanged += OnPowerModeChanged;
        lowMemoryNotification = CreateMemoryResourceNotification(LowMemoryResourceNotification);
        memoryWatch = new DispatcherTimer(TimeSpan.FromSeconds(30), DispatcherPriority.Background, (_, _) => CheckMemory(), dispatcher);
    }

    /// <summary>KokoroVoice.Shared, ParakeetDictation.Shared and MoonshineDictation.Shared, run by this exe's helper flags.</summary>
    public static void RegisterLocalModels(IProcessRunner processes, INetworkReachability network, Preferences preferences, IMainThread? mainThread,
                                           DictationSettings? dictationSettings = null)
    {
        var helperPath = Environment.ProcessPath ?? Path.Combine(AppContext.BaseDirectory, "OpenClicky.exe");
        KokoroVoice.Shared ??= new KokoroVoice(processes, network, preferences, helperPath, mainThread);
        MoonshineDictation.Shared ??= new MoonshineDictation(processes, helperPath);
        if (ParakeetDictation.Shared is null)
        {
            var parakeet = new ParakeetDictation(processes, network, preferences, helperPath, mainThread);
            if (dictationSettings is not null) parakeet.UseDictationSettings(dictationSettings);
            ParakeetDictation.Shared = parakeet;
        }
    }

    public void Start()
    {
        Companion.Start();
        companionUi.Show();
        trayIcon.IsVisible = TrayShouldShow();
        updater.Start();
        SayWhenUpdated();
        memoryWatch.Start();
        if (Companion.DictationTakeController is { } controller) controller.HideOwnWindows = () => dictationWindow?.Hide();
        // Launching at sign-in is opt-in (`registerAsLoginItem` in shell.json), as on the Mac.
        if (OpenClickyConfiguration.Settings.RegisterAsLoginItem == true && !platform.LoginItem.IsEnabled) platform.LoginItem.SetEnabled(true);
        AppLog.Write("launch: ready");
        if (restartedAfterUpdate && updater.CurrentVersion is { } updatedTo)
        {
            // The update window carried through Open: the new version is up.
            updateWindows.ShowProgress(Core.Updates.UpdateProgress.Finished(updatedTo));
            _ = dispatcher.InvokeAsync(async () =>
            {
                await Task.Delay(TimeSpan.FromSeconds(2.5));
                updateWindows.CloseProgress();
            });
        }
    }

    /// <summary>The first start of a new version says so once: the update window's Open step when Restart now restarted into
    /// it, else a short note. A development build (no installed version) says nothing.</summary>
    private void SayWhenUpdated()
    {
        if (updater.CurrentVersion is not { } current) return;
        var lastRun = preferences.GetString(Core.Updates.UpdateFlow.LastRunVersionKey);
        preferences.Set(Core.Updates.UpdateFlow.LastRunVersionKey, current);
        if (restartedAfterUpdate)
        {
            AppLog.Write($"updates: restarted into {current}");
            updateWindows.ShowProgress(Core.Updates.UpdateProgress.Opening(current));
            return;
        }
        if (Core.Updates.UpdatedNotice.Message(lastRun, current) is not { } message) return;
        AppLog.Write($"updates: updated from {lastRun} to {current}");
        updateWindows.ShowUpdatedCard(message, () => AppWindow.Ui.OpenExternal(Core.Updates.UpdateFlow.ReleaseNotesUrl(VelopackAppUpdater.RepositoryUrl, current)),
            TimeSpan.FromSeconds(12));
    }

    // MARK: - The tray

    private bool TrayShouldShow() => Companion.IsTrayIconVisible || Companion.HudPlacement == HUDPlacement.Hidden;

    private TrayMenuState ReadTrayState() => new(
        TrayMenuState.StatusTextFor(Companion.VoiceState.ToString().ToLowerInvariant(), Companion.AgentActivityText is not null),
        Companion.IsAgentModeEnabled,
        TeacherPlugin.IsEnabled,
        preferences.GetBool(DrawStageLesson.PreferenceKey, defaultValue: true),
        preferences.GetBool(TeacherPlugin.WriteQuietAnswersKey, defaultValue: false),
        DrawStageLesson.DetailFrom(OpenClickyConfiguration.Settings.DrawingDetail),
        Core.Answers.NextQuestions.IsOn(preferences),
        Companion.IsRealtimeVoiceEnabled,
        dictationSettings.DictationKey.KeycapLabel(),
        trayAgentJobs.Jobs);

    private void WireTray()
    {
        trayIcon.MenuOpened += trayAgentJobs.Refresh;
        trayIcon.AgentModeToggled += () => Companion.SetAgentModeEnabled(!Companion.IsAgentModeEnabled);
        trayIcon.TeacherLessonsToggled += () => TeacherPlugin.SetLessonsOn(!TeacherPlugin.IsEnabled, preferences);
        trayIcon.DrawingStageToggled += () => preferences.Set(DrawStageLesson.PreferenceKey, !preferences.GetBool(DrawStageLesson.PreferenceKey, defaultValue: true));
        trayIcon.QuietAnswersToggled += () => preferences.Set(TeacherPlugin.WriteQuietAnswersKey, !preferences.GetBool(TeacherPlugin.WriteQuietAnswersKey, defaultValue: false));
        trayIcon.DrawingDetailSelected += detail => OpenClickyConfiguration.Update(settings => settings.DrawingDetail = DrawStageLesson.RawValue(detail));
        trayIcon.NextStepsToggled += () => Core.Answers.NextQuestions.SetOn(preferences, !Core.Answers.NextQuestions.IsOn(preferences));
        trayIcon.RealtimeVoiceToggled += () => Companion.SetRealtimeVoiceEnabled(!Companion.IsRealtimeVoiceEnabled);
        trayIcon.GeminiApiSettingsRequested += () => Companion.ShowSettings(DictationSettingsPage.Account);
        trayIcon.NewAgentTaskRequested += () =>
        {
            Companion.SetAgentModeEnabled(true);
            companionUi.Island.OpenTextComposer();
        };
        trayIcon.AgentJobRequested += Companion.OpenAgentResultCard;
        trayIcon.ShowWorkFolderRequested += () =>
        {
            try
            {
                var folder = OpenClickyConfiguration.WorkspacePath;
                Directory.CreateDirectory(folder);
                AppWindow.Ui.OpenExternal(folder);
            }
            catch (Exception error) when (error is IOException or UnauthorizedAccessException or ArgumentException)
            {
                AppLog.Write($"tray: couldn't open the work folder ({error.GetType().Name})");
            }
        };
        trayIcon.OpenWindowRequested += () => Companion.ShowDictationWindow(DictationSection.Words);
        trayIcon.OpenIslandRequested += companionUi.IslandWindows.OpenPanel;
        trayIcon.SettingsRequested += () => Companion.ShowSettings();
        trayIcon.ReplayWelcomeRequested += Companion.ReplayWelcomeTour;
        trayIcon.QuitRequested += Companion.QuitWithFarewell;
        // The app icon's colour (Settings › General): the tray and every window drawn from now on; the
        // Settings window follows it itself.
        void ApplyAppIconColor()
        {
            OpenClickyMarkDrawing.CurrentColor = dictationSettings.AppIconColor;
            trayIcon.SetColor(dictationSettings.AppIconColor);
        }
        ApplyAppIconColor();
        dictationSettings.PropertyChanged += (_, eventArgs) =>
        {
            if (eventArgs.PropertyName == nameof(DictationSettings.AppIconColor)) dispatcher.BeginInvoke(ApplyAppIconColor);
        };
        Companion.PropertyChanged += (_, eventArgs) =>
        {
            if (eventArgs.PropertyName is nameof(CompanionManager.IsTrayIconVisible) or nameof(CompanionManager.HudPlacement))
            {
                trayIcon.IsVisible = TrayShouldShow();
            }
        };
    }

    // MARK: - ICompanionHost

    private DictationWindow Window()
    {
        if (dictationWindow is not null) return dictationWindow;
        var controller = Companion.DictationTakeController;
        mainWindowServices = new MainWindowServices
        {
            Settings = dictationSettings,
            SpaceStore = spaceStore,
            TakeStore = takeStore,
            AudioStore = controller?.AudioStore ?? new TakeAudioStore(),
            Preferences = preferences,
            Companion = Companion,
            History = new DictationHistoryActions(Companion),
            Updater = updater,
            Services = new LiveSettingsServices(
                KokoroVoice.Shared is { } kokoro ? ModelDownloadRow.For(kokoro, platform.MainThread) : new DetachedModelDownload(KokoroVoice.DownloadSizeText),
                ParakeetDictation.Shared is { } parakeet ? ModelDownloadRow.For(parakeet, platform.MainThread) : new DetachedModelDownload(ParakeetDictation.DownloadSizeText),
                new AudioPlayer()),
            TourPointer = Companion.SettingsTourPointer,
            TourNarrator = new RecordedVoiceTourNarrator(Companion.RecordedVoice),
            LoginItem = platform.LoginItem,
            Microphones = platform.Microphones,
            MicrophonePermission = platform.MicrophonePermission,
            CreateAudioCapture = platform.CreateAudioCapture,
            FrontmostApp = platform.FrontmostApp,
            SystemVoice = platform.SystemVoice,
            AudioPlayer = platform.AudioPlayer,
            Clipboard = platform.Clipboard,
            TextInserter = platform.TextInserter,
            Shortcuts = shortcuts,
        };
        dictationWindow = new DictationWindow(mainWindowServices);
        return dictationWindow;
    }

    public void ShowDictationWindow(DictationSection? section, DictationSettingsPage? settingsPage) => Window().Open(section, settingsPage);

    public void StartSettingsTour()
    {
        var window = Window();
        window.Open(settingsPage: DictationSettingsPage.General);
        window.StartSettingsTour();
    }

    public void StopSettingsTour() => dictationWindow?.Tour.Stop();

    public (ScreenPoint Location, ScreenRect DisplayFrame)? TourPrimaryButtonLocation() => companionUi.IslandWindows.TourPrimaryButtonLocation();

    public void PresentMicrophoneMenu(Action chosen) =>
        MicrophoneMenu.Present(platform.Microphones, dictationSettings.PreferredMicrophoneUID, microphoneId =>
        {
            dictationSettings.PreferredMicrophoneUID = microphoneId;
            chosen();
        });

    public void RevealSettingsFile()
    {
        try { System.Diagnostics.Process.Start("explorer.exe", $"/select,\"{OpenClickyConfiguration.SettingsFilePath}\""); }
        catch (Exception error) { AppLog.Write($"settings: couldn't reveal shell.json ({error.Message})"); }
    }

    public void Quit()
    {
        AppLog.Write("quit");
        // Stopped now, with the windows still open: at Application.Exit they are closed already,
        // and hiding a closed window throws ("Cannot set Visibility … after a Window has closed").
        try
        {
            Dispose();
        }
        catch (Exception error)
        {
            AppLog.Write($"quit: stop failed: {error.Message}");
        }
        application.Shutdown();
    }

    // MARK: - Power and memory

    private void OnPowerModeChanged(object? sender, PowerModeChangedEventArgs eventArgs)
    {
        if (eventArgs.Mode == PowerModes.Resume) dispatcher.BeginInvoke(Companion.NoteSystemResumed);
    }

    private const int LowMemoryResourceNotification = 0;
    private bool wasLowOnMemory;

    /// <summary>Windows' low-memory signal (the Mac's memory-pressure source): the local models give their memory back.</summary>
    private void CheckMemory()
    {
        if (lowMemoryNotification == 0 || !QueryMemoryResourceNotification(lowMemoryNotification, out var isLow)) return;
        if (isLow && !wasLowOnMemory) Companion.UnloadForMemoryPressure();
        wasLowOnMemory = isLow;
    }

    [DllImport("kernel32.dll")]
    private static extern nint CreateMemoryResourceNotification(int notificationType);

    [DllImport("kernel32.dll")]
    private static extern bool QueryMemoryResourceNotification(nint resourceNotificationHandle, out bool resourceState);

    [DllImport("kernel32.dll")]
    private static extern bool CloseHandle(nint handle);

    public void Dispose()
    {
        if (isDisposed) return;
        isDisposed = true;
        SystemEvents.PowerModeChanged -= OnPowerModeChanged;
        memoryWatch.Stop();
        if (lowMemoryNotification != 0) CloseHandle(lowMemoryNotification);
        mouseTalkObservation.Dispose();
        foreach (var observation in markerKeyObservations) observation.Dispose();
        OpenClickyConfiguration.SettingsChanged -= refreshMarkerKeys;
        pointerColorObservation.Dispose();
        pointerStyleObservation.Dispose();
        captionColorObservation.Dispose();
        captionGlowObservation.Dispose();
        mouseTalk.Dispose();
        screenMarker.Dispose();
        trayAgentJobs.Dispose();
        try
        {
            Companion.Dispose();
        }
        catch (Exception error)
        {
            AppLog.Write($"quit: companion stop failed: {error.Message}");
        }
        trayIcon.Dispose();
        updater.Dispose();
        guidedStepInput.Dispose();
        companionUi.Dispose();
        if (dictationWindow is not null) { dictationWindow.HidesOnClose = false; dictationWindow.Close(); }
        takeStore?.Dispose();
        OpenClickyConfiguration.StopWatchingSettingsFile();
        platform.Dispose();
    }
}

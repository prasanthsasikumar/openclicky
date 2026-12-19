// Port of GlobalPushToTalkShortcutMonitor.swift's glue: the low-level keyboard hook (Platform's
// GlobalKeyboardMonitor, the Mac's listen-only CGEvent tap) feeds CompanionShortcutRecognizer, and
// the shortcuts it completes are published on the UI thread: talk press/release as a transition,
// everything else as a companion shortcut event.
//
// The recogniser runs on the monitor's dispatch thread, in event order. The modifiers it reads are
// the physical ones held after each event, tracked here from the hook's own events (the hook
// reports left and right separately). Our own keystrokes never arrive (the monitor drops the marker).

using OpenClicky.Core.Companion;
using OpenClicky.Core.Configuration;
using OpenClicky.Core.Platform;
using OpenClicky.Core.Shortcuts;

namespace OpenClicky.Windows.Companion;

public sealed class GlobalShortcutMonitor : ICompanionShortcutSource, IDisposable
{
    private readonly IGlobalKeyboardMonitor keyboardMonitor;
    private readonly IMainThread mainThread;
    private readonly object recognizerLock = new();
    private readonly CompanionShortcutRecognizer recognizer = new();
    private PhysicalModifiers heldModifiers;
    private bool isSubscribed;

    public event Action<BuddyPushToTalkShortcut.ShortcutTransition>? ShortcutTransition;
    public event Action<CompanionShortcutEvent>? CompanionShortcut;

    public GlobalShortcutMonitor(IGlobalKeyboardMonitor keyboardMonitor, IMainThread mainThread)
    {
        this.keyboardMonitor = keyboardMonitor;
        this.mainThread = mainThread;
    }

    public DictationHotkey DictationKey
    {
        get { lock (recognizerLock) return recognizer.DictationKey; }
        set
        {
            lock (recognizerLock) recognizer.DictationKey = value;
            keyboardMonitor.SetSwallowedKeys(SwallowedKeys(value));
        }
    }

    /// <summary>The keys the hook keeps from every other app while <paramref name="dictationKey"/> dictates: Caps Lock
    /// must not toggle on every take, and a recorded key (F13, Home…) must not also do its usual job. Modifiers never are.</summary>
    public static IReadOnlyCollection<int> SwallowedKeys(DictationHotkey dictationKey) => dictationKey switch
    {
        DictationHotkey.CapsLock => [Core.Platform.VirtualKeys.CapsLock],
        DictationHotkey.Custom when CustomDictationKey.Current is { IsModifier: false } recorded => [recorded.VirtualKey],
        _ => [],
    };

    private Action<int>? keyDownWhileRecording;

    /// <summary>Settings' "Record a key…": while set, every key down (not auto-repeat) goes here, on the UI thread,
    /// instead of to the shortcuts, so the key being recorded starts nothing. Set it to null when recording ends.</summary>
    public Action<int>? KeyDownWhileRecording
    {
        get { lock (recognizerLock) return keyDownWhileRecording; }
        set
        {
            lock (recognizerLock)
            {
                // Keys let go during recording never reached the recogniser: start it from nothing held.
                if (value is null && keyDownWhileRecording is not null) recognizer.Reset();
                keyDownWhileRecording = value;
            }
        }
    }

    public bool ReportsOtherDictationKeys
    {
        get { lock (recognizerLock) return recognizer.ReportsOtherDictationKeys; }
        set { lock (recognizerLock) recognizer.ReportsOtherDictationKeys = value; }
    }

    public bool AdoptsRightAlt
    {
        get { lock (recognizerLock) return recognizer.AdoptsRightAlt; }
        set { lock (recognizerLock) recognizer.AdoptsRightAlt = value; }
    }

    public bool IsRunning => keyboardMonitor.IsRunning;

    public void Start()
    {
        if (!isSubscribed)
        {
            keyboardMonitor.KeyEvent += OnKeyEvent;
            isSubscribed = true;
        }
        // Idempotent: a running hook keeps its press in progress.
        keyboardMonitor.Start();
    }

    public void Stop()
    {
        keyboardMonitor.Stop();
        if (isSubscribed)
        {
            keyboardMonitor.KeyEvent -= OnKeyEvent;
            isSubscribed = false;
        }
        lock (recognizerLock)
        {
            recognizer.Reset();
            heldModifiers = PhysicalModifiers.None;
        }
    }

    private double lastInjectedNoteAt = double.NegativeInfinity;

    /// <summary>Runs on the monitor's dispatch thread.</summary>
    private void OnKeyEvent(RawKeyEvent rawEvent)
    {
        IReadOnlyList<CompanionShortcutEvent> shortcutEvents;
        lock (recognizerLock)
        {
            var modifier = Core.Shortcuts.VirtualKeys.ModifierFor(rawEvent.VirtualKey);
            // Auto-repeat of a held modifier changes nothing the recogniser reads.
            if (modifier != PhysicalModifiers.None && rawEvent.IsRepeat) return;
            if (modifier != PhysicalModifiers.None && rawEvent.IsInjected && rawEvent.UptimeSeconds - lastInjectedNoteAt > 10)
            {
                // Another program's SendInput (ours never reach here): say so, at most every 10 s, so a
                // run of taps nobody made can be traced to keyboard software or a remapper.
                lastInjectedNoteAt = rawEvent.UptimeSeconds;
                AppLog.Write($"shortcuts: another program sent a modifier key (vk 0x{rawEvent.VirtualKey:X2} {(rawEvent.IsDown ? "down" : "up")})");
            }
            if (modifier != PhysicalModifiers.None)
            {
                heldModifiers = rawEvent.IsDown ? heldModifiers | modifier : heldModifiers & ~modifier;
            }
            else if (rawEvent.IsRepeat)
            {
                return;
            }
            if (keyDownWhileRecording is { } recordKey)
            {
                if (rawEvent.IsDown && !rawEvent.IsRepeat)
                {
                    var virtualKey = rawEvent.VirtualKey;
                    Publish(() => recordKey(virtualKey));
                }
                return;
            }
            shortcutEvents = recognizer.Handle(new ShortcutKeyEvent(rawEvent.VirtualKey, rawEvent.IsDown, heldModifiers, rawEvent.UptimeSeconds));
        }
        foreach (var shortcutEvent in shortcutEvents)
        {
            switch (shortcutEvent.Kind)
            {
                case CompanionShortcutEventKind.TalkPressed:
                    // Win is held as half of the talk shortcut: its release must not open Start.
                    keyboardMonitor.SuppressMenuActivation();
                    Publish(() => ShortcutTransition?.Invoke(BuddyPushToTalkShortcut.ShortcutTransition.Pressed));
                    break;
                case CompanionShortcutEventKind.TalkReleased:
                    Publish(() => ShortcutTransition?.Invoke(BuddyPushToTalkShortcut.ShortcutTransition.Released));
                    break;
                default:
                    if (shortcutEvent.Kind is CompanionShortcutEventKind.DictationPressed or CompanionShortcutEventKind.DictationEditPressed
                        && DictationKey == DictationHotkey.RightAlt)
                    {
                        // Right Alt held to dictate: its release must not open the app's menu bar.
                        keyboardMonitor.SuppressMenuActivation();
                    }
                    var captured = shortcutEvent;
                    Publish(() => CompanionShortcut?.Invoke(captured));
                    break;
            }
        }
    }

    /// <summary>A mouse button held to talk (MouseTalkMonitor): the same as the talk keys going down and up.</summary>
    public void PublishMouseTalk(bool isDown) =>
        Publish(() => ShortcutTransition?.Invoke(isDown ? BuddyPushToTalkShortcut.ShortcutTransition.Pressed : BuddyPushToTalkShortcut.ShortcutTransition.Released));

    private void Publish(Action action) => mainThread.Post(() =>
    {
        try
        {
            action();
        }
        catch (Exception error)
        {
            AppLog.Write($"shortcuts: handler failed: {error}");
        }
    });

    public void Dispose() => Stop();
}

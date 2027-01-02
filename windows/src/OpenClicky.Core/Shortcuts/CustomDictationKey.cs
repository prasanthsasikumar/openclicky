//
//  CustomDictationKey.cs
//  OpenClicky (Windows port of Dictation/CustomDictationKey.swift)
//
//  A dictation key the person recorded ("Record a key…" in Settings → Dictation), for keyboards whose
//  keys never reach the usual choices. Only keys that don't type anything can be recorded: F1–F24 and
//  Insert, Home, End, Page Up, Page Down, Pause, Scroll Lock. The right-hand modifiers that could
//  dictate are the presets already (pressing one while recording picks it). A recorded key is never a
//  modifier, and the keyboard hook swallows it while it is the dictation key, so it never also does
//  its usual job. The hook's swallow table is indexed by virtual key, so a recorded Home also swallows
//  the number pad's Home (Num Lock off): the Settings hint says so.
//

using OpenClicky.Core.Localization;

namespace OpenClicky.Core.Shortcuts;

/// <param name="VirtualKey">The Win32 virtual-key code the low-level hook reports.</param>
/// <param name="IsModifier">Always false for a key that can be recorded on Windows (the modifiers are presets);
/// kept so the model reads like the Mac's.</param>
/// <param name="Label">What the picker, the hint pill and the keyboard sketch call it ("F13", "Home").</param>
public sealed record CustomDictationKey(int VirtualKey, bool IsModifier, string Label)
{
    private static volatile CustomDictationKey? current;

    /// <summary>The recorded key <see cref="DictationHotkey.Custom"/> stands for. DictationSettings keeps it in
    /// step with what is stored; the hook's dispatch thread reads it.</summary>
    public static CustomDictationKey? Current
    {
        get => current;
        set => current = value;
    }

    /// <summary>The number pad has a key with the same virtual key when Num Lock is off (Home, End…), which the
    /// hook can't tell apart: it dictates too.</summary>
    public bool HasKeypadTwin => VirtualKey is VK.Insert or VK.Home or VK.End or VK.PageUp or VK.PageDown;

    /// <summary>The recordable key with this virtual key, or null when it can't be the dictation key.</summary>
    public static CustomDictationKey? FromVirtualKey(int virtualKey) =>
        Allowed.TryGetValue(virtualKey, out var label) ? new CustomDictationKey(virtualKey, IsModifier: false, label) : null;

    /// <summary>What pressing this key while recording means.</summary>
    public static CustomDictationKeyChoice Choice(int virtualKey)
    {
        foreach (var preset in DictationHotkeys.AllCases)
        {
            if (preset.VirtualKey() == virtualKey) return new CustomDictationKeyChoice.Preset(preset);
        }
        if (TalkShortcut.Current?.VirtualKey == virtualKey) return new CustomDictationKeyChoice.Refused(TalkKeyReason);
        if (FromVirtualKey(virtualKey) is { } key) return new CustomDictationKeyChoice.Key(key);
        return new CustomDictationKeyChoice.Refused(ReasonRefused(virtualKey));
    }

    public static string TypingKeyReason => L.T("That key types or moves the cursor, so it can't be the dictation key. Try an F-key or a key like Home or Page Up.");

    public static string OtherKeyReason => L.T("That key can't be the dictation key. Try an F-key or a key like Home or Page Up.");

    public const string TalkKeyReason = "That key already talks to Clicky, so it can't be the dictation key too.";

    private static string ReasonRefused(int virtualKey) => virtualKey switch
    {
        VK.Escape => L.T("Esc stops dictation, so it can't start it too."),
        VirtualKeys.LeftWindows or VirtualKeys.RightWindows when TalkShortcut.Current is null => L.T("The Windows key is half of talking to Clicky (Ctrl + Win), so it can't be the dictation key."),
        VirtualKeys.LeftAlt => L.T("Left Alt is in too many shortcuts (Alt+Tab, Alt+F4) to be the dictation key. Right Alt is one of the built-in choices."),
        VirtualKeys.LeftShift => L.T("Left Shift is held for capitals while typing, so it can't be the dictation key. Right Shift works."),
        _ when IsTypingKey(virtualKey) => TypingKeyReason,
        _ => OtherKeyReason,
    };

    /// <summary>Letters, digits, punctuation, space, Enter, Tab, Backspace, Delete, the arrows and the number pad.</summary>
    private static bool IsTypingKey(int virtualKey) => virtualKey is
        (>= 0x30 and <= 0x39) or (>= 0x41 and <= 0x5A) or (>= 0x60 and <= 0x6F)
        or (>= 0xBA and <= 0xC0) or (>= 0xDB and <= 0xDF) or 0xE2
        or VK.Space or VK.Return or VK.Tab or VK.Back or VK.Delete or (>= VK.Left and <= VK.Down);

    /// <summary>Every key that can be recorded, with its label.</summary>
    public static readonly IReadOnlyDictionary<int, string> Allowed = BuildAllowed();

    private static Dictionary<int, string> BuildAllowed()
    {
        var keys = new Dictionary<int, string>
        {
            [VK.Insert] = "Insert", [VK.Home] = "Home", [VK.End] = "End",
            [VK.PageUp] = "Page Up", [VK.PageDown] = "Page Down", [VK.Pause] = "Pause", [VK.ScrollLock] = "Scroll Lock",
        };
        for (var number = 1; number <= 24; number++) keys[VK.F1 + number - 1] = $"F{number}";
        return keys;
    }

    /// <summary>The virtual-key codes this file names (winuser.h).</summary>
    private static class VK
    {
        public const int Back = 0x08, Tab = 0x09, Return = 0x0D, Pause = 0x13, Escape = 0x1B, Space = 0x20;
        public const int PageUp = 0x21, PageDown = 0x22, End = 0x23, Home = 0x24, Left = 0x25, Down = 0x28;
        public const int Insert = 0x2D, Delete = 0x2E, F1 = 0x70, ScrollLock = 0x91;
    }
}

/// <summary>What a key pressed while recording means.</summary>
public abstract record CustomDictationKeyChoice
{
    private CustomDictationKeyChoice() { }

    /// <summary>A key that can be recorded.</summary>
    public sealed record Key(CustomDictationKey Value) : CustomDictationKeyChoice;

    /// <summary>One of the built-in choices: pick that instead of a recorded copy of it.</summary>
    public sealed record Preset(DictationHotkey Value) : CustomDictationKeyChoice;

    public sealed record Refused(string Reason) : CustomDictationKeyChoice;
}

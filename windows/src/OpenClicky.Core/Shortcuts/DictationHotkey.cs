//
//  DictationHotkey.cs
//  OpenClicky (Windows port of Dictation/DictationHotkey.swift)
//
//  The one key that is held (or tapped) to dictate anywhere. A single key, because it has to work
//  on top of whatever app is in front without being a shortcut that app already has. The Mac uses
//  fn by default; fn is invisible to Windows, so here it is Right Ctrl by default (the left Ctrl is
//  the copy-and-paste hand), with Left Ctrl, Right Alt, Right Shift and Caps Lock as alternatives, or a
//  key the person recorded (Custom: CustomDictationKey.Current, an F-key or Home-style key).
//

using OpenClicky.Core.Localization;

namespace OpenClicky.Core.Shortcuts;

public enum DictationHotkey
{
    RightControl,
    LeftControl,
    RightAlt,
    RightShift,
    CapsLock,
    /// <summary>A recorded key (<see cref="CustomDictationKey.Current"/>). Not in <see cref="DictationHotkeys.AllCases"/>.</summary>
    Custom,
}

/// <summary>The physical modifier keys as the low-level keyboard hook tells them apart (left and right
/// sides are different virtual-key codes). <see cref="CapsLock"/> means the key is physically held,
/// not the caps-lock toggle state.</summary>
[Flags]
public enum PhysicalModifiers
{
    None = 0,
    LeftControl = 1 << 0,
    RightControl = 1 << 1,
    LeftWindows = 1 << 2,
    RightWindows = 1 << 3,
    LeftAlt = 1 << 4,
    RightAlt = 1 << 5,
    LeftShift = 1 << 6,
    RightShift = 1 << 7,
    CapsLock = 1 << 8,
}

/// <summary>The modifiers with the sides folded together, as the shortcuts read them (the Mac's
/// <c>NSEvent.ModifierFlags</c> subset: ⌃ → Control, ⌥ → Windows, ⌘ → Alt, fn → CapsLock).</summary>
[Flags]
public enum CompanionModifiers
{
    None = 0,
    Control = 1 << 0,
    Windows = 1 << 1,
    Alt = 1 << 2,
    Shift = 1 << 3,
    CapsLock = 1 << 4,
}

/// <summary>Win32 virtual-key codes the shortcuts care about (as the WH_KEYBOARD_LL hook reports them).</summary>
public static class VirtualKeys
{
    public const int Escape = 0x1B;
    public const int CapsLock = 0x14;
    public const int LeftShift = 0xA0;
    public const int RightShift = 0xA1;
    public const int LeftControl = 0xA2;
    public const int RightControl = 0xA3;
    public const int LeftAlt = 0xA4; // VK_LMENU
    public const int RightAlt = 0xA5; // VK_RMENU
    public const int LeftWindows = 0x5B;
    public const int RightWindows = 0x5C;

    /// <summary>The side-specific modifier a modifier key's virtual-key code stands for, or None.</summary>
    public static PhysicalModifiers ModifierFor(int virtualKey) => virtualKey switch
    {
        LeftControl => PhysicalModifiers.LeftControl,
        RightControl => PhysicalModifiers.RightControl,
        LeftWindows => PhysicalModifiers.LeftWindows,
        RightWindows => PhysicalModifiers.RightWindows,
        LeftAlt => PhysicalModifiers.LeftAlt,
        RightAlt => PhysicalModifiers.RightAlt,
        LeftShift => PhysicalModifiers.LeftShift,
        RightShift => PhysicalModifiers.RightShift,
        CapsLock => PhysicalModifiers.CapsLock,
        _ => PhysicalModifiers.None,
    };
}

public static class DictationHotkeys
{
    /// <summary>The built-in choices (not <see cref="DictationHotkey.Custom"/>).</summary>
    public static readonly IReadOnlyList<DictationHotkey> AllCases =
        new[] { DictationHotkey.RightControl, DictationHotkey.LeftControl, DictationHotkey.RightAlt, DictationHotkey.RightShift, DictationHotkey.CapsLock };

    public const DictationHotkey Default = DictationHotkey.RightControl;

    /// <summary>The value stored in preferences (same idea as the Swift enum's raw value).</summary>
    public static string RawValue(this DictationHotkey hotkey) => hotkey switch
    {
        DictationHotkey.RightControl => "rightControl",
        DictationHotkey.LeftControl => "leftControl",
        DictationHotkey.RightAlt => "rightAlt",
        DictationHotkey.RightShift => "rightShift",
        DictationHotkey.CapsLock => "capsLock",
        DictationHotkey.Custom => "custom",
        _ => "rightControl",
    };

    /// <summary>Reads a stored raw value. Anything unknown — including the Mac-only values "fn",
    /// "rightOption" and "rightCommand" from a shared or migrated preference — falls back to Right Ctrl,
    /// as the Mac falls back to fn. "custom" needs the recorded key too: DictationSettings.LoadDictationKey reads both.</summary>
    public static DictationHotkey FromRawValue(string? rawValue)
    {
        foreach (var hotkey in AllCases)
        {
            if (hotkey.RawValue() == rawValue) return hotkey;
        }
        return Default;
    }

    /// <summary>The virtual-key code the hook reports when this physical key moves.</summary>
    public static int VirtualKey(this DictationHotkey hotkey) => hotkey switch
    {
        DictationHotkey.RightControl => VirtualKeys.RightControl,
        DictationHotkey.LeftControl => VirtualKeys.LeftControl,
        DictationHotkey.RightAlt => VirtualKeys.RightAlt,
        DictationHotkey.RightShift => VirtualKeys.RightShift,
        DictationHotkey.CapsLock => VirtualKeys.CapsLock,
        DictationHotkey.Custom => CustomDictationKey.Current?.VirtualKey ?? -1,
        _ => VirtualKeys.RightControl,
    };

    /// <summary>The (sides folded) modifier this key sets while it is down.</summary>
    public static CompanionModifiers ModifierFlag(this DictationHotkey hotkey) => hotkey switch
    {
        DictationHotkey.RightControl => CompanionModifiers.Control,
        DictationHotkey.LeftControl => CompanionModifiers.Control,
        DictationHotkey.RightAlt => CompanionModifiers.Alt,
        DictationHotkey.RightShift => CompanionModifiers.Shift,
        DictationHotkey.CapsLock => CompanionModifiers.CapsLock,
        DictationHotkey.Custom => CompanionModifiers.None,
        _ => CompanionModifiers.Control,
    };

    /// <summary>The key's own side bit, and the same modifier on the left (the Mac's device bits).
    /// Caps Lock has no twin, like fn.</summary>
    public static (PhysicalModifiers Own, PhysicalModifiers Twin) SideBits(this DictationHotkey hotkey) => hotkey switch
    {
        DictationHotkey.RightControl => (PhysicalModifiers.RightControl, PhysicalModifiers.LeftControl),
        DictationHotkey.LeftControl => (PhysicalModifiers.LeftControl, PhysicalModifiers.RightControl),
        DictationHotkey.RightAlt => (PhysicalModifiers.RightAlt, PhysicalModifiers.LeftAlt),
        DictationHotkey.RightShift => (PhysicalModifiers.RightShift, PhysicalModifiers.LeftShift),
        DictationHotkey.CapsLock => (PhysicalModifiers.CapsLock, PhysicalModifiers.None),
        DictationHotkey.Custom => (PhysicalModifiers.None, PhysicalModifiers.None),
        _ => (PhysicalModifiers.RightControl, PhysicalModifiers.LeftControl),
    };

    /// <summary>What the settings page and the hint pill call it.</summary>
    public static string KeycapLabel(this DictationHotkey hotkey) => hotkey switch
    {
        DictationHotkey.RightControl => "right Ctrl",
        DictationHotkey.LeftControl => "left Ctrl",
        DictationHotkey.RightAlt => "right Alt",
        DictationHotkey.RightShift => "right Shift",
        DictationHotkey.CapsLock => "Caps Lock",
        DictationHotkey.Custom => CustomDictationKey.Current?.Label ?? "right Ctrl",
        _ => "right Ctrl",
    };

    public static string DisplayName(this DictationHotkey hotkey) => hotkey switch
    {
        DictationHotkey.RightControl => L.T("right control"),
        DictationHotkey.LeftControl => L.T("left control"),
        DictationHotkey.RightAlt => L.T("right alt"),
        DictationHotkey.RightShift => L.T("right shift"),
        DictationHotkey.CapsLock => L.T("caps lock"),
        DictationHotkey.Custom => CustomDictationKey.Current?.Label ?? L.T("right control"),
        _ => L.T("right control"),
    };

    /// <summary>Talk's keycaps: the ones picked in Settings (<see cref="TalkShortcut.Current"/>), or Ctrl + Win. A Ctrl
    /// dictating is talk's Ctrl too, so it is named by its side; with any other dictation key either Ctrl works (many
    /// laptops have no right Ctrl at all).</summary>
    public static IReadOnlyList<string> TalkKeycapLabels(this DictationHotkey hotkey) => TalkShortcut.Current?.KeycapLabels ?? hotkey switch
    {
        DictationHotkey.RightControl => new[] { "R Ctrl", "Win" },
        DictationHotkey.LeftControl => new[] { "L Ctrl", "Win" },
        _ => new[] { "Ctrl", "Win" },
    };

    /// <summary>Talk's keys written out ("right ctrl + windows").</summary>
    public static string TalkKeysText(this DictationHotkey hotkey) => TalkShortcut.Current?.Text ?? hotkey switch
    {
        DictationHotkey.RightControl => "right ctrl + windows",
        DictationHotkey.LeftControl => "left ctrl + windows",
        _ => "ctrl + windows",
    };

    /// <summary>Talk's keys as the voice says them ("right control and the windows key").</summary>
    public static string TalkKeysSpoken(this DictationHotkey hotkey) => TalkShortcut.Current?.Spoken ?? hotkey switch
    {
        DictationHotkey.RightControl => "right control and the windows key",
        DictationHotkey.LeftControl => "left control and the windows key",
        _ => "control and the windows key",
    };

    /// <summary>Whether a modifier event with this virtual key and this modifier state means the key
    /// went down; null when it was another key. A recorded key is no modifier: the recogniser follows its own
    /// key downs and ups.</summary>
    public static bool? IsDown(this DictationHotkey hotkey, int virtualKey, PhysicalModifiers modifiers)
    {
        if (hotkey == DictationHotkey.Custom) return null;
        if (virtualKey != hotkey.VirtualKey()) return null;
        return (modifiers & hotkey.SideBits().Own) != 0;
    }
}

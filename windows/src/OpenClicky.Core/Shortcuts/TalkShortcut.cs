//
//  TalkShortcut.cs
//  OpenClicky (Windows only)
//
//  The keys the person picked to hold while they talk to Clicky (Settings → Clicky → "Talk to Clicky"), in place
//  of the built-in Ctrl + Win: two or more modifier keys held together (L Ctrl + L Alt), or one key that types
//  nothing (F9, Pause: the keys that can also be recorded to dictate). Ctrl, Alt, Shift or Win alone is part of
//  too many shortcuts, and a letter would talk while typing, so neither can be picked.
//
//  The sides are kept as pressed: AltGr reports left Ctrl + right Alt, which must not be left Ctrl + left Alt.
//  No TalkShortcut at all (null) is Ctrl + Win, which follows the dictation key (DictationHotkeys.TalkKeycapLabels).
//

namespace OpenClicky.Core.Shortcuts;

public sealed record TalkShortcut
{
    private static volatile TalkShortcut? current;

    /// <summary>The picked keys as every text and keycap names them; null is Ctrl + Win. DictationSettings keeps it
    /// in step with what is stored, as it does CustomDictationKey.Current.</summary>
    public static TalkShortcut? Current
    {
        get => current;
        set => current = value;
    }

    private sealed record Part(PhysicalModifiers Modifier, string RawValue, string Keycap, string Text, string Spoken);

    /// <summary>The modifiers that can be held to talk, in the order they are written. Caps Lock isn't one: it toggles.</summary>
    private static readonly Part[] Parts =
    [
        new(PhysicalModifiers.LeftControl, "leftControl", "L Ctrl", "left ctrl", "left control"),
        new(PhysicalModifiers.RightControl, "rightControl", "R Ctrl", "right ctrl", "right control"),
        new(PhysicalModifiers.LeftWindows, "leftWindows", "Win", "windows", "the windows key"),
        new(PhysicalModifiers.RightWindows, "rightWindows", "R Win", "right windows", "the right windows key"),
        new(PhysicalModifiers.LeftAlt, "leftAlt", "L Alt", "left alt", "left alt"),
        new(PhysicalModifiers.RightAlt, "rightAlt", "R Alt", "right alt", "right alt"),
        new(PhysicalModifiers.LeftShift, "leftShift", "L Shift", "left shift", "left shift"),
        new(PhysicalModifiers.RightShift, "rightShift", "R Shift", "right shift", "right shift"),
    ];

    /// <summary>The modifiers held together; None when it is one key.</summary>
    public PhysicalModifiers Modifiers { get; }

    /// <summary>The one key held (F9); 0 when it is modifiers.</summary>
    public int VirtualKey { get; }

    private TalkShortcut(PhysicalModifiers modifiers, int virtualKey)
    {
        Modifiers = modifiers;
        VirtualKey = virtualKey;
    }

    /// <summary>The modifiers held together, or null when they can't be the shortcut (fewer than two, or Caps Lock).</summary>
    public static TalkShortcut? FromModifiers(PhysicalModifiers modifiers) =>
        Parts.Count(part => modifiers.HasFlag(part.Modifier)) >= 2 && !modifiers.HasFlag(PhysicalModifiers.CapsLock)
            ? new TalkShortcut(modifiers, 0) : null;

    /// <summary>One key that types nothing, or null when this one can't be the shortcut.</summary>
    public static TalkShortcut? FromVirtualKey(int virtualKey) =>
        CustomDictationKey.Allowed.ContainsKey(virtualKey) ? new TalkShortcut(PhysicalModifiers.None, virtualKey) : null;

    private IEnumerable<Part> HeldParts => Parts.Where(part => Modifiers.HasFlag(part.Modifier));

    private string KeyLabel => CustomDictationKey.Allowed[VirtualKey];

    /// <summary>What is stored: "leftControl+leftAlt", or the key's label ("F9").</summary>
    public string RawValue => VirtualKey != 0 ? KeyLabel : string.Join("+", HeldParts.Select(part => part.RawValue));

    /// <summary>Reads a stored value; anything unknown is null (Ctrl + Win).</summary>
    public static TalkShortcut? FromRawValue(string? rawValue)
    {
        if (string.IsNullOrEmpty(rawValue)) return null;
        foreach (var (virtualKey, label) in CustomDictationKey.Allowed)
        {
            if (label == rawValue) return FromVirtualKey(virtualKey);
        }
        var modifiers = PhysicalModifiers.None;
        foreach (var name in rawValue.Split('+'))
        {
            if (Parts.FirstOrDefault(part => part.RawValue == name) is not { } known) return null;
            modifiers |= known.Modifier;
        }
        return FromModifiers(modifiers);
    }

    /// <summary>One label per keycap ("L Ctrl", "L Alt").</summary>
    public IReadOnlyList<string> KeycapLabels => VirtualKey != 0 ? [KeyLabel] : [.. HeldParts.Select(part => part.Keycap)];

    /// <summary>Written out ("left ctrl + left alt").</summary>
    public string Text => VirtualKey != 0 ? KeyLabel : string.Join(" + ", HeldParts.Select(part => part.Text));

    /// <summary>As the voice says it ("left control and left alt").</summary>
    public string Spoken => VirtualKey != 0 ? KeyLabel : string.Join(" and ", HeldParts.Select(part => part.Spoken));
}

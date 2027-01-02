//
//  RecordTalkShortcutModel.cs
//  OpenClicky (Windows only)
//
//  "Change…" beside "Talk to Clicky" in Settings: takes the next keys from the keyboard hook, as
//  RecordDictationKeyModel does for the dictation key. Modifiers are held together and picked when the first is
//  let go; a key that types nothing (F9) is picked as it goes down. The page runs the timer and calls TimedOut.
//

namespace OpenClicky.Core.Shortcuts;

public sealed class RecordTalkShortcutModel
{
    public const string Prompt = "Hold the keys you want to talk with, like Ctrl + Alt, then let go. One F-key works too. Esc cancels.";
    public const string OneModifierReason = "One key like Ctrl or Alt is part of too many shortcuts. Hold two together, or press an F-key.";
    public const string OtherKeyReason = "That key can't be used to talk. Hold two of Ctrl, Alt, Shift and Win together, or press an F-key.";
    public const string DictationKeyReason = "That key already dictates, so it can't talk to Clicky too.";

    private PhysicalModifiers held;

    public bool IsRecording { get; private set; }
    public string Message { get; private set; } = Prompt;

    /// <summary>Recording started, ended, or the message changed.</summary>
    public event Action? Changed;

    /// <summary>The keys recording ended on.</summary>
    public event Action<TalkShortcut>? Chosen;

    public void Begin()
    {
        IsRecording = true;
        held = PhysicalModifiers.None;
        Say(Prompt);
    }

    public void Cancel()
    {
        if (!IsRecording) return;
        IsRecording = false;
        Say(Prompt);
    }

    /// <summary>One key going down or up, from the hook.</summary>
    /// <param name="dictationKey">The key that dictates, which can't talk as well.</param>
    public void Received(int virtualKey, bool isDown, DictationHotkey dictationKey)
    {
        if (!IsRecording) return;
        var modifier = VirtualKeys.ModifierFor(virtualKey);
        if (modifier is PhysicalModifiers.None or PhysicalModifiers.CapsLock)
        {
            if (!isDown) return;
            if (virtualKey == VirtualKeys.Escape) Cancel();
            else if (virtualKey == dictationKey.VirtualKey()) Say(DictationKeyReason);
            else if (held == PhysicalModifiers.None && TalkShortcut.FromVirtualKey(virtualKey) is { } key) Choose(key);
            else Say(OtherKeyReason);
            return;
        }
        if (isDown)
        {
            held |= modifier;
            Say(TalkShortcut.FromModifiers(held) is { } soFar ? $"{string.Join(" + ", soFar.KeycapLabels)}. Let go to use it." : Prompt);
            return;
        }
        // A key that was already down when recording started.
        if (!held.HasFlag(modifier)) return;
        if (TalkShortcut.FromModifiers(held) is { } chosen)
        {
            Choose(chosen);
            return;
        }
        held &= ~modifier;
        Say(OneModifierReason);
    }

    public void TimedOut()
    {
        if (IsRecording) Say(RecordDictationKeyModel.NothingCameThrough);
    }

    private void Choose(TalkShortcut shortcut)
    {
        IsRecording = false;
        Say(Prompt);
        Chosen?.Invoke(shortcut);
    }

    private void Say(string message)
    {
        Message = message;
        Changed?.Invoke();
    }
}

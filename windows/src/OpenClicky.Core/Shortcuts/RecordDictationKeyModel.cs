//
//  RecordDictationKeyModel.cs
//  OpenClicky (Windows port of Dictation/RecordDictationKeyModel.swift)
//
//  "Record a key…" in Settings → Dictation: takes the next key from the keyboard hook (so keys that
//  never reach a window still record), refuses keys that type, picks a preset when the key is one,
//  and says so when nothing has arrived after 10 s. The page runs the timer and calls TimedOut.
//

using OpenClicky.Core.Localization;

namespace OpenClicky.Core.Shortcuts;

public sealed class RecordDictationKeyModel
{
    public static string Prompt => L.T("Press the key you want to hold to dictate. Esc cancels.");
    public static string NothingCameThrough => L.T("Nothing came through from your keyboard. Some keyboards keep fn and media keys to themselves; try an F-key or a key on the right of the space bar.");
    public static readonly TimeSpan Timeout = TimeSpan.FromSeconds(10);

    public bool IsRecording { get; private set; }
    public string Message { get; private set; } = Prompt;

    /// <summary>Recording started, ended, or the message changed.</summary>
    public event Action? Changed;

    /// <summary>The key recording ended on (a recorded key or a preset).</summary>
    public event Action<CustomDictationKeyChoice>? Chosen;

    public void Begin()
    {
        IsRecording = true;
        Message = Prompt;
        Changed?.Invoke();
    }

    public void Cancel()
    {
        if (!IsRecording) return;
        IsRecording = false;
        Message = Prompt;
        Changed?.Invoke();
    }

    /// <summary>One key down from the hook. Returns the choice recording ended on, or null while it keeps
    /// listening (a refused key), when Esc cancelled, or when not recording.</summary>
    public CustomDictationKeyChoice? Received(int virtualKey)
    {
        if (!IsRecording) return null;
        if (virtualKey == VirtualKeys.Escape)
        {
            Cancel();
            return null;
        }
        var choice = CustomDictationKey.Choice(virtualKey);
        if (choice is CustomDictationKeyChoice.Refused refused)
        {
            Message = refused.Reason;
            Changed?.Invoke();
            return null;
        }
        IsRecording = false;
        Message = Prompt;
        Changed?.Invoke();
        Chosen?.Invoke(choice);
        return choice;
    }

    public void TimedOut()
    {
        if (!IsRecording) return;
        Message = NothingCameThrough;
        Changed?.Invoke();
    }
}

// The keys held to talk to Clicky, picked in Settings: which can be picked, how they are recorded, stored and named,
// and what the recogniser makes of them. No Mac counterpart.

using OpenClicky.Core.Companion;
using OpenClicky.Core.Configuration;
using OpenClicky.Core.Dictation;
using OpenClicky.Core.Settings;
using OpenClicky.Core.Shortcuts;
using OpenClicky.Core.Speech;
using static OpenClicky.Core.Shortcuts.CompanionShortcutEvent;

namespace OpenClicky.Core.Tests.Shortcuts;

public class TalkShortcutTests
{
    private const PhysicalModifiers LCtrl = PhysicalModifiers.LeftControl;
    private const PhysicalModifiers RCtrl = PhysicalModifiers.RightControl;
    private const PhysicalModifiers LAlt = PhysicalModifiers.LeftAlt;
    private const PhysicalModifiers RAlt = PhysicalModifiers.RightAlt;
    private const PhysicalModifiers LWin = PhysicalModifiers.LeftWindows;
    private const PhysicalModifiers None = PhysicalModifiers.None;
    private const int F9 = 0x78;

    private static readonly TalkShortcut CtrlAlt = TalkShortcut.FromModifiers(LCtrl | LAlt)!;

    /// <summary>Presses and releases keys on one recogniser, 0.5 s apart (holds, not taps) unless told otherwise.</summary>
    private sealed class Keyboard(DictationHotkey dictationKey, TalkShortcut? talk)
    {
        public CompanionShortcutRecognizer Recognizer { get; } = new(dictationKey) { TalkShortcut = talk };
        private PhysicalModifiers held;
        private double now;

        public CompanionShortcutEvent[] Down(int virtualKey, double after = 0.5) => Move(virtualKey, true, after);
        public CompanionShortcutEvent[] Up(int virtualKey, double after = 0.5) => Move(virtualKey, false, after);

        private CompanionShortcutEvent[] Move(int virtualKey, bool isDown, double after)
        {
            now += after;
            var modifier = VirtualKeys.ModifierFor(virtualKey);
            held = isDown ? held | modifier : held & ~modifier;
            return [.. Recognizer.Handle(new ShortcutKeyEvent(virtualKey, isDown, held, now))];
        }
    }

    [Fact]
    public void TwoModifiersOrOneKeyThatTypesNothingCanBePicked()
    {
        Assert.NotNull(TalkShortcut.FromModifiers(LCtrl | LAlt));
        Assert.NotNull(TalkShortcut.FromVirtualKey(F9));
        Assert.Null(TalkShortcut.FromModifiers(None));
        Assert.Null(TalkShortcut.FromModifiers(LCtrl));
        Assert.Null(TalkShortcut.FromModifiers(LCtrl | LAlt | PhysicalModifiers.CapsLock));
        Assert.Null(TalkShortcut.FromVirtualKey('A'));
    }

    [Theory]
    [InlineData(LCtrl | LAlt, "leftControl+leftAlt")]
    [InlineData(RCtrl | LWin, "rightControl+leftWindows")]
    [InlineData(LCtrl | RAlt | PhysicalModifiers.RightShift, "leftControl+rightAlt+rightShift")]
    public void PickedModifiersAreStoredAndReadBack(PhysicalModifiers modifiers, string rawValue)
    {
        var shortcut = TalkShortcut.FromModifiers(modifiers)!;
        Assert.Equal(rawValue, shortcut.RawValue);
        Assert.Equal(shortcut, TalkShortcut.FromRawValue(rawValue));
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("leftControl")]
    [InlineData("leftControl+fn")]
    [InlineData("A")]
    public void AnUnknownStoredValueIsCtrlWin(string? rawValue) => Assert.Null(TalkShortcut.FromRawValue(rawValue));

    [Fact]
    public void OneKeyIsStoredByItsLabel()
    {
        Assert.Equal("F9", TalkShortcut.FromVirtualKey(F9)!.RawValue);
        Assert.Equal(TalkShortcut.FromVirtualKey(F9), TalkShortcut.FromRawValue("F9"));
    }

    // MARK: - the recogniser

    [Fact]
    public void ThePickedModifiersTalkAndCtrlWinNoLongerDoes()
    {
        var keyboard = new Keyboard(DictationHotkey.RightControl, CtrlAlt);
        Assert.Empty(keyboard.Down(VirtualKeys.LeftControl));
        Assert.Equal([TalkPressed], keyboard.Down(VirtualKeys.LeftAlt));
        Assert.Equal([TalkReleased], keyboard.Up(VirtualKeys.LeftControl));
        Assert.Empty(keyboard.Up(VirtualKeys.LeftAlt));

        Assert.Empty(keyboard.Down(VirtualKeys.LeftControl));
        Assert.Empty(keyboard.Down(VirtualKeys.LeftWindows));
        Assert.Empty(keyboard.Up(VirtualKeys.LeftWindows));
        Assert.Empty(keyboard.Up(VirtualKeys.LeftControl));
    }

    [Fact]
    public void ADictationKeyThatIsOneOfThemGivesWayToTalk()
    {
        var keyboard = new Keyboard(DictationHotkey.LeftControl, CtrlAlt);
        Assert.Equal([DictationPressed], keyboard.Down(VirtualKeys.LeftControl));
        // The take is thrown away as a shortcut before the question opens the microphone.
        Assert.Equal([DictationReleased(wasTap: false, keyWasPressedDuringHold: true), TalkPressed], keyboard.Down(VirtualKeys.LeftAlt, after: 0.1));
        Assert.Equal([TalkReleased], keyboard.Up(VirtualKeys.LeftAlt));
        Assert.Empty(keyboard.Up(VirtualKeys.LeftControl));
        // And it dictates again on the next press.
        Assert.Equal([DictationPressed], keyboard.Down(VirtualKeys.LeftControl));
        Assert.Equal([DictationReleased(wasTap: false)], keyboard.Up(VirtualKeys.LeftControl));
    }

    [Fact]
    public void AltThenTheDictationCtrlTalksWithoutATake()
    {
        var keyboard = new Keyboard(DictationHotkey.LeftControl, CtrlAlt);
        Assert.Empty(keyboard.Down(VirtualKeys.LeftAlt));
        Assert.Equal([TalkPressed], keyboard.Down(VirtualKeys.LeftControl));
        Assert.Equal([TalkReleased], keyboard.Up(VirtualKeys.LeftControl));
        Assert.Empty(keyboard.Up(VirtualKeys.LeftAlt));
    }

    [Fact]
    public void AltGrIsNotLeftCtrlAndLeftAlt()
    {
        // AltGr reports a left Ctrl nobody pressed, then right Alt.
        var keyboard = new Keyboard(DictationHotkey.RightControl, CtrlAlt);
        Assert.Empty(keyboard.Down(VirtualKeys.LeftControl));
        Assert.Empty(keyboard.Down(VirtualKeys.RightAlt, after: 0));
        Assert.Empty(keyboard.Up(VirtualKeys.LeftControl));
        Assert.Empty(keyboard.Up(VirtualKeys.RightAlt, after: 0));
    }

    [Fact]
    public void ADictationKeyThatIsNotOneOfThemKeepsItsTake()
    {
        var keyboard = new Keyboard(DictationHotkey.RightShift, CtrlAlt);
        Assert.Equal([DictationPressed], keyboard.Down(VirtualKeys.RightShift));
        Assert.Equal([DictationEditModifierJoined], keyboard.Down(VirtualKeys.LeftControl));
        Assert.Empty(keyboard.Down(VirtualKeys.LeftAlt));
        Assert.Equal([DictationReleased(wasTap: false)], keyboard.Up(VirtualKeys.RightShift));
        // Still held back: one gesture never opens a take and a question.
        Assert.False(keyboard.Recognizer.IsTalkHeld);
        Assert.Empty(keyboard.Up(VirtualKeys.LeftAlt));
        Assert.Equal([TalkPressed], keyboard.Down(VirtualKeys.LeftAlt));
    }

    [Fact]
    public void OneKeyTalksWhileItIsHeldAndItsRepeatsChangeNothing()
    {
        var keyboard = new Keyboard(DictationHotkey.LeftControl, TalkShortcut.FromVirtualKey(F9));
        Assert.Equal([TalkPressed], keyboard.Down(F9));
        Assert.Empty(keyboard.Down(F9, after: 0.03));
        Assert.Empty(keyboard.Down(F9, after: 0.03));
        Assert.Equal([TalkReleased], keyboard.Up(F9));
        Assert.Equal([DictationPressed], keyboard.Down(VirtualKeys.LeftControl));
    }

    [Fact]
    public void TheComposerStillOpensOnTwoCtrlTapsButNotOnTwoQuickQuestions()
    {
        var keyboard = new Keyboard(DictationHotkey.RightAlt, TalkShortcut.FromModifiers(LCtrl | RCtrl));
        keyboard.Down(VirtualKeys.LeftControl);
        keyboard.Up(VirtualKeys.LeftControl, after: 0.1);
        keyboard.Down(VirtualKeys.LeftControl, after: 0.1);
        Assert.Equal([TextComposerRequested], keyboard.Up(VirtualKeys.LeftControl, after: 0.1));

        for (var press = 0; press < 2; press++)
        {
            Assert.Empty(keyboard.Down(VirtualKeys.LeftControl, after: 0.1));
            Assert.Equal([TalkPressed], keyboard.Down(VirtualKeys.RightControl, after: 0.02));
            Assert.Equal([TalkReleased], keyboard.Up(VirtualKeys.RightControl, after: 0.05));
            Assert.Empty(keyboard.Up(VirtualKeys.LeftControl, after: 0.02));
        }
    }

    [Fact]
    public void EscStillCancelsWhileThePickedKeysAreHeld()
    {
        var keyboard = new Keyboard(DictationHotkey.RightControl, CtrlAlt);
        keyboard.Down(VirtualKeys.LeftControl);
        keyboard.Down(VirtualKeys.LeftAlt);
        Assert.Equal([EscapePressed], keyboard.Down(VirtualKeys.Escape));
    }

    // MARK: - "Change…"

    private static (RecordTalkShortcutModel Model, List<TalkShortcut> Chosen) Recording()
    {
        var model = new RecordTalkShortcutModel();
        var chosen = new List<TalkShortcut>();
        model.Chosen += chosen.Add;
        model.Begin();
        return (model, chosen);
    }

    [Fact]
    public void TheKeysHeldTogetherArePickedWhenTheFirstIsLetGo()
    {
        var (model, chosen) = Recording();
        model.Received(VirtualKeys.LeftControl, true, DictationHotkey.LeftControl);
        Assert.Equal(RecordTalkShortcutModel.Prompt, model.Message);
        model.Received(VirtualKeys.LeftAlt, true, DictationHotkey.LeftControl);
        Assert.Equal("L Ctrl + L Alt. Let go to use it.", model.Message);
        Assert.Empty(chosen);
        model.Received(VirtualKeys.LeftControl, false, DictationHotkey.LeftControl);
        Assert.Equal([CtrlAlt], chosen);
        Assert.False(model.IsRecording);
        model.Received(VirtualKeys.LeftAlt, false, DictationHotkey.LeftControl);
        Assert.Single(chosen);
    }

    [Fact]
    public void OneModifierAloneExplainsAndKeepsListening()
    {
        var (model, chosen) = Recording();
        model.Received(VirtualKeys.LeftAlt, true, DictationHotkey.RightControl);
        model.Received(VirtualKeys.LeftAlt, false, DictationHotkey.RightControl);
        Assert.Equal(RecordTalkShortcutModel.OneModifierReason, model.Message);
        Assert.True(model.IsRecording);
        // One after the other is not together.
        model.Received(VirtualKeys.LeftControl, true, DictationHotkey.RightControl);
        model.Received(VirtualKeys.LeftControl, false, DictationHotkey.RightControl);
        Assert.Empty(chosen);
    }

    [Fact]
    public void AnFKeyIsPickedAsItGoesDownUnlessItDictates()
    {
        var (model, chosen) = Recording();
        model.Received(F9, true, DictationHotkey.RightControl);
        Assert.Equal([TalkShortcut.FromVirtualKey(F9)!], chosen);
    }

    [Fact]
    public void ATypingKeyExplainsAndEscCancels()
    {
        var (model, chosen) = Recording();
        // The Enter that pressed "Change…" comes up after recording started.
        model.Received(0x0D, false, DictationHotkey.RightControl);
        Assert.Equal(RecordTalkShortcutModel.Prompt, model.Message);
        model.Received('A', true, DictationHotkey.RightControl);
        Assert.Equal(RecordTalkShortcutModel.OtherKeyReason, model.Message);
        model.Received(VirtualKeys.Escape, true, DictationHotkey.RightControl);
        Assert.False(model.IsRecording);
        Assert.Empty(chosen);
    }
}

/// <summary>The tests that set <see cref="TalkShortcut.Current"/> or <see cref="CustomDictationKey.Current"/>: statics other
/// tests read, so nothing runs beside them.</summary>
[CollectionDefinition(Name, DisableParallelization = true)]
public sealed class TalkShortcutCurrentCollection
{
    public const string Name = "TalkShortcut.Current";
}

[Collection(TalkShortcutCurrentCollection.Name)]
public sealed class TalkShortcutCurrentTests : IDisposable
{
    private const int F9 = 0x78;
    private static readonly TalkShortcut CtrlAlt = TalkShortcut.FromRawValue("leftControl+leftAlt")!;

    public void Dispose()
    {
        TalkShortcut.Current = null;
        CustomDictationKey.Current = null;
    }

    [Fact]
    public void ThePickedKeysAreStoredAndLoadedAndCanGoBackToCtrlWin()
    {
        var preferences = Preferences.InMemory();
        var settings = new DictationSettings(preferences);
        Assert.Null(settings.TalkShortcut);
        settings.TalkShortcut = CtrlAlt;
        Assert.Equal("leftControl+leftAlt", preferences.GetString("keyboard.talkShortcut"));

        TalkShortcut.Current = null;
        Assert.Equal(CtrlAlt, new DictationSettings(preferences).TalkShortcut);
        Assert.Equal(CtrlAlt, TalkShortcut.Current);

        settings.TalkShortcut = null;
        Assert.False(preferences.Contains("keyboard.talkShortcut"));
        Assert.Null(TalkShortcut.Current);
        Assert.Equal(["L Ctrl", "Win"], DictationHotkey.LeftControl.TalkKeycapLabels());
    }

    [Fact]
    public void EveryTextNamesThePickedKeys()
    {
        TalkShortcut.Current = CtrlAlt;
        Assert.Equal(["L Ctrl", "L Alt"], SettingsCatalog.KeysFor("keyboard.talk", DictationHotkey.RightControl).Keys);
        Assert.Equal(["L Ctrl", "L Alt"], IslandTexts.ShortcutGrid(DictationHotkey.RightControl, false)[0].Keys);
        Assert.Contains("hold left ctrl + left alt and ask", IslandTexts.ExplainMessage(DictationHotkey.RightControl));
        Assert.Equal("left control and left alt", DictationHotkey.RightControl.TalkKeysSpoken());
        Assert.Equal("left ctrl + left alt", CompanionManager.TalkKeysCaption);
        TalkShortcut.Current = null;
        Assert.Equal("ctrl + win", CompanionManager.TalkKeysCaption);
    }

    [Fact]
    public void NoRecordingNamesThePickedKeysSoTheLineIsSaid()
    {
        TalkShortcut.Current = CtrlAlt;
        Assert.Equal("tour-talk-windows-custom.mp3", RecordedVoice.WindowsFileName(RecordedVoice.Line.TourTalk));
        TalkShortcut.Current = null;
        Assert.Equal("tour-talk-windows.mp3", RecordedVoice.WindowsFileName(RecordedVoice.Line.TourTalk));
    }

    [Fact]
    public void OneKeyCannotBothTalkAndDictate()
    {
        TalkShortcut.Current = TalkShortcut.FromVirtualKey(F9);
        Assert.Equal(new CustomDictationKeyChoice.Refused(CustomDictationKey.TalkKeyReason), CustomDictationKey.Choice(F9));

        CustomDictationKey.Current = CustomDictationKey.FromVirtualKey(F9);
        var model = new RecordTalkShortcutModel();
        model.Begin();
        model.Received(F9, true, DictationHotkey.Custom);
        Assert.Equal(RecordTalkShortcutModel.DictationKeyReason, model.Message);
        Assert.True(model.IsRecording);
    }
}

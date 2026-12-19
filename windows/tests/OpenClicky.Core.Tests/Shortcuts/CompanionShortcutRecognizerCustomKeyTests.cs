// Port of CompanionShortcutRecognizerCustomKeyTests.swift: a recorded dictation key (F13) arrives as key
// downs and ups, with auto-repeat, and must behave exactly like a modifier dictation key does.

using OpenClicky.Core.Shortcuts;
using static OpenClicky.Core.Shortcuts.CompanionShortcutEvent;

namespace OpenClicky.Core.Tests.Shortcuts;

[Collection(CustomDictationKeyCollection.Name)]
public class CompanionShortcutRecognizerCustomKeyTests
{
    private const int F13 = 0x7C;
    private const int AKey = 0x41;
    private const PhysicalModifiers None = PhysicalModifiers.None;
    private const PhysicalModifiers LCtrl = PhysicalModifiers.LeftControl;
    private const PhysicalModifiers RCtrl = PhysicalModifiers.RightControl;

    private static CompanionShortcutRecognizer Recognizer()
    {
        CustomDictationKey.Current = CustomDictationKey.FromVirtualKey(F13);
        return new CompanionShortcutRecognizer(DictationHotkey.Custom);
    }

    private static CompanionShortcutEvent[] Key(CompanionShortcutRecognizer recognizer, int virtualKey, bool isDown, double at, PhysicalModifiers modifiers = None) =>
        recognizer.Handle(new ShortcutKeyEvent(virtualKey, isDown, modifiers, at)).ToArray();

    [Fact]
    public void HoldingF13DictatesAndReleasingEnds()
    {
        var recognizer = Recognizer();
        Assert.Equal(new[] { DictationPressed }, Key(recognizer, F13, true, 0));
        Assert.True(recognizer.IsDictationKeyHeld);
        Assert.Equal(new[] { DictationReleased(wasTap: false) }, Key(recognizer, F13, false, 1.0));
    }

    [Fact]
    public void AutoRepeatIsOnePress()
    {
        var recognizer = Recognizer();
        Assert.Equal(new[] { DictationPressed }, Key(recognizer, F13, true, 0));
        Assert.Empty(Key(recognizer, F13, true, 0.5));
        Assert.Empty(Key(recognizer, F13, true, 0.6));
        Assert.Equal(new[] { DictationReleased(wasTap: false) }, Key(recognizer, F13, false, 1.0));
    }

    [Fact]
    public void ATapThenATapIsADoubleTapLikeRightControl()
    {
        var custom = Recognizer();
        var rightControl = new CompanionShortcutRecognizer(DictationHotkey.RightControl);
        var customEvents = new List<CompanionShortcutEvent>();
        var controlEvents = new List<CompanionShortcutEvent>();
        foreach (var (time, down) in new[] { (0.0, true), (0.1, false), (0.25, true), (0.3, false) })
        {
            customEvents.AddRange(Key(custom, F13, down, time));
            controlEvents.AddRange(Key(rightControl, VirtualKeys.RightControl, down, time, down ? RCtrl : None));
        }
        Assert.Equal(controlEvents, customEvents);
        Assert.Contains(DictationReleased(wasTap: true), customEvents);
        Assert.Contains(DictationDoubleTapped, customEvents);
    }

    [Fact]
    public void AnotherKeyDuringTheHoldIsReported()
    {
        var recognizer = Recognizer();
        Key(recognizer, F13, true, 0);
        Key(recognizer, AKey, true, 0.5);
        Key(recognizer, AKey, false, 0.55);
        Assert.Equal(new[] { DictationReleased(wasTap: false, keyWasPressedDuringHold: true) }, Key(recognizer, F13, false, 1.0));
    }

    [Fact]
    public void ControlJoiningMakesAnEdit()
    {
        var recognizer = Recognizer();
        Key(recognizer, F13, true, 0);
        Assert.Contains(DictationEditModifierJoined, Key(recognizer, VirtualKeys.LeftControl, true, 0.5, LCtrl));
    }

    [Fact]
    public void ControlHeldFirstIsAnEditPress()
    {
        var recognizer = Recognizer();
        Key(recognizer, VirtualKeys.LeftControl, true, 0, LCtrl);
        Assert.Equal(new[] { DictationEditPressed }, Key(recognizer, F13, true, 0.1, LCtrl));
    }

    [Fact]
    public void EscapeStillStops()
    {
        var recognizer = Recognizer();
        Key(recognizer, F13, true, 0);
        Assert.Contains(EscapePressed, Key(recognizer, VirtualKeys.Escape, true, 0.5));
    }

    [Fact]
    public void F13IsAnOrdinaryKeyWhenAPresetDictates()
    {
        CustomDictationKey.Current = CustomDictationKey.FromVirtualKey(F13);
        var recognizer = new CompanionShortcutRecognizer(DictationHotkey.RightControl);
        Assert.Empty(Key(recognizer, F13, true, 0));
        Assert.False(recognizer.IsDictationKeyHeld);
    }

    [Fact]
    public void RightControlNoLongerDictatesWhenACustomKeyDoes()
    {
        var recognizer = Recognizer();
        Assert.Empty(Key(recognizer, VirtualKeys.RightControl, true, 0, RCtrl));
        Assert.False(recognizer.IsDictationKeyHeld);
    }

    [Fact]
    public void TalkStillWorksWithACustomKey()
    {
        var recognizer = Recognizer();
        Key(recognizer, VirtualKeys.LeftControl, true, 0, LCtrl);
        Assert.Equal(new[] { TalkPressed }, Key(recognizer, VirtualKeys.LeftWindows, true, 0.05, LCtrl | PhysicalModifiers.LeftWindows));
    }

    [Fact]
    public void SwitchingToAPresetMidHoldForgetsTheHold()
    {
        var recognizer = Recognizer();
        Key(recognizer, F13, true, 0);
        recognizer.DictationKey = DictationHotkey.RightControl;
        Assert.False(recognizer.IsDictationKeyHeld);
        Assert.Empty(Key(recognizer, F13, false, 1.0));
    }
}

// Port of CustomDictationKeyTests.swift: "Record a key…": which keys can be the dictation key, and how
// the choice is stored. Windows virtual keys: F13 = 0x7C; the presets are right Ctrl 0xA3, left Ctrl
// 0xA2, right Alt 0xA5, right Shift 0xA1 and Caps Lock 0x14.

using OpenClicky.Core.Configuration;
using OpenClicky.Core.Dictation;
using OpenClicky.Core.Shortcuts;
using OpenClicky.Core.Speech;

namespace OpenClicky.Core.Tests.Shortcuts;

/// <summary>The tests that set <see cref="CustomDictationKey.Current"/> (a static) run one at a time.</summary>
[CollectionDefinition(Name)]
public sealed class CustomDictationKeyCollection
{
    public const string Name = "CustomDictationKey.Current";
}

[Collection(CustomDictationKeyCollection.Name)]
public class CustomDictationKeyTests
{
    private const int F13 = 0x7C;

    [Fact]
    public void FKeysAreAccepted()
    {
        Assert.Equal(new CustomDictationKeyChoice.Key(new CustomDictationKey(F13, false, "F13")), CustomDictationKey.Choice(F13));
        Assert.Equal("F5", CustomDictationKey.FromVirtualKey(0x74)!.Label);
        Assert.Equal("F1", CustomDictationKey.FromVirtualKey(0x70)!.Label);
        Assert.Equal("F24", CustomDictationKey.FromVirtualKey(0x87)!.Label);
        Assert.False(CustomDictationKey.FromVirtualKey(F13)!.IsModifier);
    }

    [Theory]
    [InlineData(0x2D, "Insert")]
    [InlineData(0x24, "Home")]
    [InlineData(0x23, "End")]
    [InlineData(0x21, "Page Up")]
    [InlineData(0x22, "Page Down")]
    [InlineData(0x13, "Pause")]
    [InlineData(0x91, "Scroll Lock")]
    public void NavigationKeysAreAccepted(int virtualKey, string label)
    {
        var choice = Assert.IsType<CustomDictationKeyChoice.Key>(CustomDictationKey.Choice(virtualKey));
        Assert.Equal(label, choice.Value.Label);
    }

    [Theory]
    [InlineData(0x41)] // A
    [InlineData(0x35)] // 5
    [InlineData(0x20)] // space
    [InlineData(0x0D)] // Enter
    [InlineData(0x09)] // Tab
    [InlineData(0x1B)] // Esc
    [InlineData(0x08)] // Backspace
    [InlineData(0x25)] // arrows
    [InlineData(0x26)]
    [InlineData(0x27)]
    [InlineData(0x28)]
    [InlineData(0xBE)] // period
    [InlineData(0x5B)] // left Win
    [InlineData(0x5C)] // right Win
    [InlineData(0xA4)] // left Alt
    [InlineData(0xA0)] // left Shift
    public void TypingKeysWinAndLeftModifiersAreRefused(int virtualKey)
    {
        var refused = Assert.IsType<CustomDictationKeyChoice.Refused>(CustomDictationKey.Choice(virtualKey));
        Assert.False(string.IsNullOrWhiteSpace(refused.Reason));
        Assert.Null(CustomDictationKey.FromVirtualKey(virtualKey));
    }

    [Fact]
    public void RefusalsSayWhy()
    {
        Assert.Equal(CustomDictationKey.TypingKeyReason, Assert.IsType<CustomDictationKeyChoice.Refused>(CustomDictationKey.Choice(0x41)).Reason);
        Assert.Contains("Left Shift", Assert.IsType<CustomDictationKeyChoice.Refused>(CustomDictationKey.Choice(0xA0)).Reason);
        Assert.Contains("Left Alt", Assert.IsType<CustomDictationKeyChoice.Refused>(CustomDictationKey.Choice(0xA4)).Reason);
        Assert.Contains("Windows key", Assert.IsType<CustomDictationKeyChoice.Refused>(CustomDictationKey.Choice(0x5B)).Reason);
    }

    [Theory]
    [InlineData(0xA3, DictationHotkey.RightControl)]
    [InlineData(0xA2, DictationHotkey.LeftControl)]
    [InlineData(0xA5, DictationHotkey.RightAlt)]
    [InlineData(0xA1, DictationHotkey.RightShift)]
    [InlineData(0x14, DictationHotkey.CapsLock)]
    public void PresetKeysSelectThePreset(int virtualKey, DictationHotkey preset)
    {
        Assert.Equal(new CustomDictationKeyChoice.Preset(preset), CustomDictationKey.Choice(virtualKey));
    }

    [Fact]
    public void ACustomHotkeyReportsTheKeysOwnCodeAndLabel()
    {
        CustomDictationKey.Current = CustomDictationKey.FromVirtualKey(F13);
        Assert.Equal(F13, DictationHotkey.Custom.VirtualKey());
        Assert.Equal("F13", DictationHotkey.Custom.KeycapLabel());
        Assert.Equal(CompanionModifiers.None, DictationHotkey.Custom.ModifierFlag());
        Assert.DoesNotContain(DictationHotkey.Custom, DictationHotkeys.AllCases);
        Assert.Equal("custom", DictationHotkey.Custom.RawValue());
    }

    [Fact]
    public void TheVoiceHasNoRecordingForARecordedKeyAndSaysItsName()
    {
        CustomDictationKey.Current = CustomDictationKey.FromVirtualKey(F13);
        // No such file ships, so the tour's dictate line is said by this PC's voice, naming the key.
        Assert.Equal("tour-dictate-windows-custom.mp3", RecordedVoice.WindowsFileName(RecordedVoice.Line.TourDictate, DictationHotkey.Custom));
        Assert.Equal("F13", RecordedVoice.DictateKeySpoken(DictationHotkey.Custom));
        // Talk's lines play the recorded "control and the windows key".
        Assert.Equal("tour-talk-windows-control.mp3", RecordedVoice.WindowsFileName(RecordedVoice.Line.TourTalk, DictationHotkey.Custom));
    }

    [Fact]
    public void TheSettingsHintNamesTheKeypadTwin()
    {
        CustomDictationKey.Current = CustomDictationKey.FromVirtualKey(0x24);
        Assert.Contains("number pad", OpenClicky.Core.Settings.SettingsCatalog.DictationKeyDetail(DictationHotkey.Custom));
        CustomDictationKey.Current = CustomDictationKey.FromVirtualKey(F13);
        Assert.DoesNotContain("number pad", OpenClicky.Core.Settings.SettingsCatalog.DictationKeyDetail(DictationHotkey.Custom));
    }

    [Fact]
    public void OnlyNavigationKeysHaveAKeypadTwin()
    {
        Assert.True(CustomDictationKey.FromVirtualKey(0x24)!.HasKeypadTwin);
        Assert.True(CustomDictationKey.FromVirtualKey(0x21)!.HasKeypadTwin);
        Assert.False(CustomDictationKey.FromVirtualKey(F13)!.HasKeypadTwin);
        Assert.False(CustomDictationKey.FromVirtualKey(0x91)!.HasKeypadTwin);
    }

    [Fact]
    public void ARecordedKeyIsStoredAndLoaded()
    {
        var preferences = Preferences.InMemory();
        var settings = new DictationSettings(preferences);
        settings.UseCustomKey(CustomDictationKey.FromVirtualKey(F13)!);
        Assert.Equal(DictationHotkey.Custom, settings.DictationKey);
        CustomDictationKey.Current = null;

        var reloaded = new DictationSettings(preferences);
        Assert.Equal(DictationHotkey.Custom, reloaded.DictationKey);
        Assert.Equal(F13, reloaded.CustomKey?.VirtualKey);
        Assert.Equal(F13, CustomDictationKey.Current?.VirtualKey);
    }

    [Fact]
    public void RecordingAnotherKeyTellsTheListeners()
    {
        var settings = new DictationSettings(Preferences.InMemory());
        settings.UseCustomKey(CustomDictationKey.FromVirtualKey(F13)!);
        var changed = new List<string?>();
        settings.PropertyChanged += (_, arguments) => changed.Add(arguments.PropertyName);
        settings.UseCustomKey(CustomDictationKey.FromVirtualKey(0x24)!);
        Assert.Contains(nameof(DictationSettings.DictationKey), changed);
        Assert.Equal("Home", DictationHotkey.Custom.KeycapLabel());
    }

    [Fact]
    public void PickingAPresetLeavesTheRecordedKey()
    {
        var settings = new DictationSettings(Preferences.InMemory());
        settings.UseCustomKey(CustomDictationKey.FromVirtualKey(F13)!);
        settings.DictationKey = DictationHotkey.RightShift;
        Assert.Equal(DictationHotkey.RightShift, settings.DictationKey);
        Assert.Null(settings.CustomKey);
    }

    [Fact]
    public void PresetSettingsLoadUnchanged()
    {
        var preferences = Preferences.InMemory();
        preferences.Set(DictationSettings.Keys.DictationKey, "rightAlt");
        Assert.Equal(DictationHotkey.RightAlt, new DictationSettings(preferences).DictationKey);
    }

    [Fact]
    public void AStoredKeyThatIsNowRefusedLoadsAsTheDefault()
    {
        var preferences = Preferences.InMemory();
        preferences.Set(DictationSettings.Keys.DictationKey, "custom");
        preferences.Set(DictationSettings.Keys.DictationCustomKey, 0x41); // A: a typing key, never allowed
        Assert.Equal(DictationHotkeys.Default, new DictationSettings(preferences).DictationKey);
    }

    [Fact]
    public void CustomWithNoStoredKeyLoadsAsTheDefault()
    {
        var preferences = Preferences.InMemory();
        preferences.Set(DictationSettings.Keys.DictationKey, "custom");
        Assert.Equal(DictationHotkeys.Default, new DictationSettings(preferences).DictationKey);
    }

    [Fact]
    public void CustomCannotBePickedWithoutARecordedKey()
    {
        var settings = new DictationSettings(Preferences.InMemory());
        settings.DictationKey = DictationHotkey.Custom;
        Assert.Equal(DictationHotkeys.Default, settings.DictationKey);
    }
}

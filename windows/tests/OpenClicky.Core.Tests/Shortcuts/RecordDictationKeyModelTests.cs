// Port of RecordDictationKeyModelTests.swift, with Windows virtual keys.

using OpenClicky.Core.Shortcuts;

namespace OpenClicky.Core.Tests.Shortcuts;

public class RecordDictationKeyModelTests
{
    private const int F13 = 0x7C;

    [Fact]
    public void ARefusedKeyExplainsAndKeepsListening()
    {
        var model = new RecordDictationKeyModel();
        model.Begin();
        Assert.Null(model.Received(0x41));
        Assert.True(model.IsRecording);
        Assert.Equal(CustomDictationKey.TypingKeyReason, model.Message);
    }

    [Fact]
    public void AnFKeyIsChosen()
    {
        var model = new RecordDictationKeyModel();
        CustomDictationKeyChoice? chosen = null;
        model.Chosen += choice => chosen = choice;
        model.Begin();
        var expected = new CustomDictationKeyChoice.Key(new CustomDictationKey(F13, false, "F13"));
        Assert.Equal(expected, model.Received(F13));
        Assert.Equal(expected, chosen);
        Assert.False(model.IsRecording);
    }

    [Fact]
    public void RightControlPicksThePreset()
    {
        var model = new RecordDictationKeyModel();
        model.Begin();
        Assert.Equal(new CustomDictationKeyChoice.Preset(DictationHotkey.RightControl), model.Received(0xA3));
    }

    [Fact]
    public void EscCancels()
    {
        var model = new RecordDictationKeyModel();
        CustomDictationKeyChoice? chosen = null;
        model.Chosen += choice => chosen = choice;
        model.Begin();
        Assert.Null(model.Received(0x1B));
        Assert.False(model.IsRecording);
        Assert.Null(chosen);
    }

    [Fact]
    public void NothingArrivingSaysSo()
    {
        var model = new RecordDictationKeyModel();
        model.Begin();
        Assert.Equal(RecordDictationKeyModel.Prompt, model.Message);
        model.TimedOut();
        Assert.True(model.IsRecording);
        Assert.Equal(RecordDictationKeyModel.NothingCameThrough, model.Message);
    }

    [Fact]
    public void KeysAfterRecordingAreIgnored()
    {
        var model = new RecordDictationKeyModel();
        Assert.Null(model.Received(F13));
    }

    [Fact]
    public void ARefusalThenAGoodKeyStillRecords()
    {
        var model = new RecordDictationKeyModel();
        model.Begin();
        model.Received(0x20);
        Assert.IsType<CustomDictationKeyChoice.Key>(model.Received(0x24));
        Assert.Equal(RecordDictationKeyModel.Prompt, model.Message);
    }
}

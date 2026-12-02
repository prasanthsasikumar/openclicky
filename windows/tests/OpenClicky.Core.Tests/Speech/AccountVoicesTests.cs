// The free voice's gallery (AccountVoices): the list (read from config/account-voices.json, the file the app bundles a
// copy of), what a stored choice resolves to, the /tts body, and that choosing a voice also makes the free voice speak.

using System.Text.Json;
using System.Text.Json.Nodes;
using OpenClicky.Core.Configuration;
using OpenClicky.Core.Speech;

namespace OpenClicky.Core.Tests.Speech;

public class AccountVoicesTests
{
    private static AccountVoiceList List()
    {
        var folder = new DirectoryInfo(AppContext.BaseDirectory);
        while (folder is not null && !File.Exists(Path.Combine(folder.FullName, "config", "account-voices.json"))) folder = folder.Parent;
        Assert.NotNull(folder);
        return AccountVoiceList.LoadFrom(File.ReadAllText(Path.Combine(folder!.FullName, "config", "account-voices.json")));
    }

    [Fact]
    public void TheListHasSixteenVoicesWithSarahFirstAndDefault()
    {
        var list = List();
        Assert.Equal(16, list.All.Count);
        Assert.Equal("Sarah", list.All[0].Name);
        Assert.Equal("EXAVITQu4vr4xnSDxMaL", list.DefaultId);
    }

    [Fact]
    public void AMissingOrRetiredChoiceResolvesToTheDefault()
    {
        var list = List();
        Assert.Equal(list.DefaultId, list.Resolved(null).Id);
        Assert.Equal(list.DefaultId, list.Resolved("21m00Tcm4TlvDq8ikWAM").Id);
        Assert.Equal("River", list.Resolved("SAz9YHcvj6GT2YYXdXww").Name);
    }

    [Fact]
    public void AnEmptyListStillResolvesToSarah()
    {
        Assert.Equal("EXAVITQu4vr4xnSDxMaL", AccountVoiceList.Empty.Resolved("SAz9YHcvj6GT2YYXdXww").Id);
    }

    [Fact]
    public void TheFreeVoiceBodyCarriesTextVoiceAndLanguageOnly()
    {
        var body = JsonNode.Parse(CloudVoiceRequests.AccountSpeechBody("hi", "SAz9YHcvj6GT2YYXdXww", "ml"))!.AsObject();
        Assert.Equal(3, body.Count);
        Assert.Equal("hi", (string?)body["text"]);
        Assert.Equal("SAz9YHcvj6GT2YYXdXww", (string?)body["voice_id"]);
        Assert.Equal("ml", (string?)body["language"]);
    }

    [Fact]
    public void TheChosenVoiceSurvivesSavingTheSettings()
    {
        var settings = new OpenClickyShellSettings { AccountVoiceId = "JBFqnCBsd6RMkjVDRZzb" };
        var json = JsonSerializer.Serialize(settings);
        Assert.Contains("\"accountVoiceID\"", json);
        Assert.Equal("JBFqnCBsd6RMkjVDRZzb", JsonSerializer.Deserialize<OpenClickyShellSettings>(json)!.AccountVoiceId);
    }

    [Fact]
    public void ChoosingAVoiceAlsoMakesTheFreeVoiceSpeak()
    {
        var settings = new OpenClickyShellSettings { SpeechVoice = "openai" };
        var river = List().Resolved("SAz9YHcvj6GT2YYXdXww");
        AccountVoiceChoice.Apply(river, settings);
        Assert.Equal(river.Id, settings.AccountVoiceId);
        Assert.Equal(SpeechVoiceChoice.Account, SpeechVoiceChoices.FromStored(settings.SpeechVoice));
    }

    [Fact]
    public void TheGalleryShowsOnlyWhileTheFreeVoiceSpeaks()
    {
        Assert.True(AccountVoiceChoice.GalleryIsShown(hasAccount: true, speaking: SpeechVoiceChoice.Account));
        Assert.False(AccountVoiceChoice.GalleryIsShown(hasAccount: true, speaking: SpeechVoiceChoice.Kokoro));
        Assert.False(AccountVoiceChoice.GalleryIsShown(hasAccount: true, speaking: SpeechVoiceChoice.OpenAI));
        Assert.False(AccountVoiceChoice.GalleryIsShown(hasAccount: false, speaking: SpeechVoiceChoice.Account));
    }
}

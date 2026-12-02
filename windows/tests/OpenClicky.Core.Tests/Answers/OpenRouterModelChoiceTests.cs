// Settings → Keys → OpenRouter → Model (issue #77): the model typed there is the one the answer request names, empty or
// blank means the default, what the field writes is what shell.json's `answerModels` holds, and the row is found by the
// words people search with. No network, no files.

using System.Text.Json;
using System.Text.Json.Nodes;
using OpenClicky.Core.Answers;
using OpenClicky.Core.Configuration;
using OpenClicky.Core.Providers;
using OpenClicky.Core.Settings;
using OpenClicky.Core.Tests.Providers;

namespace OpenClicky.Core.Tests.Answers;

public class OpenRouterModelChoiceTests
{
    private static readonly ProviderCredentials OnlyOpenRouter = new(null, null, null, openRouterKey: "sk-or-test");

    private static AnswerRequest SampleRequest() => new(
        [new AnswerRequest.Image([1, 2, 3], "screen 1 of 1 (10x10)", "image/png")], "You are Clicky.", [], "what is this?", [], maxTokens: 256);

    private static async Task<string?> RequestedModel(Dictionary<string, string> overrides)
    {
        var provider = Assert.IsType<OpenAIChatAnswerProvider>(await AnswerProviderFactory.MakeAsync(AnswerSource.OpenRouter, OnlyOpenRouter, overrides));
        using var request = OpenAIChatAnswerProvider.MakeHttpRequest(provider.Source, provider.ApiKey, provider.Model, SampleRequest());
        Assert.Equal("openrouter.ai", request.RequestUri!.Host);
        var body = (JsonObject)JsonNode.Parse(request.Content!.BodyText())!;
        return body["model"]?.GetValue<string>();
    }

    [Fact]
    public async Task TheTypedModelIsTheOneTheRequestNames()
    {
        Assert.Equal("deepseek/deepseek-chat-v3.1", await RequestedModel(new() { ["openRouter"] = "deepseek/deepseek-chat-v3.1" }));
        Assert.Equal("openai/gpt-4.1-mini", await RequestedModel(new() { ["openRouter"] = "  openai/gpt-4.1-mini \n" }));
        // A hand-written shell.json may spell the key in lower case.
        Assert.Equal("x-ai/grok-4", await RequestedModel(new() { ["openrouter"] = "x-ai/grok-4" }));
    }

    [Fact]
    public async Task EmptyOrBlankMeansTheDefault()
    {
        var defaultModel = AnswerSource.OpenRouter.DefaultModel();
        Assert.NotNull(defaultModel);
        Assert.Equal(defaultModel, await RequestedModel([]));
        Assert.Equal(defaultModel, await RequestedModel(new() { ["openRouter"] = "" }));
        Assert.Equal(defaultModel, await RequestedModel(new() { ["openRouter"] = "   " }));
        // Another source's model is not OpenRouter's.
        Assert.Equal(defaultModel, await RequestedModel(new() { ["groq"] = "llama" }));
    }

    [Fact]
    public void TheFieldWritesTheSameOverrideShellJsonHolds()
    {
        Assert.Equal(new Dictionary<string, string> { ["openRouter"] = "google/gemma-3" },
            AnswerModelOverrides.Setting(" google/gemma-3 ", AnswerSource.OpenRouter, null));
        // Empty removes it (and any other spelling of the key), leaving other sources alone.
        Assert.Equal(new Dictionary<string, string> { ["groq"] = "llama" },
            AnswerModelOverrides.Setting("", AnswerSource.OpenRouter, new Dictionary<string, string> { ["openrouter"] = "a/b", ["groq"] = "llama" }));
        Assert.Null(AnswerModelOverrides.Setting("  ", AnswerSource.OpenRouter, new Dictionary<string, string> { ["openRouter"] = "a/b" }));
        Assert.Equal(new Dictionary<string, string> { ["openRouter"] = "c/d" },
            AnswerModelOverrides.Setting("c/d", AnswerSource.OpenRouter, new Dictionary<string, string> { ["openrouter"] = "a/b" }));
    }

    [Fact]
    public void AShellJsonOverrideRoundTrips()
    {
        var settings = new OpenClickyShellSettings { AnswerModels = AnswerModelOverrides.Setting("openai/gpt-4.1-mini", AnswerSource.OpenRouter, null) };
        var json = JsonSerializer.Serialize(settings);
        Assert.Contains("\"answerModels\":{\"openRouter\":\"openai/gpt-4.1-mini\"}", json);
        var read = JsonSerializer.Deserialize<OpenClickyShellSettings>(json)!;
        Assert.Equal("openai/gpt-4.1-mini", AnswerModelOverrides.Model(AnswerSource.OpenRouter, read.AnswerModels));
    }

    [Theory]
    [InlineData("openrouter")]
    [InlineData("model")]
    [InlineData("deepseek")]
    [InlineData("any model")]
    public void TheKeysRowIsFoundByItsSearchWords(string query)
    {
        var catalog = new SettingsCatalog(new OpenClicky.Core.Dictation.DictationSettings(Preferences.InMemory()),
            () => new OpenClickyShellSettings(), () => new AccountCapabilities(AccountKind.OwnKeys));
        var keys = catalog.KeysItems().Single(item => item.Id == "account.keys");
        Assert.True(keys.Matches(query), query);
    }
}

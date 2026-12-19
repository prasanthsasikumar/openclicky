// The free voice's gallery: the ElevenLabs voices an account can pick from, read from the bundled
// Assets/AccountVoices/account-voices.json (a copy of config/account-voices.json; `npm run check:voices` keeps the backend,
// Mac and Windows lists equal), with a short recorded sample of each beside it. The backend refuses any voice off its own
// copy of the list and speaks the default instead.

using System.Text.Json;
using System.Text.Json.Serialization;
using OpenClicky.Core.Configuration;

namespace OpenClicky.Core.Speech;

/// <summary>One voice in the gallery. <see cref="Icon"/> is a neutral key the Settings tile maps to a glyph.</summary>
public sealed record AccountVoice(
    [property: JsonPropertyName("id")] string Id,
    [property: JsonPropertyName("name")] string Name,
    [property: JsonPropertyName("trait")] string Trait,
    [property: JsonPropertyName("icon")] string Icon,
    [property: JsonPropertyName("accent")] string Accent);

/// <summary>The gallery's voices and the default.</summary>
public sealed class AccountVoiceList
{
    public const string SarahId = "EXAVITQu4vr4xnSDxMaL";

    private sealed record ListFile(
        [property: JsonPropertyName("default")] string Default,
        [property: JsonPropertyName("voices")] List<AccountVoice> Voices);

    public IReadOnlyList<AccountVoice> All { get; }
    public string DefaultId { get; }

    private AccountVoiceList(IReadOnlyList<AccountVoice> all, string defaultId)
    {
        All = all;
        DefaultId = defaultId;
    }

    /// <summary>No voices: the list file is missing. The backend then speaks its default.</summary>
    public static AccountVoiceList Empty { get; } = new([], SarahId);

    public static AccountVoiceList LoadFrom(string json)
    {
        var file = JsonSerializer.Deserialize<ListFile>(json) ?? throw new JsonException("account-voices.json is empty");
        return new AccountVoiceList(file.Voices, file.Default);
    }

    /// <summary>The voice a stored choice means: itself when it is still on the list, else the default.</summary>
    public AccountVoice Resolved(string? stored) =>
        All.FirstOrDefault(voice => voice.Id == stored)
        ?? All.FirstOrDefault(voice => voice.Id == DefaultId)
        ?? new AccountVoice(DefaultId, "Sarah", "", "leaf", "");
}

public static class AccountVoices
{
    /// <summary>Where the app ships the list and the samples.</summary>
    public static string Folder => Path.Combine(AppContext.BaseDirectory, "Assets", "AccountVoices");

    private static readonly Lazy<AccountVoiceList> bundled = new(() =>
    {
        try
        {
            return AccountVoiceList.LoadFrom(File.ReadAllText(Path.Combine(Folder, "account-voices.json")));
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or JsonException)
        {
            AppLog.Write("voice: account-voices.json is missing from the app");
            return AccountVoiceList.Empty;
        }
    });

    /// <summary>The list the app shipped with, read once.</summary>
    public static AccountVoiceList Bundled => bundled.Value;

    /// <summary>The bundled sample of <paramref name="voice"/> saying a line, or null when it is missing.</summary>
    public static string? SamplePath(AccountVoice voice)
    {
        var path = Path.Combine(Folder, $"{voice.Id}.mp3");
        return File.Exists(path) ? path : null;
    }
}

/// <summary>What choosing a gallery voice changes in the settings.</summary>
public static class AccountVoiceChoice
{
    /// <summary>The gallery shows only while the free voice is the one speaking (picked, or Automatic landing on it), like
    /// Kokoro's own rows: under another voice the tiles would choose something nobody hears.</summary>
    public static bool GalleryIsShown(bool hasAccount, SpeechVoiceChoice speaking) => hasAccount && speaking == SpeechVoiceChoice.Account;

    public static void Apply(AccountVoice voice, OpenClickyShellSettings settings)
    {
        settings.AccountVoiceId = voice.Id;
        settings.SpeechVoice = SpeechVoiceChoice.Account.StoredValue();
    }
}

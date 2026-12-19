// AnswerVoicePlayer: a malformed /tts URL falls back to the hosted backend, and the account's free
// voice is one POST to /tts with the text, the chosen voice and the reply language (through a fake handler, no network).

using System.Net;
using System.Text.Json.Nodes;
using OpenClicky.Core.Configuration;
using OpenClicky.Core.Platform;
using OpenClicky.Core.Providers;
using OpenClicky.Core.Speech;

namespace OpenClicky.Core.Tests.Speech;

[Collection("HttpClients.Shared")]
public class AnswerVoicePlayerTests
{
    private sealed class SilentPlayer : IAudioPlayer
    {
        public Task PlayToCompletionAsync(byte[] audio, CancellationToken cancellationToken = default) => Task.CompletedTask;
        public Task PlayPcm16ToCompletionAsync(byte[] pcm16, int sampleRate, CancellationToken cancellationToken = default) => Task.CompletedTask;
        public bool IsPlaying => false;
        public void StopPlayback() { }
    }

    [Fact]
    public void AMalformedProxyUrlFallsBackToTheHostedBackend()
    {
        Assert.Equal("https://example.test/tts", AnswerVoicePlayer.ResolvedProxyUrl("https://example.test/tts").AbsoluteUri);
        Assert.Equal($"{OpenClickyConfiguration.HostedBackendUrl}/tts", AnswerVoicePlayer.ResolvedProxyUrl("not a url").AbsoluteUri);
        Assert.Equal($"{OpenClickyConfiguration.HostedBackendUrl}/tts", AnswerVoicePlayer.ResolvedProxyUrl("").AbsoluteUri);
    }

    [Fact]
    public async Task TheFreeVoiceIsOnePostToTtsWithTheChosenVoiceAndLanguage()
    {
        HttpRequestMessage? sent = null;
        string? sentBody = null;
        HttpClients.UseHandler(new DelegatingTestHandler(async (request, token) =>
        {
            sent = request;
            sentBody = await request.Content!.ReadAsStringAsync(token);
            return new HttpResponseMessage(HttpStatusCode.OK) { Content = new ByteArrayContent([9, 9]) };
        }));
        try
        {
            var player = new AnswerVoicePlayer(new SilentPlayer(), () => "https://backend.test/tts") { CurrentVoice = () => SpeechVoiceChoice.Account };
            var audio = await player.FetchAudioAsync("hello there");
            Assert.Equal([9, 9], audio);
            Assert.Equal(HttpMethod.Post, sent!.Method);
            Assert.Equal("https://backend.test/tts", sent.RequestUri!.AbsoluteUri);
            Assert.Equal("audio/mpeg", sent.HeaderValue("Accept"));
            Assert.Equal("application/json", sent.HeaderValue("Content-Type"));
            var body = JsonNode.Parse(sentBody!)!;
            Assert.Equal("hello there", (string?)body["text"]);
            Assert.Equal(AccountVoices.Bundled.Resolved(OpenClickyConfiguration.Settings.AccountVoiceId).Id, (string?)body["voice_id"]);
            Assert.Equal(ReplyLanguage.CurrentCode, (string?)body["language"]);
            Assert.Null(body["model_id"]);
        }
        finally
        {
            HttpClients.Reset();
        }
    }

    /// <summary>This PC's voice, faked: it "renders" a fixed sound.</summary>
    private sealed class FakeSystemVoice : ISystemVoice
    {
        public static readonly byte[] Sound = [7, 7, 7];
        public IReadOnlyList<SystemVoiceInfo> Voices(string? languageCode = null) => [new("aria", "Microsoft Aria", "en-US", "Female")];
        public SystemVoiceInfo? CurrentVoice(string languageCode, string? pickedVoiceId = null) => Voices(languageCode)[0];
        public double DefaultSpeakingRate => 1;
        public Task<byte[]> RenderWavAsync(string text, string languageCode, string? pickedVoiceId = null, double? speakingRate = null,
                                           CancellationToken cancellationToken = default) => Task.FromResult(Sound);
    }

    /// <summary>A refused free voice (402: the allowance is spent) never leaves the answer unspoken: the local voice says
    /// it instead, Kokoro when downloaded, else this PC's (#23).</summary>
    [Fact]
    public async Task ARefusedFreeVoiceIsSaidByTheLocalVoice()
    {
        HttpClients.UseHandler(new DelegatingTestHandler((_, _) =>
            Task.FromResult(new HttpResponseMessage((HttpStatusCode)402) { Content = new StringContent("{\"error\":\"limit\"}") })));
        try
        {
            var services = new SpeechVoiceServices(() => false, (_, _, _) => throw new InvalidOperationException("no kokoro"), new FakeSystemVoice());
            var player = new AnswerVoicePlayer(new SilentPlayer(), () => "https://backend.test/tts", services) { CurrentVoice = () => SpeechVoiceChoice.Account };
            Assert.Equal(FakeSystemVoice.Sound, await player.FetchAudioAsync("hi"));
        }
        finally
        {
            HttpClients.Reset();
        }
    }

    /// <summary>The answer's free voice asks for a stream and returns once the first audio is in; the rest keeps arriving.</summary>
    [Fact]
    public async Task TheAnswerVoiceAsksForAStreamAndPlaysPcmAsItArrives()
    {
        string? sentBody = null;
        HttpRequestMessage? sent = null;
        HttpClients.UseHandler(new DelegatingTestHandler(async (request, token) =>
        {
            sent = request;
            sentBody = await request.Content!.ReadAsStringAsync(token);
            var content = new ByteArrayContent(new byte[StreamedPcm.FirstAudioBytes + 2_000]);
            content.Headers.TryAddWithoutValidation("Content-Type", "audio/pcm;rate=24000");
            return new HttpResponseMessage(HttpStatusCode.OK) { Content = content };
        }));
        try
        {
            var player = new AnswerVoicePlayer(new SilentPlayer(), () => "https://backend.test/tts") { CurrentVoice = () => SpeechVoiceChoice.Account };
            var audio = await player.MakeAnswerSession().AudioAsync("hello there");
            var stream = Assert.IsType<SpokenAudio.Streamed>(audio).Stream;
            Assert.Equal(true, (bool?)JsonNode.Parse(sentBody!)!["stream"]);
            Assert.Contains("audio/pcm", sent!.HeaderValue("Accept"));
            var total = 0;
            while (await stream.NextChunkAsync(TimeSpan.FromSeconds(5)) is { } chunk) total += chunk.Length;
            Assert.Equal(StreamedPcm.FirstAudioBytes + 2_000, total);
        }
        finally
        {
            HttpClients.Reset();
        }
    }

    /// <summary>A backend that answers a stream request with a whole MP3 (an older or self-hosted one) is played whole.</summary>
    [Fact]
    public async Task AWholeAnswerToAStreamRequestIsPlayedWhole()
    {
        HttpClients.UseHandler(new DelegatingTestHandler((_, _) =>
        {
            var content = new ByteArrayContent([9, 9]);
            content.Headers.TryAddWithoutValidation("Content-Type", "audio/mpeg");
            return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content = content });
        }));
        try
        {
            var player = new AnswerVoicePlayer(new SilentPlayer(), () => "https://backend.test/tts") { CurrentVoice = () => SpeechVoiceChoice.Account };
            var audio = await player.MakeAnswerSession().AudioAsync("hello there");
            Assert.Equal(new byte[] { 9, 9 }, Assert.IsType<SpokenAudio.Whole>(audio).Audio);
        }
        finally
        {
            HttpClients.Reset();
        }
    }

    [Fact]
    public void TheAccountSpeechBodyAsksForAStreamOnlyWhenTold()
    {
        Assert.Null(JsonNode.Parse(CloudVoiceRequests.AccountSpeechBody("hi", "v", "en"))!["stream"]);
        Assert.Equal(true, (bool?)JsonNode.Parse(CloudVoiceRequests.AccountSpeechBody("hi", "v", "en", stream: true))!["stream"]);
    }

    [Fact]
    public void TheHealthCheckSitsBesideTts()
    {
        Assert.Equal("https://api.openclicky.org/health", AnswerVoicePlayer.HealthUrl(new Uri("https://api.openclicky.org/tts")).AbsoluteUri);
        Assert.Equal("https://example.test/api/health", AnswerVoicePlayer.HealthUrl(new Uri("https://example.test/api/tts")).AbsoluteUri);
    }

    /// <summary>The connection is opened while the person talks, at most once in 20 s, and only for the free voice.</summary>
    [Fact]
    public async Task TheWarmUpIsOneHealthCheckIn20SecondsForTheFreeVoiceOnly()
    {
        var requests = new System.Collections.Concurrent.ConcurrentQueue<string>();
        HttpClients.UseHandler(new DelegatingTestHandler((request, _) =>
        {
            requests.Enqueue($"{request.Method} {request.RequestUri!.AbsoluteUri}");
            return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK));
        }));
        try
        {
            new AnswerVoicePlayer(new SilentPlayer(), () => "https://backend.test/tts") { CurrentVoice = () => SpeechVoiceChoice.Mac }.WarmUpConnection();
            var player = new AnswerVoicePlayer(new SilentPlayer(), () => "https://backend.test/tts") { CurrentVoice = () => SpeechVoiceChoice.Account };
            player.WarmUpConnection();
            player.WarmUpConnection();
            var deadline = DateTime.UtcNow.AddSeconds(10);
            while (requests.IsEmpty && DateTime.UtcNow < deadline) await Task.Delay(20);
            await Task.Delay(200);
            Assert.Equal(["GET https://backend.test/health"], requests);
        }
        finally
        {
            HttpClients.Reset();
        }
    }

    /// <summary>Esc stops a streaming piece at once: it ends like a stopped whole piece and stops downloading.</summary>
    [Fact]
    public async Task StoppingPlaybackEndsAStreamingPiece()
    {
        var player = new AnswerVoicePlayer(new StreamingFake(), () => "https://backend.test/tts");
        var stream = new StreamedPcm();
        stream.Append([1, 2]);
        var playing = player.PlayToCompletionAsync(new SpokenAudio.Streamed(stream));
        var deadline = DateTime.UtcNow.AddSeconds(10);
        while (!player.IsPlaying && DateTime.UtcNow < deadline) await Task.Delay(10);
        Assert.True(player.IsPlaying);
        player.StopPlayback();
        await playing.WaitAsync(TimeSpan.FromSeconds(10));
        Assert.False(player.IsPlaying);
        Assert.True(stream.IsCancelled);
    }

    /// <summary>Plays a stream until it ends or is stopped (never heard: nothing is fed after the first chunk).</summary>
    private sealed class StreamingFake : IAudioPlayer
    {
        public Task PlayToCompletionAsync(byte[] audio, CancellationToken cancellationToken = default) => Task.CompletedTask;
        public Task PlayPcm16ToCompletionAsync(byte[] pcm16, int sampleRate, CancellationToken cancellationToken = default) => Task.CompletedTask;
        public async Task PlayPcm16StreamToCompletionAsync(StreamedPcm stream, CancellationToken cancellationToken = default)
        {
            while (await stream.NextChunkAsync(TimeSpan.FromSeconds(30), cancellationToken) is not null) { }
        }
        public bool IsPlaying => false;
        public void StopPlayback() { }
    }
}

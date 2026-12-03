// Ports AnswerVoicePlayer.swift: fetches the audio for one piece of a spoken answer and plays it.
// The voice is the one picked in Settings → Clicky → Voice (SpeechVoiceChoice): a key's voice
// straight from its vendor, Kokoro or this PC through CloudVoiceSpeaker, and only the account's free
// voice from the OpenClicky backend's /tts (ElevenLabs). The free voice's pieces are asked for as a
// stream (raw 24 kHz PCM, StreamedSpeech.cs) and play as they arrive; every other voice's piece is
// fetched whole. SpeechQueue overlaps fetching the next piece with playing the current one, which is
// what makes the voice start early.

using OpenClicky.Core.Configuration;
using OpenClicky.Core.Platform;
using OpenClicky.Core.Providers;

namespace OpenClicky.Core.Speech;

public sealed class AnswerVoicePlayer(IAudioPlayer audioPlayer, Func<string> currentProxyUrl, SpeechVoiceServices? services = null)
{
    /// <summary>The URLSession timeouts the Mac set: a request may take 30 s, the whole download 60 s.</summary>
    public static readonly TimeSpan RequestTimeout = TimeSpan.FromSeconds(30);
    public static readonly TimeSpan ResourceTimeout = TimeSpan.FromSeconds(60);

    private readonly object voiceLogLock = new();
    /// <summary>The voice last logged, so app.log says when it changes rather than for every sentence.</summary>
    private SpeechVoiceChoice? lastLoggedVoice;

    private readonly object playbackLock = new();
    /// <summary>The free voice's streamed piece now playing, and what stops it (<see cref="StopPlayback"/>).</summary>
    private StreamedPcm? playingStream;
    private CancellationTokenSource? playingStreamStop;

    private readonly object warmUpLock = new();
    private DateTimeOffset? lastWarmUp;
    /// <summary>At most one warm-up request in this long.</summary>
    public static readonly TimeSpan WarmUpInterval = TimeSpan.FromSeconds(20);

    /// <summary>The /tts URL, read for every request so a backend changed in shell.json while the app runs is used by the next answer.</summary>
    public Uri ProxyUrl => ResolvedProxyUrl(currentProxyUrl());

    /// <summary>The configured /tts URL, or the hosted backend's own when it is malformed.</summary>
    public static Uri ResolvedProxyUrl(string proxyUrl) =>
        Uri.TryCreate(proxyUrl, UriKind.Absolute, out var url) && (url.Scheme == Uri.UriSchemeHttps || url.Scheme == Uri.UriSchemeHttp)
            ? url
            : new Uri($"{OpenClickyConfiguration.HostedBackendUrl}/tts");

    /// <summary>The voice that speaks now; injectable for tests.</summary>
    public Func<SpeechVoiceChoice> CurrentVoice { get; init; } = () => SpeechVoiceChoices.Current(services);

    /// <summary>
    /// The voice for one answer, in the voice <see cref="CurrentVoice"/> names when the answer starts. The account's free
    /// voice comes from the backend's /tts behind AnswerVoiceSession's deadlines: a late or failed piece, and the rest of
    /// that answer, are spoken by the fastest local voice (#23). Its AudioAsync is SpeechQueue's fetch step.
    /// <paramref name="streamsFreeVoice"/>: the free voice's pieces play as they arrive (false for a caller that needs each
    /// piece's bytes whole, such as the drawing stage, which keeps every line's audio for a saved video).
    /// </summary>
    public AnswerVoiceSession MakeAnswerSession(bool streamsFreeVoice = true)
    {
        var voice = CurrentVoice();
        lock (voiceLogLock)
        {
            if (voice != lastLoggedVoice)
            {
                AppLog.Write($"voice: {voice.RawValue()}");
                lastLoggedVoice = voice;
            }
        }
        var speaksWithAccountVoice = voice == SpeechVoiceChoice.Account;
        var fallbackVoice = speaksWithAccountVoice
            ? SpeechVoiceChoices.FastestLocalVoice((services ?? SpeechVoiceServices.Current)?.KokoroIsInstalled() ?? false, ReplyLanguage.CurrentCode)
            : voice;
        return new AnswerVoiceSession(
            speaksWithAccountVoice,
            (pieceText, cancellationToken) => FetchAccountAudioAsync(pieceText, streamsFreeVoice, cancellationToken),
            async (pieceText, cancellationToken) => new SpokenAudio.Whole(
                await CloudVoiceSpeaker.AudioAsync(pieceText, fallbackVoice, services: services, cancellationToken: cancellationToken).ConfigureAwait(false)),
            onFirstAccountAudio: waited => AppLog.Write($"voice: account first sound in {waited.TotalSeconds:0.0} s"),
            onAccountTrouble: trouble =>
            {
                switch (trouble)
                {
                    case AnswerVoiceSession.AccountTrouble.TooSlow tooSlow:
                        AppLog.Write($"voice: account piece {tooSlow.PieceNumber + 1} not back in {tooSlow.Waited.TotalSeconds:0.0} s; {fallbackVoice.RawValue()} speaks the rest");
                        break;
                    case AnswerVoiceSession.AccountTrouble.Failed failed:
                        // 402 is the account's voice allowance (tts_budget): the plan, not a failure.
                        var isVoiceAllowanceSpent = failed.Error is BackendHttpException { Service: BackendHttpException.ServiceKind.Voice, Status: 402 };
                        if (!isVoiceAllowanceSpent) ClickyAnalytics.TrackTTSError(failed.Error.Message);
                        AppLog.Write($"voice: account piece {failed.PieceNumber + 1} failed ({failed.Error.GetType().Name}); {fallbackVoice.RawValue()} speaks the rest");
                        break;
                }
            },
            onAnswerOnTime: AccountVoiceRest.RecordAnswerOnTime,
            onTroubledAnswer: AccountVoiceRest.RecordTroubledAnswer);
    }

    /// <summary>
    /// The audio for <paramref name="text"/> as a one-piece answer, without playing it, in the voice <see cref="CurrentVoice"/>
    /// names, whole (a spoken notice, the voice preview: players that take bytes).
    /// </summary>
    public async Task<byte[]> FetchAudioAsync(string text, CancellationToken cancellationToken = default) =>
        await MakeAnswerSession(streamsFreeVoice: false).WholeAudioAsync(text, cancellationToken).ConfigureAwait(false);

    /// <summary>The audio for <paramref name="text"/> as a one-piece answer, the free voice as it arrives (a pointing caption);
    /// play it with <see cref="PlayToCompletionAsync(SpokenAudio, CancellationToken)"/>.</summary>
    public Task<SpokenAudio> FetchSpokenAudioAsync(string text, CancellationToken cancellationToken = default) =>
        MakeAnswerSession().AudioAsync(text, cancellationToken);

    /// <summary>
    /// One piece from the backend's /tts, the account's free ElevenLabs voice. With <paramref name="stream"/> it is asked for
    /// as raw PCM and returns as soon as the first audio is in, the rest arriving while it plays; a server that answers with
    /// whole audio instead (an older or self-hosted backend) is played whole. <paramref name="cancellationToken"/> covers the
    /// wait for the first audio only: a stream handed back is stopped by <see cref="StreamedPcm.Cancel"/>.
    /// </summary>
    private async Task<SpokenAudio> FetchAccountAudioAsync(string text, bool stream, CancellationToken cancellationToken)
    {
        // The download's own lifetime (the Mac's 60 s resource timeout); a streamed piece keeps it after this returns. The
        // limit has its own source so the reader can tell it from a stop.
        var timeLimit = new CancellationTokenSource(ResourceTimeout);
        var download = CancellationTokenSource.CreateLinkedTokenSource(timeLimit.Token);
        HttpResponseMessage? response = null;
        var handedToReader = false;
        try
        {
            using var stopsTheRequest = cancellationToken.Register(() => TryCancel(download));
            var request = new HttpRequestMessage(HttpMethod.Post, ProxyUrl);
            request.SetHeader("Accept", stream ? "audio/pcm, audio/mpeg" : "audio/mpeg");
            OpenClickyConfiguration.Authorize(request);
            // The gallery voice and the reply language; the backend picks the model and keeps the voice on its list.
            request.Content = DirectProviderRequests.JsonContent(CloudVoiceRequests.AccountSpeechBody(
                text, AccountVoices.Bundled.Resolved(OpenClickyConfiguration.Settings.AccountVoiceId).Id, ReplyLanguage.CurrentCode, stream));
            // Headers only: the body of a streamed answer is read as it arrives, so the response stays open with the reader.
            response = await BackendSignIn.SendAsync(request,
                sent => HttpClients.Shared.SendAsync(sent, HttpCompletionOption.ResponseHeadersRead, download.Token)).ConfigureAwait(false);
            var status = (int)response.StatusCode;
            if (status is < 200 or >= 300)
            {
                var refusal = await response.Content.ReadAsByteArrayAsync(download.Token).ConfigureAwait(false);
                throw new BackendHttpException(BackendHttpException.ServiceKind.Voice, status, refusal);
            }
            var contentType = response.Content.Headers.ContentType?.MediaType ?? "";
            if (!stream || !contentType.StartsWith(StreamedPcm.ContentTypePrefix, StringComparison.OrdinalIgnoreCase))
            {
                return new SpokenAudio.Whole(await response.Content.ReadAsByteArrayAsync(download.Token).ConfigureAwait(false));
            }

            var pcm = new StreamedPcm();
            pcm.SetReader(download);
            var body = await response.Content.ReadAsStreamAsync(download.Token).ConfigureAwait(false);
            var owned = new ReaderResources(response, download, timeLimit);
            handedToReader = true;
            _ = Task.Run(() => StreamedPcm.ReadAsync(body, pcm, owned, download.Token, timeLimit.Token), CancellationToken.None);
            try
            {
                await pcm.WaitForFirstAudioAsync(cancellationToken: cancellationToken).ConfigureAwait(false);
            }
            catch
            {
                pcm.Cancel();
                throw;
            }
            return new SpokenAudio.Streamed(pcm);
        }
        finally
        {
            if (!handedToReader)
            {
                response?.Dispose();
                download.Dispose();
                timeLimit.Dispose();
            }
        }
    }

    /// <summary>What a streamed piece's reader holds open and lets go of when the reading ends.</summary>
    private sealed class ReaderResources(HttpResponseMessage response, CancellationTokenSource download, CancellationTokenSource timeLimit) : IDisposable
    {
        public void Dispose()
        {
            response.Dispose();
            download.Dispose();
            timeLimit.Dispose();
        }
    }

    private static void TryCancel(CancellationTokenSource source)
    {
        try { source.Cancel(); }
        catch (ObjectDisposedException) { }
    }

    /// <summary>The backend's /health beside the /tts URL (https://api.openclicky.org/tts → https://api.openclicky.org/health).</summary>
    public static Uri HealthUrl(Uri proxyUrl) => new(proxyUrl, "health");

    /// <summary>
    /// Opens the connection to the backend before the first piece is asked for (the TLS setup is about 0.55 s from India),
    /// when the free voice is the answer voice: a GET of /health on the shared client, whose pooled connection the first
    /// piece then reuses. At most once in <see cref="WarmUpInterval"/>; never waits and never fails.
    /// </summary>
    public void WarmUpConnection()
    {
        if (CurrentVoice() != SpeechVoiceChoice.Account) return;
        var now = DateTimeOffset.UtcNow;
        lock (warmUpLock)
        {
            if (lastWarmUp is { } last && now - last < WarmUpInterval) return;
            lastWarmUp = now;
        }
        var healthUrl = HealthUrl(ProxyUrl);
        _ = Task.Run(async () =>
        {
            try
            {
                using var timeout = new CancellationTokenSource(RequestTimeout);
                using var response = await HttpClients.Shared.GetAsync(healthUrl, timeout.Token).ConfigureAwait(false);
            }
            catch (Exception)
            {
                // Only a head start: the piece's own request reports any trouble.
            }
        });
    }

    /// <summary>Plays <paramref name="audio"/> and returns when it has finished (or was stopped). Cancelling stops the audio.</summary>
    public async Task PlayToCompletionAsync(byte[] audio, CancellationToken cancellationToken = default)
    {
        cancellationToken.ThrowIfCancellationRequested();
        await audioPlayer.PlayToCompletionAsync(audio, cancellationToken).ConfigureAwait(false);
        cancellationToken.ThrowIfCancellationRequested();
    }

    /// <summary>
    /// Plays a piece, whole or streaming, and returns when it has finished (or was stopped by <see cref="StopPlayback"/>, as a
    /// stopped whole piece does). Cancelling stops the audio. A stream that stops arriving throws
    /// <see cref="StreamedPcm.StalledException"/>, so the queue hands the rest of the answer to another voice.
    /// </summary>
    public async Task PlayToCompletionAsync(SpokenAudio audio, CancellationToken cancellationToken = default)
    {
        if (audio is SpokenAudio.Whole whole)
        {
            await PlayToCompletionAsync(whole.Audio, cancellationToken).ConfigureAwait(false);
            return;
        }
        var stream = ((SpokenAudio.Streamed)audio).Stream;
        if (cancellationToken.IsCancellationRequested)
        {
            stream.Cancel();
            cancellationToken.ThrowIfCancellationRequested();
        }
        using var stop = new CancellationTokenSource();
        lock (playbackLock)
        {
            playingStream = stream;
            playingStreamStop = stop;
        }
        try
        {
            using var playback = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken, stop.Token);
            await audioPlayer.PlayPcm16StreamToCompletionAsync(stream, playback.Token).ConfigureAwait(false);
        }
        catch (Exception) when (stop.IsCancellationRequested && !cancellationToken.IsCancellationRequested)
        {
            // Stopped (StopPlayback): the piece ends here, like a stopped whole piece.
        }
        finally
        {
            lock (playbackLock)
            {
                if (ReferenceEquals(playingStream, stream))
                {
                    playingStream = null;
                    playingStreamStop = null;
                }
            }
        }
        cancellationToken.ThrowIfCancellationRequested();
    }

    /// <summary>Whether answer audio is playing.</summary>
    public bool IsPlaying
    {
        get
        {
            lock (playbackLock)
            {
                if (playingStream is not null) return true;
            }
            return audioPlayer.IsPlaying;
        }
    }

    /// <summary>Stops any playback at once, a streaming piece's download with it.</summary>
    public void StopPlayback()
    {
        StreamedPcm? stream;
        CancellationTokenSource? stop;
        lock (playbackLock)
        {
            stream = playingStream;
            stop = playingStreamStop;
            playingStream = null;
            playingStreamStop = null;
        }
        if (stop is not null) TryCancel(stop);
        stream?.Cancel();
        audioPlayer.StopPlayback();
    }
}

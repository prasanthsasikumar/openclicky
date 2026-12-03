// Ports StreamedSpeech.swift: the free voice played as it arrives. The backend's /tts answers a stream request with
// raw PCM (24 kHz, signed 16-bit little-endian, mono) relayed from ElevenLabs as it is made. A piece's fetch returns
// as soon as its first audio is in, so AnswerVoiceSession's deadline counts to the first sound, and the rest keeps
// arriving into a StreamedPcm while earlier pieces play. IAudioPlayer.PlayPcm16StreamToCompletionAsync plays it
// (on Windows through a BufferedWaveProvider, StreamedPcmPlayback below).

using OpenClicky.Core.Platform;

namespace OpenClicky.Core.Speech;

/// <summary>One piece's audio: whole bytes (any voice: MP3, WAV) or the free voice's PCM as it arrives.</summary>
public abstract record SpokenAudio
{
    private SpokenAudio() { }

    public sealed record Whole(byte[] Audio) : SpokenAudio;

    public sealed record Streamed(StreamedPcm Stream) : SpokenAudio;

    /// <summary>Stops a stream's download; nothing to do for whole audio. For a piece that will never play.</summary>
    public void Discard()
    {
        if (this is Streamed streamed) streamed.Stream.Cancel();
    }

    /// <summary>The bytes of a whole piece; a streamed piece's PCM once all of it has arrived, as a 24 kHz WAV.</summary>
    public async Task<byte[]> WholeAsync(CancellationToken cancellationToken = default) => this switch
    {
        Whole whole => whole.Audio,
        Streamed streamed => Pcm16Wav.From(await StreamedPcmPlayback.CollectAsync(streamed.Stream, cancellationToken).ConfigureAwait(false), StreamedPcm.SampleRate),
        _ => [],
    };
}

/// <summary>PCM arriving for one piece. A reader appends chunks; the player takes them in order. Safe from any thread.</summary>
public sealed class StreamedPcm
{
    /// <summary>No new audio for the stall time while the piece was playing.</summary>
    public sealed class StalledException() : Exception("the free voice stopped arriving");

    public const int SampleRate = 24_000;
    public const string ContentTypePrefix = "audio/pcm";
    /// <summary>The fetch returns once this much is in (0.3 s of audio: 24 kHz × 2 bytes × 0.3) or the piece has ended. PCM
    /// is ~384 kbit/s, so on a weak link the arrival jitters; 0.3 s in hand keeps a gap from opening right after the first
    /// sound.</summary>
    public const int FirstAudioBytes = 14_400;
    /// <summary>The reader hands over at most this much at a time (50 ms of audio).</summary>
    public const int ReadChunkBytes = 2_400;
    /// <summary>How long a playing piece may wait for its next audio before it is given up on.</summary>
    public static readonly TimeSpan StallTime = TimeSpan.FromSeconds(3);

    private readonly object stateLock = new();
    private readonly Queue<byte[]> chunks = new();
    private int bufferedBytes;
    private bool isFinished;
    private bool isCancelled;
    private Exception? failure;
    private CancellationTokenSource? reader;
    /// <summary>Completed (and replaced) on every append and at the end, waking whoever waits.</summary>
    private TaskCompletionSource changed = NewSignal();
    private readonly TaskCompletionSource ended = NewSignal();

    public StreamedPcm() { }

    /// <summary>For tests and for audio already known.</summary>
    public StreamedPcm(IEnumerable<byte[]> knownChunks, bool finished)
    {
        foreach (var chunk in knownChunks) Append(chunk);
        if (finished) Finish();
    }

    /// <summary>Stopped by <see cref="Cancel"/> (a discarded piece, esc, a new question).</summary>
    public bool IsCancelled
    {
        get { lock (stateLock) return isCancelled; }
    }

    public bool IsFinished
    {
        get { lock (stateLock) return isFinished; }
    }

    /// <summary>Completes when the piece's download has ended, for any reason (all arrived, failed, cancelled); never faults.
    /// SpeechQueue waits on it to keep at most two downloads open at once.</summary>
    public Task Ended => ended.Task;

    /// <summary>The reader's cancellation, cancelled by <see cref="Cancel"/> (at once when the piece has already been cancelled).</summary>
    public void SetReader(CancellationTokenSource readerCancellation)
    {
        bool cancelNow;
        lock (stateLock)
        {
            cancelNow = isCancelled;
            if (!cancelNow) reader = readerCancellation;
        }
        if (cancelNow) TryCancel(readerCancellation);
    }

    public void Append(byte[] chunk)
    {
        TaskCompletionSource wake;
        lock (stateLock)
        {
            if (isFinished || chunk.Length == 0) return;
            chunks.Enqueue(chunk);
            bufferedBytes += chunk.Length;
            wake = TakeSignal();
        }
        wake.TrySetResult();
    }

    /// <summary>The piece has ended: with <paramref name="error"/> when its download failed.</summary>
    public void Finish(Exception? error = null)
    {
        TaskCompletionSource wake;
        lock (stateLock)
        {
            if (isFinished) return;
            isFinished = true;
            failure = error;
            wake = TakeSignal();
        }
        wake.TrySetResult();
        ended.TrySetResult();
    }

    /// <summary>Stops the download and ends the piece; a player waiting on it stops with OperationCanceledException.</summary>
    public void Cancel()
    {
        CancellationTokenSource? cancelling;
        lock (stateLock)
        {
            isCancelled = true;
            cancelling = reader;
            reader = null;
        }
        if (cancelling is not null) TryCancel(cancelling);
        Finish(new OperationCanceledException("the streamed piece was stopped"));
    }

    /// <summary>Returns when <paramref name="minimumBytes"/> are buffered or the piece has ended; throws the piece's failure
    /// when it ended with nothing to play.</summary>
    public async Task WaitForFirstAudioAsync(int minimumBytes = FirstAudioBytes, CancellationToken cancellationToken = default)
    {
        while (true)
        {
            Task signal;
            lock (stateLock)
            {
                if (bufferedBytes >= minimumBytes || isFinished)
                {
                    if (bufferedBytes == 0 && failure is not null) throw failure;
                    return;
                }
                signal = changed.Task;
            }
            await signal.WaitAsync(cancellationToken).ConfigureAwait(false);
        }
    }

    /// <summary>The next chunk, or null once the piece has ended. Waits up to <paramref name="stallTime"/> for one to arrive,
    /// then throws <see cref="StalledException"/>.</summary>
    public async Task<byte[]?> NextChunkAsync(TimeSpan stallTime, CancellationToken cancellationToken = default)
    {
        while (true)
        {
            Task signal;
            lock (stateLock)
            {
                if (chunks.Count > 0)
                {
                    var chunk = chunks.Dequeue();
                    bufferedBytes -= chunk.Length;
                    return chunk;
                }
                if (isFinished)
                {
                    if (failure is not null) throw failure;
                    return null;
                }
                signal = changed.Task;
            }
            try
            {
                await signal.WaitAsync(stallTime, cancellationToken).ConfigureAwait(false);
            }
            catch (TimeoutException)
            {
                throw new StalledException();
            }
        }
    }

    /// <summary>
    /// Copies <paramref name="source"/> into <paramref name="into"/> as it arrives, then ends the piece (with the error when
    /// the download failed). <paramref name="owner"/> (the HTTP response) is disposed when the reading ends. Run as the
    /// stream's reader, with the token <see cref="SetReader"/> was given. <paramref name="timeoutToken"/> is the download's
    /// own time limit (linked into <paramref name="cancellationToken"/>): when it is what stopped the reading, the piece
    /// fails with a TimeoutException, so the queue hands the rest of the answer to another voice rather than taking it
    /// for a stop.
    /// </summary>
    public static async Task ReadAsync(Stream source, StreamedPcm into, IDisposable? owner, CancellationToken cancellationToken,
                                       CancellationToken timeoutToken = default)
    {
        try
        {
            var buffer = new byte[ReadChunkBytes];
            while (true)
            {
                var read = await source.ReadAsync(buffer.AsMemory(0, buffer.Length), cancellationToken).ConfigureAwait(false);
                if (read == 0) break;
                into.Append(buffer.AsSpan(0, read).ToArray());
            }
            into.Finish();
        }
        catch (Exception error)
        {
            Exception ending;
            if (timeoutToken.IsCancellationRequested && !into.IsCancelled) ending = new TimeoutException("the free voice's download ran out of time", error);
            else if (cancellationToken.IsCancellationRequested) ending = new OperationCanceledException("the streamed piece was stopped", error);
            else ending = error;
            into.Finish(ending);
        }
        finally
        {
            try { source.Dispose(); } catch (Exception) { }
            try { owner?.Dispose(); } catch (Exception) { }
        }
    }

    private TaskCompletionSource TakeSignal()
    {
        var current = changed;
        changed = NewSignal();
        return current;
    }

    private static TaskCompletionSource NewSignal() => new(TaskCreationOptions.RunContinuationsAsynchronously);

    private static void TryCancel(CancellationTokenSource source)
    {
        try { source.Cancel(); }
        catch (ObjectDisposedException) { }
    }
}

/// <summary>Turns arbitrary byte chunks into whole 16-bit samples: a sample split across two chunks keeps its first byte
/// until the next chunk.</summary>
public sealed class Pcm16Reassembler
{
    private byte? carried;

    /// <summary>The whole samples in <paramref name="chunk"/> (with the byte carried from the last one), as little-endian bytes.</summary>
    public byte[] WholeSampleBytes(ReadOnlySpan<byte> chunk)
    {
        var total = chunk.Length + (carried.HasValue ? 1 : 0);
        var whole = new byte[total - total % 2];
        var index = 0;
        var source = 0;
        if (carried is { } first && whole.Length > 0)
        {
            whole[index++] = first;
            carried = null;
        }
        while (index < whole.Length) whole[index++] = chunk[source++];
        if (source < chunk.Length) carried = chunk[source];
        return whole;
    }

    public short[] Samples(ReadOnlySpan<byte> chunk)
    {
        var bytes = WholeSampleBytes(chunk);
        var samples = new short[bytes.Length / 2];
        for (var sample = 0; sample < samples.Length; sample++)
        {
            samples[sample] = (short)(bytes[2 * sample] | (bytes[2 * sample + 1] << 8));
        }
        return samples;
    }
}

/// <summary>Plays a <see cref="StreamedPcm"/> through an <see cref="IStreamingPcmPlayer"/> (the platform's buffered output).</summary>
public static class StreamedPcmPlayback
{
    /// <summary>A piece returns once the output holds no more than this: the next piece's audio then follows it in
    /// the same output without a gap. Waiting for silence plus a 200 ms tail added ~0.25 s between sentences
    /// (heard in a loopback recording on the PC, 2026-12-03).</summary>
    public static readonly TimeSpan HandOver = TimeSpan.FromMilliseconds(60);

    /// <summary>
    /// Plays <paramref name="stream"/> to its end and returns once it has been heard. Throws
    /// <see cref="StreamedPcm.StalledException"/> when it stops arriving for <see cref="StreamedPcm.StallTime"/>; cancelling
    /// stops the audio at once. On any failure the stream's download is stopped and the output flushed.
    /// </summary>
    public static async Task PlayToCompletionAsync(StreamedPcm stream, IStreamingPcmPlayer output, CancellationToken cancellationToken = default)
    {
        var reassembler = new Pcm16Reassembler();
        try
        {
            output.Start();
            while (await stream.NextChunkAsync(StreamedPcm.StallTime, cancellationToken).ConfigureAwait(false) is { } chunk)
            {
                cancellationToken.ThrowIfCancellationRequested();
                var whole = reassembler.WholeSampleBytes(chunk);
                if (whole.Length > 0) output.Enqueue(whole);
            }
            // Every chunk is queued; hand over while the last few milliseconds still play.
            while (output.IsPlaybackActive && output.BufferedDuration > HandOver) await Task.Delay(10, cancellationToken).ConfigureAwait(false);
        }
        catch
        {
            stream.Cancel();
            output.Flush();
            throw;
        }
    }

    /// <summary>The whole of <paramref name="stream"/> once it has arrived (for a player that cannot play as it arrives).</summary>
    public static async Task<byte[]> CollectAsync(StreamedPcm stream, CancellationToken cancellationToken = default)
    {
        using var collected = new MemoryStream();
        var reassembler = new Pcm16Reassembler();
        try
        {
            while (await stream.NextChunkAsync(AnswerVoicePlayer.ResourceTimeout, cancellationToken).ConfigureAwait(false) is { } chunk)
            {
                collected.Write(reassembler.WholeSampleBytes(chunk));
            }
        }
        catch
        {
            stream.Cancel();
            throw;
        }
        return collected.ToArray();
    }
}

/// <summary>PCM16 mono wrapped in a WAV header, for a streamed piece handed on as whole audio.</summary>
public static class Pcm16Wav
{
    public static byte[] From(byte[] pcm16, int sampleRate)
    {
        using var output = new MemoryStream(44 + pcm16.Length);
        using (var writer = new BinaryWriter(output, System.Text.Encoding.ASCII, leaveOpen: true))
        {
            writer.Write("RIFF"u8);
            writer.Write(36 + pcm16.Length);
            writer.Write("WAVE"u8);
            writer.Write("fmt "u8);
            writer.Write(16);
            writer.Write((short)1);
            writer.Write((short)1);
            writer.Write(sampleRate);
            writer.Write(sampleRate * 2);
            writer.Write((short)2);
            writer.Write((short)16);
            writer.Write("data"u8);
            writer.Write(pcm16.Length);
            writer.Write(pcm16);
        }
        return output.ToArray();
    }
}

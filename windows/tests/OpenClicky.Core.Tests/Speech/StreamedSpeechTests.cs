// Ports StreamedSpeechTests.swift: the free voice's streamed pieces. A sample split across chunks comes out whole,
// a piece that stops arriving while it plays is given up on, the first audio is waited for before a fetch returns,
// a cancelled stream stops its download, and pieces fetched ahead of a cancelled answer stop downloading.

using System.Collections.Concurrent;
using System.Text;
using OpenClicky.Core.Platform;
using OpenClicky.Core.Speech;

namespace OpenClicky.Core.Tests.Speech;

public class StreamedSpeechTests
{
    private sealed class Refused : Exception;

    [Fact]
    public void ASampleSplitAcrossChunksComesOutWhole()
    {
        var reassembler = new Pcm16Reassembler();
        // 0x1234 and -2 (0xFFFE), little-endian, cut after the first and third byte.
        Assert.Empty(reassembler.Samples([0x34]));
        Assert.Equal(new short[] { 0x1234 }, reassembler.Samples([0x12, 0xFE]));
        Assert.Equal(new short[] { -2 }, reassembler.Samples([0xFF]));
    }

    [Fact]
    public void WholeSampleBytesKeepAnOddByteForTheNextChunk()
    {
        var reassembler = new Pcm16Reassembler();
        Assert.Equal(new byte[] { 1, 2 }, reassembler.WholeSampleBytes([1, 2, 3]));
        Assert.Equal(new byte[] { 3, 4, 5, 6 }, reassembler.WholeSampleBytes([4, 5, 6]));
        Assert.Empty(reassembler.WholeSampleBytes([7]));
    }

    [Fact]
    public async Task ChunksComeOutInOrderThenTheEnd()
    {
        var stream = new StreamedPcm();
        stream.Append([1, 2]);
        stream.Append([3, 4]);
        stream.Finish();
        Assert.Equal(new byte[] { 1, 2 }, await stream.NextChunkAsync(TimeSpan.FromSeconds(1)));
        Assert.Equal(new byte[] { 3, 4 }, await stream.NextChunkAsync(TimeSpan.FromSeconds(1)));
        Assert.Null(await stream.NextChunkAsync(TimeSpan.FromSeconds(1)));
    }

    [Fact]
    public async Task APieceThatStopsArrivingWhilePlayingIsGivenUpOn()
    {
        var stream = new StreamedPcm();
        stream.Append([1, 2]);
        await stream.NextChunkAsync(TimeSpan.FromSeconds(0.2));
        await Assert.ThrowsAsync<StreamedPcm.StalledException>(() => stream.NextChunkAsync(TimeSpan.FromSeconds(0.2)));
    }

    [Fact]
    public async Task AChunkArrivingWithinTheStallTimeIsPlayed()
    {
        var stream = new StreamedPcm();
        _ = Task.Run(async () =>
        {
            await Task.Delay(100);
            stream.Append([9, 9]);
        });
        Assert.Equal(new byte[] { 9, 9 }, await stream.NextChunkAsync(TimeSpan.FromSeconds(10)));
    }

    [Fact]
    public async Task TheFetchWaitsForTheFirstAudio()
    {
        var stream = new StreamedPcm();
        var waited = stream.WaitForFirstAudioAsync(minimumBytes: 4);
        stream.Append([1, 2]);
        await Task.Delay(50);
        Assert.False(waited.IsCompleted);
        stream.Append([3, 4]);
        await waited.WaitAsync(TimeSpan.FromSeconds(10));
    }

    [Fact]
    public async Task AShortFinishedPieceStillReturnsFromTheFirstAudioWait()
    {
        var stream = new StreamedPcm();
        stream.Append([1, 2]);
        stream.Finish();
        // A piece shorter than the minimum still plays.
        await stream.WaitForFirstAudioAsync(minimumBytes: 4_800).WaitAsync(TimeSpan.FromSeconds(10));
    }

    [Fact]
    public async Task AStreamThatFailsBeforeAnyAudioFailsTheFetch()
    {
        var stream = new StreamedPcm();
        var waited = stream.WaitForFirstAudioAsync();
        stream.Finish(new Refused());
        await Assert.ThrowsAsync<Refused>(() => waited.WaitAsync(TimeSpan.FromSeconds(10)));
    }

    [Fact]
    public async Task CancellingAStreamStopsItsDownloadAndItsPlayer()
    {
        var stream = new StreamedPcm();
        using var reader = new CancellationTokenSource();
        stream.SetReader(reader);
        var waiting = stream.NextChunkAsync(TimeSpan.FromSeconds(10));
        await Task.Delay(50);
        stream.Cancel();
        Assert.True(reader.IsCancellationRequested);
        await Assert.ThrowsAnyAsync<OperationCanceledException>(() => waiting.WaitAsync(TimeSpan.FromSeconds(10)));
    }

    [Fact]
    public async Task TheReaderCopiesEveryByteThenEndsAndDisposesWhatItOwns()
    {
        var source = new MemoryStream(Enumerable.Range(0, 5_000).Select(value => (byte)value).ToArray());
        var owner = new Disposed();
        var stream = new StreamedPcm();
        await StreamedPcm.ReadAsync(source, stream, owner, CancellationToken.None);
        var total = 0;
        while (await stream.NextChunkAsync(TimeSpan.FromSeconds(1)) is { } chunk) total += chunk.Length;
        Assert.Equal(5_000, total);
        Assert.True(owner.IsDisposed);
    }

    private sealed class Disposed : IDisposable
    {
        public bool IsDisposed { get; private set; }
        public void Dispose() => IsDisposed = true;
    }

    [Fact]
    public async Task PiecesFetchedAheadOfACancelledAnswerStopDownloading()
    {
        var streams = new ConcurrentQueue<StreamedPcm>();
        var queue = new SpeechQueue(
            (string _, CancellationToken _) =>
            {
                var stream = new StreamedPcm();
                stream.Append([1, 2]);
                streams.Enqueue(stream);
                return Task.FromResult<SpokenAudio>(new SpokenAudio.Streamed(stream));
            },
            async (SpokenAudio _, CancellationToken token) => await Task.Delay(TimeSpan.FromSeconds(10), token));
        queue.Enqueue("one.");
        queue.Enqueue("two.");
        queue.Enqueue("three.");
        using var runCancellation = new CancellationTokenSource();
        var run = queue.RunAsync(() => { }, runCancellation.Token);
        var deadline = DateTime.UtcNow.AddSeconds(10);
        // The third piece waits for the first stream's download to end (at most two downloads at once), so two are open.
        while (streams.Count < 2 && DateTime.UtcNow < deadline) await Task.Delay(20);
        Assert.Equal(2, streams.Count);
        queue.Cancel();
        runCancellation.Cancel();
        await Assert.ThrowsAnyAsync<OperationCanceledException>(() => run.WaitAsync(TimeSpan.FromSeconds(10)));
        // The discard runs as each cancelled fetch is observed; give it a moment.
        deadline = DateTime.UtcNow.AddSeconds(10);
        while (streams.Any(stream => !stream.IsCancelled) && DateTime.UtcNow < deadline) await Task.Delay(20);
        // The pieces fetched ahead never play: they no longer download.
        Assert.All(streams, stream => Assert.True(stream.IsCancelled));
    }

    [Fact]
    public async Task AStreamArrivingAfterTheAnswerFellBackIsDiscarded()
    {
        var late = new StreamedPcm();
        late.Append([1, 2]);
        var session = new AnswerVoiceSession(
            true,
            async (string _, CancellationToken _) =>
            {
                await Task.Delay(TimeSpan.FromSeconds(1.5), CancellationToken.None);
                return new SpokenAudio.Streamed(late);
            },
            (string text, CancellationToken _) => Task.FromResult<SpokenAudio>(new SpokenAudio.Whole(Encoding.UTF8.GetBytes(text))),
            deadline: _ => TimeSpan.FromSeconds(0.2));
        var audio = await session.AudioAsync("one");
        Assert.IsType<SpokenAudio.Whole>(audio);
        var deadline = DateTime.UtcNow.AddSeconds(10);
        while (!late.IsCancelled && DateTime.UtcNow < deadline) await Task.Delay(20);
        Assert.True(late.IsCancelled);
    }

    [Fact]
    public async Task AStreamArrivingForAStoppedAnswerIsDiscarded()
    {
        var stream = new StreamedPcm();
        stream.Append([1, 2]);
        using var stop = new CancellationTokenSource();
        var session = new AnswerVoiceSession(
            true,
            (string _, CancellationToken _) =>
            {
                stop.Cancel();
                return Task.FromResult<SpokenAudio>(new SpokenAudio.Streamed(stream));
            },
            (string text, CancellationToken _) => Task.FromResult<SpokenAudio>(new SpokenAudio.Whole(Encoding.UTF8.GetBytes(text))));
        await Assert.ThrowsAnyAsync<OperationCanceledException>(() => session.AudioAsync("one", stop.Token));
        Assert.True(stream.IsCancelled);
    }

    /// <summary>A buffered output faked: what is enqueued counts as heard at once.</summary>
    private sealed class FakeOutput : IStreamingPcmPlayer
    {
        public readonly List<byte> Heard = [];
        public int Flushes;
        public int SampleRate => StreamedPcm.SampleRate;
        public bool IsPlaybackActive => false;
        public event Action<bool>? PlaybackActiveChanged { add { } remove { } }
        public void Start() { }
        public void Enqueue(ReadOnlySpan<byte> pcm16) { lock (Heard) Heard.AddRange(pcm16.ToArray()); }
        public void Flush() => Interlocked.Increment(ref Flushes);
        public void Stop() { }
        public void Dispose() { }
    }

    /// <summary>An output still playing, holding <see cref="Buffered"/> of audio.</summary>
    private sealed class BufferingOutput : IStreamingPcmPlayer
    {
        public TimeSpan Buffered { get; set; }
        public int SampleRate => StreamedPcm.SampleRate;
        public bool IsPlaybackActive => true;
        public TimeSpan BufferedDuration => Buffered;
        public event Action<bool>? PlaybackActiveChanged { add { } remove { } }
        public void Start() { }
        public void Enqueue(ReadOnlySpan<byte> pcm16) { }
        public void Flush() { }
        public void Stop() { }
        public void Dispose() { }
    }

    /// <summary>The next sentence joins the output while the last ~60 ms still play, so sentences meet with only
    /// their own pause (the PC played ~0.25 s extra between sentences when each waited for silence plus 0.2 s).</summary>
    [Fact]
    public async Task APieceHandsOverWhileItsLastFewMillisecondsStillPlay()
    {
        var stream = new StreamedPcm([[1, 2]], finished: true);
        var output = new BufferingOutput { Buffered = TimeSpan.FromMilliseconds(500) };
        var playing = StreamedPcmPlayback.PlayToCompletionAsync(stream, output);
        await Task.Delay(300);
        Assert.False(playing.IsCompleted);
        output.Buffered = TimeSpan.FromMilliseconds(50);
        await playing.WaitAsync(TimeSpan.FromSeconds(10));
    }

    [Fact]
    public async Task AStreamPlaysToItsEndInWholeSamples()
    {
        var stream = new StreamedPcm([[1], [2, 3], [4]], finished: true);
        var output = new FakeOutput();
        await StreamedPcmPlayback.PlayToCompletionAsync(stream, output);
        Assert.Equal(new byte[] { 1, 2, 3, 4 }, output.Heard);
        Assert.Equal(0, output.Flushes);
    }

    [Fact]
    public async Task StoppingAStreamThatPlaysFlushesItAndStopsItsDownload()
    {
        var stream = new StreamedPcm();
        stream.Append([1, 2]);
        var output = new FakeOutput();
        using var stop = new CancellationTokenSource();
        // The call returns once the player has queued the chunk and is waiting for the next one, so it can be stopped
        // at once. A pause here raced the 3 s stall limit: on a busy CI runner the test's own continuation came later
        // than that, and the player gave up as stalled before it was stopped (2026-12-04).
        var playing = StreamedPcmPlayback.PlayToCompletionAsync(stream, output, stop.Token);
        Assert.Equal(new byte[] { 1, 2 }, output.Heard);
        stop.Cancel();
        await Assert.ThrowsAnyAsync<OperationCanceledException>(() => playing.WaitAsync(TimeSpan.FromSeconds(10)));
        Assert.Equal(1, output.Flushes);
        Assert.True(stream.IsCancelled);
    }

    /// <summary>A player that cannot play as it arrives waits for the whole piece and plays it as PCM16 at 24 kHz.</summary>
    [Fact]
    public async Task APlayerWithoutStreamingPlaysTheWholePieceOnceArrived()
    {
        var player = new WholePcmPlayer();
        var stream = new StreamedPcm();
        var playing = ((IAudioPlayer)player).PlayPcm16StreamToCompletionAsync(stream);
        stream.Append([1, 2, 3]);
        stream.Append([4]);
        stream.Finish();
        await playing.WaitAsync(TimeSpan.FromSeconds(10));
        Assert.Equal(new byte[] { 1, 2, 3, 4 }, player.Played);
        Assert.Equal(StreamedPcm.SampleRate, player.SampleRate);
    }

    private sealed class WholePcmPlayer : IAudioPlayer
    {
        public byte[]? Played;
        public int SampleRate;
        public Task PlayToCompletionAsync(byte[] audio, CancellationToken cancellationToken = default) => Task.CompletedTask;
        public Task PlayPcm16ToCompletionAsync(byte[] pcm16, int sampleRate, CancellationToken cancellationToken = default)
        {
            Played = pcm16;
            SampleRate = sampleRate;
            return Task.CompletedTask;
        }
        public bool IsPlaying => false;
        public void StopPlayback() { }
    }

    [Fact]
    public async Task AStreamedPieceHandedOnWholeBecomesAWav()
    {
        var bytes = await new SpokenAudio.Streamed(new StreamedPcm([[1, 2, 3, 4]], finished: true)).WholeAsync();
        Assert.Equal("RIFF", Encoding.ASCII.GetString(bytes, 0, 4));
        Assert.Equal(48, bytes.Length);
        Assert.Equal(new byte[] { 1, 2, 3, 4 }, bytes[44..]);
    }

    /// <summary>Playback starts with 0.3 s buffered (jitter on weak links), not 0.1 s.</summary>
    [Fact]
    public void TheFirstAudioIsAThirdOfASecond() => Assert.Equal(24_000 * 2 * 3 / 10, StreamedPcm.FirstAudioBytes);

    /// <summary>At most two ElevenLabs requests at once: a streamed fetch returns at its first audio while its download is
    /// still open, so the piece two places on waits for that download to end, not for the fetch to return.</summary>
    [Fact]
    public async Task AThirdPieceWaitsForTheFirstStreamsDownloadToEnd()
    {
        var streams = new ConcurrentDictionary<string, StreamedPcm>();
        var queue = new SpeechQueue(
            (string text, CancellationToken _) =>
            {
                var stream = new StreamedPcm();
                stream.Append([1, 2]);
                streams[text] = stream;
                return Task.FromResult<SpokenAudio>(new SpokenAudio.Streamed(stream));
            },
            async (SpokenAudio _, CancellationToken token) => await Task.Delay(TimeSpan.FromSeconds(30), token));
        using var runCancellation = new CancellationTokenSource();
        var run = queue.RunAsync(() => { }, runCancellation.Token);
        queue.Enqueue("one.");
        queue.Enqueue("two.");
        queue.Enqueue("three.");
        var deadline = DateTime.UtcNow.AddSeconds(10);
        while (streams.Count < 2 && DateTime.UtcNow < deadline) await Task.Delay(20);
        await Task.Delay(300);
        Assert.False(streams.ContainsKey("three."));
        streams["one."].Finish();
        deadline = DateTime.UtcNow.AddSeconds(10);
        while (!streams.ContainsKey("three.") && DateTime.UtcNow < deadline) await Task.Delay(20);
        Assert.True(streams.ContainsKey("three."));
        queue.Cancel();
        runCancellation.Cancel();
        await Assert.ThrowsAnyAsync<OperationCanceledException>(() => run.WaitAsync(TimeSpan.FromSeconds(10)));
    }

    [Fact]
    public async Task AStreamSaysWhenItsDownloadHasEndedForAnyReason()
    {
        var finished = new StreamedPcm();
        Assert.False(finished.Ended.IsCompleted);
        finished.Finish();
        await finished.Ended.WaitAsync(TimeSpan.FromSeconds(10));
        var failed = new StreamedPcm();
        failed.Finish(new Refused());
        await failed.Ended.WaitAsync(TimeSpan.FromSeconds(10));
        var cancelled = new StreamedPcm();
        cancelled.Cancel();
        await cancelled.Ended.WaitAsync(TimeSpan.FromSeconds(10));
    }

    /// <summary>A stream that never ends its body, until the read is cancelled.</summary>
    private sealed class EndlessStream : Stream
    {
        public override bool CanRead => true;
        public override bool CanSeek => false;
        public override bool CanWrite => false;
        public override long Length => throw new NotSupportedException();
        public override long Position { get => 0; set => throw new NotSupportedException(); }
        public override void Flush() { }
        public override int Read(byte[] buffer, int offset, int count) => throw new NotSupportedException();
        public override long Seek(long offset, SeekOrigin origin) => throw new NotSupportedException();
        public override void SetLength(long value) => throw new NotSupportedException();
        public override void Write(byte[] buffer, int offset, int count) => throw new NotSupportedException();
        public override async ValueTask<int> ReadAsync(Memory<byte> buffer, CancellationToken cancellationToken = default)
        {
            await Task.Delay(Timeout.Infinite, cancellationToken);
            return 0;
        }
    }

    /// <summary>The piece's own download limit is a failure the local voice recovers from, never an esc.</summary>
    [Fact]
    public async Task ADownloadThatRunsOutOfTimeFailsWithATimeoutNotAStop()
    {
        using var timeout = new CancellationTokenSource(TimeSpan.FromMilliseconds(100));
        using var download = CancellationTokenSource.CreateLinkedTokenSource(timeout.Token);
        var stream = new StreamedPcm();
        stream.SetReader(download);
        await StreamedPcm.ReadAsync(new EndlessStream(), stream, null, download.Token, timeout.Token).WaitAsync(TimeSpan.FromSeconds(10));
        await Assert.ThrowsAsync<TimeoutException>(() => stream.NextChunkAsync(TimeSpan.FromSeconds(10)));
    }

    [Fact]
    public async Task AStoppedDownloadIsStillAStop()
    {
        using var timeout = new CancellationTokenSource();
        using var download = CancellationTokenSource.CreateLinkedTokenSource(timeout.Token);
        var stream = new StreamedPcm();
        stream.SetReader(download);
        var reading = StreamedPcm.ReadAsync(new EndlessStream(), stream, null, download.Token, timeout.Token);
        stream.Cancel();
        await reading.WaitAsync(TimeSpan.FromSeconds(10));
        await Assert.ThrowsAnyAsync<OperationCanceledException>(() => stream.NextChunkAsync(TimeSpan.FromSeconds(10)));
    }
}

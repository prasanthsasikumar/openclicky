// The checked model download (ModelDownload.swift): the checksum, the install states Settings
// shows, and the conditions an automatic download waits for.

using System.Formats.Tar;
using System.Text;
using ICSharpCode.SharpZipLib.BZip2;
using OpenClicky.Core.Platform;
using OpenClicky.Core.Speech;

namespace OpenClicky.Core.Tests.Speech;

public class ModelDownloadTests
{
    /// <summary>tar, faked: writes a model folder into the folder it is told to unpack into, and checks the model's
    /// final folder is still empty while it does.</summary>
    private sealed class FakeTar(string finalModelFolder) : IProcessRunner
    {
        public bool ModelWasVisibleWhileUnpacking { get; private set; }

        public string? ResolveExecutable(string command) => command;

        public IRunningProcess Start(ProcessLaunchRequest request, CancellationToken cancellationToken = default) => throw new NotSupportedException();

        public Task<ProcessRunResult> RunAsync(ProcessLaunchRequest request, string? standardInput = null, TimeSpan? timeout = null, CancellationToken cancellationToken = default)
        {
            var target = request.Arguments[request.Arguments.ToList().IndexOf("-C") + 1];
            var model = Directory.CreateDirectory(Path.Combine(target, "the-model"));
            File.WriteAllText(Path.Combine(model.FullName, "encoder.onnx"), "half written");
            ModelWasVisibleWhileUnpacking = File.Exists(Path.Combine(finalModelFolder, "encoder.onnx"));
            File.WriteAllText(Path.Combine(model.FullName, "tokens.txt"), "tokens");
            return Task.FromResult(new ProcessRunResult(0, "", "", false));
        }
    }

    /// <summary>A fresh install used Kokoro and Parakeet while tar was still writing them (2026-10-29): the model only
    /// appears in its folder once it is whole.</summary>
    [Fact]
    public async Task AModelAppearsOnlyOnceItIsWhollyUnpacked()
    {
        var folder = Path.Combine(Path.GetTempPath(), $"openclicky-unpack-{Guid.NewGuid():N}");
        Directory.CreateDirectory(folder);
        try
        {
            var modelFolder = Path.Combine(folder, "the-model");
            var tar = new FakeTar(modelFolder);
            await ModelDownload.UnpackAsync("archive.tar.bz2", folder, tar, CancellationToken.None);
            Assert.False(tar.ModelWasVisibleWhileUnpacking);
            Assert.True(File.Exists(Path.Combine(modelFolder, "encoder.onnx")));
            Assert.True(File.Exists(Path.Combine(modelFolder, "tokens.txt")));
            Assert.False(Directory.Exists(Path.Combine(folder, ".unpacking")));
        }
        finally
        {
            Directory.Delete(folder, recursive: true);
        }
    }

    /// <summary>tar, failing the way Windows 10's does on a .tar.bz2 (built without bzip2, it exits 1), after
    /// leaving something half-made behind.</summary>
    private sealed class FailingTar : IProcessRunner
    {
        public int Runs { get; private set; }

        public string? ResolveExecutable(string command) => command;

        public IRunningProcess Start(ProcessLaunchRequest request, CancellationToken cancellationToken = default) => throw new NotSupportedException();

        public Task<ProcessRunResult> RunAsync(ProcessLaunchRequest request, string? standardInput = null, TimeSpan? timeout = null, CancellationToken cancellationToken = default)
        {
            Runs++;
            var target = request.Arguments[request.Arguments.ToList().IndexOf("-C") + 1];
            File.WriteAllText(Path.Combine(target, "left-behind-by-tar"), "half made");
            return Task.FromResult(new ProcessRunResult(1, "", "tar.exe: Error opening archive: Can't initialize filter; unable to run program \"bzip2 -d\"", false));
        }
    }

    /// <summary>A real .tar.bz2 holding the-model/encoder.onnx and the-model/tokens.txt, plus whatever <paramref name="extra"/> adds.</summary>
    private static string WriteArchive(string folder, Action<TarWriter>? extra = null)
    {
        var path = Path.Combine(folder, "the-model.tar.bz2");
        using var file = File.Create(path);
        using var bzip2 = new BZip2OutputStream(file);
        using var tar = new TarWriter(bzip2, TarEntryFormat.Pax);
        AddFile(tar, "the-model/encoder.onnx", "the encoder");
        AddFile(tar, "the-model/tokens.txt", "tokens");
        extra?.Invoke(tar);
        return path;
    }

    private static void AddFile(TarWriter tar, string name, string text) =>
        tar.WriteEntry(new PaxTarEntry(TarEntryType.RegularFile, name) { DataStream = new MemoryStream(Encoding.UTF8.GetBytes(text)) });

    private static async Task InATemporaryFolder(Func<string, Task> body)
    {
        var folder = Path.Combine(Path.GetTempPath(), $"openclicky-unpack-{Guid.NewGuid():N}");
        Directory.CreateDirectory(folder);
        try { await body(folder); }
        finally { Directory.Delete(folder, recursive: true); }
    }

    /// <summary>Windows 10's tar.exe can't read bzip2, so every model download there ended in "tar exited with 1"
    /// (issue #115): when tar fails, the app unpacks the archive itself.</summary>
    [Fact]
    public Task WhenTarFailsTheAppUnpacksTheArchiveItself() => InATemporaryFolder(async folder =>
    {
        var archive = WriteArchive(folder);
        var tar = new FailingTar();
        await ModelDownload.UnpackAsync(archive, folder, tar, CancellationToken.None);
        Assert.Equal(1, tar.Runs);
        Assert.Equal("the encoder", File.ReadAllText(Path.Combine(folder, "the-model", "encoder.onnx")));
        Assert.Equal("tokens", File.ReadAllText(Path.Combine(folder, "the-model", "tokens.txt")));
        Assert.False(File.Exists(Path.Combine(folder, "left-behind-by-tar")));
        Assert.False(Directory.Exists(Path.Combine(folder, ".unpacking")));
    });

    [Fact]
    public Task WhenNeitherTarNorTheAppCanUnpackItTheFailureNamesBothAndNothingIsLeft() => InATemporaryFolder(async folder =>
    {
        var archive = Path.Combine(folder, "the-model.tar.bz2");
        File.WriteAllText(archive, "not an archive");
        var error = await Assert.ThrowsAsync<ModelDownloadException>(() => ModelDownload.UnpackAsync(archive, folder, new FailingTar(), CancellationToken.None));
        Assert.StartsWith("it couldn't be unpacked: tar exited with 1, and unpacking without it failed too (", error.Message);
        Assert.Equal([archive], Directory.EnumerateFileSystemEntries(folder));
    });

    /// <summary>The archive is checksum-pinned, but an entry must still never land outside the model's folder.</summary>
    [Fact]
    public Task AnEntryThatWouldLandOutsideTheFolderIsRefused() => InATemporaryFolder(async folder =>
    {
        var models = Directory.CreateDirectory(Path.Combine(folder, "models")).FullName;
        var archive = WriteArchive(folder, tar => AddFile(tar, "../../escaped.txt", "outside"));
        await Assert.ThrowsAsync<ModelDownloadException>(() => ModelDownload.UnpackAsync(archive, models, new FailingTar(), CancellationToken.None));
        Assert.False(File.Exists(Path.Combine(folder, "escaped.txt")));
        Assert.False(File.Exists(Path.Combine(Path.GetDirectoryName(folder)!, "escaped.txt")));
        Assert.Empty(Directory.EnumerateFileSystemEntries(models));
    });

    [Fact]
    public void TheChecksumIsLowerCaseHexSha256()
    {
        var path = Path.GetTempFileName();
        try
        {
            File.WriteAllText(path, "abc");
            Assert.Equal("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", ModelDownload.Sha256Of(path));
        }
        finally
        {
            File.Delete(path);
        }
    }

    [Fact]
    public void InstallStatesCompareByValueAndSayWhenBusy()
    {
        Assert.Equal(ModelInstallState.Downloading(0.5), ModelInstallState.Downloading(0.5));
        Assert.NotEqual(ModelInstallState.Downloading(0.5), ModelInstallState.Downloading(0.6));
        Assert.Equal(ModelInstallState.Failed("x"), ModelInstallState.Failed("x"));
        Assert.True(ModelInstallState.Downloading(0).IsBusy);
        Assert.True(ModelInstallState.Unpacking.IsBusy);
        Assert.False(ModelInstallState.Installed.IsBusy);
        Assert.False(ModelInstallState.NotInstalled.IsBusy);
        Assert.False(ModelInstallState.Failed("x").IsBusy);
    }

    [Fact]
    public void AnAutomaticDownloadWaitsForAnUnmeteredOnlineNetwork()
    {
        Assert.False(ModelDownload.NetworkIsExpensiveOrConstrained(new FakeNetwork(online: true, metered: false, constrained: false)));
        Assert.True(ModelDownload.NetworkIsExpensiveOrConstrained(new FakeNetwork(online: true, metered: true, constrained: false)));
        Assert.True(ModelDownload.NetworkIsExpensiveOrConstrained(new FakeNetwork(online: true, metered: false, constrained: true)));
        Assert.True(ModelDownload.NetworkIsExpensiveOrConstrained(new FakeNetwork(online: false, metered: false, constrained: false)));
        Assert.Equal(2_000_000_000, ModelDownload.AutomaticDownloadFreeSpace);
    }

    [Fact]
    public void FailuresSayWhatWentWrong()
    {
        Assert.Equal("the download failed: the server answered 404.", ModelDownloadException.DownloadFailed("the server answered 404").Message);
        Assert.Equal("it couldn't be unpacked: tar exited with 1.", ModelDownloadException.UnpackFailed("tar exited with 1").Message);
    }

    [Fact]
    public void FreeSpaceIsReadFromTheDrive() => Assert.True(ModelDownload.FreeSpace(Path.GetTempPath()) > 0);

    private sealed class FakeNetwork(bool online, bool metered, bool constrained) : INetworkReachability
    {
        public bool IsOnline => online;
        public bool IsMetered => metered;
        public bool IsConstrained => constrained;
        public event Action? Changed { add { } remove { } }
        public void Dispose() { }
    }
}

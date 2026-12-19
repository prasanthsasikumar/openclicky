// Issue #111: the model folder the sherpa-onnx engine is given when the profile's name has letters
// outside ASCII.

using OpenClicky.Core.Speech;

namespace OpenClicky.Core.Tests.Speech;

public class SherpaModelPathTests
{
    [Fact]
    public void AnAsciiFolderIsPassedAsItIs()
    {
        var asked = 0;
        var folder = @"C:\Users\brian\AppData\Local\OpenClicky\Models\Parakeet";
        Assert.Equal(folder, SherpaModelPath.ForEngine(folder, _ => { asked++; return @"C:\X"; }));
        Assert.Equal(0, asked);
    }

    [Theory]
    [InlineData(@"C:\Users\José\AppData\Local\OpenClicky\Models\Parakeet", @"C:\Users\JOS~1\AppData\Local\OpenClicky\Models\Parakeet")]
    [InlineData(@"C:\Users\明\AppData\Local\OpenClicky\Models\Parakeet", @"C:\Users\B5A1~1\AppData\Local\OpenClicky\Models\Parakeet")]
    public void AFolderWithOtherLettersGoesByItsShortName(string folder, string shortName)
    {
        Assert.False(SherpaModelPath.IsPlainAscii(folder));
        Assert.Equal(shortName, SherpaModelPath.ForEngine(folder, _ => shortName));
    }

    [Fact]
    public void WithoutAUsableShortNameTheFolderIsPassedAsItIs()
    {
        var folder = @"C:\Users\José\Models";
        Assert.Equal(folder, SherpaModelPath.ForEngine(folder, _ => null));
        Assert.Equal(folder, SherpaModelPath.ForEngine(folder, _ => ""));
        // Short names switched off on the volume: Windows answers with the long name again.
        Assert.Equal(folder, SherpaModelPath.ForEngine(folder, _ => folder));
    }
}

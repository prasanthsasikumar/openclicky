// The path a sherpa-onnx engine is given for a model folder.
//
// sherpa-onnx opens its model files with narrow (byte) paths. .NET hands it UTF-8, and on Windows
// the C runtime reads those bytes in the system's ANSI code page, so a folder under a profile whose
// name has letters outside ASCII (C:\Users\José, C:\Users\明) "does not exist" to the engine while
// File.Exists says it does. The engine then hands back a dead recogniser rather than an error, and
// the first result read from it throws "Object reference not set to an instance of an object"
// (issue #111; the dead engine and that exact message were reproduced on 2026-12-13 with a model
// file the engine could not find). Windows' short (8.3) name for such a folder is plain ASCII, so
// that is what the engine gets.

namespace OpenClicky.Core.Speech;

public static class SherpaModelPath
{
    /// <summary>Whether every character survives a narrow-path API whatever the code page.</summary>
    public static bool IsPlainAscii(string path) => path.All(character => character < 128);

    /// <summary>
    /// <paramref name="modelFolder"/> as the engine can open it: itself when it is plain ASCII, else
    /// its short name from <paramref name="shortPathOf"/> when Windows has one that is. A volume with
    /// short names switched off has none, and the folder is then passed as it is.
    /// </summary>
    public static string ForEngine(string modelFolder, Func<string, string?> shortPathOf)
    {
        if (IsPlainAscii(modelFolder)) return modelFolder;
        var shortPath = shortPathOf(modelFolder);
        return !string.IsNullOrEmpty(shortPath) && IsPlainAscii(shortPath) ? shortPath : modelFolder;
    }
}

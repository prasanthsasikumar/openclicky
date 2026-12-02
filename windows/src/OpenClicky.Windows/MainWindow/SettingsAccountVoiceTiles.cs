// Settings → Clicky → Voice: the free voice's gallery. A tile per voice (symbol, name, one-word trait); clicking one plays
// its bundled sample, makes it the free voice and makes the free voice the one that speaks, so someone with their own
// voice key hears what they picked. The symbols are Segoe UI Emoji characters drawn in one colour, which every Windows
// has; the chosen tile has the accent border and the pointer tiles' check.
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using OpenClicky.Core.Configuration;
using OpenClicky.Core.Localization;
using OpenClicky.Core.Platform;
using OpenClicky.Core.Settings;
using OpenClicky.Core.Speech;

namespace OpenClicky.Windows.AppWindow;

internal static class AccountVoiceTiles
{
    private static CancellationTokenSource? playing;

    /// <summary>The card: title, how it works, then a tile per voice, four to a row.</summary>
    public static UIElement Card(ISettingsServices services, IAudioPlayer player, bool freeVoiceSpeaks)
    {
        var list = AccountVoices.Bundled;
        var chosenId = list.Resolved(OpenClickyConfiguration.Settings.AccountVoiceId).Id;
        var grid = new UniformGrid { Columns = 4, Margin = new Thickness(0, 10, 0, 0) };
        foreach (var voice in list.All)
        {
            grid.Children.Add(Tile(voice, isChosen: freeVoiceSpeaks && voice.Id == chosenId, () =>
            {
                _ = PlaySampleAsync(voice, player);
                services.PickAccountVoice(voice);
                ShellSettingsRevision.NoteChanged();
            }));
        }
        return Ui.Card(Ui.VStack(0,
            Ui.TitleAndDetail(L.T("Free voice"), L.T("Tap a voice to hear it. Answers use it from the next question."), ""),
            grid));
    }

    /// <summary>Plays <paramref name="voice"/>'s sample, stopping the one before it; a missing file is logged.</summary>
    private static async Task PlaySampleAsync(AccountVoice voice, IAudioPlayer player)
    {
        playing?.Cancel();
        var mine = playing = new CancellationTokenSource();
        var path = AccountVoices.SamplePath(voice);
        if (path is null)
        {
            AppLog.Write($"voice: no sample for {voice.Id}");
            return;
        }
        try
        {
            await player.PlayToCompletionAsync(await File.ReadAllBytesAsync(path, mine.Token), mine.Token);
        }
        catch (OperationCanceledException) { }
        catch (Exception error)
        {
            AppLog.Write($"voice: sample failed: {error.Message}");
        }
    }

    private static Button Tile(AccountVoice voice, bool isChosen, Action onChoose)
    {
        var symbol = new TextBlock
        {
            Text = Symbol(voice.Icon),
            FontFamily = new FontFamily("Segoe UI Emoji, Segoe UI Symbol"),
            FontSize = 20,
            HorizontalAlignment = HorizontalAlignment.Center,
        };
        symbol.SetResourceReference(TextBlock.ForegroundProperty, SettingsLook.Accent);
        var name = Ui.Text(voice.Name, SettingsLook.RowTitleSize, SettingsLook.TextPrimary, FontWeights.SemiBold, wrap: false);
        name.HorizontalAlignment = HorizontalAlignment.Center;
        name.Margin = new Thickness(0, 4, 0, 0);
        var trait = Ui.Text(voice.Trait, SettingsLook.CaptionSize, SettingsLook.TextSecondary, wrap: false);
        trait.HorizontalAlignment = HorizontalAlignment.Center;
        var face = new Border
        {
            CornerRadius = new CornerRadius(8),
            BorderThickness = new Thickness(isChosen ? 2 : 1),
            Padding = new Thickness(6, 10, 6, 10),
            Child = Ui.VStack(0, symbol, name, trait),
        };
        face.SetResourceReference(Border.BackgroundProperty, isChosen ? SettingsLook.Selection : SettingsLook.SubtleFill);
        face.SetResourceReference(Border.BorderBrushProperty, isChosen ? SettingsLook.Accent : SettingsLook.CardStroke);
        var faceAndCheck = new Grid();
        faceAndCheck.Children.Add(face);
        if (isChosen)
        {
            var check = PointerTiles.Check();
            check.HorizontalAlignment = HorizontalAlignment.Right;
            check.VerticalAlignment = VerticalAlignment.Top;
            check.Margin = new Thickness(0, 5, 5, 0);
            faceAndCheck.Children.Add(check);
        }
        var button = new Button
        {
            Content = faceAndCheck,
            Cursor = Cursors.Hand,
            Template = Ui.TransparentButtonTemplate(),
            Padding = new Thickness(0),
            Margin = new Thickness(0, 0, 8, 8),
            HorizontalAlignment = HorizontalAlignment.Stretch,
            HorizontalContentAlignment = HorizontalAlignment.Stretch,
            ToolTip = $"{voice.Name}, {voice.Trait}",
        };
        Ui.AutomationProperties(button, $"{voice.Name}, {voice.Trait}{(isChosen ? ", selected" : "")}");
        button.Click += (_, _) => onChoose();
        return button;
    }

    /// <summary>The character for a list icon key; an unknown key gets a speaker.</summary>
    public static string Symbol(string icon) => icon switch
    {
        "leaf" => "\U0001F343", "water" => "\U0001F30A", "book" => "\U0001F4D6", "briefcase" => "\U0001F4BC",
        "sun" => "☀", "sparkles" => "✨", "moon" => "\U0001F319", "flame" => "\U0001F525",
        "radio" => "\U0001F4FB", "heart" => "❤", "shield" => "\U0001F6E1", "mountain" => "⛰",
        "cloud" => "☁", "cup" => "☕", "tree" => "\U0001F333", "bolt" => "⚡",
        _ => "\U0001F50A",
    };
}

//
//  NextQuestionsWindow.cs
//  OpenClicky (Windows)
//
//  Next questions (Core/Answers/NextQuestions) as light HeyClicky-style cards under the island, each with Do it / Adjust / Nah.
//  It never takes the keyboard unless someone chooses Adjust, and goes when tapped, closed,
//  withdrawn (a new question, esc) or after NextQuestions.ShownFor. The card is also built on its own for the demo.
//

using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Effects;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using OpenClicky.Core.Answers;
using OpenClicky.Windows.Overlay;
using OpenClicky.Windows.Theme;
using static OpenClicky.Windows.Island.IslandUi;

namespace OpenClicky.Windows.Companion;

public sealed class NextQuestionsWindow(Dispatcher dispatcher)
{
    private const double CardWidth = 238;
    private const double ShadowMargin = 14;

    private Window? window;
    private DispatcherTimer? hideTimer;

    /// <summary>Shows <paramref name="questions"/>; <paramref name="ask"/> hears the one tapped.</summary>
    public void Show(IReadOnlyList<string> questions, Action<string> ask, Action dismiss) => dispatcher.BeginInvoke(() =>
    {
        Close();
        var cards = questions.Take(3).ToArray();
        var shown = new Window
        {
            Title = "OpenClicky next questions",
            SizeToContent = SizeToContent.Height,
            Width = CardWidth * cards.Length + 10 * Math.Max(0, cards.Length - 1) + ShadowMargin * 2,
        };
        shown.Content = new Border
        {
            Padding = new Thickness(ShadowMargin),
            Child = Card(cards, question => { Close(); ask(question); }, () => { Close(); dismiss(); }),
        };
        FloatingWindowSupport.Configure(shown, clickThrough: false);
        var area = SystemParameters.WorkArea;
        shown.WindowStartupLocation = WindowStartupLocation.Manual;
        shown.Left = area.Left + (area.Width - shown.Width) / 2;
        shown.Top = area.Top + 64;
        window = shown;
        shown.Closed += (_, _) => { if (ReferenceEquals(window, shown)) window = null; };
        hideTimer = new DispatcherTimer(NextQuestions.ShownFor, DispatcherPriority.Normal, (_, _) => Close(), dispatcher);
        shown.Show();
    });

    public void Hide() => dispatcher.BeginInvoke(Close);

    private void Close()
    {
        hideTimer?.Stop();
        hideTimer = null;
        window?.Close();
        window = null;
    }

    /// <summary>One HeyClicky-style suggestion card per follow-up question, in a row under the top island.</summary>
    public static FrameworkElement Card(IReadOnlyList<string> questions, Action<string> ask, Action close)
    {
        var secondary = DS.Brush(DS.Hex("#727782"));
        var row = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Center };
        foreach (var question in questions.Take(3))
        {
            Border? tile = null;
            var content = new StackPanel { Width = CardWidth - 30 };
            var head = new DockPanel { Margin = new Thickness(0, 0, 0, 8) };
            var brand = Text("✦", 11, DS.Brush(DS.Hex("#5879D8")), FontWeights.Bold);
            DockPanel.SetDock(brand, Dock.Left);
            head.Children.Add(brand);
            var time = Text("now", 9, secondary);
            DockPanel.SetDock(time, Dock.Right);
            head.Children.Add(time);
            head.Children.Add(Text("  OPENCLICKY · NEXT STEP", 8, secondary, FontWeights.SemiBold));

            var label = Text(question, 13, DS.Brush(DS.Hex("#252A33")), FontWeights.Medium, wrapping: TextWrapping.Wrap);
            label.MaxHeight = 56;
            var icon = SuggestionSketch(question);
            var stack = new StackPanel();
            stack.Children.Add(head);
            var body = new DockPanel();
            DockPanel.SetDock(icon, Dock.Right);
            body.Children.Add(icon);
            body.Children.Add(label);
            stack.Children.Add(body);
            var actions = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 11, 0, 0) };
            var doButton = ActionChip("Do it", () => { close(); ask(question); }, primary: true);
            actions.Children.Add(doButton);
            var adjustButton = ActionChip("Adjust", () => ShowAdjustment(content, question, ask, close), primary: false);
            actions.Children.Add(adjustButton);
            var nahButton = ActionChip("Nah", close, primary: false);
            actions.Children.Add(nahButton);
            stack.Children.Add(actions);
            tile = new Border
            {
                Width = CardWidth,
                MinHeight = 145,
                Background = DS.Brush(DS.Hex("#F7F5EF")),
                BorderBrush = DS.Brush(DS.Hex("#DFDDD6")),
                BorderThickness = new Thickness(1),
                CornerRadius = new CornerRadius(14),
                Padding = new Thickness(15, 12, 15, 12),
                Margin = new Thickness(0, 0, 10, 0),
                Child = stack,
                Effect = new DropShadowEffect { Color = Colors.Black, BlurRadius = 14, ShadowDepth = 3, Opacity = 0.22, RenderingBias = RenderingBias.Performance },
            };
            row.Children.Add(tile);
        }
        return row;
    }

    private static FrameworkElement SuggestionSketch(string question)
    {
        var sketch = new Canvas { Width = 52, Height = 38, Margin = new Thickness(6, 0, 0, 0), Background = DS.Brush(DS.Hex("#F0EFE9")) };
        var blue = DS.Brush(DS.Hex("#5879D8"));
        var purple = DS.Brush(DS.Hex("#8D75C4"));
        var points = new[] { new Point(4, 28), new Point(15, 21), new Point(25, 24), new Point(37, 10), new Point(47, 15) };
        for (var index = 0; index < points.Length - 1; index++)
            sketch.Children.Add(new System.Windows.Shapes.Line { X1 = points[index].X, Y1 = points[index].Y, X2 = points[index + 1].X, Y2 = points[index + 1].Y, Stroke = blue, StrokeThickness = 1.8 });
        foreach (var point in points)
        {
            var dot = new System.Windows.Shapes.Ellipse { Width = 4, Height = 4, Fill = purple };
            Canvas.SetLeft(dot, point.X - 2);
            Canvas.SetTop(dot, point.Y - 2);
            sketch.Children.Add(dot);
        }
        if (question.Contains("example", StringComparison.OrdinalIgnoreCase))
        {
            var frame = new System.Windows.Shapes.Rectangle { Width = 26, Height = 18, Stroke = blue, StrokeThickness = 1 };
            Canvas.SetLeft(frame, 13);
            Canvas.SetTop(frame, 9);
            sketch.Children.Add(frame);
        }
        return new Border { CornerRadius = new CornerRadius(5), Child = sketch };
    }

    private static FrameworkElement ActionChip(string title, Action clicked, bool primary)
    {
        var button = Clickable(Text(title, 9, primary ? DS.Brush(DS.Hex("#2858C8")) : DS.Brush(DS.Hex("#50545D")), FontWeights.SemiBold),
            clicked, title, primary ? DS.Brush(DS.Hex("#E6EDFF")) : DS.Brush(DS.Hex("#ECEAE4")), new CornerRadius(8));
        button.Padding = new Thickness(8, 4, 8, 4);
        button.Margin = new Thickness(0, 0, 5, 0);
        return button;
    }

    private static void ShowAdjustment(Panel content, string original, Action<string> ask, Action close)
    {
        content.Children.Clear();
        var edit = new TextBox
        {
            Text = original, AcceptsReturn = true, TextWrapping = TextWrapping.Wrap,
            MinHeight = 56, MaxHeight = 80, FontSize = 12,
            VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
        };
        content.Children.Add(Text("Adjust this follow-up", 9, DS.Brush(DS.Hex("#727782")), FontWeights.SemiBold));
        content.Children.Add(edit);
        content.Children.Add(ActionChip("Use this", () =>
        {
            var revised = edit.Text.Trim();
            if (revised.Length == 0) return;
            close();
            ask(revised);
        }, primary: true));
        edit.Focus();
        edit.SelectAll();
    }

    /// <summary>The demo: the card for <paramref name="questions"/>, drawn offscreen to a PNG.</summary>
    public static string SaveDemo(string path, IReadOnlyList<string> questions)
    {
        var frame = new Border { Padding = new Thickness(ShadowMargin), Background = DS.Brush(DS.Hex("#C9CED6")), Child = Card(questions, _ => { }, () => { }) };
        frame.Measure(new Size(double.PositiveInfinity, double.PositiveInfinity));
        frame.Arrange(new Rect(frame.DesiredSize));
        frame.UpdateLayout();
        var bitmap = new RenderTargetBitmap((int)Math.Ceiling(frame.ActualWidth * 2), (int)Math.Ceiling(frame.ActualHeight * 2), 192, 192, PixelFormats.Pbgra32);
        bitmap.Render(frame);
        var encoder = new PngBitmapEncoder();
        encoder.Frames.Add(BitmapFrame.Create(bitmap));
        Directory.CreateDirectory(System.IO.Path.GetDirectoryName(System.IO.Path.GetFullPath(path))!);
        using var file = File.Create(path);
        encoder.Save(file);
        return path;
    }
}

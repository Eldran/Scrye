using System.Globalization;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Media;
using Avalonia.Media.Immutable;
using Scrye.App.Services;
using Scrye.App.ViewModels;

namespace Scrye.App.Controls;

/// <summary>What the drawn HUD widgets of API 1.26 (<see cref="MeterListView"/>,
/// <see cref="StatGridView"/>, <see cref="EntryListView"/>) share: the two typefaces, text
/// measuring, and colours looked up in the scheme that is current when the frame is drawn -
/// so a scheme change needs only a redraw, which the view models ask for through
/// <c>Stamp</c>.</summary>
internal static class HudDraw
{
    public const string Mono = "Cascadia Mono, Consolas, DejaVu Sans Mono, Liberation Mono, monospace";
    public static readonly Typeface Ui = new(FontFamily.Default);
    public static readonly Typeface UiBold = new(FontFamily.Default, FontStyle.Normal, FontWeight.SemiBold);
    public static readonly Typeface Num = new(Mono);
    public static readonly Typeface NumBold = new(new FontFamily(Mono), FontStyle.Normal, FontWeight.SemiBold);

    public static IImmutableBrush Brush(Color c) => new ImmutableSolidColorBrush(c);

    /// <summary>A plugin's colour word (hex or theme token), or the fallback.</summary>
    public static Color Colour(string? spec, Color fallback) => HudColor.Resolve(spec) ?? fallback;

    public static FormattedText Text(string s, Typeface face, double size, IBrush brush) =>
        new(s, CultureInfo.InvariantCulture, FlowDirection.LeftToRight, face, size, brush);

    /// <summary><paramref name="s"/> cut to fit <paramref name="width"/>, with an ellipsis.</summary>
    public static FormattedText Fit(string s, Typeface face, double size, IBrush brush, double width) =>
        Fit(s, face, size, brush, width, out _);

    /// <summary>The same, saying how many of <paramref name="s"/>'s own characters are still
    /// shown (all of them when nothing was cut; the ellipsis is not one of them).</summary>
    public static FormattedText Fit(string s, Typeface face, double size, IBrush brush, double width, out int shown)
    {
        FormattedText ft = Text(s, face, size, brush);
        shown = s.Length;
        if (ft.Width <= width || s.Length <= 1) return ft;
        int n = s.Length;
        while (n > 1)
        {
            n--;
            string cut = s.Substring(0, n).TrimEnd();
            shown = cut.Length;
            ft = Text(cut + "…", face, size, brush);
            if (ft.Width <= width) break;
        }
        return ft;
    }

    /// <summary>Gives a field that is not one colour throughout its colours back: each span of
    /// the field takes the colour its markup gave it, and words the markup left plain take
    /// <paramref name="plain"/>. Text that <see cref="Fit"/> cut away is simply not painted.</summary>
    public static FormattedText Paint(FormattedText ft, Scrye.Core.Plugins.RichField field, Color plain, int shown)
    {
        if (field.Spans is not { } spans) return ft;
        int n = Math.Min(shown, field.Text.Length);
        foreach (Scrye.Core.Plugins.RichSpan s in spans)
        {
            if (s.Start >= n) continue;
            int len = Math.Min(s.Length, n - s.Start);
            Color c = s.Colour is { } rgb ? Color.FromRgb(rgb.R, rgb.G, rgb.B) : plain;
            ft.SetForegroundBrush(Brush(c), s.Start, len);
        }
        return ft;
    }

    public static ThemeScheme Theme => ThemeService.Current;

    /// <summary>A theme-token name as the markup parser wants it resolved.</summary>
    public static Scrye.Core.Text.Rgb? Token(string name) =>
        HudColor.Resolve(name) is { } c ? new Scrye.Core.Text.Rgb(c.R, c.G, c.B) : null;

    /// <summary>A row's field with its markup taken off (see <c>HudRows.Field</c>).</summary>
    public static Scrye.Core.Plugins.RichField Rich(string raw) => Scrye.Core.Plugins.HudRows.Field(raw, Token);

    /// <summary>The colour a field is drawn in: the row's own colour word first, then what the
    /// field's markup gave it, then the fallback.</summary>
    public static Color Colour(string? spec, Scrye.Core.Plugins.RichField field, Color fallback) =>
        HudColor.Resolve(spec) ?? (field.Colour is { } c ? Color.FromRgb(c.R, c.G, c.B) : fallback);

    /// <summary>What the right or left button does on a linked field, as the <c>text</c> widget
    /// does it: right shows the link's menu, else runs its rclick=; left runs its click=.
    /// Returns true when the press was used.</summary>
    public static bool Press(Control owner, Scrye.Core.Text.LinkInfo link, bool right, System.Windows.Input.ICommand cmd)
    {
        if (right)
        {
            if (link.Menu is { Count: > 0 } menu)
            {
                PluginMenu.Show(owner, menu, new MenuChoice(cmd));
                return true;
            }
            if (link.RightAction is not { Length: > 0 } ra) return false;
            link = link with { Action = ra, Prompt = false };
        }
        else if (link.Action.Length == 0 && !link.IsUrl) return false;
        if (cmd.CanExecute(link)) cmd.Execute(link);
        return true;
    }

    /// <summary>A chosen menu entry's command, run through the same link command a click is.</summary>
    private sealed class MenuChoice : System.Windows.Input.ICommand
    {
        private readonly System.Windows.Input.ICommand _link;
        public MenuChoice(System.Windows.Input.ICommand link) => _link = link;
        public bool CanExecute(object? p) => p is string { Length: > 0 };
        public void Execute(object? p)
        {
            if (p is not string { Length: > 0 } cmd) return;
            var li = new Scrye.Core.Text.LinkInfo(cmd, IsUrl: false);
            if (_link.CanExecute(li)) _link.Execute(li);
        }
        public event EventHandler? CanExecuteChanged { add { } remove { } }
    }
}

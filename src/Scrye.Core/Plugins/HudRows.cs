using System.Globalization;
using Scrye.Core.Text;

namespace Scrye.Core.Plugins;

/// <summary>One bar of a <c>meters</c> widget (API 1.26).</summary>
public readonly record struct MeterRow(string Label, double Value, double Max, string Caption,
                                       string? From, string? To, string? CaptionColor)
{
    /// <summary>How much of the bar is filled, 0-1. A value over the maximum fills the bar;
    /// the caption is the plugin's own text and still says what the number is.</summary>
    public double Fraction => Max > 0 ? Math.Clamp(Value / Max, 0, 1) : 0;
}

/// <summary>One tile of a <c>stats</c> widget (API 1.26). <see cref="PipsOf"/> above zero
/// draws a row of dots, <see cref="PipsHave"/> of them filled.</summary>
public readonly record struct StatRow(string Label, string Value, string? Color, int PipsHave, int PipsOf)
{
    public bool HasPips => PipsOf > 0;
}

/// <summary>What an <c>entries</c> line is: a row, a heading over the rows after it (the line
/// starts with <c># </c>), or a row that belongs to the one above it (it starts with
/// <c>&gt; </c> and is drawn indented), or a line of text under the row above (it starts with
/// <c>| </c>: the rest is ONE piece of markup, tabs and all, drawn in the fixed-width face
/// with every run in its own colour and every link its own - a report that opens under a row).</summary>
public enum EntryKind { Row, Heading, Sub, Text }

/// <summary>One row of an <c>entries</c> widget (API 1.26).</summary>
public readonly record struct EntryRow(string Title, string Note, string Badge,
                                       string? BadgeColor, string? TitleColor)
{
    public EntryKind Kind { get; init; }
}

/// <summary>One field of a row with its markup taken off: the words to draw, the colour and
/// weight the markup gave them (null / false when it gave none), and the link it put on them
/// (<c>click=</c>, <c>rclick=</c>, <c>menu=</c>), if any.</summary>
public readonly record struct RichField(string Text, Rgb? Colour, bool Bold, LinkInfo? Link)
{
    /// <summary>Set only when the field's words are not all one colour and weight: each stretch
    /// of <see cref="Text"/> with the colour its markup gave it (null: none), so a note such as
    /// "460d  10 timber" can show what is covered in green and what is missing in red. A field
    /// in one style throughout has no spans and is drawn in <see cref="Colour"/>.</summary>
    public IReadOnlyList<RichSpan>? Spans { get; init; }
}

/// <summary>A stretch of a <see cref="RichField"/>'s text in one style.</summary>
public readonly record struct RichSpan(int Start, int Length, Rgb? Colour, bool Bold);

/// <summary>
/// The line formats of the bound widgets added in API 1.26, in one place so the desktop's
/// controls, the tests and anything else that reads them agree. Each widget is bound to one
/// state path holding newline-separated rows of tab-separated fields - the same shape
/// <c>list</c>, <c>table</c> and <c>barlist</c> use, for the same reason: a panel's widget set
/// is fixed once it is built, so what varies has to be the content of one widget.
///
/// <para>Nothing here throws. A short row gets empty fields, a number that will not parse is
/// zero, and a blank colour means "the default" - a typo costs a colour or a bar, not the
/// panel.</para>
/// </summary>
public static class HudRows
{
    /// <summary>The most dots one stats tile draws; more than this reads as a bar, and a
    /// hostile count must not make the host draw thousands of circles.</summary>
    public const int MaxPips = 12;

    private static string[] Lines(string? text) =>
        string.IsNullOrEmpty(text) ? Array.Empty<string>() : text.Replace("\r", "").Split('\n');

    private static string F(string[] f, int i) => i < f.Length ? f[i].Trim() : "";
    private static string? C(string[] f, int i) => i < f.Length && f[i].Trim().Length > 0 ? f[i].Trim() : null;

    private static double Num(string s, double fallback) =>
        double.TryParse(s, NumberStyles.Float, CultureInfo.InvariantCulture, out double v)
        && !double.IsNaN(v) && !double.IsInfinity(v) ? v : fallback;

    /// <summary><c>meters</c>: <c>label \t value \t max \t caption \t from \t to \t caption colour</c>.
    /// <c>max</c> defaults to 100. One colour is a solid bar, two a gradient running along the
    /// whole track (so the colour at the end of the fill says how far along it is), none the
    /// theme accent. Blank lines are skipped.</summary>
    public static IReadOnlyList<MeterRow> Meters(string? text)
    {
        var rows = new List<MeterRow>();
        foreach (string line in Lines(text))
        {
            if (line.Trim().Length == 0) continue;
            string[] f = line.Split('\t');
            double max = Num(F(f, 2), 100);
            rows.Add(new MeterRow(F(f, 0), Num(F(f, 1), 0), max > 0 ? max : 100, F(f, 3),
                                  C(f, 4), C(f, 5), C(f, 6)));
        }
        return rows;
    }

    /// <summary><c>stats</c>: <c>label \t value \t colour \t have/of</c>. A blank line starts a
    /// new row of tiles; the tiles of one row share the width evenly. The fourth field, two
    /// whole numbers around a slash, adds a row of dots to the tile.</summary>
    public static IReadOnlyList<IReadOnlyList<StatRow>> Stats(string? text)
    {
        var groups = new List<IReadOnlyList<StatRow>>();
        var current = new List<StatRow>();
        foreach (string line in Lines(text))
        {
            if (line.Trim().Length == 0)
            {
                if (current.Count > 0) { groups.Add(current); current = new List<StatRow>(); }
                continue;
            }
            string[] f = line.Split('\t');
            int have = 0, of = 0;
            string pips = F(f, 3);
            int slash = pips.IndexOf('/');
            if (slash > 0
                && int.TryParse(pips.AsSpan(0, slash), NumberStyles.None, CultureInfo.InvariantCulture, out int h)
                && int.TryParse(pips.AsSpan(slash + 1), NumberStyles.None, CultureInfo.InvariantCulture, out int o)
                && o > 0)
            {
                of = Math.Min(o, MaxPips);
                have = Math.Clamp(h, 0, of);
            }
            current.Add(new StatRow(F(f, 0), F(f, 1), C(f, 2), have, of));
        }
        if (current.Count > 0) groups.Add(current);
        return groups;
    }

    /// <summary><c>entries</c>: <c>title \t note \t badge \t badge colour \t title colour</c>.
    /// Blank lines are skipped. A line that starts with <c># </c> is a heading over the rows
    /// that follow it - a list in groups from one bound value - and one that starts with
    /// <c>&gt; </c> is a sub-row of the row above it. One that starts with <c>| </c> is a line of
    /// text under the row above: everything after the mark is its <see cref="EntryRow.Title"/>,
    /// kept as written - leading spaces are its indent - and not split into fields.</summary>
    public static IReadOnlyList<EntryRow> Entries(string? text)
    {
        var rows = new List<EntryRow>();
        foreach (string raw in Lines(text))
        {
            if (raw.Trim().Length == 0) continue;
            string line = raw;
            EntryKind kind = EntryKind.Row;
            if (line.StartsWith("# ", StringComparison.Ordinal)) { kind = EntryKind.Heading; line = line.Substring(2); }
            else if (line.StartsWith("> ", StringComparison.Ordinal)) { kind = EntryKind.Sub; line = line.Substring(2); }
            else if (line.StartsWith("| ", StringComparison.Ordinal) || line == "|")
            {
                // a text line with nothing on it is nothing: a list has no blank lines
                string body = line.Length > 2 ? line.Substring(2) : "";
                if (body.Trim().Length > 0) rows.Add(new EntryRow(body, "", "", null, null) { Kind = EntryKind.Text });
                continue;
            }
            string[] f = line.Split('\t');
            rows.Add(new EntryRow(F(f, 0), F(f, 1), F(f, 2), C(f, 3), C(f, 4)) { Kind = kind });
        }
        return rows;
    }

    /// <summary>
    /// A field as the controls draw it. Any field of a <c>stats</c> or <c>entries</c> row may
    /// carry the plugin colour markup (<see cref="Markup"/>): its colour and weight apply to
    /// that field, and a <c>click=</c> / <c>rclick=</c> / <c>menu=</c> makes it a link exactly
    /// as it would in a <c>text</c> widget - which is how a row runs a command without the
    /// plugin registering a callback. The first coloured run gives the colour and the first
    /// linked run the link; a field is one thing, not a line of runs. A field with no '@' in
    /// it comes back as it is.
    /// </summary>
    /// <param name="resolve">Theme-token lookup, as <see cref="Markup.Parse"/> takes it.</param>
    public static RichField Field(string? raw, Func<string, Rgb?>? resolve)
    {
        if (string.IsNullOrEmpty(raw)) return new RichField("", null, false, null);
        if (!Markup.HasMarkup(raw)) return new RichField(raw, null, false, null);
        IReadOnlyList<StyledRun> runs = Markup.Parse(raw, resolve, Rgb.DefaultFore, Rgb.DefaultBack);
        var text = new System.Text.StringBuilder(raw.Length);
        Rgb? colour = null;
        bool bold = false, styled = false, mixed = false;
        LinkInfo? link = null;
        var spans = new List<RichSpan>();
        foreach (StyledRun run in runs)
        {
            int at = text.Length;
            text.Append(run.Text);
            if (run.Text.Trim().Length == 0) continue;
            Rgb? fore = run.Fore != Rgb.DefaultFore ? run.Fore : null;
            bool heavy = (run.Flags & RunFlags.Bold) != 0;
            if (!styled)
            {
                styled = true;                              // the first run with words decides
                colour = fore;
                bold = heavy;
            }
            else if (fore != colour || heavy != bold)
            {
                mixed = true;                               // ...unless a later one differs
            }
            spans.Add(new RichSpan(at, run.Text.Length, fore, heavy));
            link ??= run.Link;
        }
        string all = text.ToString(), shown = all.Trim();
        if (!mixed) return new RichField(shown, colour, bold, link);
        // the spans, moved to where the words stand once the field is trimmed
        int lead = all.Length - all.TrimStart().Length;
        var placed = new List<RichSpan>(spans.Count);
        foreach (RichSpan s in spans)
        {
            int start = Math.Max(0, s.Start - lead), end = Math.Min(shown.Length, s.Start + s.Length - lead);
            if (end > start) placed.Add(s with { Start = start, Length = end - start });
        }
        return new RichField(shown, colour, bold, link) { Spans = placed };
    }
}

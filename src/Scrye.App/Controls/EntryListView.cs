using System.Windows.Input;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Media;
using Avalonia.Media.Immutable;
using Scrye.Core.Plugins;
using Scrye.Core.Text;

namespace Scrye.App.Controls;

/// <summary>
/// The <c>entries</c> widget (API 1.26): rows of a title, an optional note and an optional
/// badge, from one bound value (<see cref="HudRows.Entries"/>). Three looks, picked by the
/// widget's <c>style</c>:
/// <list type="bullet">
/// <item>none - a heading: a large title with the note under it and the badge as a pill at
/// the right. Who you are, at the top of a tab.</item>
/// <item><c>"card"</c> - one raised line a row: title left, note and pill badge right. A
/// follower, the enemy, anything that is one thing with a state.</item>
/// <item><c>"compact"</c> - a striped list: title left, note right, and the badge as a dot
/// with its word - or, when the row gives the badge no colour, as a plain figure. A list of
/// powers and whether each is ready; a list of kills and what each was worth.</item>
/// </list>
///
/// <para><b>Groups.</b> In the card and compact looks a line that starts with <c># </c> is a
/// heading over the rows after it, and one that starts with <c>&gt; </c> is a sub-row of the row
/// above it, drawn indented - so one bound value can be a list in groups (buildings by realm)
/// with detail under a row (a refinery's stages). A line that starts with <c>| </c> is text
/// under the row above: one piece of markup drawn in the fixed-width face, every run in its
/// own colour and every link its own, wrapped to the panel - a monster's whole entry opening
/// under its row.</para>
///
/// <para><b>Clicks.</b> A field may carry markup (<see cref="HudRows.Field"/>): a
/// <c>click=</c>, <c>rclick=</c> or <c>menu=</c> on the title makes the whole row that link,
/// and one on the note or badge makes that field its own link - run through
/// <see cref="LinkCommand"/> exactly as a link in a <c>text</c> widget is. A row with no link,
/// in a widget with <c>onRowClick</c>, reports a left click as (title, 1-based index among the
/// rows that are not headings), the shape list and table rows report - and with
/// <c>onRowMenu</c> a right click the same way, the menu the callback returns shown at the
/// pointer.</para>
/// </summary>
public class EntryListView : Control
{
    public static readonly StyledProperty<string> RowsProperty =
        AvaloniaProperty.Register<EntryListView, string>(nameof(Rows), "");
    public static readonly StyledProperty<string> LookProperty =
        AvaloniaProperty.Register<EntryListView, string>(nameof(Look), "");
    public static readonly StyledProperty<int> StampProperty =
        AvaloniaProperty.Register<EntryListView, int>(nameof(Stamp));
    public static readonly StyledProperty<ICommand?> RowCommandProperty =
        AvaloniaProperty.Register<EntryListView, ICommand?>(nameof(RowCommand));
    public static readonly StyledProperty<ICommand?> LinkCommandProperty =
        AvaloniaProperty.Register<EntryListView, ICommand?>(nameof(LinkCommand));

    public string Rows { get => GetValue(RowsProperty); set => SetValue(RowsProperty, value); }
    public string Look { get => GetValue(LookProperty); set => SetValue(LookProperty, value); }
    public int Stamp { get => GetValue(StampProperty); set => SetValue(StampProperty, value); }
    public ICommand? RowCommand { get => GetValue(RowCommandProperty); set => SetValue(RowCommandProperty, value); }
    public ICommand? LinkCommand { get => GetValue(LinkCommandProperty); set => SetValue(LinkCommandProperty, value); }

    // onRowMenu: the right button on a row with no link of its own asks the plugin, and the
    // menu it answers with arrives through PendingMenu - the same round trip a table makes
    public static readonly StyledProperty<ICommand?> RowContextCommandProperty =
        AvaloniaProperty.Register<EntryListView, ICommand?>(nameof(RowContextCommand));
    public static readonly StyledProperty<IReadOnlyList<MenuEntry>?> PendingMenuProperty =
        AvaloniaProperty.Register<EntryListView, IReadOnlyList<MenuEntry>?>(nameof(PendingMenu));
    public static readonly StyledProperty<ICommand?> MenuChoiceCommandProperty =
        AvaloniaProperty.Register<EntryListView, ICommand?>(nameof(MenuChoiceCommand));
    public ICommand? RowContextCommand { get => GetValue(RowContextCommandProperty); set => SetValue(RowContextCommandProperty, value); }
    public IReadOnlyList<MenuEntry>? PendingMenu { get => GetValue(PendingMenuProperty); set => SetValue(PendingMenuProperty, value); }
    public ICommand? MenuChoiceCommand { get => GetValue(MenuChoiceCommandProperty); set => SetValue(MenuChoiceCommandProperty, value); }

    protected override void OnPropertyChanged(AvaloniaPropertyChangedEventArgs change)
    {
        base.OnPropertyChanged(change);
        if (change.Property == PendingMenuProperty
            && change.GetNewValue<IReadOnlyList<MenuEntry>?>() is { Count: > 0 } menu)
            PluginMenu.Show(this, menu, MenuChoiceCommand);
    }

    private const double HeadH = 38, CardH = 32, CardGap = 5, CompactH = 23, GroupH = 24, SubH = 20, Pad = 9, Indent = 14;
    private const double TextH = 16, TextSize = 11;

    static EntryListView()
    {
        AffectsMeasure<EntryListView>(RowsProperty, LookProperty);
        AffectsRender<EntryListView>(RowsProperty, LookProperty, StampProperty);
    }

    private bool Card => string.Equals(Look, "card", StringComparison.OrdinalIgnoreCase);
    private bool Compact => string.Equals(Look, "compact", StringComparison.OrdinalIgnoreCase);

    /// <summary>A row where it is drawn: its top, its height, its number among the rows that
    /// are not headings (0 for a heading), and whether it wears the stripe.</summary>
    private readonly record struct Placed(EntryRow Row, double Y, double H, int Index, bool Striped)
    {
        /// <summary>For a line of text: its pieces, left to right, already wrapped to this line.</summary>
        public List<StyledRun>? Runs { get; init; }
    }

    private double _cell;
    /// <summary>The width of one character of the fixed-width face.</summary>
    private double Cell()
    {
        if (_cell > 0) return _cell;
        // a fixed-width face gives every character this; should the face fall back to one
        // that is not, a sentence is a fairer measure than a row of the widest letter
        const string sample = "The quick brown fox, 0123456789 (x2)";
        _cell = HudDraw.Text(sample, HudDraw.Num, TextSize, Brushes.White).WidthIncludingTrailingWhitespace / sample.Length;
        return _cell > 0 ? _cell : 6.6;
    }

    /// <summary>A line of markup cut into the visual lines it takes at <paramref name="cells"/>
    /// characters wide: broken at a space where there is one, the rest carried on under the
    /// line's own indent plus two. Each piece keeps its run's colour, weight and link.</summary>
    private static List<List<StyledRun>> Wrap(string markup, int cells)
    {
        var t = HudDraw.Theme;
        IReadOnlyList<StyledRun> runs = Markup.Parse(markup, HudDraw.Token,
            new Rgb(t.Text.R, t.Text.G, t.Text.B));
        var lines = new List<List<StyledRun>>();
        string all = string.Concat(runs.Select(r => r.Text));
        if (all.Length == 0) return lines;
        int indent = Math.Min(all.Length - all.TrimStart(' ').Length + 2, Math.Max(0, cells - 8));
        cells = Math.Max(12, cells);

        // which run each character belongs to
        var owner = new int[all.Length];
        int at = 0;
        for (int r = 0; r < runs.Count; r++)
            for (int k = 0; k < runs[r].Text.Length; k++) owner[at++] = r;

        int start = 0;
        bool first = true;
        while (start < all.Length)
        {
            int room = first ? cells : cells - indent;
            int end = Math.Min(all.Length, start + room);
            if (end < all.Length)
            {
                int space = all.LastIndexOf(' ', end - 1, end - start);
                if (space > start + room / 3) end = space + 1;      // break after the space
            }
            var line = new List<StyledRun>();
            if (!first && indent > 0) line.Add(runs[owner[start]] with { Text = new string(' ', indent), Link = null });
            int i = start;
            while (i < end)
            {
                int j = i;
                while (j < end && owner[j] == owner[i]) j++;
                line.Add(runs[owner[i]] with { Text = all.Substring(i, j - i) });
                i = j;
            }
            lines.Add(line);
            start = end;
            first = false;
        }
        return lines;
    }

    private List<Placed> Layout(double width, out double height)
    {
        var placed = new List<Placed>();
        bool card = Card, compact = Compact;
        double y = 0;
        int index = 0, inGroup = 0;
        bool stripe = false;
        foreach (EntryRow r in HudRows.Entries(Rows))
        {
            if (!card && !compact)
            {
                // the heading look has no groups: every line is a title
                placed.Add(new Placed(r, y, HeadH, ++index, false));
                y += HeadH;
                continue;
            }
            if (r.Kind == EntryKind.Heading)
            {
                if (y > 0) y += 2;
                placed.Add(new Placed(r, y, GroupH, 0, false));
                y += GroupH;
                inGroup = 0;
                continue;
            }
            if (r.Kind == EntryKind.Text)
            {
                int cells = (int)((width - 2 * Pad) / Cell());
                foreach (List<StyledRun> line in Wrap(r.Title, cells))
                {
                    placed.Add(new Placed(r, y, TextH, 0, stripe) { Runs = line });
                    y += TextH;
                }
                continue;
            }
            if (r.Kind == EntryKind.Sub)
            {
                placed.Add(new Placed(r, y, SubH, ++index, stripe));     // its parent's stripe
                y += SubH + (card ? CardGap : 0);
                continue;
            }
            stripe = inGroup++ % 2 == 0;
            double h = compact ? CompactH : CardH;
            placed.Add(new Placed(r, y, h, ++index, card || stripe));
            y += h + (card ? CardGap : 0);
        }
        if (card && placed.Count > 0 && placed[^1].Row.Kind != EntryKind.Heading) y -= CardGap;
        height = Math.Max(0, y);
        return placed;
    }

    protected override Size MeasureOverride(Size availableSize)
    {
        double w = double.IsInfinity(availableSize.Width) ? 420 : availableSize.Width;
        Layout(w, out double h);
        return new Size(w, h);
    }

    /// <summary>Where the links of the last frame are: a field's own box first, then the row's.</summary>
    private readonly List<(Rect Box, LinkInfo Link)> _links = new();

    public override void Render(DrawingContext context)
    {
        try { RenderCore(context); }
        catch (Exception ex) { Services.CrashLog.DrawFailed(GetType().Name, ex); }
    }

    private void RenderCore(DrawingContext context)
    {
        _links.Clear();
        List<Placed> rows = Layout(Bounds.Width, out _);
        if (rows.Count == 0) return;
        var t = HudDraw.Theme;
        IImmutableBrush dim = HudDraw.Brush(t.TextDim), raised = HudDraw.Brush(t.PanelAlt);
        bool card = Card, compact = Compact;
        double w = Bounds.Width;
        // hit-testable everywhere, so a click between the words still finds its row
        context.FillRectangle(Brushes.Transparent, new Rect(Bounds.Size));

        foreach (Placed p in rows)
        {
            EntryRow r = p.Row;
            double y = p.Y;
            if (p.Runs is { } pieces)
            {
                // a line of text under a row: on the row's surface, each piece in its own colour
                if (p.Striped) context.FillRectangle(raised, new Rect(0, y - 1, w, p.H + 1));
                double x = Pad;
                foreach (StyledRun run in pieces)
                {
                    // each piece is as wide as it measures, spaces and all, so the next one
                    // starts where this one ends whatever face was found
                    IBrush rb = HudDraw.Brush(Color.FromRgb(run.Fore.R, run.Fore.G, run.Fore.B));
                    FormattedText ft = HudDraw.Text(run.Text, (run.Flags & RunFlags.Bold) != 0 ? HudDraw.NumBold : HudDraw.Num, TextSize, rb);
                    double rw = ft.WidthIncludingTrailingWhitespace;
                    if (run.Text.Trim().Length > 0)
                    {
                        context.DrawText(ft, new Point(x, y + (p.H - ft.Height) / 2));
                        if (run.Link is not null) _links.Add((new Rect(x, y, rw, p.H), run.Link));
                    }
                    x += rw;
                }
                continue;
            }
            RichField title = HudDraw.Rich(r.Title), note = HudDraw.Rich(r.Note), badgeF = HudDraw.Rich(r.Badge);
            var rowBox = new Rect(0, y, w, p.H);
            var fieldLinks = new List<(Rect, LinkInfo)>();

            if (!card && !compact)
            {
                IBrush tb = HudDraw.Brush(HudDraw.Colour(r.TitleColor, title, t.Text));
                double right = w;
                if (badgeF.Text.Length > 0)
                {
                    Color bc = HudDraw.Colour(r.BadgeColor, badgeF, t.TextDim);
                    double left = DrawPill(context, badgeF.Text, HudDraw.Brush(bc), bc, w, y + 3);
                    if (badgeF.Link is not null) fieldLinks.Add((new Rect(left, y + 3, w - left, 18), badgeF.Link));
                    right = left - 8;
                }
                FormattedText tt = HudDraw.Fit(title.Text, HudDraw.UiBold, 15, tb, Math.Max(20, right));
                context.DrawText(tt, new Point(0, y));
                if (note.Text.Length > 0)
                    context.DrawText(HudDraw.Fit(note.Text, HudDraw.Ui, 11, dim, Math.Max(20, right)),
                                     new Point(0, y + tt.Height + 1));
                Remember(fieldLinks, rowBox, title.Link ?? note.Link);
                continue;
            }

            if (r.Kind == EntryKind.Heading)
            {
                // a group's heading: its name in its own colour, a rule, and the note at the right
                IBrush hb = HudDraw.Brush(HudDraw.Colour(r.TitleColor, title, t.TextDim));
                FormattedText ht = HudDraw.Text(title.Text, HudDraw.UiBold, 11.5, hb);
                double mid = y + p.H / 2 + 1;
                context.DrawText(ht, new Point(2, mid - ht.Height / 2));
                double ruleEnd = w;
                if (note.Text.Length > 0)
                {
                    FormattedText nt = HudDraw.Text(note.Text, HudDraw.Ui, 10.5, dim);
                    ruleEnd = w - nt.Width - 8;
                    context.DrawText(nt, new Point(w - nt.Width, mid - nt.Height / 2));
                }
                double ruleStart = ht.Width + 10;
                if (ruleEnd > ruleStart + 6)
                    context.DrawLine(new ImmutablePen(HudDraw.Brush(t.Line), 1), new Point(ruleStart, mid), new Point(ruleEnd, mid));
                Remember(fieldLinks, rowBox, title.Link ?? note.Link);
                continue;
            }

            bool sub = r.Kind == EntryKind.Sub;
            if (p.Striped)
            {
                // a sub-row sits on its parent's surface, joined to it
                var box = sub ? new Rect(0, y - (card ? CardGap : 0) - 3, w, p.H + (card ? CardGap : 0) + 3) : rowBox;
                context.DrawRectangle(raised, null, box, 5, 5);
            }
            double x1 = w - Pad;
            double textY(FormattedText ft) => y + (p.H - ft.Height) / 2;

            if (badgeF.Text.Length > 0)
            {
                double before = x1;
                if (card && !sub)
                {
                    Color bc = HudDraw.Colour(r.BadgeColor, badgeF, t.TextDim);
                    x1 = DrawPill(context, badgeF.Text, HudDraw.Brush(bc), bc, x1, y + (p.H - 18) / 2);
                }
                else if (r.BadgeColor is null && badgeF.Colour is null)
                {
                    // no colour: the badge is a figure (a count, a class), not a state - no dot
                    FormattedText bt = HudDraw.Text(badgeF.Text, HudDraw.NumBold, 11, HudDraw.Brush(t.Text));
                    x1 -= bt.Width;
                    context.DrawText(bt, new Point(x1, textY(bt)));
                }
                else
                {
                    IImmutableBrush bb = HudDraw.Brush(HudDraw.Colour(r.BadgeColor, badgeF, t.TextDim));
                    FormattedText bt = HudDraw.Text(badgeF.Text, HudDraw.UiBold, 11, bb);
                    x1 -= bt.Width;
                    context.DrawText(bt, new Point(x1, textY(bt)));
                    context.DrawEllipse(bb, null, new Point(x1 - 8, y + p.H / 2), 3.5, 3.5);
                    x1 -= 12;
                }
                if (badgeF.Link is not null) fieldLinks.Add((new Rect(x1, y, before - x1, p.H), badgeF.Link));
                x1 -= 10;
            }
            double x0 = Pad + (sub ? Indent : 0);
            if (note.Text.Length > 0)
            {
                // the title keeps at least a third of the row; a long note is cut, not the name
                double room = Math.Max(30, (x1 - x0) * 0.66);
                IBrush nb = HudDraw.Brush(HudDraw.Colour(null, note, t.TextDim));
                FormattedText nt = HudDraw.Paint(
                    HudDraw.Fit(note.Text, compact ? HudDraw.Num : HudDraw.Ui, sub ? 10.5 : 11, nb, room, out int noteShown),
                    note, t.TextDim, noteShown);
                x1 -= nt.Width;
                context.DrawText(nt, new Point(x1, textY(nt)));
                if (note.Link is not null) fieldLinks.Add((new Rect(x1, y, nt.Width, p.H), note.Link));
                x1 -= 10;
            }
            IBrush titleBrush = HudDraw.Brush(HudDraw.Colour(r.TitleColor, title, sub ? t.TextDim : t.Text));
            Typeface face = (card && !sub) || title.Bold ? HudDraw.UiBold : HudDraw.Ui;
            FormattedText tx = HudDraw.Fit(title.Text, face, sub ? 11 : 12, titleBrush, Math.Max(20, x1 - x0), out int titleShown);
            // a row's own colour word paints the whole title; otherwise its markup's colours stand
            if (r.TitleColor is null) HudDraw.Paint(tx, title, sub ? t.TextDim : t.Text, titleShown);
            context.DrawText(tx, new Point(x0, textY(tx)));
            Remember(fieldLinks, rowBox, title.Link);
        }
    }

    /// <summary>Fields' own links are tried before the row's, so they go in first.</summary>
    private void Remember(List<(Rect, LinkInfo)> fields, Rect row, LinkInfo? rowLink)
    {
        _links.AddRange(fields);
        if (rowLink is not null) _links.Add((row, rowLink));
    }

    /// <summary>An outlined pill ending at <paramref name="right"/>; returns its left edge.</summary>
    private static double DrawPill(DrawingContext context, string text, IImmutableBrush brush, Color colour,
                                   double right, double top)
    {
        FormattedText ft = HudDraw.Text(text, HudDraw.UiBold, 10.5, brush);
        double pw = ft.Width + 16, ph = 18;
        var pill = new Rect(right - pw, top, pw, ph);
        var wash = new ImmutableSolidColorBrush(colour, 0.12);
        context.DrawRectangle(wash, new ImmutablePen(brush, 1), pill.Deflate(0.5), ph / 2, ph / 2);
        context.DrawText(ft, new Point(pill.X + 8, top + (ph - ft.Height) / 2));
        return pill.X;
    }

    private LinkInfo? LinkAt(Point p)
    {
        foreach ((Rect box, LinkInfo link) in _links)
            if (box.Contains(p)) return link;
        return null;
    }

    protected override void OnPointerPressed(PointerPressedEventArgs e)
    {
        base.OnPointerPressed(e);
        PointerPointProperties props = e.GetCurrentPoint(this).Properties;
        Point at = e.GetPosition(this);

        if (LinkCommand is { } links && LinkAt(at) is { } link)
        {
            if (!props.IsLeftButtonPressed && !props.IsRightButtonPressed) return;
            if (HudDraw.Press(this, link, props.IsRightButtonPressed, links)) e.Handled = true;
            return;
        }

        // left is onRowClick, right is onRowMenu, and neither fires the other
        ICommand? cmd = props.IsLeftButtonPressed ? RowCommand : props.IsRightButtonPressed ? RowContextCommand : null;
        if (cmd is null) return;
        foreach (Placed p in Layout(Bounds.Width, out _))
        {
            if (p.Index == 0 || at.Y < p.Y || at.Y >= p.Y + p.H) continue;
            var hit = new TableRow(p.Index, HudDraw.Rich(p.Row.Title).Text);
            if (cmd.CanExecute(hit)) cmd.Execute(hit);
            e.Handled = true;
            return;
        }
    }

    private bool _hand;

    protected override void OnPointerMoved(PointerEventArgs e)
    {
        base.OnPointerMoved(e);
        bool over = LinkCommand is not null && LinkAt(e.GetPosition(this)) is not null;
        if (over == _hand) return;
        _hand = over;
        Cursor = over ? new Cursor(StandardCursorType.Hand) : Cursor.Default;
    }

    protected override void OnPointerExited(PointerEventArgs e)
    {
        base.OnPointerExited(e);
        if (!_hand) return;
        _hand = false;
        Cursor = Cursor.Default;
    }
}

using Avalonia;
using Avalonia.Controls;
using Avalonia.Media;
using Avalonia.Media.Immutable;
using Scrye.Core.Plugins;

namespace Scrye.App.Controls;

/// <summary>
/// The <c>stats</c> widget (API 1.26): small tiles, each a dim label over a value, laid out in
/// rows. The row format is <see cref="HudRows.Stats"/>: a blank line in the bound value starts
/// a new row, and the tiles of one row share the width evenly - so the plugin decides what
/// sits beside what and the panel's width decides how wide. A row with more tiles than fit at
/// a readable width wraps. A tile with a <c>have/of</c> field shows its value beside the label
/// and a row of dots under them.
///
/// <para><see cref="Compact"/> (<c>style = "compact"</c>) draws each tile as one line, label
/// left and value right, for long lists of small counts.</para>
/// </summary>
public class StatGridView : Control
{
    public static readonly StyledProperty<string> RowsProperty =
        AvaloniaProperty.Register<StatGridView, string>(nameof(Rows), "");
    public static readonly StyledProperty<bool> CompactProperty =
        AvaloniaProperty.Register<StatGridView, bool>(nameof(Compact));
    public static readonly StyledProperty<int> StampProperty =
        AvaloniaProperty.Register<StatGridView, int>(nameof(Stamp));

    public string Rows { get => GetValue(RowsProperty); set => SetValue(RowsProperty, value); }
    public bool Compact { get => GetValue(CompactProperty); set => SetValue(CompactProperty, value); }
    public int Stamp { get => GetValue(StampProperty); set => SetValue(StampProperty, value); }

    public static readonly StyledProperty<System.Windows.Input.ICommand?> LinkCommandProperty =
        AvaloniaProperty.Register<StatGridView, System.Windows.Input.ICommand?>(nameof(LinkCommand));
    /// <summary>Runs a tile's link: a label or value with <c>click=</c> / <c>rclick=</c> /
    /// <c>menu=</c> markup makes its whole tile that link, as in a <c>text</c> widget.</summary>
    public System.Windows.Input.ICommand? LinkCommand { get => GetValue(LinkCommandProperty); set => SetValue(LinkCommandProperty, value); }

    private readonly List<(Rect Box, Scrye.Core.Text.LinkInfo Link)> _links = new();

    private const double Gap = 5, PadX = 7, MinTile = 76, MinCompact = 92;
    private const double TileH = 40, CompactH = 22, LabelSize = 10, ValueSize = 13, Pip = 8;

    static StatGridView()
    {
        AffectsMeasure<StatGridView>(RowsProperty, CompactProperty);
        AffectsRender<StatGridView>(RowsProperty, CompactProperty, StampProperty);
    }

    /// <summary>Every tile's rectangle for a given width: one visual line per group, wrapped
    /// into more when the group has more tiles than fit.</summary>
    private List<(StatRow Tile, Rect Box)> Layout(double width, out double height)
    {
        var boxes = new List<(StatRow, Rect)>();
        double tileH = Compact ? CompactH : TileH, min = Compact ? MinCompact : MinTile;
        int fit = Math.Max(1, (int)((width + Gap) / (min + Gap)));
        double y = 0;
        foreach (IReadOnlyList<StatRow> group in HudRows.Stats(Rows))
        {
            for (int start = 0; start < group.Count; start += fit)
            {
                // a wrapped group keeps one tile width, so its lines stay in columns
                int per = Math.Min(fit, group.Count);
                int n = Math.Min(per, group.Count - start);
                double w = (width - Gap * (per - 1)) / per;
                for (int i = 0; i < n; i++)
                    boxes.Add((group[start + i], new Rect(i * (w + Gap), y, w, tileH)));
                y += tileH + Gap;
            }
        }
        height = y > 0 ? y - Gap : 0;
        return boxes;
    }

    protected override Size MeasureOverride(Size availableSize)
    {
        double w = double.IsInfinity(availableSize.Width) ? 420 : availableSize.Width;
        Layout(w, out double h);
        return new Size(w, h);
    }

    public override void Render(DrawingContext context)
    {
        try { RenderCore(context); }
        catch (Exception ex) { Services.CrashLog.DrawFailed(GetType().Name, ex); }
    }

    private void RenderCore(DrawingContext context)
    {
        var t = HudDraw.Theme;
        IImmutableBrush dim = HudDraw.Brush(t.TextDim);
        IImmutableBrush surface = HudDraw.Brush(Compact ? t.InsetBg : t.PanelAlt);
        bool compact = Compact;

        _links.Clear();
        context.FillRectangle(Brushes.Transparent, new Rect(Bounds.Size));
        foreach ((StatRow raw, Rect box) in Layout(Bounds.Width, out _))
        {
            context.DrawRectangle(surface, null, box, 5, 5);
            RichField labelF = HudDraw.Rich(raw.Label), valueF = HudDraw.Rich(raw.Value);
            StatRow s = raw with { Label = labelF.Text, Value = valueF.Text };
            if ((labelF.Link ?? valueF.Link) is { } link) _links.Add((box, link));
            IBrush vb = HudDraw.Brush(HudDraw.Colour(raw.Color, valueF, t.Text));
            double inner = box.Width - 2 * PadX;

            if (compact || s.HasPips)
            {
                // one line: label left, value right
                FormattedText vt = HudDraw.Text(s.Value, HudDraw.NumBold, compact ? 11 : 12, vb);
                double lineY = compact ? box.Y + (box.Height - vt.Height) / 2 : box.Y + 5;
                context.DrawText(vt, new Point(box.Right - PadX - vt.Width, lineY));
                FormattedText lt = HudDraw.Fit(s.Label, HudDraw.Ui, compact ? 11 : LabelSize, dim,
                                               Math.Max(8, inner - vt.Width - 6));
                context.DrawText(lt, new Point(box.X + PadX, lineY + (vt.Height - lt.Height) / 2));

                if (!compact)
                {
                    // the dots: filled in the value's colour, the rest as outlines
                    var ring = new ImmutablePen(dim, 1);
                    double py = box.Bottom - 7 - Pip / 2, px = box.X + PadX + Pip / 2;
                    for (int i = 0; i < s.PipsOf; i++)
                    {
                        var c = new Point(px + i * (Pip + 4), py);
                        if (c.X + Pip / 2 > box.Right - PadX) break;
                        if (i < s.PipsHave) context.DrawEllipse(vb, null, c, Pip / 2, Pip / 2);
                        else context.DrawEllipse(null, ring, c, Pip / 2 - 0.5, Pip / 2 - 0.5);
                    }
                }
                continue;
            }

            // a label a little too long for its tile is set a size smaller before it is cut
            FormattedText label = HudDraw.Text(s.Label, HudDraw.Ui, LabelSize, dim);
            if (label.Width > inner) label = HudDraw.Fit(s.Label, HudDraw.Ui, LabelSize - 1.5, dim, inner);
            context.DrawText(label, new Point(box.X + PadX, box.Y + 5));
            FormattedText value = HudDraw.Fit(s.Value, HudDraw.NumBold, ValueSize, vb, inner);
            context.DrawText(value, new Point(box.X + PadX, box.Bottom - 6 - value.Height));
        }
    }

    private Scrye.Core.Text.LinkInfo? LinkAt(Point p)
    {
        foreach ((Rect box, Scrye.Core.Text.LinkInfo link) in _links)
            if (box.Contains(p)) return link;
        return null;
    }

    protected override void OnPointerPressed(Avalonia.Input.PointerPressedEventArgs e)
    {
        base.OnPointerPressed(e);
        if (LinkCommand is not { } cmd || LinkAt(e.GetPosition(this)) is not { } link) return;
        Avalonia.Input.PointerPointProperties props = e.GetCurrentPoint(this).Properties;
        if (!props.IsLeftButtonPressed && !props.IsRightButtonPressed) return;
        if (HudDraw.Press(this, link, props.IsRightButtonPressed, cmd)) e.Handled = true;
    }

    private bool _hand;

    protected override void OnPointerMoved(Avalonia.Input.PointerEventArgs e)
    {
        base.OnPointerMoved(e);
        bool over = LinkCommand is not null && LinkAt(e.GetPosition(this)) is not null;
        if (over == _hand) return;
        _hand = over;
        Cursor = over ? new Avalonia.Input.Cursor(Avalonia.Input.StandardCursorType.Hand) : Avalonia.Input.Cursor.Default;
    }

    protected override void OnPointerExited(Avalonia.Input.PointerEventArgs e)
    {
        base.OnPointerExited(e);
        if (!_hand) return;
        _hand = false;
        Cursor = Avalonia.Input.Cursor.Default;
    }
}

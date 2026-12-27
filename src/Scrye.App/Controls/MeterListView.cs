using Avalonia;
using Avalonia.Controls;
using Avalonia.Media;
using Avalonia.Media.Immutable;
using Scrye.Core.Plugins;

namespace Scrye.App.Controls;

/// <summary>
/// The <c>meters</c> widget (API 1.26): a stack of labelled bars from one bound value, each
/// with its caption to the right of the bar instead of inside it. The row format is
/// <see cref="HudRows.Meters"/>. A bar given two colours is a gradient that runs along the
/// whole track and is cut off where the fill ends, so the colour at the tip says how far along
/// the bar is - what the block-character bars in the guild panels did by hand.
///
/// <para>Labels share a column and captions share a column, each as wide as its widest, so
/// the bars of one widget line up.</para>
/// </summary>
public class MeterListView : Control
{
    public static readonly StyledProperty<string> RowsProperty =
        AvaloniaProperty.Register<MeterListView, string>(nameof(Rows), "");
    public static readonly StyledProperty<int> StampProperty =
        AvaloniaProperty.Register<MeterListView, int>(nameof(Stamp));

    public string Rows { get => GetValue(RowsProperty); set => SetValue(RowsProperty, value); }
    /// <summary>Bumped by the view model on a scheme change; its only job is a redraw.</summary>
    public int Stamp { get => GetValue(StampProperty); set => SetValue(StampProperty, value); }

    private const double RowH = 19, BarH = 9, Gap = 10, LabelSize = 11.5, CapSize = 11;

    static MeterListView()
    {
        AffectsMeasure<MeterListView>(RowsProperty);
        AffectsRender<MeterListView>(RowsProperty, StampProperty);
    }

    protected override Size MeasureOverride(Size availableSize)
    {
        int n = HudRows.Meters(Rows).Count;
        double w = double.IsInfinity(availableSize.Width) ? 420 : availableSize.Width;
        return new Size(w, n * RowH);
    }

    public override void Render(DrawingContext context)
    {
        try { RenderCore(context); }
        catch (Exception ex) { Services.CrashLog.DrawFailed(GetType().Name, ex); }
    }

    private void RenderCore(DrawingContext context)
    {
        var parsed = HudRows.Meters(Rows);
        if (parsed.Count == 0) return;
        // a label or caption may carry colour markup; a bar has no links
        var captions = new RichField[parsed.Count];
        var rows = new MeterRow[parsed.Count];
        for (int k = 0; k < parsed.Count; k++)
        {
            captions[k] = HudDraw.Rich(parsed[k].Caption);
            rows[k] = parsed[k] with { Label = HudDraw.Rich(parsed[k].Label).Text, Caption = captions[k].Text };
        }
        var t = HudDraw.Theme;
        IImmutableBrush dim = HudDraw.Brush(t.TextDim), track = HudDraw.Brush(t.InsetBg);
        var edge = new ImmutablePen(HudDraw.Brush(t.Line), 1);

        double labelW = 0, capW = 0;
        foreach (MeterRow r in rows)
        {
            labelW = Math.Max(labelW, HudDraw.Text(r.Label, HudDraw.Ui, LabelSize, dim).Width);
            capW = Math.Max(capW, HudDraw.Text(r.Caption, HudDraw.Num, CapSize, dim).Width);
        }
        // the bar keeps at least a third of the width; a long label is cut, not the bar
        labelW = Math.Min(labelW, Bounds.Width * 0.38);
        double barX = labelW > 0 ? labelW + Gap : 0;
        double barW = Math.Max(24, Bounds.Width - barX - (capW > 0 ? capW + Gap : 0));

        for (int i = 0; i < rows.Length; i++)
        {
            MeterRow r = rows[i];
            double y = i * RowH;
            if (r.Label.Length > 0)
            {
                FormattedText lt = HudDraw.Fit(r.Label, HudDraw.Ui, LabelSize, dim, labelW);
                context.DrawText(lt, new Point(0, y + (RowH - lt.Height) / 2));
            }

            var bar = new Rect(barX, y + (RowH - BarH) / 2, barW, BarH);
            double rad = BarH / 2;
            context.DrawRectangle(track, edge, bar, rad, rad);
            double fillW = bar.Width * r.Fraction;
            if (fillW > 0.5)
            {
                Color from = HudDraw.Colour(r.From, t.Accent);
                IBrush fill = r.To is null
                    ? HudDraw.Brush(from)
                    : new ImmutableLinearGradientBrush(
                        new[] { new ImmutableGradientStop(0, from),
                                new ImmutableGradientStop(1, HudDraw.Colour(r.To, from)) },
                        startPoint: new RelativePoint(0, 0.5, RelativeUnit.Relative),
                        endPoint: new RelativePoint(1, 0.5, RelativeUnit.Relative));
                // the gradient is painted over the whole track and clipped to the fill
                using (context.PushClip(new RoundedRect(bar, rad)))
                using (context.PushClip(new Rect(bar.X, bar.Y, fillW, bar.Height)))
                    context.DrawRectangle(fill, null, bar, rad, rad);
            }

            if (r.Caption.Length > 0)
            {
                IBrush cb = HudDraw.Brush(HudDraw.Colour(r.CaptionColor, captions[i], t.Text));
                FormattedText ct = HudDraw.Text(r.Caption, HudDraw.Num, CapSize, cb);
                context.DrawText(ct, new Point(Bounds.Width - ct.Width, y + (RowH - ct.Height) / 2));
            }
        }
    }
}

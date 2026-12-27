using System.Globalization;
using System.Windows.Input;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Media;
using Avalonia.Media.Immutable;

namespace Scrye.App.Controls;

/// <summary>A clicked cell: zero-based column and row plus the character there.</summary>
public readonly record struct GridCell(int Col, int Row, char Ch);

/// <summary>
/// Renders a grid of coloured square cells from a character map: <see cref="GridText"/>
/// is newline-separated rows, <see cref="Palette"/> maps each character to a colour.
/// Cell size adapts to the available width (min 3, max 12 px) with a 1px gap so each
/// cell reads as its own tile — the Avalonia successor to MUSHclient miniwindow maps.
/// Unknown characters render dark; whitespace renders as background.
///
/// <para>Characters listed in <see cref="LabelChars"/> also get drawn as a letter on top of
/// their tile, in black or white depending on how light the tile is. A colour alone says
/// "something is here"; the letter says what — which is what the legend under these charts
/// has always been compensating for. Letters are skipped when the cells are too small to
/// hold one, so a dense grid degrades to plain tiles rather than to mush.</para>
///
/// <para><b>Weave mode</b> (plugin API 1.7, <see cref="Weave"/>). For maps that want visible
/// connections between tiles: cells at EVEN column/row indices are full-size tiles ("nodes"),
/// the odd cells woven between them are narrow and draw the connector characters
/// <c>-</c> <c>|</c> <c>/</c> <c>\</c> <c>x</c> as thin lines in their palette colour rather
/// than as tiles (<c>x</c> is both diagonals — two corridors crossing). A 41x29 character grid
/// thus renders as 21x15 rooms with the exits drawn between them, at nearly the same tile size
/// as an unwoven 21x15 — which is the whole point: doubling the character resolution must not
/// halve the map. Any other character on an odd cell falls back to a small tile. Hit-testing
/// reports the raw (col, row) of the doubled grid, so the bound plugin does the halving.</para>
/// </summary>
public class ColorGridView : Control
{
    public static readonly StyledProperty<string> GridTextProperty =
        AvaloniaProperty.Register<ColorGridView, string>(nameof(GridText), "");

    public static readonly StyledProperty<Dictionary<char, Color>?> PaletteProperty =
        AvaloniaProperty.Register<ColorGridView, Dictionary<char, Color>?>(nameof(Palette));

    /// <summary>Optional command run when a cell is clicked, with a <see cref="GridCell"/>
    /// parameter (col, row, char). When set, the grid becomes hit-testable and clickable.</summary>
    public static readonly StyledProperty<ICommand?> CellCommandProperty =
        AvaloniaProperty.Register<ColorGridView, ICommand?>(nameof(CellCommand));

    /// <summary>Optional command run when the pointer moves onto a DIFFERENT cell (plugin API
    /// 1.6's colorgrid <c>onHover</c>), with a <see cref="GridCell"/> parameter. Fires once per
    /// cell change — never per pixel — and once with <c>(-1, -1, '\0')</c> when the pointer
    /// leaves the grid, so a bound plugin can clear its preview. When set, the grid becomes
    /// hit-testable even without a click command.</summary>
    public static readonly StyledProperty<ICommand?> HoverCommandProperty =
        AvaloniaProperty.Register<ColorGridView, ICommand?>(nameof(HoverCommand));

    /// <summary>Optional command run on a cell's SECONDARY activation — a right-click (plugin
    /// API 1.9's colorgrid <c>onRightClick</c>) — with a <see cref="GridCell"/> parameter.
    /// A right-click runs this and never <see cref="CellCommand"/>; a left click runs
    /// <see cref="CellCommand"/> and never this. When set, the grid becomes hit-testable even
    /// without a click command.</summary>
    public static readonly StyledProperty<ICommand?> ContextCommandProperty =
        AvaloniaProperty.Register<ColorGridView, ICommand?>(nameof(ContextCommand));

    /// <summary>Characters that get a letter drawn on their tile (e.g. "SXHWTI&gt;*B").
    /// Empty means tiles only.</summary>
    public static readonly StyledProperty<string> LabelCharsProperty =
        AvaloniaProperty.Register<ColorGridView, string>(nameof(LabelChars), "");

    /// <summary>Weave mode (API 1.7): even cells are tiles, odd cells are thin connector
    /// lines. See the class remarks.</summary>
    public static readonly StyledProperty<bool> WeaveProperty =
        AvaloniaProperty.Register<ColorGridView, bool>(nameof(Weave));

    /// <summary>Micro-icons (plugin API 1.8): maps a grid character to one of the named
    /// glyphs in <see cref="IconGlyphs"/>. An iconed cell draws a muted tile of its palette
    /// colour with the glyph on top in a lightened shade of the same colour — so terrain
    /// looks like terrain instead of a heatmap, and a palette change recolours everything.
    /// Icons win over <see cref="LabelChars"/> letters; below <see cref="MinIconCell"/> the
    /// cell falls back to the plain tile (and then the letter rules apply), so a dense grid
    /// degrades exactly like the letters do. Unknown glyph names render as plain tiles.</summary>
    /// <summary>The widget's <c>style</c> (API 1.27). <c>"rooms"</c> on a weave grid draws it as
    /// a map - see <see cref="RenderRooms"/>; anything else is the plain look.</summary>
    public static readonly StyledProperty<string?> LookProperty =
        AvaloniaProperty.Register<ColorGridView, string?>(nameof(Look));

    public static readonly StyledProperty<Dictionary<char, string>?> IconsProperty =
        AvaloniaProperty.Register<ColorGridView, Dictionary<char, string>?>(nameof(Icons));

    /// <summary>Upper clamp for the cell size (plugin API 1.8's colorgrid <c>cell</c>).
    /// The default 12 keeps dense grids compact; a chart that wants readable icons
    /// (the viking sea chart) raises it and the cells grow — still shrinking to fit
    /// the available width, exactly as before, just allowed to be bigger first.</summary>
    public static readonly StyledProperty<double> MaxCellProperty =
        AvaloniaProperty.Register<ColorGridView, double>(nameof(MaxCell), 12);

    /// <summary>Image tiles (plugin API 1.17): maps a grid character to an image file — the
    /// runtime hands absolute paths, having already resolved the plugin-relative spec and
    /// dropped anything outside the plugin's own folder. An imaged cell draws the bitmap AS
    /// the tile, nearest-neighbour scaled so pixel art keeps its fat pixels, and wins over
    /// <see cref="Icons"/> and letters for that character. Below <see cref="MinIconCell"/>,
    /// or when the file failed to load, the cell falls back exactly as an unknown icon does:
    /// plain palette tile, then the letter rules — so a missing PNG costs the art, never the
    /// map. A raid chart that wants big tiles raises <see cref="MaxCell"/>, same as icons.</summary>
    public static readonly StyledProperty<Dictionary<char, string>?> ImagesProperty =
        AvaloniaProperty.Register<ColorGridView, Dictionary<char, string>?>(nameof(Images));

    /// <summary>A context menu handed back by the plugin's right-click callback (API 1.18).
    /// Setting a non-null list shows it at the pointer via <see cref="PluginMenu"/>; the
    /// bound view-model pushes a fresh list instance per menu, so every change fires. The
    /// property holds no UI state worth reading back — it is a one-way "show this now".</summary>
    public static readonly StyledProperty<IReadOnlyList<Scrye.Core.Plugins.MenuEntry>?> PendingMenuProperty =
        AvaloniaProperty.Register<ColorGridView, IReadOnlyList<Scrye.Core.Plugins.MenuEntry>?>(nameof(PendingMenu));

    /// <summary>Command run with the chosen menu entry's command string — wired by the host
    /// to the same run-as-if-typed path as <c>click=</c> markup.</summary>
    public static readonly StyledProperty<ICommand?> MenuChoiceCommandProperty =
        AvaloniaProperty.Register<ColorGridView, ICommand?>(nameof(MenuChoiceCommand));

    /// <summary>Optional command run while the grid is dragged with the left button (plugin API
    /// 1.25's colorgrid <c>onDrag</c>), with a <see cref="GridCell"/> whose Col/Row are the whole
    /// tiles moved since the last report, in grid indices (a weave tile is two). When set, a left
    /// click is fired on RELEASE and only when the pointer stayed within a few pixels.</summary>
    public static readonly StyledProperty<ICommand?> DragCommandProperty =
        AvaloniaProperty.Register<ColorGridView, ICommand?>(nameof(DragCommand));

    /// <summary>Optional command run per mouse wheel notch over the grid (plugin API 1.25's
    /// colorgrid <c>onWheel</c>), with the cell under the pointer (-1,-1 when none) and Ch
    /// '+' (away from the user) or '-'. When set, the grid keeps the wheel.</summary>
    public static readonly StyledProperty<ICommand?> WheelCommandProperty =
        AvaloniaProperty.Register<ColorGridView, ICommand?>(nameof(WheelCommand));

    public ICommand? CellCommand { get => GetValue(CellCommandProperty); set => SetValue(CellCommandProperty, value); }
    public ICommand? DragCommand { get => GetValue(DragCommandProperty); set => SetValue(DragCommandProperty, value); }
    public ICommand? WheelCommand { get => GetValue(WheelCommandProperty); set => SetValue(WheelCommandProperty, value); }
    public ICommand? HoverCommand { get => GetValue(HoverCommandProperty); set => SetValue(HoverCommandProperty, value); }
    public ICommand? ContextCommand { get => GetValue(ContextCommandProperty); set => SetValue(ContextCommandProperty, value); }
    public string LabelChars { get => GetValue(LabelCharsProperty); set => SetValue(LabelCharsProperty, value); }
    public bool Weave { get => GetValue(WeaveProperty); set => SetValue(WeaveProperty, value); }
    public string? Look { get => GetValue(LookProperty); set => SetValue(LookProperty, value); }
    public Dictionary<char, string>? Icons { get => GetValue(IconsProperty); set => SetValue(IconsProperty, value); }
    public double MaxCell { get => GetValue(MaxCellProperty); set => SetValue(MaxCellProperty, value); }
    public Dictionary<char, string>? Images { get => GetValue(ImagesProperty); set => SetValue(ImagesProperty, value); }
    public IReadOnlyList<Scrye.Core.Plugins.MenuEntry>? PendingMenu { get => GetValue(PendingMenuProperty); set => SetValue(PendingMenuProperty, value); }
    public ICommand? MenuChoiceCommand { get => GetValue(MenuChoiceCommandProperty); set => SetValue(MenuChoiceCommandProperty, value); }

    /// <summary>Loaded bitmaps per grid character; a null entry means the load was tried and
    /// failed (missing or unreadable file), so a bad path costs one attempt, not one per frame.
    /// Cleared when <see cref="Images"/> changes.</summary>
    private readonly Dictionary<char, Avalonia.Media.Imaging.Bitmap?> _bitmaps = new();

    public ColorGridView()
    {
        // pixel-art tiles must scale by fat pixels, not by smear
        RenderOptions.SetBitmapInterpolationMode(this, Avalonia.Media.Imaging.BitmapInterpolationMode.None);
    }

    private Avalonia.Media.Imaging.Bitmap? BitmapFor(char ch, Dictionary<char, string> images)
    {
        if (_bitmaps.TryGetValue(ch, out Avalonia.Media.Imaging.Bitmap? cached)) return cached;
        Avalonia.Media.Imaging.Bitmap? bmp = null;
        if (images.TryGetValue(ch, out string? path))
            try { bmp = new Avalonia.Media.Imaging.Bitmap(path); }
            catch { bmp = null; }        // unreadable file: remembered as a miss, tile fallback
        _bitmaps[ch] = bmp;
        return bmp;
    }

    /// <summary>Draw the imaged cell at (x, y). False when the bitmap is missing or failed to
    /// load, so the caller falls through to icons and then the plain tile.</summary>
    private bool DrawImageTile(DrawingContext context, char ch, double x, double y, double size,
                               Dictionary<char, string> images)
    {
        Avalonia.Media.Imaging.Bitmap? bmp = BitmapFor(ch, images);
        if (bmp is null) return false;
        context.DrawImage(bmp, new Rect(bmp.Size), new Rect(x, y, size - 1, size - 1));
        return true;
    }

    /// <summary>Last cell reported to <see cref="HoverCommand"/>; (-1,-1) = pointer not over a cell.</summary>
    private int _hoverCol = -1, _hoverRow = -1;

    /// <summary>Below this cell size a letter is illegible, so we draw tiles only.</summary>
    private const double MinLabelCell = 7;

    /// <summary>Below this cell size a glyph is just noise; iconed cells fall back to tiles.</summary>
    private const double MinIconCell = 8;

    private static readonly ImmutableSolidColorBrush LabelDark = new(Color.FromRgb(0x08, 0x06, 0x14));
    private static readonly ImmutableSolidColorBrush LabelLight = new(Color.FromRgb(0xF4, 0xEF, 0xFF));

    private static readonly ImmutableSolidColorBrush Unknown = new(Color.FromRgb(0x28, 0x28, 0x28));
    private readonly Dictionary<char, IImmutableBrush> _brushes = new();

    static ColorGridView()
    {
        AffectsMeasure<ColorGridView>(GridTextProperty, WeaveProperty, MaxCellProperty, LookProperty);
        AffectsRender<ColorGridView>(GridTextProperty, PaletteProperty, LabelCharsProperty, WeaveProperty, IconsProperty, MaxCellProperty, ImagesProperty, LookProperty);
    }

    // ---- micro-icon glyphs (API 1.8) ---------------------------------------------------
    // Each glyph is designed in a 12-unit box and scaled by u = cellSize / 12. Fill is the
    // main shape; Stroke is line work drawn with a round-capped pen. Either may be empty.
    // The SVG path mini-language keeps these auditable against the design mock.

    /// <summary>The public glyph vocabulary, for docs and validation.</summary>
    public static readonly string[] IconGlyphs =
    {
        "water", "dashes", "grass", "hill", "tree", "pine", "mountain", "house", "tower",
        "gate", "ruin", "star", "person", "ship", "anchor", "flag", "bolt", "crown",
        "hammer", "cross", "dot",
    };

    internal static (string Fill, string Stroke) IconPaths(string name, double u) => name switch
    {
        "water" => ("", F("M{0},{1} q{2},{3} {4},0 t{4},0 t{4},0 M{0},{5} q{2},{3} {4},0 t{4},0 t{4},0",
                         1.5 * u, 4.5 * u, 1.5 * u, -2 * u, 3 * u, 8 * u)),
        "dashes" => ("", F("M{0},{1} h{2} M{0},{3} h{4}", 2.5 * u, 4.5 * u, 7 * u, 7.5 * u, 4.5 * u)),
        "grass" => ("", F("M{0},{1} v{2} M{3},{4} v{5} M{6},{1} v{2}",
                          2.5 * u, 8.5 * u, -3 * u, 5.5 * u, 9 * u, -4 * u, 8.5 * u)),
        "hill" => ("", F("M{0},{1} q{2},{3} {4},0 M{5},{1} q{6},{7} {8},0",
                         1 * u, 8.5 * u, 2.5 * u, -5 * u, 5 * u, 5.5 * u, 2.2 * u, -3.6 * u, 4.4 * u)),
        "tree" => (F("M{0},{1} L{2},{3} L{4},{3} Z M{5},{3} h{6} v{7} h-{6} Z",
                     6 * u, 1.2 * u, 9.6 * u, 7 * u, 2.4 * u, 5.1 * u, 1.8 * u, 3.4 * u), ""),
        "pine" => (F("M{0},{1} L{2},{3} L{4},{3} L{5},{6} L{7},{6} L{8},{3} L{9},{3} Z M{10},{6} h{11} v{12} h-{11} Z",
                     6 * u, 1 * u, 8.8 * u, 4.6 * u, 7.6 * u, 10 * u, 8 * u, 2 * u, 4.4 * u, 3.2 * u, 5.2 * u, 1.6 * u, 2.6 * u), ""),
        "mountain" => (F("M{0},{1} L{2},{3} L{4},{5} L{6},{7} L{8},{1} Z",
                         1 * u, 9.5 * u, 4.5 * u, 2.5 * u, 6.5 * u, 6.5 * u, 8 * u, 4 * u, 11 * u), ""),
        "house" => (F("M{0},{1} h{2} v{3} h-{2} Z M{4},{1} L{5},{6} L{7},{1} Z",
                      2.5 * u, 6 * u, 7 * u, 4 * u, 1.5 * u, 6 * u, 2 * u, 10.5 * u), ""),
        "tower" => (F("M{0},{1} h{2} v{3} h{4} v-{3} h{2} v{5} h-{6} Z M{7},{8} h{9} v{10} h-{9} Z",
                      3.5 * u, 3 * u, 1.5 * u, 1.4 * u, 2 * u, 2.8 * u, 5 * u, 4.2 * u, 5.8 * u, 3.6 * u, 4.4 * u), ""),
        "gate" => (F("M{0},{1} v-{2} q{3},-{4} {5},0 v{2} h-{6} v-{7} h-{8} v{7} Z",
                     2.5 * u, 10.5 * u, 5 * u, 3.5 * u, 4 * u, 7 * u, 2 * u, 3.5 * u, 3 * u), ""),
        "ruin" => (F("M{0},{1} h{2} v{3} h-{2} Z M{4},{5} h{2} v{6} h-{2} Z M{7},{8} h{2} v{9} h-{2} Z",
                     2.5 * u, 5 * u, 1.7 * u, 5 * u, 5.2 * u, 3.4 * u, 6.6 * u, 7.9 * u, 6.2 * u, 3.8 * u), ""),
        "star" => (F("M{0},{1} L{2},{3} L{4},{0} L{2},{5} L{0},{6} L{7},{5} L{1},{0} L{7},{3} Z",
                     6 * u, 1.5 * u, 7.2 * u, 4.8 * u, 10.5 * u, 7.2 * u, 10.5 * u, 4.8 * u), ""),
        "person" => (F("M{0},{1} a{2},{2} 0 1 0 0.01,0 Z M{3},{4} q{5},{6} {7},0 Z",
                       6 * u, 2 * u, 1.8 * u, 3.4 * u, 10.5 * u, 2.6 * u, -5 * u, 5.2 * u), ""),
        "ship" => (F("M{0},{1} h{2} l-{3},{4} h-{5} Z M{6},{7} v{8} l-{9},0 Z",
                     2 * u, 7.5 * u, 8 * u, 1.5 * u, 2.5 * u, 5 * u, 6.5 * u, 1.5 * u, 5 * u, 3.6 * u), ""),
        "anchor" => ("", F("M{0},{1} v{2} M{3},{4} h{5} M{6},{7} a{8},{8} 0 0 0 {9},0 M{0},{10} a{11},{11} 0 1 1 0.01,0",
                           6 * u, 3.6 * u, 6 * u, 3.8 * u, 5 * u, 4.4 * u, 2.6 * u, 8 * u, 3.4 * u, 6.8 * u, 2.4 * u, 1.2 * u)),
        "flag" => (F("M{0},{1} L{2},{3} L{0},{4} Z", 5 * u, 1.5 * u, 10 * u, 3.5 * u, 5.5 * u),
                   F("M{0},{1} v{2}", 4.4 * u, 1.5 * u, 9 * u)),
        "bolt" => (F("M{0},{1} L{2},{3} L{4},{3} L{5},{6} L{7},{8} L{0},{8} Z",
                     6.5 * u, 1 * u, 3.5 * u, 6.5 * u, 5.5 * u, 4.5 * u, 10.5 * u, 8.5 * u, 5 * u), ""),
        "crown" => (F("M{0},{1} v-{2} l{3},{4} l{5},-{6} l{5},{6} l{3},-{4} v{2} Z",
                      2 * u, 9 * u, 4 * u, 2.3 * u, 2 * u, 1.7 * u, 3 * u), ""),
        "hammer" => (F("M{0},{1} h{2} v{3} h-{2} Z", 3 * u, 2.5 * u, 6 * u, 2.2 * u),
                     F("M{0},{1} L{0},{2}", 6 * u, 4.7 * u, 10.5 * u)),
        "cross" => ("", F("M{0},{0} L{1},{1} M{1},{0} L{0},{1}", 3 * u, 9 * u)),
        "dot" => (F("M{0},{1} a{2},{2} 0 1 0 0.01,0 Z", 6 * u, 3.8 * u, 2.2 * u), ""),
        _ => ("", ""),
    };

    private static string F(string fmt, params double[] a)
    {
        object[] inv = new object[a.Length];
        for (int i = 0; i < a.Length; i++) inv[i] = a[i].ToString("0.##", CultureInfo.InvariantCulture);
        return string.Format(CultureInfo.InvariantCulture, fmt, inv);
    }

    // parsed geometry per (glyph, cell size) — sizes are few (one per grid), so this stays tiny
    private readonly Dictionary<(string, double), (Geometry? Fill, Geometry? Stroke)> _iconGeo = new();
    // muted tile / lightened ink per character, rebuilt on palette swap alongside _brushes
    private readonly Dictionary<char, (IImmutableBrush Bg, IImmutableBrush Ink, ImmutablePen Pen)> _iconInk = new();

    private static Color Mix(Color c, byte target, double k) => Color.FromRgb(
        (byte)(c.R + (target - c.R) * k), (byte)(c.G + (target - c.G) * k), (byte)(c.B + (target - c.B) * k));

    private (Geometry? Fill, Geometry? Stroke) IconGeo(string name, double size)
    {
        if (_iconGeo.TryGetValue((name, size), out var cached)) return cached;
        (string fill, string stroke) = IconPaths(name, size / 12.0);
        var geo = (fill.Length > 0 ? Geometry.Parse(fill) : null,
                   stroke.Length > 0 ? Geometry.Parse(stroke) : null);
        _iconGeo[(name, size)] = geo;
        return geo;
    }

    /// <summary>Muted tile + lightened glyph ink for a palette colour, so every icon
    /// automatically matches its terrain colour and the theme it came from.</summary>
    private (IImmutableBrush Bg, IImmutableBrush Ink, ImmutablePen Pen) IconInk(char ch, Dictionary<char, Color>? palette, double size)
    {
        if (_iconInk.TryGetValue(ch, out var cached) && Math.Abs(cached.Pen.Thickness - PenWidth(size)) < 0.01)
            return cached;
        Color tile = palette is not null && palette.TryGetValue(ch, out Color pc) ? pc : Color.FromRgb(0x28, 0x28, 0x28);
        var ink = new ImmutableSolidColorBrush(Mix(tile, 255, 0.22));
        var made = ((IImmutableBrush)new ImmutableSolidColorBrush(Mix(tile, 0, 0.55)), (IImmutableBrush)ink,
                    new ImmutablePen(ink, PenWidth(size), lineCap: PenLineCap.Round, lineJoin: PenLineJoin.Round));
        _iconInk[ch] = made;
        return made;
    }

    private static double PenWidth(double size) => Math.Max(1, size * 0.11);

    /// <summary>Draw the iconed cell at (x, y): muted tile, then the glyph. Returns false when
    /// the glyph name is unknown so the caller can fall back to a plain tile.</summary>
    private bool DrawIcon(DrawingContext context, char ch, string name, double x, double y, double size,
                          Dictionary<char, Color>? palette)
    {
        (Geometry? fill, Geometry? stroke) = IconGeo(name, size);
        if (fill is null && stroke is null) return false;
        (IImmutableBrush bg, IImmutableBrush ink, ImmutablePen pen) = IconInk(ch, palette, size);
        context.FillRectangle(bg, new Rect(x, y, size - 1, size - 1));
        using (context.PushTransform(Matrix.CreateTranslation(x, y)))
        {
            if (fill is not null) context.DrawGeometry(ink, null, fill);
            if (stroke is not null) context.DrawGeometry(null, pen, stroke);
        }
        return true;
    }

    public string GridText { get => GetValue(GridTextProperty); set => SetValue(GridTextProperty, value); }
    public Dictionary<char, Color>? Palette { get => GetValue(PaletteProperty); set => SetValue(PaletteProperty, value); }

    private static string[] Rows(string text) =>
        text.Length == 0 ? Array.Empty<string>() : text.Split('\n');

    private double CellFor(string[] rows, double width)
    {
        int cols = 0;
        foreach (string r in rows) cols = Math.Max(cols, r.Length);
        if (cols == 0) return 0;
        double max = Math.Clamp(MaxCell, 3, 64);   // a hostile spec value must not explode layout
        return Math.Clamp(Math.Floor(width / cols), 3, max);
    }

    /// <summary>
    /// Weave cell sizes for the available width: (node, edge), where node is the side of an
    /// even-indexed tile and edge the thickness of the odd cells between them. Edge tracks
    /// node at roughly half so connectors read as passages, not as second-class rooms; node
    /// shrinks (to a floor of 4) until the woven row fits. Returns (0,0) for an empty grid.
    /// </summary>
    private static (double Node, double Edge) WeaveCellsFor(string[] rows, double width)
    {
        int cols = 0;
        foreach (string r in rows) cols = Math.Max(cols, r.Length);
        if (cols == 0) return (0, 0);
        int nodes = (cols + 1) / 2, edges = cols / 2;
        // node + edge/2 per pair is the ideal budget; start there, clamp, then shrink to fit
        double node = Math.Clamp(Math.Floor(width * 2 / (nodes * 2 + edges)), 4, 14);
        double edge = Math.Max(2, Math.Floor(node / 2));
        while (node > 4 && nodes * node + edges * edge > width)
        {
            node -= 1;
            edge = Math.Max(2, Math.Floor(node / 2));
        }
        return (node, edge);
    }

    /// <summary>Pixel offset of column/row index <paramref name="i"/> in weave layout —
    /// the even cells before it are node-sized, the odd ones edge-sized.</summary>
    private static double WeaveOffset(int i, double node, double edge) =>
        (i + 1) / 2 * node + i / 2 * edge;

    protected override Size MeasureOverride(Size availableSize)
    {
        // Report the TIGHT content size, not the offered width: in a vertical stack the
        // grid still gets arranged full-width (alignment stretch), so nothing changes —
        // but inside a horizontal "row" container (API 1.8) the neighbours pack right up
        // against the grid instead of against a phantom full-width slab. With an infinite
        // offer the cells simply take their ceiling size.
        string[] rows = Rows(GridText);
        int cols = 0;
        foreach (string r in rows) cols = Math.Max(cols, r.Length);
        double width = double.IsInfinity(availableSize.Width) ? double.PositiveInfinity : availableSize.Width;
        if (Weave)
        {
            double pad = RoomsLook ? RoomsPad : 0;
            (double node, double edge) = WeaveCellsFor(rows, Math.Max(0, width - 2 * pad));
            if (node <= 0) return default;
            return new Size(WeaveOffset(cols, node, edge) + 2 * pad, WeaveOffset(rows.Length, node, edge) + 2 * pad);
        }
        double cell = CellFor(rows, width);
        return new Size(cols * cell, rows.Length * cell);
    }

    public override void Render(DrawingContext context)
    {
        try { RenderCore(context); }
        catch (Exception ex) { Services.CrashLog.DrawFailed(GetType().Name, ex); }
    }

    private void RenderCore(DrawingContext context)
    {
        string[] rows = Rows(GridText);
        if (rows.Length == 0) return;
        Dictionary<char, Color>? palette = Palette;

        // When interactive, fill a transparent background so the whole grid is hit-testable
        // (a bare Control only receives pointer events where it has drawn something).
        if (CellCommand is not null || HoverCommand is not null || ContextCommand is not null
            || DragCommand is not null || WheelCommand is not null)
            context.FillRectangle(Brushes.Transparent, new Rect(Bounds.Size));

        if (RoomsLook) { RenderRooms(context, rows, palette); return; }
        if (Weave) { RenderWeave(context, rows, palette); return; }

        double cell = CellFor(rows, Bounds.Width);
        if (cell <= 0) return;

        string labels = LabelChars ?? "";
        bool drawLabels = labels.Length > 0 && cell >= MinLabelCell;
        double fontSize = System.Math.Floor(cell * 0.78);
        Dictionary<char, string>? icons = Icons;
        bool drawIcons = icons is not null && icons.Count > 0 && cell >= MinIconCell;
        Dictionary<char, string>? images = Images;
        bool drawImages = images is not null && images.Count > 0 && cell >= MinIconCell;

        for (int r = 0; r < rows.Length; r++)
        {
            string row = rows[r];
            for (int c = 0; c < row.Length; c++)
            {
                char ch = row[c];
                if (ch == ' ') continue;

                // an image tile replaces everything for this char; a failed load falls through
                if (drawImages && DrawImageTile(context, ch, c * cell, r * cell, cell, images!))
                    continue;

                // an iconed cell replaces both the flat tile and any letter for this char
                if (drawIcons && icons!.TryGetValue(ch, out string? glyph)
                    && DrawIcon(context, ch, glyph, c * cell, r * cell, cell, palette))
                    continue;

                context.FillRectangle(BrushFor(ch, palette),
                    new Rect(c * cell, r * cell, cell - 1, cell - 1));

                if (!drawLabels || labels.IndexOf(ch) < 0) continue;
                Color tile = palette is not null && palette.TryGetValue(ch, out Color pc)
                    ? pc : Color.FromRgb(0x28, 0x28, 0x28);
                FormattedText ft = LabelFor(ch, tile, fontSize);
                // centre in the tile (the tile is cell-1 wide because of the 1px gap)
                context.DrawText(ft, new Point(
                    c * cell + (cell - 1 - ft.Width) / 2,
                    r * cell + (cell - 1 - ft.Height) / 2));
            }
        }
    }

    /// <summary>The characters weave mode draws as lines rather than tiles.</summary>
    private static bool IsConnector(char ch) => ch is '-' or '|' or '/' or '\\' or 'x';

    private void RenderWeave(DrawingContext context, string[] rows, Dictionary<char, Color>? palette)
    {
        (double node, double edge) = WeaveCellsFor(rows, Bounds.Width);
        if (node <= 0) return;

        string labels = LabelChars ?? "";
        bool drawLabels = labels.Length > 0 && node >= MinLabelCell;
        double fontSize = System.Math.Floor(node * 0.78);
        Dictionary<char, string>? icons = Icons;
        bool drawIcons = icons is not null && icons.Count > 0 && node >= MinIconCell;
        Dictionary<char, string>? images = Images;
        bool drawImages = images is not null && images.Count > 0 && node >= MinIconCell;
        // connector line thickness: reads at a glance yet clearly thinner than a tile
        double t = Math.Max(2, Math.Floor(node / 3));

        for (int r = 0; r < rows.Length; r++)
        {
            string row = rows[r];
            double y = WeaveOffset(r, node, edge);
            double h = r % 2 == 0 ? node : edge;
            for (int c = 0; c < row.Length; c++)
            {
                char ch = row[c];
                if (ch == ' ') continue;
                double x = WeaveOffset(c, node, edge);
                double w = c % 2 == 0 ? node : edge;
                bool isNode = c % 2 == 0 && r % 2 == 0;

                if (!isNode && IsConnector(ch))
                {
                    // Lines overshoot the cell by 1px each side to bridge the tiles'
                    // 1px gap — a connector must TOUCH the rooms it connects.
                    switch (ch)
                    {
                        case '-':
                            context.FillRectangle(BrushFor(ch, palette),
                                new Rect(x - 1, y + (h - t) / 2, w + 2, t));
                            break;
                        case '|':
                            context.FillRectangle(BrushFor(ch, palette),
                                new Rect(x + (w - t) / 2, y - 1, t, h + 2));
                            break;
                        case '/':
                            context.DrawLine(PenFor(ch, palette, t),
                                new Point(x - 1, y + h + 1), new Point(x + w + 1, y - 1));
                            break;
                        case '\\':
                            context.DrawLine(PenFor(ch, palette, t),
                                new Point(x - 1, y - 1), new Point(x + w + 1, y + h + 1));
                            break;
                        default:   // 'x' — both diagonals cross here
                            context.DrawLine(PenFor(ch, palette, t),
                                new Point(x - 1, y + h + 1), new Point(x + w + 1, y - 1));
                            context.DrawLine(PenFor(ch, palette, t),
                                new Point(x - 1, y - 1), new Point(x + w + 1, y + h + 1));
                            break;
                    }
                    continue;
                }

                // node cells — and any non-connector character that strays onto an odd cell —
                // draw as tiles, exactly like the unwoven grid (icons and images on nodes only:
                // an odd cell is too narrow for either even when a stray character lands there)
                if (isNode && drawImages && DrawImageTile(context, ch, x, y, node, images!))
                    continue;
                if (isNode && drawIcons && icons!.TryGetValue(ch, out string? glyph)
                    && DrawIcon(context, ch, glyph, x, y, node, palette))
                    continue;

                context.FillRectangle(BrushFor(ch, palette), new Rect(x, y, w - 1, h - 1));

                if (!isNode || !drawLabels || labels.IndexOf(ch) < 0) continue;
                Color tile = palette is not null && palette.TryGetValue(ch, out Color pc)
                    ? pc : Color.FromRgb(0x28, 0x28, 0x28);
                FormattedText ft = LabelFor(ch, tile, fontSize);
                context.DrawText(ft, new Point(
                    x + (w - 1 - ft.Width) / 2,
                    y + (h - 1 - ft.Height) / 2));
            }
        }
    }

    // ---- the rooms look (API 1.27) -------------------------------------------------------
    // style = "rooms" on a weave grid: a map rather than a mosaic. Tiles are rooms - a border in
    // the tile's palette colour over a muted tint of it - joined by thin connectors that run
    // under them, on a framed ground of its own. Three characters have a shape instead:
    //   '.'  an empty square: a faint dot, so the area's outline shows and not the grid's
    //   '?'  something not seen yet: a dashed outline, and the connector to it is dashed
    //   '@'  you: a solid tile in a ring
    // Cells, clicks, labels and icons mean exactly what they mean in the plain weave.

    private const double RoomsPad = 8;            // frame to map, each side
    private const double MinBorderCell = 8;       // below this a border would BE the room

    private bool RoomsLook => Weave && string.Equals(Look, "rooms", StringComparison.OrdinalIgnoreCase);

    /// <summary>Cell sizes and where cell (0,0) starts: the control's corner in the plain weave;
    /// in the rooms look, inside the frame and centred in the width. Drawing, clicking and
    /// dragging all go through this, so they cannot disagree.</summary>
    private (double Node, double Edge, Point Origin) WeaveLayout(string[] rows)
    {
        if (!RoomsLook)
        {
            (double n, double e) = WeaveCellsFor(rows, Bounds.Width);
            return (n, e, default);
        }
        (double node, double edge) = WeaveCellsFor(rows, Math.Max(0, Bounds.Width - 2 * RoomsPad));
        int cols = 0;
        foreach (string r in rows) cols = Math.Max(cols, r.Length);
        double left = Math.Max(RoomsPad, Math.Floor((Bounds.Width - WeaveOffset(cols, node, edge)) / 2));
        return (node, edge, new Point(left, RoomsPad));
    }

    private sealed record RoomPaint(IImmutableBrush Tile, IImmutableBrush Fill, IImmutableBrush Ink,
                                    ImmutablePen Border, ImmutablePen Dashed, ImmutablePen Glyph);
    private readonly Dictionary<(char, double), RoomPaint> _roomInk = new();

    private static Color Blend(Color a, Color b, double k) => Color.FromRgb(
        (byte)(a.R + (b.R - a.R) * k), (byte)(a.G + (b.G - a.G) * k), (byte)(a.B + (b.B - a.B) * k));

    private RoomPaint RoomInk(char ch, Dictionary<char, Color>? palette, Color ground, double node)
    {
        if (_roomInk.TryGetValue((ch, node), out RoomPaint? cached)) return cached;
        Color c = palette is not null && palette.TryGetValue(ch, out Color pc) ? pc : Unknown.Color;
        var tile = new ImmutableSolidColorBrush(c);
        // the mark on a room: its colour pushed away from the ground, so it reads in Light too
        bool light = IsLight(ground);
        var ink = new ImmutableSolidColorBrush(Mix(c, light ? (byte)0 : (byte)255, light ? 0.35 : 0.6));
        // the inside: halfway to the ground on a dark scheme (a deeper tint is lost against it),
        // a pale wash on a light one
        double pen = Math.Max(1, node * 0.11);
        var made = new RoomPaint(tile, new ImmutableSolidColorBrush(Blend(c, ground, light ? 0.76 : 0.50)), ink,
            new ImmutablePen(tile, pen),
            new ImmutablePen(tile, pen, new ImmutableDashStyle(new[] { 1.8, 1.4 }, 0)),
            new ImmutablePen(ink, PenWidth(node), lineCap: PenLineCap.Round, lineJoin: PenLineJoin.Round));
        _roomInk[(ch, node)] = made;
        return made;
    }

    private void RenderRooms(DrawingContext context, string[] rows, Dictionary<char, Color>? palette)
    {
        (double node, double edge, Point origin) = WeaveLayout(rows);
        if (node <= 0) return;

        Color ground = HudDraw.Colour("inset", Color.FromRgb(0x10, 0x14, 0x1A));
        Color line = HudDraw.Colour("line", Color.FromRgb(0x2C, 0x35, 0x42));
        context.DrawRectangle(new ImmutableSolidColorBrush(ground), new ImmutablePen(new ImmutableSolidColorBrush(line), 1),
            new RoundedRect(new Rect(Bounds.Size).Deflate(0.5), 6));

        bool bordered = node >= MinBorderCell;
        double tile = node - 1, radius = bordered ? node * 0.22 : 0;
        double t = Math.Max(1.5, Math.Round(node * 0.21));
        string labels = LabelChars ?? "";
        bool drawLabels = labels.Length > 0 && node >= MinLabelCell;
        double fontSize = Math.Floor(node * 0.78);
        Dictionary<char, string>? icons = node >= MinIconCell ? Icons : null;
        Dictionary<char, string>? images = node >= MinIconCell ? Images : null;

        char At(int r, int c) => r >= 0 && r < rows.Length && c >= 0 && c < rows[r].Length ? rows[r][c] : ' ';
        Rect CellRect(int r, int c) => new(origin.X + WeaveOffset(c, node, edge), origin.Y + WeaveOffset(r, node, edge),
                                           c % 2 == 0 ? node : edge, r % 2 == 0 ? node : edge);
        // the middle of a room's tile (which is a pixel short of its cell)
        Point Middle(int r, int c) { Rect q = CellRect(r, c); return new Point(q.X + tile / 2, q.Y + tile / 2); }

        // Connectors first, each from the middle of one room to the middle of the next: the
        // rooms are drawn over their ends, so a line always meets the border it runs to.
        void Link(char ch, int r1, int c1, int r2, int c2)
        {
            bool unseen = At(r1, c1) == '?' || At(r2, c2) == '?';
            var brush = BrushFor(ch, palette);
            context.DrawLine(unseen ? new ImmutablePen(brush, t, new ImmutableDashStyle(new[] { 0.8, 0.8 }, 0))
                                    : PenFor(ch, palette, t), Middle(r1, c1), Middle(r2, c2));
        }
        for (int r = 0; r < rows.Length; r++)
            for (int c = 0; c < rows[r].Length; c++)
            {
                char ch = rows[r][c];
                if (!IsConnector(ch) || (r % 2 == 0 && c % 2 == 0)) continue;
                if (ch == '-' && c % 2 == 1 && r % 2 == 0) Link(ch, r, c - 1, r, c + 1);
                else if (ch == '|' && r % 2 == 1 && c % 2 == 0) Link(ch, r - 1, c, r + 1, c);
                else if (r % 2 == 1 && c % 2 == 1)
                {
                    if (ch is '/' or 'x') Link(ch, r + 1, c - 1, r - 1, c + 1);
                    if (ch is '\\' or 'x') Link(ch, r - 1, c - 1, r + 1, c + 1);
                }
            }

        IImmutableBrush dot = new ImmutableSolidColorBrush(Blend(line, ground, 0.15));
        IImmutableBrush groundBrush = new ImmutableSolidColorBrush(ground);
        Rect? you = null;
        for (int r = 0; r < rows.Length; r++)
            for (int c = 0; c < rows[r].Length; c++)
            {
                char ch = rows[r][c];
                bool isNode = r % 2 == 0 && c % 2 == 0;
                if (ch == ' ' || (!isNode && IsConnector(ch))) continue;
                Rect cell = CellRect(r, c);
                var box = new Rect(cell.X, cell.Y, cell.Width - 1, cell.Height - 1);
                if (!isNode) { context.FillRectangle(BrushFor(ch, palette), box); continue; }   // a stray character

                if (ch == '.')
                {
                    double d = Math.Max(0.75, node * 0.075);
                    context.DrawEllipse(dot, null, box.Center, d, d);
                    continue;
                }
                if (ch == '@') { you = box; continue; }          // last, over its neighbours
                if (images is not null && DrawImageTile(context, ch, box.X, box.Y, node, images)) continue;

                RoomPaint paint = RoomInk(ch, palette, ground, node);
                if (!bordered) { context.FillRectangle(paint.Tile, box); }
                else
                {
                    Rect inner = box.Deflate(paint.Border.Thickness / 2);
                    context.DrawRectangle(ch == '?' ? groundBrush : paint.Fill, ch == '?' ? paint.Dashed : paint.Border,
                                          new RoundedRect(inner, radius));
                }
                if (ch == '?' && bordered) continue;

                if (icons is not null && icons.TryGetValue(ch, out string? glyph))
                {
                    (Geometry? fill, Geometry? stroke) = IconGeo(glyph, node);
                    if (fill is not null || stroke is not null)
                    {
                        using (context.PushTransform(Matrix.CreateTranslation(box.X - 0.5, box.Y - 0.5)))
                        {
                            if (fill is not null) context.DrawGeometry(paint.Ink, null, fill);
                            if (stroke is not null) context.DrawGeometry(null, paint.Glyph, stroke);
                        }
                        continue;
                    }
                }
                if (!drawLabels || labels.IndexOf(ch) < 0) continue;
                var ft = new FormattedText(ch.ToString(), CultureInfo.InvariantCulture, FlowDirection.LeftToRight,
                    new Typeface("Cascadia Mono, Consolas, monospace", FontStyle.Normal, FontWeight.Bold), fontSize,
                    bordered ? paint.Ink : IsLight(((ImmutableSolidColorBrush)paint.Tile).Color) ? LabelDark : LabelLight);
                context.DrawText(ft, new Point(box.X + (tile - ft.Width) / 2, box.Y + (tile - ft.Height) / 2));
            }

        if (you is not { } me) return;
        RoomPaint mine = RoomInk('@', palette, ground, node);
        if (bordered)
            context.DrawRectangle(groundBrush, mine.Border, new RoundedRect(me.Inflate(node * 0.09), radius * 1.5));
        context.DrawRectangle(mine.Tile, null, new RoundedRect(bordered ? me.Deflate(node * 0.12) : me, radius * 0.6));
    }

    // FormattedText is not cheap to build, and a 16x16 chart redraws on every feed tick, so
    // cache per (char, ink). The ink only has two values, so the cache stays tiny.
    private readonly Dictionary<(char, bool), FormattedText> _labels = new();
    private double _labelSize;

    private FormattedText LabelFor(char ch, Color tile, double fontSize)
    {
        if (fontSize != _labelSize) { _labels.Clear(); _labelSize = fontSize; }
        bool onLight = IsLight(tile);
        if (_labels.TryGetValue((ch, onLight), out FormattedText? cached)) return cached;
        var ft = new FormattedText(ch.ToString(), CultureInfo.InvariantCulture, FlowDirection.LeftToRight,
            new Typeface("Cascadia Mono, Consolas, monospace", FontStyle.Normal, FontWeight.Bold),
            fontSize, onLight ? LabelDark : LabelLight);
        _labels[(ch, onLight)] = ft;
        return ft;
    }

    /// <summary>Perceived lightness (ITU-R BT.601), which tracks how bright a colour looks far
    /// better than a raw RGB average — the neon cyans and limes here are light despite their
    /// modest red channel.</summary>
    private static bool IsLight(Color c) => (0.299 * c.R + 0.587 * c.G + 0.114 * c.B) > 140;

    private IImmutableBrush BrushFor(char ch, Dictionary<char, Color>? palette)
    {
        if (_brushes.TryGetValue(ch, out IImmutableBrush? cached)) return cached;
        IImmutableBrush brush = palette is not null && palette.TryGetValue(ch, out Color color)
            ? new ImmutableSolidColorBrush(color)
            : Unknown;
        _brushes[ch] = brush;
        return brush;
    }

    // Pens for weave-mode diagonal connectors, cached like the brushes (a map redraws on
    // every arrival). Thickness varies with cell size, so it joins the key.
    private readonly Dictionary<(char, double), ImmutablePen> _pens = new();

    private ImmutablePen PenFor(char ch, Dictionary<char, Color>? palette, double thickness)
    {
        if (_pens.TryGetValue((ch, thickness), out ImmutablePen? cached)) return cached;
        var pen = new ImmutablePen(BrushFor(ch, palette), thickness);
        _pens[(ch, thickness)] = pen;
        return pen;
    }

    protected override void OnPropertyChanged(AvaloniaPropertyChangedEventArgs change)
    {
        base.OnPropertyChanged(change);
        if (change.Property == PaletteProperty) { _brushes.Clear(); _pens.Clear(); _labels.Clear(); _iconInk.Clear(); _roomInk.Clear(); }   // palette swap: rebuild caches
        if (change.Property == ImagesProperty) _bitmaps.Clear();   // new image map: reload on next render
        if (change.Property == PendingMenuProperty
            && change.GetNewValue<IReadOnlyList<Scrye.Core.Plugins.MenuEntry>?>() is { Count: > 0 } menu)
            PluginMenu.Show(this, menu, MenuChoiceCommand);
        if (change.Property == CellCommandProperty || change.Property == HoverCommandProperty
            || change.Property == ContextCommandProperty || change.Property == DragCommandProperty
            || change.Property == WheelCommandProperty)
            InvalidateVisual();   // toggle hit-test background
    }

    /// <summary>The cell under a pointer position, or null when off the grid / past a row's end.
    /// Shared by click and hover so the two can never disagree about what was hit.</summary>
    private GridCell? CellAt(Point p)
    {
        string[] rows = Rows(GridText);
        int col, row;
        if (Weave)
        {
            (double node, double edge, Point origin) = WeaveLayout(rows);
            if (node <= 0) return null;
            p -= origin;
            if (p.X < 0 || p.Y < 0) return null;      // on the rooms look's frame, not a cell
            // a (node, edge) pair repeats; which half of the pair the point falls in
            // decides even (tile) vs odd (connector) index
            double pair = node + edge;
            int cp = (int)(p.X / pair);
            int rp = (int)(p.Y / pair);
            col = cp * 2 + (p.X - cp * pair < node ? 0 : 1);
            row = rp * 2 + (p.Y - rp * pair < node ? 0 : 1);
        }
        else
        {
            double cell = CellFor(rows, Bounds.Width);
            if (cell <= 0) return null;
            col = (int)(p.X / cell);
            row = (int)(p.Y / cell);
        }
        if (row < 0 || row >= rows.Length) return null;
        if (col < 0 || col >= rows[row].Length) return null;
        return new GridCell(col, row, rows[row][col]);
    }

    protected override void OnPointerMoved(PointerEventArgs e)
    {
        base.OnPointerMoved(e);
        if (_pressing) { DragTo(e.GetPosition(this)); return; }   // no hover while a button is down
        ICommand? cmd = HoverCommand;
        if (cmd is null) return;

        GridCell? hit = CellAt(e.GetPosition(this));
        int col = hit?.Col ?? -1, row = hit?.Row ?? -1;
        if (col == _hoverCol && row == _hoverRow) return;   // same cell — per-pixel silence
        _hoverCol = col; _hoverRow = row;

        GridCell report = hit ?? new GridCell(-1, -1, '\0');
        if (cmd.CanExecute(report)) cmd.Execute(report);
    }

    protected override void OnPointerExited(PointerEventArgs e)
    {
        base.OnPointerExited(e);
        if (_hoverCol == -1 && _hoverRow == -1) return;
        _hoverCol = -1; _hoverRow = -1;

        ICommand? cmd = HoverCommand;
        if (cmd is null) return;
        var report = new GridCell(-1, -1, '\0');
        if (cmd.CanExecute(report)) cmd.Execute(report);
    }

    protected override void OnPointerPressed(PointerPressedEventArgs e)
    {
        base.OnPointerPressed(e);

        // Which button decides which callback. Before API 1.9 this fired CellCommand for ANY
        // button, so a right-click silently ran onClick; a press that is neither left nor
        // right (middle, pen barrel, touch contact past the first) now does nothing at all.
        Point at = e.GetPosition(this);
        PointerPointProperties props = e.GetCurrentPoint(this).Properties;
        ICommand? cmd = props.IsLeftButtonPressed ? CellCommand
            : props.IsRightButtonPressed ? ContextCommand
            : null;
        // A draggable grid (API 1.25) holds its left click until release: the press may turn
        // out to be the start of a drag, and a drag must not walk you to where it began.
        if (props.IsLeftButtonPressed && DragCommand is not null)
        {
            _pressing = true;
            _dragging = false;
            _pressAt = _dragLast = at;
            _dragX = _dragY = 0;
            _pressCell = CellAt(at);
            e.Pointer.Capture(this);
            e.Handled = true;
            return;
        }
        if (cmd is null) return;

        if (CellAt(at) is not { } hit) return;
        if (cmd.CanExecute(hit)) cmd.Execute(hit);
        e.Handled = true;
    }

    // ---- drag and wheel (API 1.25) -------------------------------------------------------

    /// <summary>Pixels the pointer may wander while pressed and still count as a click.</summary>
    private const double DragSlop = 4;

    private bool _pressing, _dragging;
    private Point _pressAt, _dragLast;
    private GridCell? _pressCell;
    private double _dragX, _dragY;      // pixels dragged and not yet reported as whole tiles
    private double _wheelAcc;           // wheel delta not yet reported (touchpads send fractions)

    /// <summary>The distance from one tile to the next: a cell, or a weave node plus its edge.</summary>
    private double TilePitch()
    {
        string[] rows = Rows(GridText);
        if (Weave)
        {
            (double node, double edge, _) = WeaveLayout(rows);
            return node + edge;
        }
        return CellFor(rows, Bounds.Width);
    }

    private void DragTo(Point p)
    {
        if (!_dragging)
        {
            if (Math.Abs(p.X - _pressAt.X) < DragSlop && Math.Abs(p.Y - _pressAt.Y) < DragSlop) return;
            _dragging = true;
            Cursor = new Cursor(StandardCursorType.SizeAll);
        }
        _dragX += p.X - _dragLast.X;
        _dragY += p.Y - _dragLast.Y;
        _dragLast = p;
        double pitch = TilePitch();
        if (pitch <= 0) return;
        int sx = (int)(_dragX / pitch), sy = (int)(_dragY / pitch);   // whole tiles, toward zero
        if (sx == 0 && sy == 0) return;
        _dragX -= sx * pitch;
        _dragY -= sy * pitch;
        int unit = Weave ? 2 : 1;
        var report = new GridCell(sx * unit, sy * unit, '\0');
        ICommand? cmd = DragCommand;
        if (cmd is not null && cmd.CanExecute(report)) cmd.Execute(report);
    }

    private void EndPress()
    {
        _pressing = false;
        _dragging = false;
        _pressCell = null;
        _hoverCol = _hoverRow = -1;      // the map moved under the pointer: re-report on next move
        Cursor = null;
    }

    protected override void OnPointerReleased(PointerReleasedEventArgs e)
    {
        base.OnPointerReleased(e);
        if (!_pressing) return;
        bool dragged = _dragging;
        GridCell? hit = _pressCell;
        EndPress();
        e.Pointer.Capture(null);
        e.Handled = true;
        if (dragged || hit is not { } cell) return;
        ICommand? cmd = CellCommand;
        if (cmd is not null && cmd.CanExecute(cell)) cmd.Execute(cell);
    }

    protected override void OnPointerCaptureLost(PointerCaptureLostEventArgs e)
    {
        base.OnPointerCaptureLost(e);
        if (_pressing) EndPress();       // focus stolen mid-press: neither a click nor more drag
    }

    protected override void OnPointerWheelChanged(PointerWheelEventArgs e)
    {
        base.OnPointerWheelChanged(e);
        ICommand? cmd = WheelCommand;
        if (cmd is null) return;
        e.Handled = true;                // the wheel zooms this grid; it does not scroll the panel
        _wheelAcc += e.Delta.Y;
        while (Math.Abs(_wheelAcc) >= 1)
        {
            int sign = Math.Sign(_wheelAcc);
            _wheelAcc -= sign;
            GridCell? hit = CellAt(e.GetPosition(this));
            var report = new GridCell(hit?.Col ?? -1, hit?.Row ?? -1, sign > 0 ? '+' : '-');
            if (cmd.CanExecute(report)) cmd.Execute(report);
        }
    }
}

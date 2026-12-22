using System.Globalization;
using Avalonia;
using Avalonia.Media;
using Avalonia.Media.Immutable;
using Scrye.Core.Plugins;

namespace Scrye.App.Controls;

/// <summary>
/// The rooms look of the 3D view (<c>style = "rooms"</c>, plugin API 1.27): the same map the
/// colour grid draws in that style, lying on its floor. A room is a slab with a border in its
/// colour, connectors run along the floor between them, each level stands on a faint plate, and
/// a link between levels is a line from one floor to the next. As in the grid, <c>?</c> is a
/// dashed outline and <c>@</c> a solid block in a ring; labels and icons lie on the slabs.
///
/// <para>Only the drawing differs: the camera, picking, hover, clicks and menus are the plain
/// view's own.</para>
/// </summary>
public partial class Scene3DView
{
    public static readonly StyledProperty<string?> LookProperty =
        AvaloniaProperty.Register<Scene3DView, string?>(nameof(Look));
    public static readonly StyledProperty<string> LabelCharsProperty =
        AvaloniaProperty.Register<Scene3DView, string>(nameof(LabelChars), "");
    public static readonly StyledProperty<Dictionary<char, string>?> IconsProperty =
        AvaloniaProperty.Register<Scene3DView, Dictionary<char, string>?>(nameof(Icons));

    public string? Look { get => GetValue(LookProperty); set => SetValue(LookProperty, value); }
    public string LabelChars { get => GetValue(LabelCharsProperty); set => SetValue(LabelCharsProperty, value); }
    public Dictionary<char, string>? Icons { get => GetValue(IconsProperty); set => SetValue(IconsProperty, value); }

    private bool RoomsLook => string.Equals(Look, "rooms", StringComparison.OrdinalIgnoreCase);

    private const double SlabHeight = 0.2;        // world units
    private const double PlateMargin = 0.8;       // floor beyond the outermost rooms
    private const int MaxFloorDots = 900;
    private const double MinSlabRadius = 3.5;     // below this a room is just its colour
    private const int BatchFrom = 250;            // rooms in view on one level: see DrawManySlabs
    private const double MinMarkRadius = 5;       // below this no letter or icon can be read

    private sealed record SlabPaint(IImmutableBrush Solid, IImmutableBrush Top, IImmutableBrush SideLit,
                                    IImmutableBrush SideDark, IImmutableBrush Ink, Color Colour);
    private readonly Dictionary<(char, int), SlabPaint> _paints = new();

    /// <summary>Which side of your level the one being drawn is on: 1 above, -1 below, 0 yours
    /// (or a scene without one). Set by <see cref="RenderRooms"/> level by level.</summary>
    private int _tier;
    private Color _ground;

    /// <summary>A colour as it looks on the level being drawn: levels above you are cool and
    /// pale, levels below a rusty red-brown, so the two are told apart at a glance and neither is
    /// taken for your own. A room in a colour of its own (a monster, a route) is tinted less, so
    /// it still says what it is.</summary>
    private Color Tinted(Color c, Color ground, bool marked = false)
    {
        if (_tier == 0) return c;
        bool light = IsLight(ground);
        return _tier > 0 ? Blend(c, light ? Color.FromRgb(0x3D, 0x7F, 0xD0) : Color.FromRgb(0xD6, 0xEE, 0xFF), marked ? 0.3 : 0.75)
                         : Blend(c, light ? Color.FromRgb(0xB0, 0x4A, 0x2A) : Color.FromRgb(0xC8, 0x54, 0x36), marked ? 0.25 : 0.65);
    }
    // glyphs in their own 12-unit box; the slab's transform sizes and lays them
    private readonly Dictionary<string, (Geometry? Fill, Geometry? Stroke)> _glyphs = new();

    private static Color Blend(Color a, Color b, double k) => Color.FromRgb(
        (byte)(a.R + (b.R - a.R) * k), (byte)(a.G + (b.G - a.G) * k), (byte)(a.B + (b.B - a.B) * k));
    private static bool IsLight(Color c) => 0.299 * c.R + 0.587 * c.G + 0.114 * c.B > 140;
    private static ImmutableSolidColorBrush Solid(Color c) => new(c);

    private SlabPaint PaintFor(char ch, Color ground)
    {
        if (_paints.TryGetValue((ch, _tier), out SlabPaint? p)) return p;
        bool light = IsLight(ground);
        // the tops follow the flat map: well clear of a dark ground, a pale wash on a light one
        double muted = light ? 0.70 : _tier > 0 ? 0.34 : 0.48;
        Color own = ColourOf(ch);
        bool plain = own == ColourOf('#') || ch is '-' or '|' or '/' or '\\';
        Color c = Tinted(own, ground, marked: !plain), away = IsLight(ground) ? Colors.Black : Colors.White;
        p = ch == '@'
            ? new SlabPaint(Solid(c), Solid(c), Solid(Blend(c, Colors.Black, 0.3)), Solid(Blend(c, Colors.Black, 0.5)), Solid(ground), c)
            : new SlabPaint(Solid(c), Solid(Blend(c, ground, muted)), Solid(Blend(Blend(c, ground, muted), Colors.Black, 0.25)),
                            Solid(Blend(Blend(c, ground, muted), Colors.Black, 0.48)), Solid(Blend(c, away, light ? 0.35 : 0.6)), c);
        return _paints[(ch, _tier)] = p;
    }

    private (Geometry? Fill, Geometry? Stroke) Glyph(string name)
    {
        if (_glyphs.TryGetValue(name, out var g)) return g;
        (string fill, string stroke) = ColorGridView.IconPaths(name, 1);
        g = (fill.Length > 0 ? Geometry.Parse(fill) : null, stroke.Length > 0 ? Geometry.Parse(stroke) : null);
        return _glyphs[name] = g;
    }

    private static StreamGeometry Polygon(ReadOnlySpan<Point> pts)
    {
        var g = new StreamGeometry();
        using StreamGeometryContext c = g.Open();
        c.BeginFigure(pts[0], true);
        for (int i = 1; i < pts.Length; i++) c.LineTo(pts[i]);
        c.EndFigure(true);
        return g;
    }

    /// <summary>The square's outline with its corners cut, as offsets from its middle in units
    /// of its half width (east, north), clockwise seen from above.</summary>
    private static readonly (double E, double N)[] SlabShape =
    {
        (-0.72, 1), (0.72, 1), (1, 0.72), (1, -0.72), (0.72, -1), (-0.72, -1), (-1, -0.72), (-1, 0.72),
    };

    private void RenderRooms(DrawingContext context, Size size)
    {
        Color ground = HudDraw.Colour("inset", Color.FromRgb(0x10, 0x14, 0x1A));
        Color line = HudDraw.Colour("line", Color.FromRgb(0x2C, 0x35, 0x42));
        _ground = ground;
        var frame = new RoundedRect(new Rect(size).Deflate(0.5), 6);
        context.DrawRectangle(Solid(ground), new ImmutablePen(Solid(line), 1), frame);
        Scene3D? scene = Scene;
        if (scene is null || scene.IsEmpty || size.Width <= 0 || size.Height <= 0)
        {
            _projected = null; _projectedScene = null;
            return;
        }

        using (context.PushClip(new RoundedRect(new Rect(size).Deflate(1), 5)))
        {
            _camera.Sync(scene, size.Width, size.Height);
            ProjectedNode[] p = _camera.Project(scene, size.Width, size.Height);
            _projected = p; _projectedScene = scene;

            var (ax, ay, nx, ny, uy) = _camera.Axes();
            var east = new Vector(ax, ay);
            var north = new Vector(nx, ny);
            var down = new Vector(0, -uy * SlabHeight);        // from a slab's top to the floor
            double unit = _camera.Scale;
            double wire = Math.Round(Math.Clamp(unit * 0.17, 1.2, 4), 1);
            double edge = Math.Clamp(unit * 0.07, 1, 2);
            Rect view = new Rect(size).Inflate(unit + 4);

            // Whole levels, lowest first (see LevelsBottomUp); on a level, the links that come up
            // to it, its plate, its own links, then its rooms back to front.
            var nodesOf = new Dictionary<double, List<int>>();
            foreach (int i in SceneCamera.DrawOrder(p))
            {
                double z = scene.Nodes[i].Z;
                if (!nodesOf.TryGetValue(z, out List<int>? l)) nodesOf[z] = l = new List<int>();
                l.Add(i);
            }
            var linksOf = new Dictionary<double, List<SceneLink>>();
            foreach (SceneLink l in scene.Links)
            {
                double z = Math.Max(scene.Nodes[l.A].Z, scene.Nodes[l.B].Z);
                if (!linksOf.TryGetValue(z, out List<SceneLink>? ls)) linksOf[z] = ls = new List<SceneLink>();
                ls.Add(l);
            }

            HashSet<int> ghosts = _ghosts = Covering(scene, p);

            foreach (double z in SceneCamera.LevelsBottomUp(scene))
            {
                bool other = scene.Level is double lv && Math.Abs(z - lv) > 1e-9;
                _tier = !other ? 0 : z > scene.Level ? 1 : -1;
                // a level above yours lies over it: thin enough to read your own through
                double strength = _tier == 0 ? 1 : _tier > 0 ? 0.75 : 0.85;
                using (context.PushOpacity(strength))
                {
                    List<int> rooms = nodesOf[z];
                    linksOf.TryGetValue(z, out List<SceneLink>? links);

                    foreach (SceneLink l in links ?? new List<SceneLink>())
                    {
                        if (Math.Abs(scene.Nodes[l.A].Z - scene.Nodes[l.B].Z) < 1e-9) continue;
                        (int lo, int hi) = scene.Nodes[l.A].Z < scene.Nodes[l.B].Z ? (l.A, l.B) : (l.B, l.A);
                        var from = new Point(p[lo].X, p[lo].Y);
                        Point to = new Point(p[hi].X, p[hi].Y) + down;
                        if (!view.Contains(from) && !view.Contains(to)) continue;
                        DrawWire(context, scene, l, from, to, Math.Max(1.2, wire * 0.75));
                    }

                    if (Math.Abs(z - Math.Round(z)) < 1e-9)
                        DrawFloor(context, scene, p, rooms, line, ground, east, north, down, view, dots: !other);

                    foreach (SceneLink l in links ?? new List<SceneLink>())
                    {
                        if (Math.Abs(scene.Nodes[l.A].Z - scene.Nodes[l.B].Z) >= 1e-9) continue;
                        Point a = new Point(p[l.A].X, p[l.A].Y) + down, b = new Point(p[l.B].X, p[l.B].Y) + down;
                        if (!view.Contains(a) && !view.Contains(b)) continue;
                        if (ghosts.Contains(l.A) || ghosts.Contains(l.B))
                            using (context.PushOpacity(GhostStrength)) DrawWire(context, scene, l, a, b, 1);
                        else DrawWire(context, scene, l, a, b, wire);
                    }

                    List<int> seen = rooms.FindAll(i => view.Contains(new Point(p[i].X, p[i].Y)));
                    if (_tier > 0 && ghosts.Count > 0)
                    {
                        using (context.PushOpacity(GhostStrength))
                            foreach (int i in seen)
                                if (ghosts.Contains(i) && i != _hover) DrawGhost(context, scene.Nodes[i].Ch, p[i], unit, east, north, ground);
                        seen.RemoveAll(i => ghosts.Contains(i) && i != _hover);
                    }
                    if (seen.Count > BatchFrom) DrawManySlabs(context, scene, p, seen, unit, east, north, down, ground, edge);
                    else foreach (int i in seen)
                            DrawSlab(context, scene.Nodes[i].Ch, p[i], unit, east, north, down, ground, edge,
                                     focus: i == scene.Focus, hover: i == _hover);
                }
            }
            _tier = 0;
        }
    }

    /// <summary>The rooms on levels above yours that lie over a room of your own on screen. Those
    /// are drawn as faint outlines: levels stacked straight on top of each other (a sea, a
    /// tower) would otherwise bury the one you are on, whichever way the map is turned.</summary>
    private static HashSet<int> Covering(Scene3D scene, ProjectedNode[] p)
    {
        var found = new HashSet<int>();
        if (scene.Level is not double level) return found;
        double reach = 1;
        foreach (ProjectedNode n in p) reach = Math.Max(reach, 2 * n.Radius);
        // your level's rooms by square of the screen, so only near ones are compared
        var mine = new Dictionary<(int, int), List<int>>();
        for (int i = 0; i < p.Length; i++)
        {
            if (Math.Abs(scene.Nodes[i].Z - level) > 1e-9) continue;
            var at = ((int)Math.Floor(p[i].X / reach), (int)Math.Floor(p[i].Y / reach));
            if (!mine.TryGetValue(at, out List<int>? l)) mine[at] = l = new List<int>();
            l.Add(i);
        }
        for (int i = 0; i < p.Length; i++)
        {
            if (scene.Nodes[i].Z <= level + 1e-9) continue;
            int cx = (int)Math.Floor(p[i].X / reach), cy = (int)Math.Floor(p[i].Y / reach);
            for (int dx = -1; dx <= 1; dx++)
                for (int dy = -1; dy <= 1; dy++)
                    if (mine.TryGetValue((cx + dx, cy + dy), out List<int>? l))
                        foreach (int j in l)
                        {
                            double r = p[i].Radius + p[j].Radius;
                            if (Math.Abs(p[i].X - p[j].X) < r && Math.Abs(p[i].Y - p[j].Y) < r) { found.Add(i); break; }
                        }
        }
        return found;
    }

    private const double GhostStrength = 0.4;
    /// <summary>The last frame's outlines (indexes), for the pointer: see <see cref="PastGhosts"/>.</summary>
    private HashSet<int> _ghosts = new();

    /// <summary>The pointer is on an outline. What it is drawn faintly OVER is what the user sees
    /// and means, so a solid room under it wins; with none there, the outline itself is hit.</summary>
    private int PastGhosts(Point at, int ghost)
    {
        var solid = (ProjectedNode[])_projected!.Clone();
        foreach (int i in _ghosts)
            if (i < solid.Length) solid[i] = solid[i] with { X = 1e9 };       // out of reach
        int hit = SceneCamera.Pick(_projectedScene!, solid, at.X, at.Y);
        return hit >= 0 ? hit : ghost;
    }

    private void DrawGhost(DrawingContext context, char ch, ProjectedNode n, double unit, Vector east, Vector north, Color ground)
    {
        double half = n.Radius / unit;
        SlabPaint paint = PaintFor(ch, ground);
        Span<Point> shape = stackalloc Point[SlabShape.Length];
        for (int k = 0; k < shape.Length; k++)
            shape[k] = new Point(n.X, n.Y) + east * (SlabShape[k].E * half) + north * (SlabShape[k].N * half);
        context.DrawGeometry(null, new ImmutablePen(paint.Solid, 1), Polygon(shape));
    }

    private void DrawWire(DrawingContext context, Scene3D scene, SceneLink l, Point a, Point b, double thick)
    {
        bool unseen = scene.Nodes[l.A].Ch == '?' || scene.Nodes[l.B].Ch == '?';
        IImmutableBrush brush = PaintFor(l.Ch, _ground).Solid;
        context.DrawLine(unseen ? new ImmutablePen(brush, thick, new ImmutableDashStyle(new[] { 0.9, 0.9 }, 0))
                                : new ImmutablePen(brush, thick), a, b);
    }

    private void DrawFloor(DrawingContext context, Scene3D scene, ProjectedNode[] p, List<int> rooms,
                                  Color line, Color ground, Vector east, Vector north, Vector down, Rect view, bool dots)
    {
        double minX = double.MaxValue, maxX = double.MinValue, minY = double.MaxValue, maxY = double.MinValue;
        foreach (int i in rooms)
        {
            SceneNode n = scene.Nodes[i];
            minX = Math.Min(minX, n.X); maxX = Math.Max(maxX, n.X);
            minY = Math.Min(minY, n.Y); maxY = Math.Max(maxY, n.Y);
        }
        SceneNode first = scene.Nodes[rooms[0]];
        Point anchor = new Point(p[rooms[0]].X, p[rooms[0]].Y) + down;
        Point At(double x, double y) => anchor + east * (x - first.X) + north * (y - first.Y);
        double m = PlateMargin;
        Span<Point> plate = stackalloc Point[]
            { At(minX - m, maxY + m), At(maxX + m, maxY + m), At(maxX + m, minY - m), At(minX - m, minY - m) };
        Color rim = _tier == 0 ? line : Blend(ground, Tinted(line, ground), 0.75);
        Color floor = Blend(ground, rim, 0.38);
        context.DrawGeometry(new ImmutableSolidColorBrush(floor, _tier > 0 ? 0.2 : 0.4), new ImmutablePen(new ImmutableSolidColorBrush(rim), 1),
                             Polygon(plate));

        if (!dots || east.Length < 9) return;
        int w = (int)(Math.Floor(maxX) - Math.Ceiling(minX)) + 1, h = (int)(Math.Floor(maxY) - Math.Ceiling(minY)) + 1;
        if (w <= 0 || h <= 0 || (long)w * h > MaxFloorDots) return;
        var brush = new ImmutableSolidColorBrush(Blend(line, IsLight(ground) ? Colors.Black : Colors.White, 0.12));
        for (int x = 0; x < w; x++)
            for (int y = 0; y < h; y++)
            {
                Point at = At(Math.Ceiling(minX) + x, Math.Ceiling(minY) + y);
                if (view.Contains(at)) context.DrawEllipse(brush, null, at, 1, 1);
            }
    }

    private void DrawSlab(DrawingContext context, char ch, ProjectedNode n, double unit, Vector east, Vector north,
                          Vector down, Color ground, double edge, bool focus, bool hover)
    {
        double half = n.Radius / unit;                        // half width, in world units
        var top = new Point(n.X, n.Y);
        SlabPaint paint = PaintFor(ch, ground);
        Span<Point> shape = stackalloc Point[SlabShape.Length];
        for (int k = 0; k < shape.Length; k++)
            shape[k] = top + east * (SlabShape[k].E * half) + north * (SlabShape[k].N * half);

        if (n.Radius < MinSlabRadius && !focus && ch != '?')
        {
            context.DrawGeometry(paint.Solid, null, Polygon(shape));
            return;
        }
        if (ch == '?')
        {
            // not a room yet: an outline on the floor where one would stand
            for (int k = 0; k < shape.Length; k++) shape[k] += down;
            // (dashes on a tiny outline run together into a blob, so that one is a plain line)
            context.DrawGeometry(null, n.Radius < 7 ? new ImmutablePen(paint.Solid, 1)
                : new ImmutablePen(paint.Solid, edge, new ImmutableDashStyle(new[] { 1.8, 1.4 }, 0)), Polygon(shape));
            return;
        }
        if (focus)
        {
            // the ring lies on the floor round the block
            double ring = half + Math.Max(0.13, 3 / unit);
            Span<Point> around = stackalloc Point[SlabShape.Length];
            for (int k = 0; k < around.Length; k++)
                around[k] = top + down + east * (SlabShape[k].E * ring) + north * (SlabShape[k].N * ring);
            context.DrawGeometry(Solid(ground), new ImmutablePen(paint.Solid, edge * 1.2), Polygon(around));
        }

        if (down.Y > 0.75)
        {
            // the sides that face the viewer: their outward normal points down the screen
            Span<Point> side = stackalloc Point[4];
            for (int k = 0; k < shape.Length; k++)
            {
                int j = (k + 1) % shape.Length;
                Vector run = shape[j] - shape[k];
                double e = (SlabShape[k].E + SlabShape[j].E) / 2, nn = (SlabShape[k].N + SlabShape[j].N) / 2;
                Vector outward = east * e + north * nn;
                if (outward.Y <= 0 || run.SquaredLength < 0.01) continue;
                side[0] = shape[k]; side[1] = shape[j]; side[2] = shape[j] + down; side[3] = shape[k] + down;
                context.DrawGeometry(outward.X < 0 ? paint.SideLit : paint.SideDark, null, Polygon(side));
            }
        }
        IImmutableBrush rim = hover ? paint.Ink : paint.Solid;
        context.DrawGeometry(hover && ch != '@' ? paint.SideLit : paint.Top,
                             new ImmutablePen(rim, hover ? edge * 1.5 : edge, lineJoin: PenLineJoin.Round), Polygon(shape));
        if (n.Radius >= MinMarkRadius) DrawMark(context, ch, top, half, east, north, paint);
    }

    /// <summary>
    /// A crowded level: all the slabs of one colour as three shapes (two sides, the tops) rather
    /// than several each, so turning a map of a thousand rooms stays smooth. Sides go down before
    /// tops for the whole level at once; slabs stand apart, so that only shows when the view is
    /// almost side-on. You, unseen exits and the hovered room are still drawn one by one, last.
    /// </summary>
    private void DrawManySlabs(DrawingContext context, Scene3D scene, ProjectedNode[] p, List<int> seen, double unit,
                               Vector east, Vector north, Vector down, Color ground, double edge)
    {
        var single = new List<int>();
        var groups = new Dictionary<char, List<int>>();
        foreach (int i in seen)
        {
            char ch = scene.Nodes[i].Ch;
            if (ch is '?' or '@' || i == scene.Focus || i == _hover) { single.Add(i); continue; }
            if (!groups.TryGetValue(ch, out List<int>? g)) groups[ch] = g = new List<int>();
            g.Add(i);
        }

        // a plain square here: at the size a crowded map is seen at, cut corners do not show
        ReadOnlySpan<(double E, double N)> square = stackalloc (double, double)[] { (-1, 1), (1, 1), (1, -1), (-1, -1) };
        Span<Vector> offset = stackalloc Vector[4];
        for (int k = 0; k < 4; k++) offset[k] = east * square[k].E + north * square[k].N;

        static void Quad(StreamGeometryContext g, Point a, Point b, Point c, Point d)
        {
            g.BeginFigure(a, true); g.LineTo(b); g.LineTo(c); g.LineTo(d); g.EndFigure(true);
        }
        foreach ((char ch, List<int> g) in groups)
        {
            SlabPaint paint = PaintFor(ch, ground);
            for (int k = 0; k < 4 && down.Y > 0.75; k++)
            {
                int j = (k + 1) % 4;
                Vector outward = offset[k] + offset[j];
                if (outward.Y <= 0) continue;
                var sides = new StreamGeometry();
                using (StreamGeometryContext c = sides.Open())
                {
                    c.SetFillRule(FillRule.NonZero);
                    foreach (int i in g)
                    {
                        double half = p[i].Radius / unit;
                        if (p[i].Radius < MinSlabRadius) continue;
                        Point a = new Point(p[i].X, p[i].Y) + offset[k] * half, b = new Point(p[i].X, p[i].Y) + offset[j] * half;
                        Quad(c, a, b, b + down, a + down);
                    }
                }
                context.DrawGeometry(outward.X < 0 ? paint.SideLit : paint.SideDark, null, sides);
            }
        }
        foreach ((char ch, List<int> g) in groups)
        {
            SlabPaint paint = PaintFor(ch, ground);
            bool flat = p[g[0]].Radius < MinSlabRadius;
            var tops = new StreamGeometry();
            using (StreamGeometryContext c = tops.Open())
            {
                c.SetFillRule(FillRule.NonZero);
                foreach (int i in g)
                {
                    double half = p[i].Radius / unit;
                    var at = new Point(p[i].X, p[i].Y);
                    Quad(c, at + offset[0] * half, at + offset[1] * half, at + offset[2] * half, at + offset[3] * half);
                }
            }
            context.DrawGeometry(flat ? paint.Solid : paint.Top, flat ? null : new ImmutablePen(paint.Solid, edge), tops);
            foreach (int i in g)
                if (p[i].Radius >= MinMarkRadius)
                    DrawMark(context, ch, new Point(p[i].X, p[i].Y), p[i].Radius / unit, east, north, paint);
        }
        foreach (int i in single)
            DrawSlab(context, scene.Nodes[i].Ch, p[i], unit, east, north, down, ground, edge,
                     focus: i == scene.Focus, hover: i == _hover);
    }

    /// <summary>A letter or icon lying on a slab. It keeps to the slab's own sides but takes the
    /// quarter turn nearest upright, so turning the map never leaves it on its head.</summary>
    private void DrawMark(DrawingContext context, char ch, Point top, double half, Vector east, Vector north, SlabPaint paint)
    {
        (Geometry? fill, Geometry? stroke) = Icons is { } icons && icons.TryGetValue(ch, out string? name) ? Glyph(name) : (null, null);
        bool letter = fill is null && stroke is null;
        if (letter && (LabelChars ?? "").IndexOf(ch) < 0) return;

        // how far each side points up the screen, before the tilt squashes it: the x parts of the
        // axes are the turn's cosine and sine, and the tilt leaves x alone
        double n = east.X, e = -north.X;
        (Vector right, Vector up) = Math.Abs(n) >= Math.Abs(e)
            ? n >= 0 ? (east, north) : (east * -1, north * -1)
            : e > 0 ? (north * -1, east) : (north, east * -1);
        double k = 2 * half / 12;                             // a 12-unit box across the slab
        Matrix lay = new(right.X * k, right.Y * k, -up.X * k, -up.Y * k, top.X, top.Y);
        using (context.PushTransform(Matrix.CreateTranslation(-6, -6) * lay))
        {
            if (fill is not null) context.DrawGeometry(paint.Ink, null, fill);
            if (stroke is not null)
                context.DrawGeometry(null, new ImmutablePen(paint.Ink, 1.4, lineCap: PenLineCap.Round, lineJoin: PenLineJoin.Round), stroke);
            if (!letter) return;
            var ft = new FormattedText(ch.ToString(), CultureInfo.InvariantCulture, FlowDirection.LeftToRight,
                new Typeface("Cascadia Mono, Consolas, monospace", FontStyle.Normal, FontWeight.Bold), 10.5, paint.Ink);
            context.DrawText(ft, new Point(6 - ft.Width / 2, 6 - ft.Height / 2));
        }
    }
}

using System.Globalization;
using System.Runtime.CompilerServices;
using System.Text;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Input.Platform; // Avalonia 12: SetTextAsync is now an extension method (ClipboardExtensions)
using Avalonia.Media;
using Avalonia.Media.Immutable;
using Avalonia.Media.TextFormatting;
using Avalonia.Threading;
using Avalonia.VisualTree;
using Scrye.Core.Text;

namespace Scrye.App.Controls;

/// <summary>A clicked MXP command link: the command, and whether to put it in the
/// input box (SEND PROMPT) instead of sending immediately.</summary>
public sealed class CommandLinkClickedEventArgs : EventArgs
{
    public string Command { get; }
    public bool Prompt { get; }
    public CommandLinkClickedEventArgs(string command, bool prompt) { Command = command; Prompt = prompt; }
}

/// <summary>Where the right-click menu's "Add to notes" goes: the character's own page (none on a
/// quick connect) or the shared one. <c>Add</c> takes the text and whether it is for the shared page.</summary>
public sealed record NoteTarget(string? Character, Action<string, bool> Add);

/// <summary>
/// Virtualized, colour-aware scrollback renderer. Lives inside a ScrollViewer:
/// it reports its full content height via <see cref="MeasureOverride"/> (so the
/// ScrollViewer supplies a scrollbar), then draws ONLY the lines inside the
/// current viewport each render — reading the ScrollViewer's offset. Auto-follows
/// the tail unless the user has scrolled up. Uses monospace cell metrics for
/// advance, so alignment holds. (Selection and clickable links: a later pass.)
/// </summary>
public class OutputView : Control
{
    public static readonly DirectProperty<OutputView, ScrollbackBuffer?> SourceProperty =
        AvaloniaProperty.RegisterDirect<OutputView, ScrollbackBuffer?>(
            nameof(Source), o => o.Source, (o, v) => o.Source = v);

    public static readonly StyledProperty<FontFamily> FontFamilyProperty =
        AvaloniaProperty.Register<OutputView, FontFamily>(
            nameof(FontFamily), new FontFamily("Cascadia Mono, Consolas, Menlo, monospace"));

    public static readonly StyledProperty<double> FontSizeProperty =
        AvaloniaProperty.Register<OutputView, double>(nameof(FontSize), 14d);

    /// <summary>Case-insensitive term to highlight across the visible band (find-in-scrollback).</summary>
    public static readonly StyledProperty<string?> SearchTermProperty =
        AvaloniaProperty.Register<OutputView, string?>(nameof(SearchTerm));

    /// <summary>Line index to scroll into view (the current find match); -1 = none.</summary>
    public static readonly StyledProperty<int> ActiveMatchLineProperty =
        AvaloniaProperty.Register<OutputView, int>(nameof(ActiveMatchLine), -1);

    /// <summary>When true, search highlighting is case-sensitive.</summary>
    public static readonly StyledProperty<bool> MatchCaseProperty =
        AvaloniaProperty.Register<OutputView, bool>(nameof(MatchCase));

    /// <summary>Show a HH:mm:ss gutter (local time) before each line.</summary>
    public static readonly StyledProperty<bool> ShowTimestampsProperty =
        AvaloniaProperty.Register<OutputView, bool>(nameof(ShowTimestamps));

    /// <summary>True while the view is glued to the newest line (read-only:
    /// scrolling up clears it, <see cref="ScrollToEnd"/> or scrolling back down sets it).
    /// The split-scrollback pane watches this to decide when to show the live tail.</summary>
    public static readonly DirectProperty<OutputView, bool> IsFollowingTailProperty =
        AvaloniaProperty.RegisterDirect<OutputView, bool>(
            nameof(IsFollowingTail), o => o.IsFollowingTail);

    /// <summary>Lines that arrived while scrolled up (read-only; resets on return to the tail).</summary>
    public static readonly DirectProperty<OutputView, int> PendingLinesProperty =
        AvaloniaProperty.RegisterDirect<OutputView, int>(
            nameof(PendingLines), o => o.PendingLines);

    /// <summary>The notes the menu can add to; null hides those entries.</summary>
    public static readonly StyledProperty<NoteTarget?> NotesProperty =
        AvaloniaProperty.Register<OutputView, NoteTarget?>(nameof(Notes));
    public NoteTarget? Notes { get => GetValue(NotesProperty); set => SetValue(NotesProperty, value); }

    private ScrollbackBuffer? _source;
    private ScrollViewer? _scrollViewer;
    private double _lineHeight = 16;
    private double _charWidth = 8;
    private bool _stickToBottom = true;
    private int _pendingLines;
    private int _lastCount;
    // BaseSequence at the last change. Its RISE is exactly how many lines the buffer just
    // dropped off the front — see OnSourceChanged, which is the only thing that can tell a
    // trim from an ordinary add, because both leave Count looking much the same.
    private long _lastBase;

    // Where each buffer was read up to, for a view that comes back to it (RemembersPlace).
    // Weak on the buffer, so a closed world's place goes with it. Shared by every view: the
    // world tabs recycle ONE set of panes, so the place has to outlive the view that took it.
    private static readonly ConditionalWeakTable<ScrollbackBuffer, StrongBox<ScrollPlace>> Places = new();
    // A place (or "the newest line") is waiting to be put back once the new buffer is laid
    // out. Until then the ScrollViewer still holds the offset of the LAST buffer, and what it
    // says about following means nothing - see ScrollViewerOnPropertyChanged.
    private bool _restoring;
    private bool _restoreHooked;
    private readonly Action _followTail;

    // text selection, in (line, column) content coordinates
    private (int line, int col)? _selAnchor;
    private (int line, int col)? _selCaret;
    private bool _selecting;

    // clickable links (MXP SEND/A + auto-detected URLs)
    private (int line, LinkSpan span)? _pressedLink;   // link under the pointer at press time
    private bool _hoveringLink;

    private readonly Dictionary<uint, IImmutableBrush> _brushCache = new();
    private readonly Dictionary<(uint fore, uint back), Rgb> _readableCache = new();
    // The terminal surface follows the active scheme (per-scheme since "void"; always
    // dark). Cached per colour; ThemeService.Changed repaints us when the scheme moves.
    private Avalonia.Media.Color _surfaceColor;
    private IImmutableBrush _surfaceBrush = new ImmutableSolidColorBrush(Color.FromRgb(0x08, 0x0A, 0x0C));
    private Rgb _surfaceRgb = new(0x08, 0x0A, 0x0C);

    private IImmutableBrush Background
    {
        get
        {
            Avalonia.Media.Color c = Services.ThemeService.Current.OutputSurface;
            if (c != _surfaceColor)
            {
                _surfaceColor = c;
                _surfaceBrush = new ImmutableSolidColorBrush(c);
                _surfaceRgb = new Rgb(c.R, c.G, c.B);
                _readableCache.Clear();   // the lift floor moved with the surface
                DropLayouts();            // and so did the colours laid out over it
            }
            return _surfaceBrush;
        }
    }

    /// <summary>The colour behind default-background text (matches <see cref="Background"/>).</summary>
    private Rgb SurfaceRgb { get { _ = Background; return _surfaceRgb; } }
    private const double MinContrast = 3.0;                          // readability floor (WCAG contrast ratio) for glyph vs surface
    private static readonly IImmutableBrush SelectionBrush = new ImmutableSolidColorBrush(Color.FromArgb(0x55, 0x35, 0xC4, 0xD6));
    private static readonly IImmutableBrush MatchBrush = new ImmutableSolidColorBrush(Color.FromArgb(0x55, 0xF0, 0xC0, 0x40));
    private static readonly IImmutableBrush ActiveMatchBrush = new ImmutableSolidColorBrush(Color.FromArgb(0xAA, 0xF0, 0xC0, 0x40));
    private static readonly IImmutableBrush LinkBrush = new ImmutableSolidColorBrush(Color.FromArgb(0xB0, 0x35, 0xC4, 0xD6));
    private static readonly Pen LinkPen = new(LinkBrush);

    /// <summary>A command link (MXP SEND) was clicked. URL links open in the browser
    /// directly and do not raise this.</summary>
    public event EventHandler<CommandLinkClickedEventArgs>? CommandLinkClicked;

    public OutputView()
    {
        Focusable = true;   // needed so Ctrl+C reaches OnKeyDown
        _followTail = () => { if (_stickToBottom && !_restoring) ScrollToBottom(); };
        BuildContextMenu();
    }

    static OutputView()
    {
        AffectsMeasure<OutputView>(FontFamilyProperty, FontSizeProperty);
        AffectsRender<OutputView>(FontFamilyProperty, FontSizeProperty, SearchTermProperty,
                                  ActiveMatchLineProperty, MatchCaseProperty, ShowTimestampsProperty);
    }

    public string? SearchTerm { get => GetValue(SearchTermProperty); set => SetValue(SearchTermProperty, value); }
    public int ActiveMatchLine { get => GetValue(ActiveMatchLineProperty); set => SetValue(ActiveMatchLineProperty, value); }
    public bool MatchCase { get => GetValue(MatchCaseProperty); set => SetValue(MatchCaseProperty, value); }
    public bool ShowTimestamps { get => GetValue(ShowTimestampsProperty); set => SetValue(ShowTimestampsProperty, value); }

    /// <summary>Left origin of line text: 2px pad plus the timestamp gutter when shown
    /// ("HH:mm:ss" = 8 chars + a space of separation).</summary>
    private double OriginX => 2 + (ShowTimestamps ? 9 * _charWidth : 0);

    public bool IsFollowingTail => _stickToBottom;
    public int PendingLines => _pendingLines;

    /// <summary>
    /// Keep this view's place in each buffer it shows, and go back to it when the buffer comes
    /// back (Joakim, 30 Oct 2026: switching between connected characters threw the chat pane
    /// back to the start of the session). Following the newest line comes back following it;
    /// scrolled back to read comes back to the same line. Off, or a buffer never shown here
    /// before: the newest line. The split's live tail leaves it off - it always shows the end.
    /// </summary>
    public bool RemembersPlace { get; set; }

    private void SetFollowing(bool value)
    {
        if (_stickToBottom == value) return;
        bool old = _stickToBottom;
        _stickToBottom = value;
        RaisePropertyChanged(IsFollowingTailProperty, old, value);
        if (value) SetPendingLines(0);
    }

    private void SetPendingLines(int value)
    {
        if (_pendingLines == value) return;
        int old = _pendingLines;
        _pendingLines = value;
        RaisePropertyChanged(PendingLinesProperty, old, value);
    }

    public ScrollbackBuffer? Source
    {
        get => _source;
        set
        {
            ScrollbackBuffer? old = _source;
            if (!ReferenceEquals(old, value)) SavePlace(old);
            if (!SetAndRaise(SourceProperty, ref _source, value)) return;
            if (old is not null) old.Changed -= OnSourceChanged;
            if (_source is not null) _source.Changed += OnSourceChanged;
            _lastCount = _source?.Count ?? 0;
            _lastBase = _source?.BaseSequence ?? 0;
            SetPendingLines(0);
            InvalidateMeasure();
            InvalidateVisual();
            if (_source is not null) RequestRestore();
        }
    }

    /// <summary>Remember where this view is in <paramref name="buffer"/> (the one it is showing,
    /// about to stop showing). Not while a restore is still waiting: the offset then belongs to
    /// the buffer before, and the place kept from last time is the right one.</summary>
    private void SavePlace(ScrollbackBuffer? buffer)
    {
        if (!RemembersPlace || buffer is null || _scrollViewer is null || _restoring) return;
        ScrollPlace place = ScrollPlace.Capture(_stickToBottom, _scrollViewer.Offset.Y, _lineHeight,
                                                _lastBase, _lastCount, _pendingLines);
        if (Places.TryGetValue(buffer, out StrongBox<ScrollPlace>? box)) box.Value = place;
        else Places.Add(buffer, new StrongBox<ScrollPlace>(place));
    }

    /// <summary>
    /// Put the view back where it was in this buffer - or at the newest line - at the end of
    /// the first layout pass that has the buffer's extent in it, and only once the view is
    /// actually SHOWN: a hidden pane is not measured, and a restore against the last buffer's
    /// extent (or a fresh pane's 0) gets clamped there for good - which is the original bug
    /// again the moment the panes are turned back on. Done in LayoutUpdated rather than a
    /// Background post so the first frame drawn is already in the right place.
    ///
    /// <para>The restore wins over a find match bound in the same switch (TerminalPane's
    /// Source binding comes first); paging or jumping by hand cancels it.</para>
    /// </summary>
    private void RequestRestore()
    {
        _restoring = true;
        if (!_restoreHooked)
        {
            _restoreHooked = true;
            LayoutUpdated += OnLayoutUpdatedRestore;    // kept across detach/attach by Avalonia
        }
        InvalidateMeasure();                            // so a layout pass is sure to come
    }

    private void OnLayoutUpdatedRestore(object? sender, EventArgs e) => ApplyRestore();

    private void CancelRestore()
    {
        _restoring = false;
        if (!_restoreHooked) return;
        _restoreHooked = false;
        LayoutUpdated -= OnLayoutUpdatedRestore;
    }

    private void ApplyRestore()
    {
        if (!_restoring || _source is null) { CancelRestore(); return; }
        // not shown (detached, a hidden pane zone, no height yet): wait for the pass that shows it
        if (_scrollViewer is null || !IsEffectivelyVisible || _scrollViewer.Viewport.Height <= 0) return;
        ScrollPlace place = RemembersPlace && Places.TryGetValue(_source, out StrongBox<ScrollPlace>? kept)
            ? kept.Value
            : new ScrollPlace(Following: true, TopLine: 0, TotalAtSave: 0, PendingAtSave: 0);
        var (y, follow, pending) = place.Restore(_source.BaseSequence, _source.Count,
                                                 _lineHeight, _scrollViewer.Viewport.Height);
        _scrollViewer.Offset = new Vector(_scrollViewer.Offset.X, y);   // still _restoring: the watcher keeps out
        CancelRestore();                                                 // done: unhook
        SetFollowing(follow);
        if (!follow) SetPendingLines(pending);
        InvalidateVisual();
    }

    public FontFamily FontFamily { get => GetValue(FontFamilyProperty); set => SetValue(FontFamilyProperty, value); }
    public double FontSize { get => GetValue(FontSizeProperty); set => SetValue(FontSizeProperty, value); }

    protected override void OnAttachedToVisualTree(VisualTreeAttachmentEventArgs e)
    {
        base.OnAttachedToVisualTree(e);
        _scrollViewer = this.FindAncestorOfType<ScrollViewer>();
        if (_scrollViewer is not null)
            _scrollViewer.PropertyChanged += ScrollViewerOnPropertyChanged;
        // A view built fresh (a world tab or chat tab shown again) used to sit at offset 0 -
        // the start of the session - until the next line arrived to scroll it down.
        if (_source is not null) RequestRestore();
        // scheme switches must repaint the custom-drawn surface even with no new output
        Services.ThemeService.Changed += InvalidateVisual;
    }

    protected override void OnDetachedFromVisualTree(VisualTreeAttachmentEventArgs e)
    {
        Services.ThemeService.Changed -= InvalidateVisual;
        SavePlace(_source);
        if (_scrollViewer is not null)
            _scrollViewer.PropertyChanged -= ScrollViewerOnPropertyChanged;
        _scrollViewer = null;
        DropLayouts();
        base.OnDetachedFromVisualTree(e);
    }

    private void ScrollViewerOnPropertyChanged(object? sender, AvaloniaPropertyChangedEventArgs e)
    {
        if (e.Property == ScrollViewer.OffsetProperty)
        {
            // mid-switch the offset is the last buffer's (or being clamped to the new one's
            // extent): following is decided by ApplyRestore, not by where that happens to land
            if (!_restoring) SetFollowing(IsAtBottom());
            InvalidateVisual();   // redraw the newly-visible band
        }
    }

    private double ExtentHeight => (_source?.Count ?? 0) * _lineHeight;

    private bool IsAtBottom()
    {
        if (_scrollViewer is null) return true;
        double vp = _scrollViewer.Viewport.Height;
        return _scrollViewer.Offset.Y >= ExtentHeight - vp - 2;
    }

    private void OnSourceChanged()
    {
        int count = _source?.Count ?? 0;
        long baseSeq = _source?.BaseSequence ?? 0;

        if (count == 0)                       // cleared: no position left to hold
        {
            _lastCount = 0;
            _lastBase = baseSeq;
            SetPendingLines(0);
            InvalidateMeasure();
            InvalidateVisual();
            return;
        }

        // How many lines fell off the FRONT since last time. The buffer trims in chunks
        // (2,000 by default) once it passes its cap, and BaseSequence rises by exactly that
        // many — Count alone cannot tell a trim from a quiet moment, because a trim that
        // coincides with new arrivals leaves it almost unchanged.
        long trimmed = Math.Max(0, baseSeq - _lastBase);
        int added = count - _lastCount + (int)trimmed;
        _lastCount = count;
        _lastBase = baseSeq;

        InvalidateMeasure();   // extent changed
        if (_stickToBottom)
        {
            // scroll to the tail once the new extent has been laid out
            // (still following then: a restore that lands scrolled back, or a scroll up in
            // between, must not be yanked to the bottom by a post made before it)
            Dispatcher.UIThread.Post(_followTail, DispatcherPriority.Background);
        }
        else
        {
            // A trim moved every remaining line UP by `trimmed`, under a scrollbar that did
            // not move. Left alone, the text you were reading silently jumps forward by a
            // whole chunk — which is what "I scrolled back, left it, and it reset" is.
            // So the reading position travels with the content.
            if (trimmed > 0 && !_restoring && _scrollViewer is not null && _lineHeight > 0)
            {
                double y = Math.Max(0, _scrollViewer.Offset.Y - trimmed * _lineHeight);
                _scrollViewer.Offset = new Vector(_scrollViewer.Offset.X, y);
            }
            // ...and the new-lines count is what ARRIVED, not the change in Count: a trim
            // used to make that difference negative and reset the chip to zero.
            SetPendingLines(added > 0 ? _pendingLines + added : _pendingLines);
        }
        InvalidateVisual();
    }

    /// <summary>Page the view by one viewport, keeping one line of overlap so you can see
    /// where you were. Negative pages up. Paging up stops following the tail; paging back to
    /// the bottom resumes it, which the offset watcher does on its own.</summary>
    public void Page(int direction)
    {
        if (_scrollViewer is null || _lineHeight <= 0) return;
        double vp = _scrollViewer.Viewport.Height;
        double step = Math.Max(_lineHeight, vp - _lineHeight);   // one line of overlap
        double target = Math.Clamp(_scrollViewer.Offset.Y + direction * step,
                                   0, Math.Max(0, ExtentHeight - vp));
        CancelRestore();                                // a key pressed by hand beats a restore
        if (direction < 0) SetFollowing(false);
        _scrollViewer.Offset = new Vector(_scrollViewer.Offset.X, target);
        InvalidateVisual();
    }

    /// <summary>Jump back to the newest line and resume following the tail.</summary>
    public void ScrollToEnd()
    {
        CancelRestore();
        SetFollowing(true);
        ScrollToBottom();
        InvalidateVisual();
    }

    /// <summary>Jump to the oldest line kept, which stops following the tail.</summary>
    public void ScrollToTop()
    {
        if (_scrollViewer is null) return;
        CancelRestore();
        SetFollowing(false);
        _scrollViewer.Offset = new Vector(_scrollViewer.Offset.X, 0);
        InvalidateVisual();
    }

    private void ScrollToBottom()
    {
        if (_scrollViewer is null) return;
        double target = Math.Max(0, ExtentHeight - _scrollViewer.Viewport.Height);
        _scrollViewer.Offset = new Vector(_scrollViewer.Offset.X, target);
    }

    protected override void OnPropertyChanged(AvaloniaPropertyChangedEventArgs change)
    {
        base.OnPropertyChanged(change);
        if (change.Property == FontFamilyProperty || change.Property == FontSizeProperty) DropLayouts();
        if (change.Property == ActiveMatchLineProperty)
            ScrollLineIntoView(change.GetNewValue<int>());
    }

    /// <summary>Centre a line in the viewport (used to jump to a find match).</summary>
    private void ScrollLineIntoView(int line)
    {
        if (_scrollViewer is null || _lineHeight <= 0 || line < 0) return;
        double vp = _scrollViewer.Viewport.Height;
        double target = Math.Clamp(line * _lineHeight - vp / 2, 0, Math.Max(0, ExtentHeight - vp));
        SetFollowing(false);
        _scrollViewer.Offset = new Vector(_scrollViewer.Offset.X, target);
        InvalidateVisual();
    }

    // ---- selection + copy ----------------------------------------------------

    protected override void OnPointerPressed(PointerPressedEventArgs e)
    {
        base.OnPointerPressed(e);
        if (e.GetCurrentPoint(this).Properties.IsRightButtonPressed) _menuLine = LineTextAt(e.GetPosition(this));
        if (!e.GetCurrentPoint(this).Properties.IsLeftButtonPressed) return;
        var cell = HitTest(e.GetPosition(this));

        // pressing on a link starts a click, not a selection
        LinkSpan? link = LinkAt(cell);
        if (link is not null)
        {
            _pressedLink = (cell.line, link.Value);
            e.Pointer.Capture(this);
            Focus();
            return;
        }

        _pressedLink = null;
        _selAnchor = _selCaret = cell;
        _selecting = true;
        e.Pointer.Capture(this);
        Focus();
        InvalidateVisual();
    }

    protected override void OnPointerMoved(PointerEventArgs e)
    {
        base.OnPointerMoved(e);
        if (_selecting)
        {
            _selCaret = HitTest(e.GetPosition(this));
            InvalidateVisual();
            return;
        }
        // hand cursor over links
        bool over = LinkAt(HitTest(e.GetPosition(this))) is not null;
        if (over != _hoveringLink)
        {
            _hoveringLink = over;
            Cursor = over ? new Cursor(StandardCursorType.Hand) : Cursor.Default;
        }
    }

    protected override void OnPointerReleased(PointerReleasedEventArgs e)
    {
        base.OnPointerReleased(e);
        if (_selecting) { _selecting = false; e.Pointer.Capture(null); return; }
        if (_pressedLink is not (int line, LinkSpan span)) return;
        _pressedLink = null;
        e.Pointer.Capture(null);

        // activate only when released over the same link
        var cell = HitTest(e.GetPosition(this));
        if (cell.line != line || !span.Contains(cell.col)) return;
        ActivateLink(span.Link);
    }

    private void ActivateLink(LinkInfo link)
    {
        if (link.IsUrl)
        {
            // The URL is MUD-authored and shell-executed, so only web links may pass: a
            // file:// path, a UNC share or a bare executable name would otherwise be opened
            // (or run) by the OS on a single click.
            if (!Uri.TryCreate(link.Action, UriKind.Absolute, out Uri? uri)
                || (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps))
                return;
            try
            {
                System.Diagnostics.Process.Start(
                    new System.Diagnostics.ProcessStartInfo(uri.AbsoluteUri) { UseShellExecute = true });
            }
            catch { /* no browser / malformed url — ignore */ }
            return;
        }
        // multi-command SEND ("cmd1|cmd2"): first command is the default action
        string command = link.Action.Split('|')[0];
        CommandLinkClicked?.Invoke(this, new CommandLinkClickedEventArgs(command, link.Prompt));
    }

    private LinkSpan? LinkAt((int line, int col) cell)
    {
        if (_source is null || cell.line < 0 || cell.line >= _source.Count) return null;
        foreach (LinkSpan span in _source[cell.line].Links)
            if (span.Contains(cell.col)) return span;
        return null;
    }

    /// <summary>Something is selected here right now.
    ///
    /// <para>The window uses this to decide whether a click should hand focus to the command
    /// line: a click that ended a drag-selection must NOT, or the Ctrl+C that follows it goes
    /// to the input box instead of reaching <see cref="OnKeyDown"/> here. The selection itself
    /// lives in fields rather than in the focus, so it survives either answer.</para></summary>
    public bool HasSelection =>
        _selAnchor is not null && _selCaret is not null && _selAnchor.Value != _selCaret.Value;

    protected override void OnKeyDown(KeyEventArgs e)
    {
        base.OnKeyDown(e);
        if (e.Key is Key.PageUp or Key.PageDown)
        {
            Page(e.Key == Key.PageUp ? -1 : 1);
            e.Handled = true;
        }
        else if (e.Key == Key.C && e.KeyModifiers.HasFlag(KeyModifiers.Control))
        {
            CopySelection(CopyFormat.Plain);
            e.Handled = true;
        }
        else if (e.Key == Key.A && e.KeyModifiers.HasFlag(KeyModifiers.Control))
        {
            SelectAll();
            e.Handled = true;
        }
        else if (e.Key == Key.Escape)
        {
            _selAnchor = _selCaret = null;
            InvalidateVisual();
        }
    }

    // ---- copy in three formats ------------------------------------------------

    private enum CopyFormat { Plain, Ansi, Html }

    private void BuildContextMenu()
    {
        MenuItem Item(string header, string? gesture, Action action)
        {
            var mi = new MenuItem { Header = header };
            if (gesture is not null) mi.InputGesture = KeyGesture.Parse(gesture);
            mi.Click += (_, _) => action();
            return mi;
        }

        var menu = new ContextMenu();
        menu.Items.Add(Item("Copy", "Ctrl+C", () => CopySelection(CopyFormat.Plain)));
        menu.Items.Add(Item("Copy as ANSI", null, () => CopySelection(CopyFormat.Ansi)));
        menu.Items.Add(Item("Copy as HTML", null, () => CopySelection(CopyFormat.Html)));
        menu.Items.Add(new Separator());
        menu.Items.Add(Item("Select all", "Ctrl+A", SelectAll));

        // what is marked, or else the line that was right-clicked - taken when the menu opens,
        // because by the time an entry is picked new output may have moved everything
        string noteText = "";
        var rule = new Separator();
        MenuItem mine = Item("", null, () => Notes?.Add(noteText, false));
        MenuItem shared = Item("", null, () => Notes?.Add(noteText, true));
        menu.Items.Add(rule);
        menu.Items.Add(mine);
        menu.Items.Add(shared);
        menu.Opening += (_, _) =>
        {
            NoteTarget? to = Notes;
            List<IReadOnlyList<StyledRun>>? marked = SelectedSlices();
            noteText = marked is not null ? TextExporter.ToPlain(marked) : _menuLine ?? "";
            _menuLine = null;
            int lines = PasteText.Lines(noteText).Count;
            string what = marked is null ? "this line" : lines == 1 ? "selection" : $"{lines} lines";
            rule.IsVisible = shared.IsVisible = to is not null;
            mine.IsVisible = to?.Character is not null;
            mine.Header = $"Add {what} to {to?.Character}'s notes";
            shared.Header = $"Add {what} to the shared notes";
            mine.IsEnabled = shared.IsEnabled = lines > 0;
        };
        ContextMenu = menu;
    }

    private string? _menuLine;     // the line under the last right-click, until its menu opens

    /// <summary>The text of the line at a point; null below the last one.</summary>
    private string? LineTextAt(Point p) =>
        _source is { } s && _lineHeight > 0 && (int)(p.Y / _lineHeight) is var i && i >= 0 && i < s.Count
            ? s[i].PlainText : null;

    private void SelectAll()
    {
        if (_source is null || _source.Count == 0) return;
        _selAnchor = (0, 0);
        _selCaret = (_source.Count - 1, _source[_source.Count - 1].PlainText.Length);
        InvalidateVisual();
    }

    /// <summary>The selection as per-line run slices, ready for the exporters.</summary>
    private List<IReadOnlyList<StyledRun>>? SelectedSlices()
    {
        if (_selAnchor is null || _selCaret is null || _source is null) return null;
        var (a, b) = Ordered(_selAnchor.Value, _selCaret.Value);
        if (a == b) return null;
        var slices = new List<IReadOnlyList<StyledRun>>();
        for (int i = a.line; i <= b.line && i < _source.Count; i++)
        {
            Line line = _source[i];
            int s = i == a.line ? a.col : 0;
            int e = i == b.line ? b.col : line.PlainText.Length;
            slices.Add(TextExporter.Slice(line, s, e));
        }
        return slices;
    }

    private void CopySelection(CopyFormat format)
    {
        List<IReadOnlyList<StyledRun>>? slices = SelectedSlices();
        if (slices is null || slices.Count == 0) return;
        string text = format switch
        {
            CopyFormat.Ansi => TextExporter.ToAnsi(slices),
            CopyFormat.Html => TextExporter.ToHtml(slices),
            _ => TextExporter.ToPlain(slices),
        };
        if (text.Length > 0)
            TopLevel.GetTopLevel(this)?.Clipboard?.SetTextAsync(text);
    }

    private (FontFamily, double)? _metricsFor;

    private (int line, int col) HitTest(Point p)
    {
        int line = _lineHeight > 0 ? (int)(p.Y / _lineHeight) : 0;
        int maxLine = Math.Max(0, (_source?.Count ?? 1) - 1);
        line = Math.Clamp(line, 0, maxLine);
        int col = _charWidth > 0 ? (int)Math.Round((p.X - OriginX) / _charWidth) : 0;
        return (line, Math.Max(0, col));
    }

    private static ((int line, int col) a, (int line, int col) b) Ordered((int line, int col) x, (int line, int col) y) =>
        (x.line < y.line || (x.line == y.line && x.col <= y.col)) ? (x, y) : (y, x);

    private void MeasureMetrics()
    {
        // every new line asks for a measure; the size of an M only changes with the font
        if (_metricsFor == (FontFamily, FontSize)) return;
        _metricsFor = (FontFamily, FontSize);
        var ft = new FormattedText("M", CultureInfo.CurrentCulture, FlowDirection.LeftToRight,
            new Typeface(FontFamily), FontSize, Brushes.White);
        _charWidth = ft.Width <= 0 ? FontSize * 0.6 : ft.Width;
        _lineHeight = Math.Ceiling(ft.Height <= 0 ? FontSize * 1.3 : ft.Height);
    }

    protected override Size MeasureOverride(Size availableSize)
    {
        MeasureMetrics();
        double width = double.IsInfinity(availableSize.Width) ? 0 : availableSize.Width;
        return new Size(width, ExtentHeight);
    }

    public override void Render(DrawingContext context)
    {
        try { RenderCore(context); }
        catch (Exception ex) { Services.CrashLog.DrawFailed(GetType().Name, ex); }
    }

    private void RenderCore(DrawingContext context)
    {
        Rect bounds = new(Bounds.Size);
        double offsetY = _scrollViewer?.Offset.Y ?? 0;
        double viewportH = _scrollViewer?.Viewport.Height ?? bounds.Height;

        // paint the visible band (content coordinates) with the terminal background
        context.FillRectangle(Background, new Rect(0, offsetY, bounds.Width, viewportH));

        ScrollbackBuffer? src = _source;
        if (src is null || src.Count == 0 || _lineHeight <= 0) return;

        int first = Math.Max(0, (int)(offsetY / _lineHeight));
        int last = Math.Min(src.Count - 1, (int)((offsetY + viewportH) / _lineHeight));
        // The text just got shorter (oldest lines trimmed, cleared, another world's buffer) and the
        // scroll offset has not caught up: it points past the end, so there is nothing to draw.
        if (last < first) return;

        (int line, int col)? selA = null, selB = null;
        if (_selAnchor is not null && _selCaret is not null && _selAnchor.Value != _selCaret.Value)
        {
            var (a, b) = Ordered(_selAnchor.Value, _selCaret.Value);
            selA = a; selB = b;
        }
        string? term = SearchTerm;

        bool stamps = ShowTimestamps;
        for (int i = first; i <= last; i++)
        {
            double y = i * _lineHeight;
            string plain = src[i].PlainText;
            if (selA is not null) DrawSelection(context, i, y, plain.Length, selA.Value, selB!.Value);
            if (!string.IsNullOrEmpty(term)) DrawMatches(context, plain, term!, y, i == ActiveMatchLine);
            if (stamps && plain.Length > 0 && !src[i].Continuation) DrawTimestamp(context, src[i], y);
            DrawLine(context, src[i], y);
            DrawLinks(context, src[i], y);
        }
        TrimLayouts(src, first, last);
    }

    /// <summary>Cyan underline beneath every clickable region (MXP links + detected URLs).</summary>
    private void DrawLinks(DrawingContext ctx, Line line, double y)
    {
        IReadOnlyList<LinkSpan> links = line.Links;
        if (links.Count == 0) return;
        double uy = y + _lineHeight - 1;
        foreach (LinkSpan span in links)
        {
            double x = OriginX + span.Start * _charWidth;
            ctx.DrawLine(LinkPen, new Point(x, uy), new Point(x + span.Length * _charWidth, uy));
        }
    }

    private void DrawSelection(DrawingContext ctx, int line, double y, int len,
                              (int line, int col) a, (int line, int col) b)
    {
        if (line < a.line || line > b.line) return;
        int start = line == a.line ? a.col : 0;
        int end = line == b.line ? b.col : len;
        if (end > len) end = len;
        if (line == a.line && line == b.line && start == end) end = start + 1;   // caret-ish
        if (end <= start) return;
        double x = OriginX + start * _charWidth;
        ctx.FillRectangle(SelectionBrush, new Rect(x, y, (end - start) * _charWidth, _lineHeight));
    }

    private void DrawMatches(DrawingContext ctx, string plain, string term, double y, bool active)
    {
        StringComparison cmp = MatchCase ? StringComparison.Ordinal : StringComparison.OrdinalIgnoreCase;
        int from = 0;
        while (from <= plain.Length - term.Length)
        {
            int idx = plain.IndexOf(term, from, cmp);
            if (idx < 0) break;
            double x = OriginX + idx * _charWidth;
            ctx.FillRectangle(active ? ActiveMatchBrush : MatchBrush,
                              new Rect(x, y, term.Length * _charWidth, _lineHeight));
            from = idx + term.Length;
        }
    }

    private static readonly IImmutableBrush TimestampBrush = new ImmutableSolidColorBrush(Color.FromArgb(0x90, 0x6E, 0x76, 0x81));

    /// <summary>Dim HH:mm:ss (local time) in the gutter.</summary>
    private void DrawTimestamp(DrawingContext context, Line line, double y)
    {
        LaidOutLine laid = LayoutsFor(line);
        laid.Stamp ??= new TextLayout(line.ReceivedUtc.ToLocalTime().ToString("HH:mm:ss"),
            new Typeface(FontFamily), FontSize, TimestampBrush);
        laid.Stamp.Draw(context, new Point(2, y));
    }

    // ---- laid-out text, kept while it is on screen ----------------------------
    // Every new line repaints the whole band, and laying text out (fonts, shaping, glyphs) was
    // most of what a repaint cost: some forty lines set again for each one that was new. A Line
    // never changes, so its layouts are made once and kept for as long as it stays in view.

    private sealed class LaidOutLine
    {
        public TextLayout[]? Runs;       // one per StyledRun
        public IImmutableBrush[]? Fore;  // the colour each was laid out in (underline, strikeout)
        public TextLayout? Stamp;
        public void Dispose()
        {
            if (Runs is not null) foreach (TextLayout t in Runs) t.Dispose();
            Stamp?.Dispose();
        }
    }

    private readonly Dictionary<Line, LaidOutLine> _layouts = new(ReferenceEqualityComparer.Instance);

    private LaidOutLine LayoutsFor(Line line)
    {
        if (!_layouts.TryGetValue(line, out LaidOutLine? laid)) _layouts[line] = laid = new LaidOutLine();
        return laid;
    }

    private void DropLayouts()
    {
        foreach (LaidOutLine laid in _layouts.Values) laid.Dispose();
        _layouts.Clear();
    }

    /// <summary>Let go of the lines that have scrolled away. Not on every repaint: once there are
    /// as many of them as there are on screen, and some to spare.</summary>
    private void TrimLayouts(ScrollbackBuffer src, int first, int last)
    {
        int shown = last - first + 1;
        if (_layouts.Count <= shown * 2 + 32) return;
        var visible = new HashSet<Line>(shown, ReferenceEqualityComparer.Instance);
        for (int i = first; i <= last; i++) visible.Add(src[i]);
        foreach (KeyValuePair<Line, LaidOutLine> kv in _layouts)
        {
            if (visible.Contains(kv.Key)) continue;
            kv.Value.Dispose();
            _layouts.Remove(kv.Key);     // allowed while enumerating a Dictionary
        }
    }

    private void DrawLine(DrawingContext context, Line line, double y)
    {
        LaidOutLine laid = LayoutsFor(line);
        laid.Runs ??= LayOutRuns(line, laid);
        double x = OriginX;
        for (int i = 0; i < line.Runs.Count; i++)
        {
            StyledRun run = line.Runs[i];
            Rgb back = (run.Flags & RunFlags.Inverse) != 0 ? run.Fore : run.Back;
            double w = run.Text.Length * _charWidth;

            if (!back.Equals(Rgb.DefaultBack))
                context.FillRectangle(BrushFor(back), new Rect(x, y, w, _lineHeight));

            laid.Runs[i].Draw(context, new Point(x, y));

            if ((run.Flags & RunFlags.Underline) != 0)
            {
                double uy = y + _lineHeight - 1;
                context.DrawLine(new Pen(laid.Fore![i]), new Point(x, uy), new Point(x + w, uy));
            }
            if ((run.Flags & RunFlags.Strikeout) != 0)
            {
                // through the middle of the glyph box, not the baseline
                double sy = y + _lineHeight * 0.5;
                context.DrawLine(new Pen(laid.Fore![i]), new Point(x, sy), new Point(x + w, sy));
            }

            x += w;
        }
    }

    private TextLayout[] LayOutRuns(Line line, LaidOutLine laid)
    {
        var texts = new TextLayout[line.Runs.Count];
        laid.Fore = new IImmutableBrush[texts.Length];
        for (int i = 0; i < texts.Length; i++)
        {
            StyledRun run = line.Runs[i];
            Rgb fore = run.Fore, back = run.Back;
            if ((run.Flags & RunFlags.Inverse) != 0) (fore, back) = (back, fore);

            // the surface behind this run: its own background, or the panel background for default-back runs
            Rgb surface = back.Equals(Rgb.DefaultBack) ? SurfaceRgb : back;
            // lift near-invisible text (e.g. MUD "black" body text) to a readable contrast
            laid.Fore[i] = BrushFor(ReadableFore(fore, surface));

            var weight = (run.Flags & RunFlags.Bold) != 0 ? FontWeight.Bold : FontWeight.Normal;
            var slant = (run.Flags & RunFlags.Italic) != 0 ? FontStyle.Italic : FontStyle.Normal;
            texts[i] = new TextLayout(run.Text, new Typeface(FontFamily, slant, weight), FontSize, laid.Fore[i]);
        }
        return texts;
    }

    private IImmutableBrush BrushFor(Rgb c)
    {
        uint key = (uint)((c.R << 16) | (c.G << 8) | c.B);
        if (!_brushCache.TryGetValue(key, out IImmutableBrush? brush))
        {
            brush = new ImmutableSolidColorBrush(Color.FromRgb(c.R, c.G, c.B));
            _brushCache[key] = brush;
        }
        return brush;
    }

    // ---- readability floor -------------------------------------------------
    // The MUD sometimes sends body text in a near-black colour that reads fine on a
    // light terminal but disappears on Scrye's dark output surface. When a run's
    // contrast against the surface falls below MinContrast we lift the foreground
    // toward white by the smallest amount that clears the floor (hue preserved as
    // far as possible). Colours that are already legible are returned untouched, so
    // ordinary theming and bright MUD colours are unaffected.

    private Rgb ReadableFore(Rgb fore, Rgb back)
    {
        var key = (Key(fore), Key(back));
        if (_readableCache.TryGetValue(key, out Rgb cached)) return cached;
        Rgb result = ComputeReadable(fore, back);
        _readableCache[key] = result;
        return result;

        static uint Key(Rgb c) => (uint)((c.R << 16) | (c.G << 8) | c.B);
    }

    private static Rgb ComputeReadable(Rgb fore, Rgb back)
    {
        double lb = Luminance(back);
        if (Contrast(Luminance(fore), lb) >= MinContrast) return fore;   // already legible
        if (lb > 0.5) return fore;                                       // light surface: don't lift toward white
        Rgb best = fore;
        for (int i = 1; i <= 16; i++)
        {
            double t = i / 16.0;
            best = new Rgb(
                (byte)(fore.R + (255 - fore.R) * t),
                (byte)(fore.G + (255 - fore.G) * t),
                (byte)(fore.B + (255 - fore.B) * t));
            if (Contrast(Luminance(best), lb) >= MinContrast) break;
        }
        return best;
    }

    private static double Contrast(double l1, double l2)
    {
        double hi = Math.Max(l1, l2), lo = Math.Min(l1, l2);
        return (hi + 0.05) / (lo + 0.05);
    }

    private static double Luminance(Rgb c) =>
        0.2126 * Channel(c.R) + 0.7152 * Channel(c.G) + 0.0722 * Channel(c.B);

    private static double Channel(byte b)
    {
        double s = b / 255.0;
        return s <= 0.03928 ? s / 12.92 : Math.Pow((s + 0.055) / 1.055, 2.4);
    }
}

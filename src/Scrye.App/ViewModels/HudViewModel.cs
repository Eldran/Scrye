using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.Globalization;
using System.Linq;
using Avalonia.Threading;
using Scrye.Core.Plugins;
using Scrye.Core.State;

namespace Scrye.App.ViewModels;

/// <summary>
/// The per-world HUD: the set of declarative panels plugins contribute via
/// <c>scrye.addPanel</c> (Foundation D). Builds a panel's widgets from a
/// <see cref="PanelSpec"/> and keeps their bound values in sync with the session's
/// <see cref="StateStore"/>. State fires on the session loop thread, so updates are
/// marshalled to the UI thread. Watches are disposed with the world.
/// </summary>
/// <summary>
/// Widget view-models whose colours were resolved from the theme at panel-build time
/// implement this so a scheme change can re-resolve them in place. The alternative —
/// replaying <see cref="HudViewModel.AddPanel"/> from the retained specs — would re-register
/// state watches, which is only legal on the session-loop thread, and that thread only runs
/// while connected. Swapping brushes touches no state at all, so it is safe on the UI thread
/// where the theme change happens, works on disconnected tabs, and preserves input drafts
/// and tab selection that a rebuild would reset.
/// </summary>
public interface IReThemable
{
    /// <summary>Re-resolve this widget's colours against <see cref="Services.ThemeService.Current"/>.
    /// Called on the UI thread only.</summary>
    void ReTheme();
}

public sealed class HudViewModel : IDisposable
{
    private readonly StateStore _state;
    private readonly Action<string, string>? _invokeAction;   // (pluginId, actionId) → run on loop
    // (pluginId, actionId, col, row, char, onMenu) — the trailing callback receives the
    // plugin callback's context menu (API 1.18) back ON THE UI THREAD when it returned one;
    // pass null when a menu could never apply (left clicks, hover)
    private readonly Action<string, string, int, int, string, Action<IReadOnlyList<Scrye.Core.Plugins.MenuEntry>>?>? _invokeCellAction;
    private readonly Action<string, string, string>? _invokeSubmit;  // (pluginId, actionId, text) → input widget submit
    // (pluginId, actionId, label, index, onMenu) — same menu tail as the cell invoke
    private readonly Action<string, string, string, int, Action<IReadOnlyList<Scrye.Core.Plugins.MenuEntry>>?>? _invokeChoice;
    private readonly Action<string, bool>? _runCommand;   // (command, prompt) → a click= run in widget text
    // State-watch subscriptions per PANEL (keyed pluginId|title), not per plugin: rebuilding one
    // panel must drop exactly that panel's watches and leave its siblings alone. RemovePanels
    // still disposes a whole plugin's worth by matching the key prefix.
    // Only mutated on the construction thread (pre-loop) or the loop thread — never concurrently.
    private readonly Dictionary<string, List<IDisposable>> _panelSubs = new(StringComparer.Ordinal);

    // Panel view models by key, mutated on the same thread as _specs. The Panels collection is
    // only touched on the UI thread, so a rebuild cannot safely search it — this index is how the
    // loop thread finds the panel it is replacing.
    private readonly Dictionary<string, HudPanelViewModel> _panelsByKey = new(StringComparer.Ordinal);

    public ObservableCollection<HudPanelViewModel> Panels { get; } = new();

    /// <summary>Panels that asked to live inside a capture pane (<c>pane = "Chats"</c>, API 1.28).
    /// Alive like any other, but not on the HUD: the pane of that name draws them behind its
    /// gear. No place, no book, no roll-up - and whatever the layout remembers of those from
    /// before is left as it is.</summary>
    public ObservableCollection<HudPanelViewModel> PanePanels { get; } = new();
    private bool _buildingForPane;

    // The original specs, kept alongside the rendered panels. AddPanel turns a spec into
    // view models and would otherwise discard it — but the companion streams the *spec*, not
    // the rendering, so a mobile client can draw the panel itself (companion design §2).
    private readonly Dictionary<string, PanelSpec> _specs = new(StringComparer.Ordinal);

    /// <summary>Live panel specs by panel key (<c>pluginId|title</c>), for companion
    /// snapshots. Mutated on the same threads as <see cref="_panelSubs"/>.</summary>
    public IReadOnlyDictionary<string, PanelSpec> PanelSpecs => _specs;

    /// <summary>Raised with (panelKey, spec) when a panel is built, so a companion server can
    /// stream it. Null when no companion server is running.</summary>
    public Action<string, PanelSpec>? PanelAdded { get; set; }

    /// <summary>Raised with the panel key when a panel goes away (plugin disabled or reloaded).</summary>
    public Action<string>? PanelRemoved { get; set; }

    /// <summary>Saved canvas placement for a panel key (pluginId|title), or null. Set by the
    /// world before plugins load so restored panels come back where the user dragged them.
    /// W/H are the user-resized size; 0 = never resized (the panel auto-sizes).</summary>
    public Func<string, (double X, double Y, double W, double H)?>? LoadPosition { get; set; }

    /// <summary>Saved collapsed state for a panel key, or null when the world has never seen it.
    /// Separate from <see cref="LoadPosition"/> because a panel can be collapsed without ever
    /// having been dragged, and the position tuple has no room for a flag that is not a size.</summary>
    public Func<string, bool>? LoadCollapsed { get; set; }

    /// <summary>Raised after the user drags or resizes a panel (persist the layout).</summary>
    public Action? PanelMoved { get; set; }

    public HudViewModel(StateStore state, Action<string, string>? invokeAction = null,
                        Action<string, string, int, int, string, Action<IReadOnlyList<Scrye.Core.Plugins.MenuEntry>>?>? invokeCellAction = null,
                        Action<string, string, string>? invokeSubmit = null,
                        Action<string, string, string, int, Action<IReadOnlyList<Scrye.Core.Plugins.MenuEntry>>?>? invokeChoice = null,
                        Action<string, bool>? runCommand = null)
    {
        _state = state;
        _invokeAction = invokeAction;
        _invokeCellAction = invokeCellAction;
        _invokeSubmit = invokeSubmit;
        _invokeChoice = invokeChoice;
        _runCommand = runCommand;
        // Live re-theme: scheme changes re-resolve every token-derived brush in place.
        Services.ThemeService.Changed += OnThemeChanged;
    }

    /// <summary>Walk every panel and re-resolve theme-derived colours. Brush swaps only —
    /// no state watches, no widget churn — so this is UI-thread work (see <see cref="IReThemable"/>).</summary>
    private void OnThemeChanged()
    {
        if (!Dispatcher.UIThread.CheckAccess()) { Dispatcher.UIThread.Post(OnThemeChanged); return; }
        foreach (HudPanelViewModel panel in Panels.Concat(PanePanels))
        {
            panel.ReTheme();
            foreach (object w in panel.Widgets) (w as IReThemable)?.ReTheme();
            foreach (HudTabViewModel tab in panel.Tabs)
                foreach (object w in tab.Widgets) (w as IReThemable)?.ReTheme();
        }
    }

    /// <summary>
    /// Add a panel from a spec, or replace one that already exists under the same key.
    ///
    /// <para><b>Replacing is the point.</b> A panel's widget set is fixed at build time, so a
    /// plugin that needs to offer something it could not know at load — a town list that arrives
    /// with the feed, the resolve options for the node you are standing on — used to have no way
    /// to say so. Calling <c>scrye.addPanel</c> again with the same title now rebuilds that panel
    /// in place: same view model, so the canvas position and any drag survive, and the companion
    /// gets the new spec under the same id (its client replaces by key already).</para>
    ///
    /// <para>Called during plugin load on the UI thread (pre-connect) or on the loop thread during
    /// a hot-reload or a live rebuild. State watches register on the calling thread; only the
    /// collection edits are marshalled to the UI.</para>
    /// </summary>
    public void AddPanel(string pluginId, PanelSpec spec)
    {
        string title = string.IsNullOrWhiteSpace(spec.Title) ? pluginId : spec.Title;
        string key = pluginId + "|" + title;
        bool rebuild = _panelsByKey.TryGetValue(key, out HudPanelViewModel? existing);
        HudPanelViewModel panel;

        if (rebuild)
        {
            panel = existing!;
            // Drop the old panel's watches first: BuildWidget below seeds each bound widget with
            // the current value, and leaving the previous subscriptions alive would keep writing
            // into view models that are about to be thrown away.
            DisposeSubs(key);
        }
        else
        {
            panel = new HudPanelViewModel(title, pluginId);
            if (LoadPosition?.Invoke(key) is (double px, double py, double pw, double ph))
            {
                panel.X = px; panel.Y = py;
                if (pw > 0) panel.UserWidth = pw;
                if (ph > 0) panel.UserHeight = ph;
            }
            // Restore the collapse BEFORE wiring Moved, or applying the saved state would
            // immediately write the layout back out as if the user had just done it.
            if (string.IsNullOrWhiteSpace(spec.Pane) && LoadCollapsed?.Invoke(key) == true) panel.IsCollapsed = true;
            // a book moving its own pages is not the user moving a panel: the book operation
            // saves once when it is done, and saving mid-load would drop panels not loaded yet
            panel.Moved = p => { if (_bookSync) return; SyncBook(p); PanelMoved?.Invoke(); };
            panel.CanDropOnto = target => CanJoin(panel, target);
            panel.DroppedOnto = target => JoinBook(panel, target);
            panel.LeaveBook = p => LeaveBook(p);
        }

        // Brushes are built here (immutable, so they cross threads safely) but ASSIGNED on the UI
        // thread below: on a rebuild the panel is already bound, and raising PropertyChanged off
        // the UI thread would violate Avalonia's thread affinity.
        double width = spec.Width > 0 ? spec.Width : 220;
        Avalonia.Media.IBrush? bgBrush = HudColor.Brush(spec.Background);
        Avalonia.Media.IBrush? acBrush = HudColor.Brush(spec.Accent);

        _buildingForPane = !string.IsNullOrWhiteSpace(spec.Pane);   // read by BuildWidget, same thread
        string? panelFg = spec.Foreground;   // default text colour for widgets that don't set their own
        var subs = new List<IDisposable>();
        var widgets = new List<object>();
        var tabs = new List<HudTabViewModel>();
        if (spec.Tabs.Count > 0)
        {
            foreach (PanelTabSpec tab in spec.Tabs)
            {
                var tabVm = new HudTabViewModel(tab.Title);
                foreach (WidgetSpec w in tab.Widgets) tabVm.Widgets.Add(BuildWidget(pluginId, w, subs, panelFg, spec.Accent));
                tabs.Add(tabVm);
            }
        }
        else
        {
            foreach (WidgetSpec w in spec.Widgets) widgets.Add(BuildWidget(pluginId, w, subs, panelFg, spec.Accent));
        }
        if (!string.IsNullOrWhiteSpace(spec.Attention))
        {
            string? last = null;                       // the value found now is old news
            BindText(spec.Attention, s =>
            {
                if (last is not null && s != last) panel.SetAttention(!string.IsNullOrWhiteSpace(s));
                last = s;
            }, subs);
        }
        if (subs.Count > 0) _panelSubs[key] = subs;

        _panelsByKey[key] = panel;
        _specs[key] = spec;
        // The companion protocol has no separate "updated" message and needs none: the client
        // stores panels in a map by id, so re-sending the spec replaces it (and keeps the
        // selected tab, which is tracked separately).
        PanelAdded?.Invoke(key, spec);

        Post(() =>
        {
            // Chrome is re-applied on every build so a rebuild can change width or accent.
            panel.Width = width;
            panel.BackgroundBrush = bgBrush;
            panel.AccentBrush = acBrush;
            // the original colour specs, kept so a theme change can re-resolve token names
            panel.BackgroundSpec = spec.Background;
            panel.AccentSpec = spec.Accent;

            // Refill in place rather than swapping the panel object: the HUD surface places a
            // panel when it first appears, and replacing the instance would make it jump back to
            // the default position on every rebuild.
            panel.Widgets.Clear();
            foreach (object w in widgets) panel.Widgets.Add(w);
            // a rebuild keeps the tab that was open (by position: a rebuild re-creates the tabs)
            int openTab = panel.SelectedTab is null ? 0 : panel.Tabs.IndexOf(panel.SelectedTab);
            panel.Tabs.Clear();
            foreach (HudTabViewModel t in tabs)
            {
                HudTabViewModel tab = t;
                tab.SelectCommand = new RelayCommand(() => panel.SelectedTab = tab);
                tab.Panel = panel;
                panel.Tabs.Add(tab);
            }
            panel.SelectedTab = tabs.Count == 0 ? null : tabs[Math.Clamp(openTab, 0, tabs.Count - 1)];
            panel.RaiseHasTabsChanged();
            panel.Solo = spec.Solo;
            string? pane = string.IsNullOrWhiteSpace(spec.Pane) ? null : spec.Pane.Trim();
            if (pane is not null)
            {
                if (panel.Book is not null) LeaveBook(panel);
                Panels.Remove(panel);              // a rebuild may move it off the HUD
                PanePanels.Remove(panel);
                panel.IsCollapsed = false;         // a pane has nothing to roll it up into
                panel.PaneName = pane;
                PanePanels.Add(panel);
            }
            else if (!rebuild || PanePanels.Remove(panel))
            {
                panel.PaneName = null;
                Panels.Add(panel);
                AttachToSavedBook(panel);
            }
            else if (panel.Solo && panel.Book is not null) LeaveBook(panel);   // it opted out since
        });
    }

    /// <summary>Dispose and forget one panel's state watches.</summary>
    private void DisposeSubs(string key)
    {
        if (!_panelSubs.TryGetValue(key, out List<IDisposable>? subs)) return;
        foreach (IDisposable s in subs) s.Dispose();
        _panelSubs.Remove(key);
    }

    /// <summary>Remove a plugin's panels + state-watches (on reload/disable). Subscription
    /// disposal runs on the caller's (loop) thread; the collection edit is marshalled to the UI.</summary>
    public void RemovePanels(string pluginId)
    {
        // Drop the retained specs on the caller's thread (same as the subscriptions below),
        // not inside the marshalled UI edit — otherwise a companion snapshot taken between
        // the two would still advertise panels that are already gone.
        string prefix = pluginId + "|";
        var doomed = new List<string>();
        foreach (string key in _specs.Keys)
            if (key.StartsWith(prefix, StringComparison.Ordinal)) doomed.Add(key);
        foreach (string key in doomed)
        {
            DisposeSubs(key);
            _panelsByKey.Remove(key);
            _specs.Remove(key);
            PanelRemoved?.Invoke(key);
        }

        Post(() =>
        {
            for (int i = PanePanels.Count - 1; i >= 0; i--)
                if (PanePanels[i].PluginId == pluginId) PanePanels.RemoveAt(i);
            for (int i = Panels.Count - 1; i >= 0; i--)
                if (Panels[i].PluginId == pluginId)
                {
                    // out of the tabs, not out of the book: turning the plugin back on
                    // puts its page back where it was
                    if (Panels[i].Book is { } book) Guarded(() => book.Unload(Panels[i]));
                    Panels.RemoveAt(i);
                }
        });
    }

    // ---- books ---------------------------------------------------------------------
    // All on the UI thread: books are drawing, and drawing lives there. Opening one is a drag
    // (HudDrag drops a panel's title onto another's), flipping is a tab, leaving is the ⤴.

    private readonly List<HudBookViewModel> _books = new();
    private bool _bookSync;   // while a book moves its pages, their own "moved" reports are its doing

    /// <summary>The world's books, for saving the layout.</summary>
    public IReadOnlyList<HudBookViewModel> Books => _books;

    /// <summary>Books saved with the layout, set by the world before plugins add their panels:
    /// each panel that arrives joins its book then.</summary>
    public void LoadBooks(IEnumerable<HudBookViewModel> books)
    {
        foreach (HudBookViewModel b in books)
            if (b.PageKeys.Count >= 2) { b.Flipped = () => PanelMoved?.Invoke(); _books.Add(b); }
    }

    private void Guarded(Action a)
    {
        bool was = _bookSync;
        _bookSync = true;
        try { a(); } finally { _bookSync = was; }
    }

    private void AttachToSavedBook(HudPanelViewModel panel)
    {
        if (panel.Solo) return;
        foreach (HudBookViewModel b in _books)
            if (b.PageKeys.Contains(panel.Key)) { Guarded(() => b.Attach(panel)); return; }
    }

    /// <summary>The page on show moved, resized or rolled up: the book, and every other page
    /// in it, follow - so a flip opens the next page in the same place and size.</summary>
    private void SyncBook(HudPanelViewModel panel)
    {
        if (_bookSync || panel.Book is not { } book || !panel.IsShown) return;
        Guarded(() => book.TakeFrom(panel));
    }

    private static bool CanJoin(HudPanelViewModel dragged, HudPanelViewModel target) =>
        !ReferenceEquals(dragged, target) && !dragged.Solo && !target.Solo && target.IsShown
        && (dragged.Book is null || !ReferenceEquals(dragged.Book, target.Book));

    /// <summary>A panel was dropped on another's title: they become a book (or the panel joins
    /// the target's book), with the dropped panel on show, where the target was.</summary>
    public void JoinBook(HudPanelViewModel dragged, HudPanelViewModel target)
    {
        if (!CanJoin(dragged, target)) return;
        Guarded(() =>
        {
            if (dragged.Book is not null) LeaveBookCore(dragged, place: false);
            HudBookViewModel? book = target.Book;
            if (book is null)
            {
                book = new HudBookViewModel(Guid.NewGuid().ToString("N")[..12])
                {
                    X = target.X, Y = target.Y,
                    // one width for every page, so flipping does not jump sideways
                    W = Math.Max(target.EffectiveWidth, dragged.EffectiveWidth),
                    H = target.UserHeight,
                    Collapsed = false,
                };
                book.Flipped = () => PanelMoved?.Invoke();
                book.PageKeys.Add(target.Key);
                _books.Add(book);
                book.Attach(target);
            }
            book.PageKeys.Add(dragged.Key);
            book.FrontKey = dragged.Key;
            book.Attach(dragged);
            dragged.RequestPlace();          // Attach moved it to the book's place
        });
        PanelMoved?.Invoke();
    }

    /// <summary>Take a page out of its book and set it down beside the book.</summary>
    public void LeaveBook(HudPanelViewModel panel)
    {
        if (panel.Book is null) return;
        Guarded(() => LeaveBookCore(panel, place: true));
        PanelMoved?.Invoke();
    }

    private void LeaveBookCore(HudPanelViewModel panel, bool place)
    {
        HudBookViewModel book = panel.Book!;
        book.Remove(panel);
        if (place)
        {
            if (!double.IsNaN(book.X)) panel.X = book.X + 28;
            if (!double.IsNaN(book.Y)) panel.Y = book.Y + 28;
            panel.RequestPlace();
        }
        if (book.PageKeys.Count <= 1)
        {
            // one page is not a book: what is left stands on its own, where the book was
            foreach (HudPanelViewModel rest in book.Loaded.ToList())
            {
                book.Unload(rest);
                rest.RequestPlace();
            }
            _books.Remove(book);
        }
    }

    /// <summary>What a click= / rclick= / menu= in a row's field runs: the same path as a link
    /// in a text widget - as if typed, so the plugin's own aliases get first refusal.</summary>
    private System.Windows.Input.ICommand? RowLinks() =>
        _runCommand is null ? null
            : new RelayCommand<Scrye.Core.Text.LinkInfo>(link => _runCommand(link.Action, link.Prompt));

    private object BuildWidget(string pluginId, WidgetSpec w, List<IDisposable> subs, string? panelFg = null,
                               string? panelAccent = null)
    {
        // text-bearing widgets fall back to the panel's default foreground when they set no colour
        string? textColor = w.Color ?? panelFg;
        switch ((w.Type ?? "label").ToLowerInvariant())
        {
            case "button":
            {
                string? actionId = w.Action;
                string? contextId = w.ContextAction;
                return new ButtonWidgetViewModel(w.Text ?? "Button",
                    () => { if (actionId is not null) _invokeAction?.Invoke(pluginId, actionId); },
                    contextId is null ? null
                        : () => _invokeAction?.Invoke(pluginId, contextId),
                    w.Color);
            }
            case "row":
            {
                // side-by-side container (API 1.8): children are ordinary widgets built by
                // this same method, so anything that stacks can also sit in a row
                var hrow = new RowWidgetViewModel { Wrap = _buildingForPane };
                if (w.Children is not null)
                    foreach (WidgetSpec child in w.Children)
                        hrow.Children.Add(BuildWidget(pluginId, child, subs, panelFg, panelAccent));
                return hrow;
            }
            case "buttonrow":
            {
                var row = new ButtonRowWidgetViewModel();
                // Bound form: the labels come from state rather than the spec, so a plugin can
                // offer choices it could not know at load time (voyage resolve options, a town
                // list that arrives with the feed). One callback serves the whole row and gets
                // the clicked label plus its 1-based index.
                if (!string.IsNullOrEmpty(w.Bind) && !string.IsNullOrEmpty(w.Action))
                {
                    string actionId = w.Action;
                    string? rowContext = w.ContextAction;
                    BindText(w.Bind, s => RebuildChoices(row, s, pluginId, actionId, rowContext), subs);
                    return row;
                }
                if (w.Children is not null)
                    foreach (WidgetSpec child in w.Children)
                    {
                        string? childAction = child.Action;
                        string? childContext = child.ContextAction;
                        row.Buttons.Add(new ButtonWidgetViewModel(child.Text ?? "Button",
                            () => { if (childAction is not null) _invokeAction?.Invoke(pluginId, childAction); },
                            childContext is null ? null
                                : () => _invokeAction?.Invoke(pluginId, childContext),
                            child.Color));
                    }
                return row;
            }
            case "progress":
            {
                var vm = new ProgressWidgetViewModel(w.Text ?? "", w.Color);   // bar honours explicit colour only
                BindNumber(w.Value, v => vm.Value = v, subs);
                BindNumber(w.Max, v => vm.Maximum = v, subs);
                return vm;
            }
            case "value":
            {
                var vm = new LabelWidgetViewModel(textColor) { Prefix = w.Text ?? "" };
                BindText(w.Bind, vm.SetValue, subs);
                return vm;
            }
            case "gauge":
            {
                var vm = new GaugeWidgetViewModel(w.Text ?? "", w.Color, w.Dim);   // dim: darken as value drops
                BindNumber(w.Value, v => vm.Value = v, subs);
                BindNumber(w.Max, v => vm.Maximum = v, subs);
                return vm;
            }
            case "text":
            {
                var vm = new TextWidgetViewModel(textColor);
                // click= runs in the text go through the same path as typing the command, so a
                // plugin's own aliases get first refusal — no per-widget callback needed.
                if (_runCommand is not null)
                    vm.LinkCommand = new RelayCommand<Scrye.Core.Text.LinkInfo>(
                        link => _runCommand(link.Action, link.Prompt));
                BindText(w.Bind, s => vm.Text = s, subs);
                return vm;
            }
            case "barlist":
            {
                var vm = new BarListWidgetViewModel();
                BindText(w.Bind, s => vm.Rows = s, subs);
                return vm;
            }
            // ---- API 1.26: the widgets that take a panel past one block of text ----
            case "section":
            {
                // a heading wears its own colour, else the panel's accent, else the theme's
                var vm = new SectionWidgetViewModel(w.Text ?? "", w.Color ?? panelAccent);
                BindText(w.Bind, s => vm.Note = s, subs);
                // `value` names the state the heading stands over: while that is empty the
                // heading is hidden, so a block that comes and goes takes its heading along
                if (!string.IsNullOrEmpty(w.Value))
                {
                    vm.IsShown = false;
                    BindText(w.Value, s => vm.IsShown = s.Trim().Length > 0, subs);
                }
                return vm;
            }
            case "meters":
            {
                var vm = new DrawnRowsWidgetViewModel(DrawnRowsKind.Meters, w.Style);
                BindText(w.Bind, s => vm.Rows = s, subs);
                return vm;
            }
            case "stats":
            {
                var vm = new DrawnRowsWidgetViewModel(DrawnRowsKind.Stats, w.Style);
                vm.LinkCommand = RowLinks();
                BindText(w.Bind, s => vm.Rows = s, subs);
                return vm;
            }
            case "entries":
            {
                var vm = new DrawnRowsWidgetViewModel(DrawnRowsKind.Entries, w.Style);
                vm.LinkCommand = RowLinks();
                if (!string.IsNullOrEmpty(w.Action))
                {
                    string actionId = w.Action;
                    vm.RowCommand = new RelayCommand<Controls.TableRow>(row =>
                        _invokeChoice?.Invoke(pluginId, actionId, row.Label, row.Index, null));
                }
                // onRowMenu, as on a list or table: the row's right-click goes to the plugin,
                // and the menu it returns comes back to be shown at the pointer
                if (!string.IsNullOrEmpty(w.ContextAction))
                {
                    string contextId = w.ContextAction;
                    vm.RowContextCommand = new RelayCommand<Controls.TableRow>(row =>
                        _invokeChoice?.Invoke(pluginId, contextId, row.Label, row.Index,
                            menu => vm.PendingMenu = menu));
                    vm.MenuChoice = new RelayCommand<string>(cmd => _runCommand?.Invoke(cmd, false));
                }
                BindText(w.Bind, s => vm.Rows = s, subs);
                return vm;
            }
            // list and table share one view-model and one control: a list IS a two-column,
            // headerless table whose trailing column is dimmed and right-aligned. Keeping them
            // one implementation means they can never drift apart visually.
            case "list":
            {
                var vm = new TableWidgetViewModel(textColor, w.Separator, columns: null,
                                                  align: w.Align ?? "lr", dimTrailing: true);
                WireRowClick(vm, w, pluginId);
                BindText(w.Bind, s => vm.Rows = s, subs);
                return vm;
            }
            case "table":
            {
                var vm = new TableWidgetViewModel(textColor, w.Separator,
                                                  w.Columns is null ? null : System.Linq.Enumerable.ToArray(w.Columns),
                                                  w.Align, dimTrailing: false);
                WireRowClick(vm, w, pluginId);
                BindText(w.Bind, s => vm.Rows = s, subs);
                return vm;
            }
            case "input":
            {
                string? actionId = w.Action;
                var vm = new InputWidgetViewModel(w.Text ?? "",
                    text => { if (actionId is not null) _invokeSubmit?.Invoke(pluginId, actionId, text); },
                    w.Width);
                BindText(w.Bind, vm.SetValue, subs);   // seed + track the current value
                return vm;
            }
            case "colorgrid":
            {
                var vm = new ColorGridWidgetViewModel(w.Palette, w.Labels, w.Weave, w.Icons, w.Cell, w.Images, w.Style);
                if (!string.IsNullOrEmpty(w.Action))
                {
                    string actionId = w.Action;
                    vm.CellCommand = new RelayCommand<Controls.GridCell>(cell =>
                        _invokeCellAction?.Invoke(pluginId, actionId, cell.Col, cell.Row, cell.Ch.ToString(), null));
                }
                if (!string.IsNullOrEmpty(w.HoverAction))
                {
                    // onHover (1.6): same (col,row,char) path as onClick; the control fires it
                    // only when the hovered CELL changes, and once with (-1,-1,"") on exit.
                    string hoverId = w.HoverAction;
                    vm.HoverCommand = new RelayCommand<Controls.GridCell>(cell =>
                        _invokeCellAction?.Invoke(pluginId, hoverId, cell.Col, cell.Row,
                            cell.Ch == '\0' ? "" : cell.Ch.ToString(), null));
                }
                if (!string.IsNullOrEmpty(w.ContextAction))
                {
                    // onRightClick (1.9): same (col,row,char) shape as onClick, separate id.
                    // Since 1.18 its return may be a context menu — handed back on the UI
                    // thread and pushed at the view, which shows it at the pointer.
                    string contextId = w.ContextAction;
                    vm.ContextCommand = new RelayCommand<Controls.GridCell>(cell =>
                        _invokeCellAction?.Invoke(pluginId, contextId, cell.Col, cell.Row,
                            cell.Ch.ToString(), menu => vm.PendingMenu = menu));
                    vm.MenuChoice = new RelayCommand<string>(cmd => _runCommand?.Invoke(cmd, false));
                }
                if (!string.IsNullOrEmpty(w.DragAction))
                {
                    // onDrag (1.25): (dcol, drow, "") - tiles moved since the last report
                    string dragId = w.DragAction;
                    vm.DragCommand = new RelayCommand<Controls.GridCell>(cell =>
                        _invokeCellAction?.Invoke(pluginId, dragId, cell.Col, cell.Row, "", null));
                }
                if (!string.IsNullOrEmpty(w.WheelAction))
                {
                    // onWheel (1.25): (col, row, "+"|"-") per notch, the cell under the pointer
                    string wheelId = w.WheelAction;
                    vm.WheelCommand = new RelayCommand<Controls.GridCell>(cell =>
                        _invokeCellAction?.Invoke(pluginId, wheelId, cell.Col, cell.Row, cell.Ch.ToString(), null));
                }
                BindText(w.Bind, s => vm.GridText = s, subs);
                return vm;
            }
            case "scene3d":
            {
                // API 1.24: a map in 3D, with its first child as the 2D stand-in - drawn while
                // the bound scene is empty (the plugin's 2D setting), and the companion's only view.
                object? standIn = w.Children is { Count: > 0 } kids
                    ? BuildWidget(pluginId, kids[0], subs, panelFg) : null;
                var vm = new Scene3DWidgetViewModel(w.Palette, w.Height, standIn, w.Style, w.Labels, w.Icons);
                // Clicks, hovers and right-clicks go through the CHOICE path as (id, index): a
                // point's id is a name from a dynamic set, which is what that path carries.
                if (!string.IsNullOrEmpty(w.Action))
                {
                    string actionId = w.Action;
                    vm.ClickCommand = new RelayCommand<string>(id =>
                        _invokeChoice?.Invoke(pluginId, actionId, id, 1, null));
                }
                if (!string.IsNullOrEmpty(w.HoverAction))
                {
                    string hoverId = w.HoverAction;
                    vm.HoverCommand = new RelayCommand<string>(id =>
                        _invokeChoice?.Invoke(pluginId, hoverId, id, 0, null));
                }
                if (!string.IsNullOrEmpty(w.ContextAction))
                {
                    string contextId = w.ContextAction;
                    vm.ContextCommand = new RelayCommand<string>(id =>
                        _invokeChoice?.Invoke(pluginId, contextId, id, 1, menu => vm.PendingMenu = menu));
                    vm.MenuChoice = new RelayCommand<string>(cmd => _runCommand?.Invoke(cmd, false));
                }
                BindText(w.Bind, s => vm.SceneText = s, subs);
                return vm;
            }
            default: // "label"
            {
                var vm = new LabelWidgetViewModel(textColor) { Text = w.Text ?? "" };
                if (!string.IsNullOrEmpty(w.Bind)) BindText(w.Bind, s => vm.Text = s, subs);
                return vm;
            }
        }
    }

    /// <summary>Wire a list/table's <c>onRowClick</c> (API 1.15): the clicked row reports
    /// through the choice path with (first cell, 1-based row index) — the same shape a bound
    /// buttonrow reports, because a clickable row is a choice from a dynamic set.</summary>
    private void WireRowClick(TableWidgetViewModel vm, WidgetSpec w, string pluginId)
    {
        if (!string.IsNullOrEmpty(w.Action))
        {
            string actionId = w.Action;
            vm.RowCommand = new RelayCommand<Controls.TableRow>(row =>
                _invokeChoice?.Invoke(pluginId, actionId, row.Label, row.Index, null));
        }
        // onRowMenu (1.18): the row's right-click, through the same choice path; the
        // callback's returned menu comes back on the UI thread and shows at the pointer.
        if (!string.IsNullOrEmpty(w.ContextAction))
        {
            string contextId = w.ContextAction;
            vm.RowContextCommand = new RelayCommand<Controls.TableRow>(row =>
                _invokeChoice?.Invoke(pluginId, contextId, row.Label, row.Index,
                    menu => vm.PendingMenu = menu));
            vm.MenuChoice = new RelayCommand<string>(cmd => _runCommand?.Invoke(cmd, false));
        }
    }

    /// <summary>Repopulate a bound buttonrow from a newline-separated list of labels. Blank
    /// lines are skipped, and an empty value clears the row — which is how a plugin says
    /// "nothing to choose right now" without leaving stale buttons on screen.</summary>
    private void RebuildChoices(ButtonRowWidgetViewModel row, string labels, string pluginId,
                                string actionId, string? contextId = null)
    {
        row.Buttons.Clear();
        if (string.IsNullOrWhiteSpace(labels)) return;
        int index = 0;
        foreach (string raw in labels.Split('\n'))
        {
            string label = raw.Trim();
            if (label.Length == 0) continue;
            index++;
            int captured = index;                       // capture per iteration, not by reference
            row.Buttons.Add(new ButtonWidgetViewModel(label,
                () => _invokeChoice?.Invoke(pluginId, actionId, label, captured, null),
                contextId is null ? null
                    : () => _invokeChoice?.Invoke(pluginId, contextId, label, captured, null)));
        }
    }

    private void BindText(string? path, Action<string> set, List<IDisposable> subs)
    {
        if (string.IsNullOrEmpty(path)) return;
        set(_state.Get(path).Text);                          // seed the current value
        string key = NormalizePath(path);
        var slot = new Coalesced<string>(set);
        // Watch fires for the path AND its descendants. Only an exact hit carries this
        // widget's own value; a child change (".raw" under "character.gline1") re-reads the
        // bound path instead of showing the child's text. Still on the session loop here.
        subs.Add(_state.Watch(path, (changed, v) =>
            slot.Push(changed == key ? v.Text : _state.Get(key).Text)));
    }

    /// <summary>StateStore's own path normalisation (it passes watchers the normalised key).</summary>
    private static string NormalizePath(string path) => path.Trim().ToLowerInvariant();

    /// <summary>
    /// One widget's latest-value slot. A GMCP burst can change a bound path many times per
    /// frame; each change overwrites the slot, and only the first since the last drain posts
    /// to the UI thread, so a widget costs at most one queued UI operation at a time instead
    /// of one per change. Pushed from the session loop, drained on the UI thread.
    /// </summary>
    private sealed class Coalesced<T>
    {
        private readonly object _gate = new();
        private readonly Action<T> _set;
        private T _latest = default!;
        private bool _pending;

        public Coalesced(Action<T> set) => _set = set;

        public void Push(T value)
        {
            lock (_gate)
            {
                _latest = value;
                if (_pending) return;   // a drain is already queued; it will take this value
                _pending = true;
            }
            Post(Drain);
        }

        private void Drain()
        {
            T value;
            lock (_gate) { value = _latest; _pending = false; }
            _set(value);
        }
    }

    private void BindNumber(string? pathOrLiteral, Action<double> set, List<IDisposable> subs)
    {
        if (string.IsNullOrEmpty(pathOrLiteral)) return;
        // A purely-numeric string that isn't an existing path is a literal (e.g. max = "100").
        if (double.TryParse(pathOrLiteral, NumberStyles.Any, CultureInfo.InvariantCulture, out double literal)
            && !_state.Has(pathOrLiteral))
        {
            set(literal);
            return;
        }
        set(ParseNum(_state.Get(pathOrLiteral).Text));
        string key = NormalizePath(pathOrLiteral);
        var slot = new Coalesced<double>(set);
        // Same exact-path rule and coalescing as BindText.
        subs.Add(_state.Watch(pathOrLiteral, (changed, v) =>
            slot.Push(ParseNum(changed == key ? v.Text : _state.Get(key).Text))));
    }

    private static double ParseNum(string s) =>
        double.TryParse(s, NumberStyles.Any, CultureInfo.InvariantCulture, out double d) ? d : 0;

    private static void Post(Action action)
    {
        // Guarded: a plugin feeding bad widget data must never crash the whole client —
        // log it and carry on. (Posted actions run on the UI thread where a throw is fatal.)
        void Safe() => Services.CrashLog.Guard("Hud widget update", action);
        if (Dispatcher.UIThread.CheckAccess()) Safe();
        else Dispatcher.UIThread.Post(Safe);
    }

    public void Dispose()
    {
        Services.ThemeService.Changed -= OnThemeChanged;   // static event: detach or leak the world
        foreach (List<IDisposable> subs in _panelSubs.Values)
            foreach (IDisposable s in subs) s.Dispose();
        _panelSubs.Clear();
        _panelsByKey.Clear();
        Panels.Clear();
    }
}

/// <summary>One HUD panel: a title and a heterogeneous list of widget view-models
/// (rendered by type via DataTemplates) — or a set of <see cref="Tabs"/> when the
/// spec is tabbed. <see cref="PluginId"/> lets the host drop a plugin's panels on
/// reload/disable.</summary>
public sealed class HudPanelViewModel : ViewModelBase
{
    public string Title { get; }
    public string PluginId { get; }
    /// <summary>The capture pane this panel lives in, or null on the HUD.</summary>
    public string? PaneName { get; internal set; }
    public ObservableCollection<object> Widgets { get; } = new();
    public ObservableCollection<HudTabViewModel> Tabs { get; } = new();
    public bool HasTabs => Tabs.Count > 0;

    /// <summary>The tab whose widgets are showing. The panel draws its own strip of tab
    /// buttons (pills in the panel's accent) rather than a TabControl, so which one is open
    /// lives here - and survives a rebuild of the panel.</summary>
    private HudTabViewModel? _selectedTab;
    public HudTabViewModel? SelectedTab
    {
        get => _selectedTab;
        set
        {
            HudTabViewModel? old = _selectedTab;
            if (!SetField(ref _selectedTab, value)) return;
            if (old is not null) old.IsSelected = false;
            if (value is not null) value.IsSelected = true;
        }
    }

    /// <summary>Tabs is observable, but HasTabs is derived from its Count and so has to be
    /// raised by hand after a rebuild swaps a tabbed panel for a flat one or back.</summary>
    internal void RaiseHasTabsChanged()
    {
        OnPropertyChanged(nameof(HasTabs));
        OnPropertyChanged(nameof(ShowFlat));
        OnPropertyChanged(nameof(ShowTabs));
    }

    // ---- collapsing --------------------------------------------------------------------
    //
    // Rolled up to its title strip, a panel costs ~22px instead of its full height but stays
    // exactly where you put it — and the strip is its own way back, so unlike hiding a panel
    // outright there is nothing to go looking for and nothing that can be lost. On a small
    // screen four collapsed strips in a corner is the difference between a usable output pane
    // and a cramped one.
    //
    // Collapsing changes nothing about the plugin: the widgets stay bound, state watches keep
    // firing, timers keep running. It is a drawing decision, not a lifecycle one.

    private bool _collapsed;
    public bool IsCollapsed
    {
        get => _collapsed;
        set
        {
            if (!SetField(ref _collapsed, value)) return;
            OnPropertyChanged(nameof(CollapseGlyph));
            OnPropertyChanged(nameof(CollapseTip));
            OnPropertyChanged(nameof(ShowFlat));
            OnPropertyChanged(nameof(ShowTabs));
            OnPropertyChanged(nameof(EffectiveHeight));
            OnPropertyChanged(nameof(ShowBookStrip));
            SeenIfVisible();
            RaiseAttentionChanged();
            Moved?.Invoke(this);          // the layout changed: persist it
        }
    }

    /// <summary>Points the way the click will move the panel: ▾ rolls it up, ▸ opens it.</summary>
    public string CollapseGlyph => _collapsed ? "▸" : "▾";
    public string CollapseTip => _collapsed ? "Expand this panel" : "Collapse to its title";

    // Two properties rather than a converter, because the row's visibility is really
    // "flat AND open" / "tabbed AND open" and XAML has no AND.
    public bool ShowFlat => !HasTabs && !_collapsed;
    public bool ShowTabs => HasTabs && !_collapsed;

    public RelayCommand ToggleCollapseCommand { get; }

    private double _width = 220;
    public double Width
    {
        get => _width;
        set { if (SetField(ref _width, value)) OnPropertyChanged(nameof(EffectiveWidth)); }
    }

    /// <summary>User-resized width, NaN = never resized. Overrides the spec's
    /// <see cref="Width"/> in <see cref="EffectiveWidth"/> and survives rebuilds
    /// (a rebuild re-applies the spec width, which must not undo a user resize).</summary>
    private double _userWidth = double.NaN;
    public double UserWidth
    {
        get => _userWidth;
        set { if (SetField(ref _userWidth, value)) OnPropertyChanged(nameof(EffectiveWidth)); }
    }

    /// <summary>What the panel Border binds: the user's width when they resized, else the spec's.</summary>
    public double EffectiveWidth => double.IsNaN(_userWidth) ? _width : _userWidth;

    /// <summary>User-resized height, NaN = auto-size to content (bound straight to
    /// Border.Height, where NaN means "unset"). When fixed and the content is taller,
    /// the panel's ScrollViewer takes over.</summary>
    private double _userHeight = double.NaN;
    public double UserHeight
    {
        get => _userHeight;
        set
        {
            if (!SetField(ref _userHeight, value)) return;
            OnPropertyChanged(nameof(TabMaxHeight));
            OnPropertyChanged(nameof(EffectiveHeight));
        }
    }

    /// <summary>What the panel Border binds. NaN means "auto" to Avalonia, which is exactly
    /// what a collapsed panel wants: shrink to the title strip whatever height the user had
    /// fixed — and get that height back untouched when it opens again.</summary>
    public double EffectiveHeight => _collapsed ? double.NaN : _userHeight;

    /// <summary>Cap for a tabbed panel's per-tab ScrollViewer: 460 while auto-sizing (the
    /// long tabs would otherwise grow the panel unbounded), uncapped once the user fixed
    /// the height — the panel itself is the constraint then.</summary>
    public double TabMaxHeight => double.IsNaN(_userHeight) ? 460 : double.PositiveInfinity;

    /// <summary>Plugin-chosen panel background / accent (border + title). Null = follow the theme.
    /// Set from PanelSpec.Background / .Accent; the XAML overrides the themed defaults when present.
    /// Settable and notifying because AddPanel re-applies them when a panel is rebuilt.</summary>
    private Avalonia.Media.IBrush? _backgroundBrush;
    public Avalonia.Media.IBrush? BackgroundBrush
    {
        get => _backgroundBrush;
        set { if (SetField(ref _backgroundBrush, value)) OnPropertyChanged(nameof(HasBackground)); }
    }
    public bool HasBackground => BackgroundBrush is not null;

    private Avalonia.Media.IBrush? _accentBrush;
    public Avalonia.Media.IBrush? AccentBrush
    {
        get => _accentBrush;
        set { if (SetField(ref _accentBrush, value)) OnPropertyChanged(nameof(HasAccent)); }
    }
    public bool HasAccent => AccentBrush is not null;

    /// <summary>The spec's colour strings, kept verbatim so <see cref="ReTheme"/> can
    /// re-resolve token names ("accent", "panel") against the new scheme. Assigned on the
    /// UI thread in AddPanel's marshalled block, read on the UI thread here.</summary>
    public string? BackgroundSpec { get; set; }
    public string? AccentSpec { get; set; }

    /// <summary>Re-resolve the panel chrome after a scheme change (UI thread). Hex literals
    /// resolve to the same colour and cost one fresh immutable brush; token names follow
    /// the new scheme — the whole point.</summary>
    public void ReTheme()
    {
        BackgroundBrush = HudColor.Brush(BackgroundSpec);
        AccentBrush = HudColor.Brush(AccentSpec);
    }

    /// <summary>Stable key for saved-position lookup across reloads/restarts.</summary>
    public string Key => PluginId + "|" + Title;

    /// <summary>Canvas position. NaN = not yet placed — the HUD surface assigns a default
    /// (stacked down the right edge) on first layout; a drag overwrites it.</summary>
    public double X { get; set; } = double.NaN;
    public double Y { get; set; } = double.NaN;

    /// <summary>Set by <see cref="HudViewModel"/>; the drag behavior calls <see cref="ReportMoved"/>.</summary>
    internal Action<HudPanelViewModel>? Moved;
    public void ReportMoved() => Moved?.Invoke(this);

    // ---- books (pages shown one at a time; see HudBookViewModel) ----------------------

    private HudBookViewModel? _book;
    /// <summary>The book this panel is a page of, or null when it stands on its own.</summary>
    public HudBookViewModel? Book
    {
        get => _book;
        internal set { if (SetField(ref _book, value)) RaiseBookChanged(); }
    }

    public bool InBook => _book is not null;

    /// <summary>The book's tabs, drawn under the title of the page on show.</summary>
    public ObservableCollection<HudBookTabViewModel>? BookTabs => _book?.Tabs;

    /// <summary>Tabs only when there is something to flip to, and not while rolled up.</summary>
    public bool ShowBookStrip => _book is { LoadedCount: >= 2 } && !_collapsed;

    internal void RaiseBookChanged()
    {
        OnPropertyChanged(nameof(InBook));
        OnPropertyChanged(nameof(BookTabs));
        OnPropertyChanged(nameof(ShowBookStrip));
        RaiseAttentionChanged();
    }

    private bool _shown = true;
    /// <summary>Drawn on the HUD. Always true on its own; in a book, only the page on show.
    /// A hidden page is still fully alive - bound, watched, updating - just not drawn.</summary>
    public bool IsShown
    {
        get => _shown;
        internal set { if (SetField(ref _shown, value)) SeenIfVisible(); }
    }

    // ---- attention (something happened in a panel that cannot be seen; API 1.30) --------

    private bool _attention;
    /// <summary>The plugin has news here and the panel has not been open since: its tab in the
    /// book is lit.</summary>
    public bool Attention => _attention;

    /// <summary>Rolled up there are no tabs to light, so the title says it, for any page.</summary>
    public bool TitleAttention => _collapsed && (_attention || (_book?.Loaded.Any(p => p._attention) ?? false));

    internal void SetAttention(bool on)
    {
        if (on && _shown && !_collapsed) return;       // it is in view already
        if (_attention == on) return;
        _attention = on;
        OnPropertyChanged(nameof(Attention));
        RaiseAttentionChanged();
        if (_book is { } book)
            foreach (HudPanelViewModel p in book.Loaded) p.RaiseAttentionChanged();
    }

    private void SeenIfVisible() { if (_shown && !_collapsed) SetAttention(false); }
    private void RaiseAttentionChanged() => OnPropertyChanged(nameof(TitleAttention));

    /// <summary>The plugin asked for this panel never to go into a book (<c>solo = true</c>,
    /// API 1.22): a chat window that must stay in view.</summary>
    public bool Solo { get; internal set; }

    private bool _dropTarget;
    /// <summary>Another panel is being dragged over this one's title: dropping it here makes a book.</summary>
    public bool IsDropTarget
    {
        get => _dropTarget;
        set => SetField(ref _dropTarget, value);
    }

    /// <summary>Raised when this panel must be put (back) at <see cref="X"/>/<see cref="Y"/> and
    /// brought to the front - a book flipped to it. The drag behavior does the placing.</summary>
    public event Action? PlaceRequested;
    internal void RequestPlace() => PlaceRequested?.Invoke();

    /// <summary>Set by <see cref="HudViewModel"/>: may this panel be dropped onto that one?</summary>
    internal Func<HudPanelViewModel, bool>? CanDropOnto;
    /// <summary>Set by <see cref="HudViewModel"/>: this panel was dropped onto that one's title.</summary>
    internal Action<HudPanelViewModel>? DroppedOnto;
    public bool CanDropOn(HudPanelViewModel target) => CanDropOnto?.Invoke(target) ?? false;
    public void DropOn(HudPanelViewModel target) => DroppedOnto?.Invoke(target);

    /// <summary>The ⤴ on a page's title: take it out of its book and set it down beside it.</summary>
    public RelayCommand LeaveBookCommand { get; }
    internal Action<HudPanelViewModel>? LeaveBook;

    public HudPanelViewModel(string title, string pluginId)
    {
        Title = title;
        PluginId = pluginId;
        ToggleCollapseCommand = new RelayCommand(() => IsCollapsed = !IsCollapsed);
        LeaveBookCommand = new RelayCommand(() => LeaveBook?.Invoke(this));
    }
}

/// <summary>One tab in a tabbed HUD panel.</summary>
public sealed class HudTabViewModel : ViewModelBase
{
    public string Title { get; }
    public ObservableCollection<object> Widgets { get; } = new();
    public HudTabViewModel(string title) => Title = title;

    private bool _isSelected;
    /// <summary>Set by the panel (<see cref="HudPanelViewModel.SelectedTab"/>); drives the
    /// tab button's selected look.</summary>
    public bool IsSelected { get => _isSelected; set => SetField(ref _isSelected, value); }

    /// <summary>Opens this tab. Assigned when the panel is filled.</summary>
    public RelayCommand? SelectCommand { get; set; }

    /// <summary>The panel this tab is in, for the open tab's accent. Assigned with
    /// <see cref="SelectCommand"/>.</summary>
    public HudPanelViewModel? Panel { get; set; }
}

/// <summary>A <c>section</c> widget (API 1.26): a heading in small capitals with a rule after
/// it and an optional bound note at the right.</summary>
public sealed class SectionWidgetViewModel : ViewModelBase, IReThemable
{
    public string Title { get; }
    private readonly string? _colour;   // the spec string, for re-resolving on theme change

    public SectionWidgetViewModel(string title, string? colour = null)
    {
        Title = title.ToUpperInvariant();
        _colour = colour;
        _colorBrush = HudColor.Brush(colour);
    }

    /// <summary>The heading's colour when the widget or its panel names one; null follows the
    /// theme accent. Drives the same <c>wc</c> class the label widgets use.</summary>
    private Avalonia.Media.IBrush? _colorBrush;
    public Avalonia.Media.IBrush? ColorBrush
    {
        get => _colorBrush;
        private set { if (SetField(ref _colorBrush, value)) OnPropertyChanged(nameof(HasColor)); }
    }
    public bool HasColor => ColorBrush is not null;
    public void ReTheme() => ColorBrush = HudColor.Brush(_colour);

    private string _note = "";
    public string Note
    {
        get => _note;
        set { if (SetField(ref _note, value ?? "")) OnPropertyChanged(nameof(HasNote)); }
    }
    public bool HasNote => _note.Length > 0;

    private bool _isShown = true;
    /// <summary>False while the state named by the widget's <c>value</c> is empty.</summary>
    public bool IsShown { get => _isShown; set => SetField(ref _isShown, value); }
}

/// <summary>Which drawn control a <see cref="DrawnRowsWidgetViewModel"/> feeds.</summary>
public enum DrawnRowsKind { Meters, Stats, Entries }

/// <summary>The <c>meters</c>, <c>stats</c> and <c>entries</c> widgets (API 1.26): one bound
/// value of rows, drawn by <c>MeterListView</c>, <c>StatGridView</c> or <c>EntryListView</c>.
/// The controls look their colours up when they draw, so a scheme change only has to ask for
/// a redraw - which is what <see cref="Stamp"/> is for.</summary>
public sealed class DrawnRowsWidgetViewModel : ViewModelBase, IReThemable
{
    public DrawnRowsKind Kind { get; }
    public bool IsMeters => Kind == DrawnRowsKind.Meters;
    public bool IsStats => Kind == DrawnRowsKind.Stats;
    public bool IsEntries => Kind == DrawnRowsKind.Entries;

    /// <summary>The widget's <c>style</c>, lower-cased; "" when it set none.</summary>
    public string Look { get; }
    public bool IsCompact => Look == "compact";

    public DrawnRowsWidgetViewModel(DrawnRowsKind kind, string? style)
    {
        Kind = kind;
        Look = (style ?? "").Trim().ToLowerInvariant();
    }

    private string _rows = "";
    public string Rows { get => _rows; set => SetField(ref _rows, value ?? ""); }

    private int _stamp;
    public int Stamp { get => _stamp; private set => SetField(ref _stamp, value); }
    public void ReTheme() => Stamp++;

    /// <summary>Set when an <c>entries</c> widget has an <c>onRowClick</c>.</summary>
    public System.Windows.Input.ICommand? RowCommand { get; set; }

    /// <summary>Runs the links that markup puts on a row's fields (stats and entries).</summary>
    public System.Windows.Input.ICommand? LinkCommand { get; set; }

    /// <summary>Set when an <c>entries</c> widget has an <c>onRowMenu</c>: a row's right-click,
    /// whose returned menu comes back through <see cref="PendingMenu"/>.</summary>
    public System.Windows.Input.ICommand? RowContextCommand { get; set; }

    /// <summary>Runs a chosen menu entry's command as if the user typed it.</summary>
    public System.Windows.Input.ICommand? MenuChoice { get; set; }

    private IReadOnlyList<Scrye.Core.Plugins.MenuEntry>? _pendingMenu;
    /// <summary>A fresh list per menu; the view shows it at the pointer on every change.</summary>
    public IReadOnlyList<Scrye.Core.Plugins.MenuEntry>? PendingMenu
    {
        get => _pendingMenu;
        set => SetField(ref _pendingMenu, value);
    }
}

/// <summary>A clickable button widget: its <see cref="Command"/> invokes the plugin's callback.
/// <see cref="ContextCommand"/> is the API 1.9 secondary activation (right-click on the desktop,
/// long-press on the phone) and is null unless the widget declared <c>onRightClick</c>.</summary>
public sealed class ButtonWidgetViewModel : ViewModelBase, IReThemable
{
    public string Text { get; }
    public RelayCommand Command { get; }

    /// <summary>Bound by <c>behaviors:RightClick.Command</c> in the button template. Null when
    /// the widget declared no onRightClick, which is what keeps the behaviour inert.</summary>
    public RelayCommand? ContextCommand { get; }

    // Same shape as LabelWidgetViewModel: keep the SPEC string so a theme change can
    // re-resolve a token like "accent", and drive a `.wc` class rather than binding
    // Foreground directly — a null brush on a Button would paint its label with nothing.
    private readonly string? _colour;
    private Avalonia.Media.IBrush? _colorBrush;

    /// <summary>Custom foreground brush, or null to follow the theme. Lets a plugin show a
    /// button's STATE — armed, running, paused — without a second widget to read.</summary>
    public Avalonia.Media.IBrush? ColorBrush
    {
        get => _colorBrush;
        private set { if (SetField(ref _colorBrush, value)) OnPropertyChanged(nameof(HasColor)); }
    }
    public bool HasColor => ColorBrush is not null;

    public ButtonWidgetViewModel(string text, Action onClick, Action? onRightClick = null,
                                 string? colorHex = null)
    {
        Text = text;
        Command = new RelayCommand(onClick);
        ContextCommand = onRightClick is null ? null : new RelayCommand(onRightClick);
        _colour = colorHex;
        _colorBrush = HudColor.Brush(colorHex);
    }

    public void ReTheme() => ColorBrush = HudColor.Brush(_colour);
}

/// <summary>Widgets laid out side by side (the "row" container, API 1.8). Children are
/// ordinary widget view-models rendered by the same DataTemplates as stacked widgets;
/// each takes its measured width — a chart on the left, its notes on the right.</summary>
public sealed class RowWidgetViewModel : ViewModelBase, IReThemable
{
    /// <summary>In a capture pane: children that do not fit go under the others.</summary>
    public bool Wrap { get; init; }
    public System.Collections.ObjectModel.ObservableCollection<object> Children { get; } = new();

    public void ReTheme()
    {
        foreach (object c in Children) (c as IReThemable)?.ReTheme();
    }
}

/// <summary>A row of buttons rendered side by side as equal-width columns (a "buttonrow" widget).</summary>
public sealed class ButtonRowWidgetViewModel : ViewModelBase, IReThemable
{
    public System.Collections.ObjectModel.ObservableCollection<ButtonWidgetViewModel> Buttons { get; } = new();

    // so a button coloured with a theme TOKEN re-resolves with everything else
    public void ReTheme() { foreach (ButtonWidgetViewModel b in Buttons) b.ReTheme(); }
}

/// <summary>An inline text field with a label; pressing Enter (or the Set button) submits the
/// current text to the plugin. <see cref="Prefix"/> labels it; <see cref="Text"/> is two-way and
/// seeded from the widget's bound state so it shows the current value.</summary>
public sealed class InputWidgetViewModel : ViewModelBase
{
    private readonly Action<string> _submit;
    public string Prefix { get; }

    private string _text = "";
    public string Text { get => _text; set => SetField(ref _text, value); }

    public RelayCommand SubmitCommand { get; }

    /// <summary>API 1.23: the plugin asked for a field of a given width in characters, so it
    /// is drawn at that width beside its Set button rather than stretched across the row.</summary>
    public bool HasWidth { get; }

    /// <summary>The field's width in pixels for <see cref="HasWidth"/>: characters at the
    /// widget font size (11) plus the box's padding and border.</summary>
    public double BoxWidth { get; }

    public InputWidgetViewModel(string prefix, Action<string> submit, int widthChars = 0)
    {
        Prefix = prefix;
        _submit = submit;
        SubmitCommand = new RelayCommand(() => _submit(_text ?? ""));
        HasWidth = widthChars > 0;
        BoxWidth = HasWidth ? Math.Clamp(widthChars, 1, 80) * 7.0 + 14 : double.NaN;
    }

    /// <summary>Update the displayed value from state without firing a submit.</summary>
    public void SetValue(string v) => Text = v ?? "";
}

/// <summary>
/// Resolves a plugin colour string — either a "#RRGGBB" literal or a semantic
/// <see cref="ThemeToken"/> name — into a brush. Null for empty/unrecognised, so the widget
/// falls back to the theme default rather than rendering in some arbitrary colour.
///
/// <para>Tokens are looked up in <see cref="Services.ThemeService.Current"/> at the moment the
/// panel is built — brushes stay immutable for thread safety — and re-resolved in place on
/// every scheme change via <see cref="IReThemable"/>, so token-coloured panels follow the
/// theme live while hex literals stay exactly what the plugin asked for.</para>
/// </summary>
internal static class HudColor
{
    // IMMUTABLE brush: HUD widgets are built on the session-loop thread (scrye.addPanel
    // runs there), but rendered on the UI thread. A mutable SolidColorBrush has thread
    // affinity and Avalonia 12 throws a cross-thread error when the compositor touches it;
    // immutable brushes are frozen and safe to use from any thread.
    public static Avalonia.Media.IBrush? Brush(string? colour)
    {
        Avalonia.Media.Color? c = Resolve(colour);
        return c is null ? null : new Avalonia.Media.Immutable.ImmutableSolidColorBrush(c.Value);
    }

    /// <summary>The resolved colour, or null when the string names nothing we know.</summary>
    public static Avalonia.Media.Color? Resolve(string? colour)
    {
        if (string.IsNullOrWhiteSpace(colour)) return null;
        string v = colour.Trim();

        if (v[0] == '#')
            return v.Length == 7 &&
                   uint.TryParse(v.AsSpan(1), System.Globalization.NumberStyles.HexNumber, null, out uint hex)
                ? Avalonia.Media.Color.FromRgb((byte)(hex >> 16), (byte)(hex >> 8), (byte)hex)
                : null;

        Services.ThemeScheme s = Services.ThemeService.Current;
        return v.ToLowerInvariant() switch
        {
            ThemeToken.Accent => s.Accent,
            ThemeToken.Text => s.Text,
            ThemeToken.Dim => s.TextDim,
            ThemeToken.Bg => s.Bg,
            ThemeToken.Panel => s.Panel,
            ThemeToken.PanelAlt => s.PanelAlt,
            ThemeToken.Inset => s.InsetBg,
            ThemeToken.Line => s.Line,
            ThemeToken.Success => s.Success,
            ThemeToken.Warning => s.Warning,
            ThemeToken.Error => s.Error,
            ThemeToken.Info => s.Info,
            _ => null,
        };
    }

    /// <summary>
    /// The same lookup as <see cref="Resolve"/>, in the engine's <see cref="Scrye.Core.Text.Rgb"/>
    /// form. This is what <c>Scrye.Core.Text.Markup</c> is handed so a plugin's inline colour
    /// markup resolves theme tokens through exactly the table the HUD widgets use — one place
    /// where "accent" is defined, whether it appears in a widget spec or mid-sentence.
    /// </summary>
    public static Scrye.Core.Text.Rgb? ResolveRgb(string? colour)
    {
        Avalonia.Media.Color? c = Resolve(colour);
        return c is null ? null : new Scrye.Core.Text.Rgb(c.Value.R, c.Value.G, c.Value.B);
    }
}

/// <summary>A text widget: static text, or a prefix + a live bound value. An optional
/// "#RRGGBB" colour overrides the theme foreground (see <see cref="HasColor"/>).</summary>
public sealed class LabelWidgetViewModel : ViewModelBase, IReThemable
{
    public string Prefix { get; set; } = "";
    private readonly string? _colour;   // the spec string, for re-resolving on theme change

    /// <summary>Custom foreground brush, or null to follow the theme.</summary>
    private Avalonia.Media.IBrush? _colorBrush;
    public Avalonia.Media.IBrush? ColorBrush
    {
        get => _colorBrush;
        private set { if (SetField(ref _colorBrush, value)) OnPropertyChanged(nameof(HasColor)); }
    }
    public bool HasColor => ColorBrush is not null;

    public LabelWidgetViewModel(string? colorHex = null)
    {
        _colour = colorHex;
        _colorBrush = HudColor.Brush(colorHex);
    }

    public void ReTheme() => ColorBrush = HudColor.Brush(_colour);

    private string _text = "";
    public string Text { get => _text; set => SetField(ref _text, value); }

    /// <summary>Set the bound portion; the displayed text is <see cref="Prefix"/> + value.</summary>
    public void SetValue(string value) => Text = Prefix + value;
}

/// <summary>A labelled gauge: current/max readout inside the bar, fill colour shifting
/// with the percentage (cyan healthy → amber warning → red critical).</summary>
public sealed class GaugeWidgetViewModel : ViewModelBase, IReThemable
{
    // immutable (thread-safe) — built off the UI thread during plugin load
    private static readonly Avalonia.Media.IBrush Healthy =
        new Avalonia.Media.Immutable.ImmutableSolidColorBrush(Avalonia.Media.Color.FromRgb(0x35, 0xC4, 0xD6));
    private static readonly Avalonia.Media.IBrush Warning =
        new Avalonia.Media.Immutable.ImmutableSolidColorBrush(Avalonia.Media.Color.FromRgb(0xE0, 0xA8, 0x30));
    private static readonly Avalonia.Media.IBrush Critical =
        new Avalonia.Media.Immutable.ImmutableSolidColorBrush(Avalonia.Media.Color.FromRgb(0xE0, 0x50, 0x50));

    public string Label { get; }
    private readonly string? _colour;                   // the spec string, for re-resolving on theme change
    private Avalonia.Media.IBrush? _custom;             // plugin-chosen bar colour (overrides the gradient)
    private readonly bool _dim;                         // dim mode: bar darkens as the value drops
    private Avalonia.Media.Color _base;                 // base hue for dim mode

    public GaugeWidgetViewModel(string label, string? colorHex = null, bool dim = false)
    {
        Label = label;
        _colour = colorHex;
        _dim = dim;
        _base = ParseColor(colorHex) ?? Avalonia.Media.Color.FromRgb(0x46, 0xB4, 0x5A);  // default green
        _custom = dim ? null : HudColor.Brush(colorHex);   // fixed colour only when not dimming
    }

    private static Avalonia.Media.Color? ParseColor(string? colour) => HudColor.Resolve(colour);

    /// <summary>Only matters when the gauge's colour is a theme token ("success"); the
    /// built-in ratio ramp is deliberately scheme-independent and stays put.</summary>
    public void ReTheme()
    {
        _base = ParseColor(_colour) ?? Avalonia.Media.Color.FromRgb(0x46, 0xB4, 0x5A);
        _custom = _dim ? null : HudColor.Brush(_colour);
        OnPropertyChanged(nameof(BarBrush));
    }

    private double _value;
    public double Value
    {
        get => _value;
        set { if (SetField(ref _value, value)) Changed(); }
    }

    private double _maximum = 100;
    public double Maximum
    {
        get => _maximum;
        set { if (SetField(ref _maximum, value)) Changed(); }
    }

    public string Caption => $"{_value:0}/{_maximum:0}";

    // ---- what the BAR is given, as opposed to what the numbers say -------------
    //
    // A value ABOVE the maximum is a normal state on 3Scapes, not a glitch: a wiz boost puts
    // you over your ceiling and it drains back down as you spend it. So 315/45 is a real
    // reading and the caption has to show it.
    //
    // The control must not be handed it, though. ProgressBar coerces Value into its range and
    // its Value property binds two-way by default, so an out-of-range value would be clamped
    // and written straight back into this view model -- the caption would then read 45/45 and
    // the boost would vanish from a display whose whole job is to show it. Binding the bar to
    // its own clamped properties keeps the control in range and the numbers true.

    public double BarMaximum => _maximum > 0 ? _maximum : 1;
    public double BarValue => Math.Clamp(_value, 0, BarMaximum);

    public Avalonia.Media.IBrush BarBrush
    {
        get
        {
            double r = System.Math.Clamp(_maximum > 0 ? _value / _maximum : 0, 0, 1);
            if (_dim)
            {
                double b = 0.30 + 0.70 * r;   // brightness 30% (empty) → 100% (full)
                return new Avalonia.Media.Immutable.ImmutableSolidColorBrush(
                    Avalonia.Media.Color.FromRgb((byte)(_base.R * b), (byte)(_base.G * b), (byte)(_base.B * b)));
            }
            return _custom ?? (r >= 0.5 ? Healthy : r >= 0.25 ? Warning : Critical);
        }
    }

    private void Changed()
    {
        OnPropertyChanged(nameof(Caption));
        OnPropertyChanged(nameof(BarBrush));
        OnPropertyChanged(nameof(BarValue));
        OnPropertyChanged(nameof(BarMaximum));
    }
}

/// <summary>A multi-line monospace text block bound to a state path (plugins compose
/// whole report sections into one path). Optional "#RRGGBB" foreground override.</summary>
public sealed class TextWidgetViewModel : ViewModelBase, IReThemable
{
    private readonly string? _colour;

    private Avalonia.Media.IBrush _foreground;
    public Avalonia.Media.IBrush Foreground
    {
        get => _foreground;
        private set => SetField(ref _foreground, value);
    }

    /// <summary>Set when the host can run a command — bound to StyledTextView.LinkCommand so
    /// <c>click=</c> runs in the text become clickable. Null leaves the text inert.</summary>
    public System.Windows.Input.ICommand? LinkCommand { get; set; }

    public TextWidgetViewModel(string? colour)
    {
        _colour = colour;
        _foreground = Resolve(colour);
    }

    // Falls back to the scheme's body text rather than a hard-coded light grey, so a plugin
    // that sets no colour reads correctly in the Light scheme too.
    private static Avalonia.Media.IBrush Resolve(string? colour) =>
        new Avalonia.Media.Immutable.ImmutableSolidColorBrush(   // immutable: built off the UI thread
            HudColor.Resolve(colour) ?? Services.ThemeService.Current.Text);

    /// <summary>Always assigns a FRESH brush instance, even when the colour is an unchanged
    /// hex literal: StyledTextView drops its parse cache on any Foreground change, and the
    /// re-parse is what re-resolves the markup's own theme tokens against the new scheme.</summary>
    public void ReTheme() => Foreground = Resolve(_colour);

    private string _text = "";
    public string Text { get => _text; set => SetField(ref _text, value); }
}

/// <summary>A dynamic list of labelled "fill × quality" bars. <see cref="Rows"/> is a
/// newline-separated string; each line is <c>label \t caption \t value \t max \t refined</c>.
/// Rendered by <c>BarListView</c>.</summary>
public sealed class BarListWidgetViewModel : ViewModelBase
{
    private string _rows = "";
    public string Rows { get => _rows; set => SetField(ref _rows, value); }
}

/// <summary>
/// The <c>list</c> and <c>table</c> widgets: <see cref="Rows"/> is newline-separated, each line
/// split into cells by <see cref="Separator"/>. Rendered by <c>Controls.DataTableView</c>.
///
/// <para>Unlike every other widget, the number of rows shown here follows the bound state value
/// rather than the panel spec — which is the point. The widget <i>set</i> is still fixed at
/// build time; what varies is the content of this one widget.</para>
/// </summary>
public sealed class TableWidgetViewModel : ViewModelBase, IReThemable
{
    private readonly string? _colour;

    private Avalonia.Media.IBrush? _colorBrush;
    public Avalonia.Media.IBrush? ColorBrush
    {
        get => _colorBrush;
        private set => SetField(ref _colorBrush, value);
    }
    public string Separator { get; }
    public string[]? Columns { get; }
    public string? Align { get; }
    public bool DimTrailing { get; }

    public TableWidgetViewModel(string? colour, string? separator, string[]? columns,
                                string? align, bool dimTrailing)
    {
        _colour = colour;
        _colorBrush = HudColor.Brush(colour);
        Separator = string.IsNullOrEmpty(separator) ? "\t" : separator;
        Columns = columns is { Length: > 0 } ? columns : null;
        Align = align;
        DimTrailing = dimTrailing;
    }

    public void ReTheme() => ColorBrush = HudColor.Brush(_colour);

    private string _rows = "";
    public string Rows { get => _rows; set => SetField(ref _rows, value); }

    /// <summary>Set when the widget declared <c>onRowClick</c> (API 1.15); null keeps the
    /// table inert exactly as before the feature existed.</summary>
    public System.Windows.Input.ICommand? RowCommand { get; set; }

    /// <summary>Set when the widget declared <c>onRowMenu</c> (API 1.18) — fired by a row's
    /// right-click through the choice path; the callback's returned menu comes back through
    /// <see cref="PendingMenu"/>.</summary>
    public System.Windows.Input.ICommand? RowContextCommand { get; set; }

    /// <summary>Runs a chosen menu entry's command as if the user typed it.</summary>
    public System.Windows.Input.ICommand? MenuChoice { get; set; }

    private IReadOnlyList<Scrye.Core.Plugins.MenuEntry>? _pendingMenu;
    /// <summary>A fresh list instance per menu, pushed from the invoke round-trip; the view
    /// shows it at the pointer on every non-null change.</summary>
    public IReadOnlyList<Scrye.Core.Plugins.MenuEntry>? PendingMenu
    {
        get => _pendingMenu;
        set => SetField(ref _pendingMenu, value);
    }
}

/// <summary>A grid of coloured cells: newline-separated rows of characters, coloured
/// via the palette (char → colour). Rendered by <c>Controls.ColorGridView</c>.</summary>
public sealed class ColorGridWidgetViewModel : ViewModelBase, IReThemable
{
    private readonly IReadOnlyDictionary<string, string>? _paletteSpec;   // original strings, for re-theme

    private Dictionary<char, Avalonia.Media.Color> _palette = new();
    public Dictionary<char, Avalonia.Media.Color> Palette
    {
        get => _palette;
        private set => SetField(ref _palette, value);
    }

    /// <summary>Set when the colorgrid is clickable — bound to ColorGridView.CellCommand.</summary>
    public System.Windows.Input.ICommand? CellCommand { get; set; }

    /// <summary>Set when the colorgrid has an onHover callback (API 1.6) — bound to
    /// ColorGridView.HoverCommand. Fired per cell-change, and with (-1,-1,'\0') on exit.</summary>
    public System.Windows.Input.ICommand? HoverCommand { get; set; }

    /// <summary>Set when the colorgrid has an onRightClick callback (API 1.9) — bound to
    /// ColorGridView.ContextCommand. Right-click fires this INSTEAD of CellCommand.</summary>
    public System.Windows.Input.ICommand? ContextCommand { get; set; }

    /// <summary>Runs a chosen menu entry's command as if the user typed it (API 1.18).</summary>
    public System.Windows.Input.ICommand? MenuChoice { get; set; }

    /// <summary>Set when the colorgrid has an onDrag callback (API 1.25) — bound to
    /// ColorGridView.DragCommand. Fired with (dcol, drow) per whole tile dragged.</summary>
    public System.Windows.Input.ICommand? DragCommand { get; set; }

    /// <summary>Set when the colorgrid has an onWheel callback (API 1.25) — bound to
    /// ColorGridView.WheelCommand. Fired per notch with (col, row, '+'|'-').</summary>
    public System.Windows.Input.ICommand? WheelCommand { get; set; }

    private IReadOnlyList<Scrye.Core.Plugins.MenuEntry>? _pendingMenu;
    /// <summary>The onRightClick callback's returned menu (API 1.18), pushed from the invoke
    /// round-trip as a fresh list instance; the view shows it at the pointer on every
    /// non-null change.</summary>
    public IReadOnlyList<Scrye.Core.Plugins.MenuEntry>? PendingMenu
    {
        get => _pendingMenu;
        set => SetField(ref _pendingMenu, value);
    }

    /// <summary>Characters drawn as a letter on top of their tile; see WidgetSpec.Labels.</summary>
    public string LabelChars { get; }

    /// <summary>Weave mode (API 1.7) — even cells tiles, odd cells thin connector lines;
    /// see WidgetSpec.Weave. Bound to ColorGridView.Weave.</summary>
    public bool Weave { get; }

    /// <summary>The spec's style: "rooms" (API 1.27) draws a weave grid as a map; see
    /// WidgetSpec.Style. Bound to ColorGridView.Look.</summary>
    public string? Look { get; }

    /// <summary>Micro-icon map (API 1.8) — character to glyph name; see WidgetSpec.Icons.
    /// Bound to ColorGridView.Icons; null when the widget declared none.</summary>
    public Dictionary<char, string>? Icons { get; }

    /// <summary>Image-tile map (API 1.17) — character to an absolute image path the runtime
    /// already resolved and folder-sandboxed; see WidgetSpec.Images. Bound to
    /// ColorGridView.Images; null when the widget declared none.</summary>
    public Dictionary<char, string>? Images { get; }

    /// <summary>Cell-size ceiling (API 1.8) — the compact default 12 unless the spec raised
    /// it; see WidgetSpec.Cell. Bound to ColorGridView.MaxCell.</summary>
    public double MaxCell { get; }

    public ColorGridWidgetViewModel(IReadOnlyDictionary<string, string>? palette, string? labels = null,
        bool weave = false, IReadOnlyDictionary<string, string>? icons = null, double cell = 0,
        IReadOnlyDictionary<string, string>? images = null, string? look = null)
    {
        Look = look;
        MaxCell = cell > 0 ? System.Math.Clamp(cell, 3, 64) : 12;
        _paletteSpec = palette;
        _palette = ResolvePalette(palette);
        LabelChars = labels ?? "";
        Weave = weave;
        if (icons is not null && icons.Count > 0)
        {
            Icons = new Dictionary<char, string>();
            foreach ((string key, string val) in icons)
                if (key.Length >= 1 && !string.IsNullOrWhiteSpace(val))
                    Icons[key[0]] = val.Trim().ToLowerInvariant();
        }
        if (images is not null && images.Count > 0)
        {
            Images = new Dictionary<char, string>();
            foreach ((string key, string val) in images)
                if (key.Length >= 1 && !string.IsNullOrWhiteSpace(val))
                    Images[key[0]] = val;   // paths verbatim: the runtime resolved them
        }
    }

    private string _gridText = "";
    public string GridText { get => _gridText; set => SetField(ref _gridText, value); }

    private static Dictionary<char, Avalonia.Media.Color> ResolvePalette(
        IReadOnlyDictionary<string, string>? palette)
    {
        var resolved = new Dictionary<char, Avalonia.Media.Color>();
        if (palette is not null)
            foreach ((string key, string val) in palette)
                if (key.Length >= 1 && HudColor.Resolve(val) is { } c)
                    resolved[key[0]] = c;
        return resolved;
    }

    /// <summary>A NEW dictionary instance on purpose: ColorGridView clears its brush, pen,
    /// label and icon-ink caches on a PaletteProperty swap, which is exactly the reset a
    /// scheme change needs.</summary>
    public void ReTheme() => Palette = ResolvePalette(_paletteSpec);
}

/// <summary>
/// A <c>scene3d</c> widget (plugin API 1.24): the bound JSON scene drawn by
/// <c>Controls.Scene3DView</c>, or - while the scene is empty - its 2D stand-in, an ordinary
/// widget view-model (<see cref="StandIn"/>) rendered by the usual templates. The plugin
/// switches between the two by binding a scene or an empty string; nothing is rebuilt.
/// </summary>
public sealed class Scene3DWidgetViewModel : ViewModelBase, IReThemable
{
    private readonly IReadOnlyDictionary<string, string>? _paletteSpec;   // original strings, for re-theme

    /// <summary>The 2D stand-in's view-model, or null when the widget declared none.</summary>
    public object? StandIn { get; }

    /// <summary>The view's height in pixels (WidgetSpec.Height, default 320).</summary>
    public double Height { get; }

    public System.Windows.Input.ICommand? ClickCommand { get; set; }
    public System.Windows.Input.ICommand? HoverCommand { get; set; }
    public System.Windows.Input.ICommand? ContextCommand { get; set; }
    public System.Windows.Input.ICommand? MenuChoice { get; set; }

    private IReadOnlyList<Scrye.Core.Plugins.MenuEntry>? _pendingMenu;
    /// <summary>The right-click callback's returned menu, pushed as a fresh list per menu.</summary>
    public IReadOnlyList<Scrye.Core.Plugins.MenuEntry>? PendingMenu
    {
        get => _pendingMenu;
        set => SetField(ref _pendingMenu, value);
    }

    private Dictionary<char, Avalonia.Media.Color> _palette;
    public Dictionary<char, Avalonia.Media.Color> Palette
    {
        get => _palette;
        private set => SetField(ref _palette, value);
    }

    private Scrye.Core.Plugins.Scene3D _scene = Scrye.Core.Plugins.Scene3D.Empty;
    /// <summary>The parsed scene; <see cref="Scrye.Core.Plugins.Scene3D.Empty"/> while there is none.</summary>
    public Scrye.Core.Plugins.Scene3D Scene
    {
        get => _scene;
        private set
        {
            if (!SetField(ref _scene, value)) return;
            OnPropertyChanged(nameof(Has3D));
            OnPropertyChanged(nameof(Show2D));
        }
    }

    /// <summary>True while there is a scene to draw: the 3D view shows and the stand-in hides.</summary>
    public bool Has3D => !_scene.IsEmpty;
    /// <summary>True while the 2D stand-in is on show (no scene, and there is a stand-in).</summary>
    public bool Show2D => _scene.IsEmpty && StandIn is not null;

    private string _sceneText = "";
    /// <summary>The bound JSON. Parsed once per change; an unchanged string is not re-parsed.</summary>
    public string SceneText
    {
        get => _sceneText;
        set
        {
            value ??= "";
            if (value == _sceneText) return;
            _sceneText = value;
            Scene = Scrye.Core.Plugins.Scene3D.Parse(value);
        }
    }

    /// <summary>The spec's style: "rooms" (API 1.27) draws slabs on floors; bound to
    /// Scene3DView.Look, with the marks that look puts on a slab.</summary>
    public string? Look { get; }
    public string LabelChars { get; }
    public Dictionary<char, string>? Icons { get; }

    public Scene3DWidgetViewModel(IReadOnlyDictionary<string, string>? palette, int height, object? standIn,
        string? look = null, string? labels = null, IReadOnlyDictionary<string, string>? icons = null)
    {
        Look = look;
        LabelChars = labels ?? "";
        if (icons is { Count: > 0 })
        {
            Icons = new Dictionary<char, string>();
            foreach ((string key, string val) in icons)
                if (key.Length >= 1 && !string.IsNullOrWhiteSpace(val))
                    Icons[key[0]] = val.Trim().ToLowerInvariant();
        }
        _paletteSpec = palette;
        _palette = ResolvePalette(palette);
        Height = height > 0 ? System.Math.Clamp(height, 80, 2000) : 320;
        StandIn = standIn;
    }

    private static Dictionary<char, Avalonia.Media.Color> ResolvePalette(
        IReadOnlyDictionary<string, string>? palette)
    {
        var resolved = new Dictionary<char, Avalonia.Media.Color>();
        if (palette is not null)
            foreach ((string key, string val) in palette)
                if (key.Length >= 1 && HudColor.Resolve(val) is { } c)
                    resolved[key[0]] = c;
        return resolved;
    }

    /// <summary>A new palette instance (the view drops its brush caches on the swap), and the
    /// stand-in re-themes with it.</summary>
    public void ReTheme()
    {
        Palette = ResolvePalette(_paletteSpec);
        (StandIn as IReThemable)?.ReTheme();
    }
}

/// <summary>A progress bar widget bound to a current value and a maximum. An optional
/// "#RRGGBB" colour overrides the theme accent for the bar fill.</summary>
public sealed class ProgressWidgetViewModel : ViewModelBase, IReThemable
{
    public string Label { get; }
    private readonly string? _colour;

    private Avalonia.Media.IBrush? _colorBrush;
    public Avalonia.Media.IBrush? ColorBrush
    {
        get => _colorBrush;
        private set { if (SetField(ref _colorBrush, value)) OnPropertyChanged(nameof(HasColor)); }
    }
    public bool HasColor => ColorBrush is not null;

    public ProgressWidgetViewModel(string label, string? colorHex = null)
    {
        Label = label;
        _colour = colorHex;
        _colorBrush = HudColor.Brush(colorHex);
    }

    public void ReTheme() => ColorBrush = HudColor.Brush(_colour);

    private double _value;
    public double Value
    {
        get => _value;
        set { if (SetField(ref _value, value)) Changed(); }
    }

    private double _maximum = 100;
    public double Maximum
    {
        get => _maximum;
        set { if (SetField(ref _maximum, value)) Changed(); }
    }

    public string Caption => $"{_value:0}/{_maximum:0}";

    // ---- what the BAR is given, as opposed to what the numbers say -------------
    //
    // A value ABOVE the maximum is a normal state on 3Scapes, not a glitch: a wiz boost puts
    // you over your ceiling and it drains back down as you spend it. So 315/45 is a real
    // reading and the caption has to show it.
    //
    // The control must not be handed it, though. ProgressBar coerces Value into its range and
    // its Value property binds two-way by default, so an out-of-range value would be clamped
    // and written straight back into this view model -- the caption would then read 45/45 and
    // the boost would vanish from a display whose whole job is to show it. Binding the bar to
    // its own clamped properties keeps the control in range and the numbers true.

    /// <summary>The maximum the bar is drawn against. A real maximum of zero is a legitimate
    /// reading -- a character with no morgue coffin reports 0/0 -- so the caption keeps it and
    /// only the bar substitutes a divisor it can use.</summary>
    public double BarMaximum => _maximum > 0 ? _maximum : 1;

    /// <summary>The value the bar is drawn with: clamped, so a boost fills it rather than
    /// overflowing it.</summary>
    public double BarValue => Math.Clamp(_value, 0, BarMaximum);

    private void Changed()
    {
        OnPropertyChanged(nameof(Caption));
        OnPropertyChanged(nameof(BarValue));
        OnPropertyChanged(nameof(BarMaximum));
    }
}

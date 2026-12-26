using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.IO;
using Avalonia.Controls;
using Avalonia.Input.Platform;   // Avalonia 12: SetTextAsync is an extension method (ClipboardExtensions)
using Avalonia.Threading;
using Scrye.App.Companion;
using Scrye.Companion.Protocol;
using Scrye.Companion.Server.Hub;
using Scrye.Core.Automation;
using Scrye.Core.Logging;
using Scrye.Core.Model;
using Scrye.Core.Plugins;
using Scrye.Core.Profiles;
using Scrye.Core.Session;
using Scrye.Core.Text;
using Scrye.Scripting;
using Scrye.Scripting.Plugins;

namespace Scrye.App.ViewModels;

/// <summary>
/// Wraps a live <see cref="MudSession"/> for one world tab. Engine lines land on
/// the session loop (background); we enqueue them and drain to the
/// <see cref="ScrollbackBuffer"/> on a UI-thread timer, so the renderer sees at
/// most one update per frame instead of one per line (firehose-safe). The same
/// timer drains the <see cref="Debugger"/>'s event queue.
/// </summary>
public sealed class WorldViewModel : ViewModelBase, IAsyncDisposable
{
    private static readonly Rgb EchoColour = new(0x60, 0xC0, 0xF0);   // cyan-ish for local echo
    private static readonly Rgb SystemColour = new(0xF0, 0xC0, 0x40); // amber for system notices
    private static readonly Rgb RelayColour  = new(0xC0, 0x90, 0xE0); // violet for another world's chat
    private static readonly Rgb PluginColour = new(0x90, 0xE0, 0x90); // green for plugin output

    private readonly MudSession _session;
    private readonly LuaScriptHost _scriptHost;
    private readonly PluginManager _plugins;
    private readonly CommandHistory _history = new();
    private readonly CompletionEngine _completion = new();
    private bool _logging;
    private readonly ConcurrentQueue<Line> _pending = new();
    private readonly ConcurrentQueue<(string Pane, Line Line)> _pendingRouted = new();
    private readonly DispatcherTimer _flushTimer;
    private readonly List<Line> _drainBuffer = new(256);

    public string Title { get; }

    /// <summary>Which profile chain (mud/account/character) this tab was resolved from,
    /// so layer edits can be re-resolved and live-applied. Null for quick-connect tabs.</summary>
    public ProfileRef? Ref { get; init; }

    private string? _sessionId;

    /// <summary>Stable identity for the companion protocol. Derived from <see cref="Ref"/>
    /// so it survives reconnects and desktop restarts; quick-connect tabs (no profile) get a
    /// random ephemeral id instead.
    ///
    /// <para>Computed lazily rather than in the constructor because <see cref="Ref"/> is an
    /// <c>init</c> property — it is not assigned until the object initializer has run.</para></summary>
    public string SessionId => _sessionId ??= Ref is { } r
        ? CompanionSessionId.FromProfile(r.Mud, r.Account, r.Character)
        : CompanionSessionId.NewEphemeral();

    /// <summary>The companion fan-out point, or null when the server is not running.
    /// Set by <c>MainWindowViewModel</c> when the server starts.</summary>
    public CompanionHub? Companion { get; set; }

    /// <summary>Web Push fan-out, or null when the companion server is not running.
    /// Set alongside <see cref="Companion"/>.</summary>
    public Scrye.Companion.Server.Push.PushNotifier? Notifier { get; set; }

    /// <summary>The session's shared state tree. Owned by the session loop — read it from
    /// another thread only through a snapshot.</summary>
    public Scrye.Core.State.StateStore GameState => _session.GameState;

    public ScrollbackBuffer Scrollback { get; } = new();
    public RelayCommand SubmitCommand { get; }

    /// <summary>Output-pane font, resolved from the profile cascade (global default,
    /// per-world override). Falls back to the terminal monospace stack.</summary>
    public Avalonia.Media.FontFamily OutputFontFamily { get; private set; } =
        new("Cascadia Mono, Consolas, Menlo, monospace");
    public double OutputFontSize { get; private set; } = 14d;

    /// <summary>The trigger debugger / event timeline for this world's session.</summary>
    public DebuggerViewModel Debugger { get; }

    /// <summary>Replay transport: load/step recordings and re-run them against the current triggers.</summary>
    public ReplayViewModel Replay { get; }

    /// <summary>Declarative HUD panels contributed by plugins (Foundation D).</summary>
    public HudViewModel Hud { get; }

    /// <summary>Running-sequence status strip (Foundation E command sequences).</summary>
    public SequenceViewModel Sequence { get; }

    /// <summary>Find-in-scrollback bar (Ctrl+F): searches this world's output.</summary>
    public FindViewModel Find { get; }

    /// <summary>All capture panes regardless of zone (top tabs, bottom tabs, right tabs,
    /// floating windows). Auto-created on first routed line or restored from the saved layout.</summary>
    private readonly List<CapturePaneViewModel> _allPanes = new();
    private readonly Dictionary<CapturePaneViewModel, Window> _floatWindows = new();
    private bool _restoringLayout;   // suppress saves while applying a loaded layout

    public System.Collections.ObjectModel.ObservableCollection<CapturePaneViewModel> BottomPanes { get; } = new();
    public System.Collections.ObjectModel.ObservableCollection<CapturePaneViewModel> RightPanes { get; } = new();
    /// <summary>Panes docked ABOVE the output (Joakim, 2 Nov 2026: the Chats pane at the top).</summary>
    public System.Collections.ObjectModel.ObservableCollection<CapturePaneViewModel> TopPanes { get; } = new();

    private CapturePaneViewModel? _selectedBottomPane;
    public CapturePaneViewModel? SelectedBottomPane
    {
        get => _selectedBottomPane;
        set
        {
            if (SetField(ref _selectedBottomPane, value) && value is not null)
                value.Unread = 0;   // viewing the tab clears its badge
        }
    }

    private CapturePaneViewModel? _selectedTopPane;
    public CapturePaneViewModel? SelectedTopPane
    {
        get => _selectedTopPane;
        set
        {
            if (SetField(ref _selectedTopPane, value) && value is not null)
                value.Unread = 0;
        }
    }

    private CapturePaneViewModel? _selectedRightPane;
    public CapturePaneViewModel? SelectedRightPane
    {
        get => _selectedRightPane;
        set
        {
            if (SetField(ref _selectedRightPane, value) && value is not null)
                value.Unread = 0;
        }
    }

    /// <summary>The Panes menu's rows: optional panes the loaded plugins offer (a Tells pane,
    /// a Party pane), each with an on/off button. See <see cref="PaneOption"/>.</summary>
    public System.Collections.ObjectModel.ObservableCollection<PaneOption> PaneOptions { get; } = new();
    public bool HasPaneOptions => PaneOptions.Count > 0;
    public bool NoPaneOptions => PaneOptions.Count == 0;

    /// <summary>Re-read every <c>plugin.&lt;id&gt;.panes</c> value. Runs ON the session loop (the
    /// state store is single-threaded there); the rows are applied on the UI thread.</summary>
    private void RefreshPaneOptions()
    {
        var rows = new List<(string Label, string Detail, bool On, string Command)>();
        foreach (var kv in _session.GameState.Snapshot())
        {
            const string prefix = "plugin.";
            const string suffix = ".panes";
            if (!kv.Key.StartsWith(prefix, StringComparison.Ordinal) ||
                !kv.Key.EndsWith(suffix, StringComparison.Ordinal)) continue;
            string id = kv.Key[prefix.Length..^suffix.Length];
            if (id.Length == 0 || id.Contains('.')) continue;       // exactly plugin.<id>.panes
            foreach (string raw in kv.Value.Text.Split('\n'))
            {
                if (string.IsNullOrWhiteSpace(raw)) continue;
                string[] f = raw.Split('\t');
                string label = f[0].Trim();
                string detail = f.Length > 1 ? f[1].Trim() : "";
                string state = f.Length > 2 ? f[2].Trim() : "";
                string command = f.Length > 3 ? f[3].Trim() : "";
                bool on = state.Equals("on", StringComparison.OrdinalIgnoreCase);
                bool off = state.Equals("off", StringComparison.OrdinalIgnoreCase);
                if (label.Length == 0 || command.Length == 0 || !(on || off)) continue;
                rows.Add((label, detail, on, command));
            }
        }
        Dispatcher.UIThread.Post(() =>
        {
            PaneOptions.Clear();
            foreach ((string label, string detail, bool on, string command) in rows)
                PaneOptions.Add(new PaneOption(label, detail, on, new RelayCommand(
                    // run the way a panel link runs: the plugin's own alias takes it
                    () => HandleCommandLink(command, prompt: false, IdleSource.PanelLink))));
            OnPropertyChanged(nameof(HasPaneOptions));
            OnPropertyChanged(nameof(NoPaneOptions));
        });
    }

    private bool _showPanes;
    /// <summary>The "Panes" toggle: shows or hides the pane zones above and below the output.
    /// Auto-opens when the first pane docks there and closes when the last one leaves; each
    /// zone's row collapses when it is hidden (<see cref="UpdateZones"/>).</summary>
    public bool ShowPanes
    {
        get => _showPanes;
        set
        {
            if (SetField(ref _showPanes, value)) { UpdateZones(); OnPropertyChanged(nameof(ShowNotes)); }
        }
    }

    // ---- the Notes pane ----------------------------------------------------------------

    private NotesViewModel? _notes;              // made the first time it is needed
    private CapturePaneViewModel? _notesPane;    // null while closed
    private PaneDock _notesDock = PaneDock.Bottom;

    private NotesViewModel Notes => _notes ??= new NotesViewModel(
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Scrye", "notes"),
        _session.Profile.Host.Trim(), _session.Profile.DataName, SendLines, AppendSystem);

    /// <summary>The "Notes" toggle (and <c>.notes</c>): the pane is open and in sight.</summary>
    public bool ShowNotes
    {
        get => _notesPane is { } p && (p.Dock is PaneDock.Right or PaneDock.Floating || _showPanes);
        set
        {
            if (value == ShowNotes) return;
            if (!value) ClosePane(_notesPane!);
            else if (_notesPane is not null) ShowPanes = true;      // it was only hidden with the rest
            else
            {
                OpenNotes(_notesDock);
                SaveLayout();
            }
            if (value) _notesPane!.OpenRequested?.Invoke(_notesPane);
        }
    }

    private void OpenNotes(PaneDock dock)
    {
        Notes.Refresh();
        _notesPane = CreatePane("Notes", dock, Notes);
    }

    /// <summary>The window came to the front: the files may have been edited meanwhile.</summary>
    public void RefreshNotes() => _notes?.Refresh();

    private void HandleNoteCommand(string text, bool shared)
    {
        if (text.Length == 0)
        {
            AppendSystem("usage: .note <text> adds a line to this character's notes, .noteall <text> to the ones "
                         + "every character on this MUD sees; .notes opens and closes the pane");
            return;
        }
        AddNote(text, shared);
    }

    private Controls.NoteTarget? _noteTarget;
    /// <summary>"Add to notes" in the right-click menu of the output and the panes.</summary>
    public Controls.NoteTarget NoteTarget => _noteTarget ??= new(_session.Profile.DataName, AddNote);

    private void AddNote(string text, bool shared)
    {
        IReadOnlyList<string> lines = PasteText.Lines(text);
        if (lines.Count == 0) return;
        NotesPageViewModel page = shared ? Notes.Shared : Notes.Pages[0];
        page.File.Append(string.Join(Environment.NewLine, lines));
        AppendSystem(lines.Count == 1 ? $"noted ({page.Name})" : $"noted {lines.Count} lines ({page.Name})");
    }

    private bool _bottomZoneVisible;
    /// <summary>The bottom zone: shown with the toggle while it holds a pane - or while no
    /// zone does, so the toggle on its own still opens the (empty) pane area as it always did.</summary>
    public bool BottomZoneVisible
    {
        get => _bottomZoneVisible;
        private set
        {
            // the row is sized only when the zone appears or goes, so a height dragged with
            // the splitter survives a pane moving in or out while the zone stays shown
            if (SetField(ref _bottomZoneVisible, value))
                PanesRowHeight = value ? new GridLength(190) : new GridLength(0);
        }
    }

    private bool _topZoneVisible;
    /// <summary>The top zone: shown with the toggle while a pane is docked there.</summary>
    public bool TopZoneVisible
    {
        get => _topZoneVisible;
        private set
        {
            if (SetField(ref _topZoneVisible, value))
                TopPanesRowHeight = value ? new GridLength(190) : new GridLength(0);
        }
    }

    private void UpdateZones()
    {
        BottomZoneVisible = _showPanes && (BottomPanes.Count > 0 || TopPanes.Count == 0);
        TopZoneVisible = _showPanes && TopPanes.Count > 0;
    }

    private GridLength _panesRowHeight = new(0);
    public GridLength PanesRowHeight { get => _panesRowHeight; set => SetField(ref _panesRowHeight, value); }

    private GridLength _topPanesRowHeight = new(0);
    public GridLength TopPanesRowHeight { get => _topPanesRowHeight; set => SetField(ref _topPanesRowHeight, value); }

    private bool _rightVisible;
    /// <summary>Right pane-zone visibility (auto: shown while any pane is docked right).</summary>
    public bool RightVisible
    {
        get => _rightVisible;
        private set
        {
            if (SetField(ref _rightVisible, value))
                RightPanesColWidth = value ? new GridLength(300) : new GridLength(0);
        }
    }

    private GridLength _rightPanesColWidth = new(0);
    public GridLength RightPanesColWidth { get => _rightPanesColWidth; set => SetField(ref _rightPanesColWidth, value); }

    // ---- pane creation / placement / persistence -------------------------------

    private CapturePaneViewModel CreatePane(string name, PaneDock dock, NotesViewModel? notes = null)
    {
        var pane = new CapturePaneViewModel(name, OutputFontFamily, OutputFontSize)
        {
            Notes = notes,
            NoteTarget = NoteTarget,
            ShowTimestamps = ShowTimestamps,
            MoveRequested = MovePane,
            CloseRequested = ClosePane,
            LinkClicked = (command, prompt) => HandleCommandLink(command, prompt),
            IsOpen = p => p.Dock == PaneDock.Floating || ReferenceEquals(p, SelectedBottomPane)
                          || ReferenceEquals(p, SelectedRightPane) || ReferenceEquals(p, SelectedTopPane),
            OpenRequested = p =>
            {
                if (p.Dock == PaneDock.Right) SelectedRightPane = p;
                else if (p.Dock == PaneDock.Top) SelectedTopPane = p;
                else if (p.Dock == PaneDock.Bottom) SelectedBottomPane = p;
            },
        };
        LinkPanePanels(pane);
        _allPanes.Add(pane);
        PlacePane(pane, dock);
        return pane;
    }

    /// <summary>Give a pane the panels plugins docked into it (addPanel pane = "...", API 1.28).
    /// Run when a pane is made and when those panels come or go. While no pane of that name is
    /// open the panel is simply not drawn; it comes with the pane.</summary>
    private void LinkPanePanels(CapturePaneViewModel pane)
    {
        if (Hud is null || pane.IsNotes) return;
        var mine = new List<HudPanelViewModel>();
        foreach (HudPanelViewModel p in Hud.PanePanels)
            if (string.Equals(p.PaneName, pane.Name, StringComparison.OrdinalIgnoreCase)) mine.Add(p);
        if (System.Linq.Enumerable.SequenceEqual(mine, pane.SettingsPanels)) { pane.RaiseSettingsChanged(); return; }
        pane.SettingsPanels.Clear();
        foreach (HudPanelViewModel p in mine) pane.SettingsPanels.Add(p);
    }

    /// <summary>Move a pane into a zone: detach it everywhere, then attach to the target.
    /// Closing a floating pane's window re-docks it where it was docked before it floated.</summary>
    private void PlacePane(CapturePaneViewModel pane, PaneDock dock)
    {
        BottomPanes.Remove(pane);
        RightPanes.Remove(pane);
        TopPanes.Remove(pane);
        if (_floatWindows.Remove(pane, out Window? open)) open.Close();   // removed first: Closed won't re-dock
        if (ReferenceEquals(SelectedBottomPane, pane)) SelectedBottomPane = BottomPanes.Count > 0 ? BottomPanes[0] : null;
        if (ReferenceEquals(SelectedRightPane, pane)) SelectedRightPane = RightPanes.Count > 0 ? RightPanes[0] : null;
        if (ReferenceEquals(SelectedTopPane, pane)) SelectedTopPane = TopPanes.Count > 0 ? TopPanes[0] : null;

        pane.Dock = dock;
        if (dock != PaneDock.Floating) pane.LastDocked = dock;
        switch (dock)
        {
            case PaneDock.Bottom:
                BottomPanes.Add(pane);
                SelectedBottomPane ??= pane;
                if (!ShowPanes) ShowPanes = true;
                break;
            case PaneDock.Right:
                RightPanes.Add(pane);
                SelectedRightPane ??= pane;
                break;
            case PaneDock.Top:
                TopPanes.Add(pane);
                SelectedTopPane ??= pane;
                if (!ShowPanes) ShowPanes = true;
                break;
            case PaneDock.Floating:
                OpenFloatWindow(pane);
                break;
        }
        if (BottomPanes.Count == 0 && TopPanes.Count == 0 && ShowPanes) ShowPanes = false;
        RightVisible = RightPanes.Count > 0;
        UpdateZones();
        if (pane.IsNotes) { _notesDock = dock; OnPropertyChanged(nameof(ShowNotes)); }
    }

    private void MovePane(CapturePaneViewModel pane, PaneDock dock)
    {
        if (pane.Dock == dock && dock != PaneDock.Floating) return;
        PlacePane(pane, dock);
        SaveLayout();
    }

    private void ClosePane(CapturePaneViewModel pane)
    {
        if (!pane.IsNotes) _closedPanes.Add(pane.Name);      // so a declaring plugin does not re-create it next start
        BottomPanes.Remove(pane);
        RightPanes.Remove(pane);
        TopPanes.Remove(pane);
        if (_floatWindows.Remove(pane, out Window? open)) open.Close();
        if (ReferenceEquals(SelectedBottomPane, pane)) SelectedBottomPane = BottomPanes.Count > 0 ? BottomPanes[0] : null;
        if (ReferenceEquals(SelectedRightPane, pane)) SelectedRightPane = RightPanes.Count > 0 ? RightPanes[0] : null;
        if (ReferenceEquals(SelectedTopPane, pane)) SelectedTopPane = TopPanes.Count > 0 ? TopPanes[0] : null;
        _allPanes.Remove(pane);
        if (BottomPanes.Count == 0 && TopPanes.Count == 0 && ShowPanes) ShowPanes = false;
        RightVisible = RightPanes.Count > 0;
        UpdateZones();
        if (pane.IsNotes)
        {
            _notesPane = null;
            _notes?.Save();
            OnPropertyChanged(nameof(ShowNotes));
        }
        SaveLayout();
    }

    private void OpenFloatWindow(CapturePaneViewModel pane)
    {
        var view = new Views.CapturePaneView { DataContext = pane };
        var win = new Window
        {
            Title = $"{Title} — {pane.Name}",
            Width = 560,
            Height = 400,
            Content = view,
            Background = Avalonia.Media.Brushes.Black,
            Icon = new WindowIcon(Avalonia.Platform.AssetLoader.Open(new Uri("avares://Scrye.App/Assets/scrye.ico"))),
        };
        _floatWindows[pane] = win;
        win.Closed += (_, _) =>
        {
            // Detach the output views from the pane's buffer: they subscribe to it, and the
            // buffer outlives this window, so leaving them bound would keep them alive.
            view.DataContext = null;
            // user closed the window: bring the pane home to the zone it floated from
            if (_floatWindows.Remove(pane) && _allPanes.Contains(pane))
            {
                PlacePane(pane, pane.LastDocked);
                SaveLayout();
            }
        };
        win.Show();
        pane.Unread = 0;   // it's visible now
    }

    private void SaveLayout()
    {
        if (_restoringLayout) return;
        var layout = new Services.WorldLayout {
            ShowTimestamps = ShowTimestamps, KeepHistory = _keepHistory,
            NotesOpen = _notesPane is not null, NotesDock = _notesDock.ToString(),
        };
        layout.ClosedPanes.AddRange(_closedPanes);
        foreach (CapturePaneViewModel p in _allPanes)
            if (!p.IsNotes) layout.Panes.Add(new Services.PaneLayoutEntry { Name = p.Name, Dock = p.Dock.ToString() });
        // HUD panels: fold the loaded panels into the remembered set, then write the whole set.
        // A panel whose plugin is disabled right now is not in Hud.Panels, and writing only the
        // loaded ones would erase its place for good; keeping the remembered set current also
        // means re-enabling a plugin mid-session puts its panel back where it was last left,
        // not where it was when the session started. The lock: LoadPosition/LoadCollapsed are
        // read from the session loop when a plugin is enabled or reloaded there.
        if (Hud is not null)
            lock (_savedHud)
            {
                foreach (HudPanelViewModel hp in Hud.Panels)
                {
                    if (!double.IsNaN(hp.X) && !double.IsNaN(hp.Y))
                        _savedHud[hp.Key] = (hp.X, hp.Y,
                            double.IsNaN(hp.UserWidth) ? 0 : hp.UserWidth,
                            double.IsNaN(hp.UserHeight) ? 0 : hp.UserHeight);
                    else _savedHud.Remove(hp.Key);   // loaded but never placed: as before, nothing to keep
                    if (hp.IsCollapsed) _savedCollapsed.Add(hp.Key);
                    else _savedCollapsed.Remove(hp.Key);
                }
                foreach (KeyValuePair<string, (double X, double Y, double W, double H)> kv in _savedHud)
                    layout.HudPanels.Add(new Services.HudPanelLayout
                    {
                        Name = kv.Key, X = kv.Value.X, Y = kv.Value.Y, W = kv.Value.W, H = kv.Value.H,
                    });
                // Collapsed panels go in their own list: a panel can be rolled up before it has
                // ever been dragged, and the entries above are only written once it has a position.
                layout.CollapsedHudPanels.AddRange(_savedCollapsed);
            }
        // Books keep every page, loaded or not, so a disabled plugin's page goes back into its
        // book when it is turned on again. NaN (not placed / auto size) is written as 0:
        // System.Text.Json refuses NaN.
        if (Hud is not null)
            foreach (HudBookViewModel b in Hud.Books)
                layout.HudBooks.Add(new Services.HudBookLayout
                {
                    Id = b.Id, Pages = new System.Collections.Generic.List<string>(b.PageKeys), Front = b.FrontKey,
                    X = double.IsNaN(b.X) ? 0 : b.X, Y = double.IsNaN(b.Y) ? 0 : b.Y,
                    W = double.IsNaN(b.W) ? 0 : b.W, H = double.IsNaN(b.H) ? 0 : b.H,
                    Collapsed = b.Collapsed,
                });
        Services.PaneLayoutStore.Save(_session.Profile.StorageName, layout);
    }

    /// <summary>HUD panel places and roll-ups, by panel key: seeded from the saved layout,
    /// updated on every save, and written whole — including panels not loaded right now.
    /// Guarded by locking <see cref="_savedHud"/> (read from the loop, written on the UI).</summary>
    private readonly Dictionary<string, (double X, double Y, double W, double H)> _savedHud = new(StringComparer.Ordinal);
    private readonly HashSet<string> _savedCollapsed = new(StringComparer.Ordinal);

    /// <summary>Recreate the saved pane setup (docks + timestamp toggle) for this world.
    /// Takes the layout the constructor already read, rather than reading the file twice.</summary>
    private void RestoreLayout(Services.WorldLayout? layout)
    {
        if (layout is null) return;
        _restoringLayout = true;
        try
        {
            ShowTimestamps = layout.ShowTimestamps;
            _keepHistory = layout.KeepHistory;
            foreach (string closed in layout.ClosedPanes) _closedPanes.Add(closed);
            foreach (Services.PaneLayoutEntry entry in layout.Panes)
            {
                if (string.IsNullOrWhiteSpace(entry.Name)) continue;
                if (FindPane(entry.Name) is not null) continue;
                PaneDock dock = Enum.TryParse(entry.Dock, out PaneDock d) ? d : PaneDock.Bottom;
                CreatePane(entry.Name, dock);
            }
            if (Enum.TryParse(layout.NotesDock, out PaneDock nd)) _notesDock = nd;
            if (layout.NotesOpen) OpenNotes(_notesDock);
        }
        finally { _restoringLayout = false; }
    }

    /// <summary>Names the user closed by hand; see <c>WorldLayout.ClosedPanes</c>.</summary>
    private readonly HashSet<string> _closedPanes = new(StringComparer.OrdinalIgnoreCase);

    /// <summary>Create any capture pane a loaded plugin declares in its manifest, so the pane
    /// is there as soon as the plugin is enabled rather than the first time something is
    /// routed into it. Re-run after enable/reload/rescan, and idempotent.
    ///
    /// <para>Skips a pane the user closed by hand — that choice outlives a restart. A line
    /// actually routed to it still recreates it through the normal path, which is right: at
    /// that point there is something in it to read.</para></summary>
    private void EnsureDeclaredPanes()
    {
        bool made = false;
        foreach (PluginInfo p in _plugins.ListPlugins())
        {
            if (!p.Loaded || p.Panes is null) continue;
            foreach (string name in p.Panes)
            {
                if (string.IsNullOrWhiteSpace(name)) continue;
                string pane = name.Trim();
                if (_closedPanes.Contains(pane) || FindPane(pane) is not null) continue;
                CreatePane(pane, PaneDock.Bottom);      // docking bottom also opens the zone
                made = true;
            }
        }
        if (made) SaveLayout();
    }

    private CapturePaneViewModel? FindPane(string name)
    {
        foreach (CapturePaneViewModel p in _allPanes)
            if (!p.IsNotes && string.Equals(p.Name, name, StringComparison.OrdinalIgnoreCase)) return p;
        return null;
    }

    /// <summary>Plugins-manager panel: list / reload / enable-disable this world's plugins.</summary>
    public PluginsViewModel Plugins { get; }

    /// <summary>Game-state inspector: live filterable view of the StateStore (idea #9).</summary>
    public StateViewModel StateInspector { get; }

    /// <summary>Companion panel: start/stop the phone server, show how to reach it, and list
    /// what can notify. Named <c>CompanionPanel</c> rather than <c>Companion</c> because that
    /// name is already the protocol fan-out hub on this class.</summary>
    public CompanionViewModel CompanionPanel { get; }

    private string _input = "";
    public string Input { get => _input; set => SetField(ref _input, value); }

    // ---- multi-session tab state ----------------------------------------------

    /// <summary>Set by the main window when this becomes the visible tab; clears the badge.</summary>
    private bool _isActive;
    public bool IsActive
    {
        get => _isActive;
        set
        {
            if (SetField(ref _isActive, value) && value) Unread = 0;
        }
    }

    private int _unread;
    /// <summary>Lines that arrived while another tab was active (the tab-header badge).</summary>
    public int Unread
    {
        get => _unread;
        private set
        {
            if (SetField(ref _unread, value))
            {
                OnPropertyChanged(nameof(HasUnread));
                OnPropertyChanged(nameof(UnreadText));
            }
        }
    }
    public bool HasUnread => _unread > 0;
    public string UnreadText => _unread > 99 ? "99+" : _unread.ToString();

    private ConnectionState _connState = ConnectionState.Disconnected;
    /// <summary>Connection state mirrored onto the UI thread (drives the tab's status dot).</summary>
    public ConnectionState ConnState
    {
        get => _connState;
        private set
        {
            _stateReported = true;
            if (SetField(ref _connState, value))
            {
                OnPropertyChanged(nameof(StatusBrush));
                OnPropertyChanged(nameof(StatusTip));
                OnPropertyChanged(nameof(CanReconnect));
            }
        }
    }

    private static readonly Avalonia.Media.IBrush ConnectedBrush =
        new Avalonia.Media.Immutable.ImmutableSolidColorBrush(Avalonia.Media.Color.FromRgb(0x4C, 0xC3, 0x8A));
    private static readonly Avalonia.Media.IBrush BusyBrush =
        new Avalonia.Media.Immutable.ImmutableSolidColorBrush(Avalonia.Media.Color.FromRgb(0xF0, 0xC0, 0x40));
    private static readonly Avalonia.Media.IBrush DownBrush =
        new Avalonia.Media.Immutable.ImmutableSolidColorBrush(Avalonia.Media.Color.FromRgb(0xE5, 0x48, 0x4D));
    private static readonly Avalonia.Media.IBrush IdleBrush =
        new Avalonia.Media.Immutable.ImmutableSolidColorBrush(Avalonia.Media.Color.FromRgb(0x6E, 0x76, 0x81));

    public Avalonia.Media.IBrush StatusBrush => _connState switch
    {
        ConnectionState.Connected => ConnectedBrush,
        ConnectionState.Connecting or ConnectionState.Disconnecting => BusyBrush,
        ConnectionState.Failed => DownBrush,
        _ => IdleBrush,
    };
    public string StatusTip => $"{Title}: {_connState}";

    private bool _connectStarted;   // ConnectAsync was called (a tab with no host never is)
    private bool _stateReported;    // the connection has said something since
    private bool _reconnecting;

    /// <summary>Not connected and not on the way: dropped, failed, auto-reconnect gave up - or
    /// never started (no host). A connect that was started but has not reported yet is NOT
    /// down: ConnState starts at Disconnected, and reconnecting in that moment replaced the
    /// connection about to be made.</summary>
    public bool IsDown =>
        !_connectStarted
        || (_stateReported && _connState is ConnectionState.Disconnected or ConnectionState.Failed);

    /// <summary>Down, with a host to go back to and no reconnect already under way: the
    /// Reconnect button shows.</summary>
    public bool CanReconnect =>
        _connectStarted && IsDown && !_reconnecting && !string.IsNullOrWhiteSpace(_session.Profile.Host);

    /// <summary>Connect this tab again, keeping its scrollback, panes and plugins: the Reconnect
    /// button, <c>.reconnect</c>, and a double-click on a character whose tab is already open
    /// (which passes the profile as it is NOW, so a host or password fixed since is used).
    /// Before 1.10.7, once auto-reconnect gave up the only way back was closing the tab.</summary>
    public async Task ReconnectAsync(WorldProfile? settings = null)
    {
        if (_reconnecting) { AppendSystem("already reconnecting"); return; }
        if (_connState == ConnectionState.Connecting) { AppendSystem("already connecting"); return; }
        if (string.IsNullOrWhiteSpace(settings?.Host ?? _session.Profile.Host))
        {
            if (settings is not null) _session.UseConnectionSettings(settings);
            AppendSystem("no host set — add one on the MUD layer (Edit the MUD).");
            return;
        }
        _reconnecting = true;
        _connectStarted = true;
        OnPropertyChanged(nameof(CanReconnect));
        try { await _session.ReconnectAsync(settings); }
        catch (Exception ex) { AppendSystem($"reconnect failed: {ex.Message}"); }
        finally
        {
            _reconnecting = false;
            OnPropertyChanged(nameof(CanReconnect));
        }
    }

    public RelayCommand ReconnectCommand { get; }

    /// <summary>Set by the main window: sends a command to every connected world
    /// (input-broadcast). Null when this tab stands alone.</summary>
    public Action<string>? Broadcast { get; set; }

    /// <summary>Set by the main window: raise an app-level toast (title, body).</summary>
    public Action<string, string>? Toast { get; set; }

    private bool _isBroadcast;
    /// <summary>When on, plain input from this tab goes to ALL worlds ("All" toggle).
    /// Client "." and "/" commands stay local.</summary>
    public bool IsBroadcast { get => _isBroadcast; set => SetField(ref _isBroadcast, value); }

    private bool _showTimestamps;
    /// <summary>HH:mm:ss gutter in the output and capture panes (".ts" toggle; persisted).</summary>
    public bool ShowTimestamps
    {
        get => _showTimestamps;
        set
        {
            if (SetField(ref _showTimestamps, value))
            {
                foreach (CapturePaneViewModel p in _allPanes) p.ShowTimestamps = value;
                SaveLayout();
            }
        }
    }

    // ---- text-to-speech (accessibility) ----------------------------------------

    private readonly Services.SpeechService _speech = new();

    /// <summary>Speech is Windows-only (System.Speech); elsewhere the toggle is hidden.</summary>
    public bool TtsSupported => Services.SpeechService.Supported;

    private bool _ttsEnabled;
    /// <summary>Speak incoming lines aloud while this tab is active (".tts" / TTS toggle).</summary>
    public bool TtsEnabled
    {
        get => _ttsEnabled;
        set
        {
            if (SetField(ref _ttsEnabled, value) && !value) _speech.Stop();
        }
    }

    /// <summary>A broadcast command arriving at this world: echo it distinctly and send.</summary>
    public void ReceiveBroadcast(string text)
    {
        EchoTyped("» ", text);
        _session.Submit(text, _broadcastingFromHere ? IdleSource.Keyboard : IdleSource.Broadcast);
    }

    private bool _showDebugger;
    public bool ShowDebugger
    {
        get => _showDebugger;
        set
        {
            if (SetField(ref _showDebugger, value))
            {
                DebuggerColWidth = value ? new GridLength(400) : new GridLength(0);
                Debugger.Visible = value;   // hidden: events are parked raw, no row work per flush
            }
        }
    }

    // Width of the debugger's grid column. Bound two-way in spirit: the GridSplitter
    // overrides it live while dragging; toggling the panel resets it (0 hidden / 400 shown).
    private GridLength _debuggerColWidth = new(0);
    public GridLength DebuggerColWidth { get => _debuggerColWidth; set => SetField(ref _debuggerColWidth, value); }

    /// <summary>Persist a plugin enable/disable to the connected node's profile (set by
    /// MainWindowViewModel for profile worlds; null for quick-connect = session-only).</summary>
    public Action<string, bool>? PersistPluginEnable { get; set; }

    /// <summary>Persist a trigger's Notify flag to the connected node's profile layer. Assigned
    /// by the shell, which owns the profile store; null for a quick-connect world, and the
    /// companion panel greys the tick boxes out when it is.</summary>
    public Action<TriggerDef, bool>? PersistTriggerNotify { get; set; }

    /// <summary>Persist the idle guard's settings (on, limit in seconds, what counts) to the
    /// connected node's profile layer. Null for a quick-connect world: the settings then last
    /// for the session.</summary>
    public Action<bool, int, IdleSource, bool>? PersistIdleGuard { get; set; }

    /// <summary>Persist the anti-idle's settings (on, interval in seconds, away limit in minutes
    /// with 0 for none) to the connected node's profile layer. Null for a quick-connect world.</summary>
    public Action<bool, int, int>? PersistAntiIdle { get; set; }

    /// <summary>Write a parsed MUSHclient import into this world's own profile layer.
    /// Set by the shell, which owns the profile store; null on a quick-connect tab, which has
    /// no layer to write to. Returns false if the save failed (it has already toasted).</summary>
    public Func<Scrye.Core.Automation.MushclientImport, bool>? ImportRules { get; set; }

    public WorldViewModel(WorldProfile profile, IReadOnlyList<string>? enabledPlugins = null)
    {
        Title = profile.Name;
        _session = new MudSession(profile);
        _session.LineReady += line => { _secrets.Observe(line.PlainText); _pending.Enqueue(line); };
        _session.EchoModeChanged += _secrets.ServerEcho;

        // What the GMCP feed has looked like before, one file per MUD (scoped by host like
        // plugin-shared, so every character on the MUD reads one memory):
        // %APPDATA%/Scrye/gmcp-shape/<host>.json. A package or field never seen before is then
        // announced as it arrives, and '.gmcp fields' opens with what changed.
        {
            string scope = string.IsNullOrWhiteSpace(profile.Host) ? profile.Name : profile.Host.Trim().ToLowerInvariant();
            scope = string.Join("_", scope.Split(Path.GetInvalidFileNameChars()));
            string shapeFile = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
                "Scrye", "gmcp-shape", scope + ".json");
            _session.Post(() => _session.GmcpAudit.UseShapeFile(shapeFile));
        }

        // Companion state feed. Fires on the session loop, which is where StateStore lives —
        // publishing is a channel write per subscriber, so nothing crosses back to the UI
        // thread (companion design §4.1). Changed is preferred over Watch: it covers every
        // leaf without a subscription per subtree, and already carries the Removed flag.
        _session.GameState.Changed += change =>
            Companion?.PublishState(StateUpdateMessage.From(SessionId, change));
        _session.StateChanged += s =>
        {
            _pending.Enqueue(Line.FromText($"[{s}]", SystemColour));
            if (s is not ConnectionState.Connected) _secrets.Reset();   // nobody is asking any more
            Dispatcher.UIThread.Post(() =>
            {
                ConnState = s;   // status dot on the UI thread
                if (s is ConnectionState.Disconnected or ConnectionState.Failed) SaveHistory();

                // Keep every device's session picker honest about connect/disconnect.
                Companion?.PublishSessionState(new SessionStateMessage(
                    SessionId, s == ConnectionState.Connected,
                    Ref?.Character ?? Title, Ref?.Mud ?? Title));

                if (s is ConnectionState.Connected or ConnectionState.Disconnected or ConnectionState.Failed)
                    Toast?.Invoke(Title, s switch
                    {
                        ConnectionState.Connected => "connected",
                        ConnectionState.Failed => "connection failed",
                        _ => "disconnected",
                    });
            });
        };

        // trigger notifications + sounds (session loop → UI/audio)
        _session.NotifyRequested += line =>
        {
            Dispatcher.UIThread.Post(() => Toast?.Invoke(Title, line.PlainText));

            // The same event also reaches the phone, as a Web Push if any device opted in
            // (companion design §7.2). No new concept for the user: whatever they already
            // flagged Notify on — a tell, low health, a finished route — now travels.
            // Fire-and-forget, so a slow push service cannot stall the session loop.
            Notifier?.NotifyInBackground(
                Ref?.Character ?? Title, line.PlainText, SessionId, DateTimeOffset.UtcNow);
        };
        _session.SoundRequested += sound => Services.SoundService.Play(sound, Title);
        // the transcript stopped itself on a write error: logging is off, so `.log` starts a
        // new one rather than "stopping" a dead one, and auto-log may start it on reconnect
        _session.LogFailed += () => Dispatcher.UIThread.Post(() => _logging = false);
        _session.MsspReceived += mssp =>
        {
            string name = mssp.TryGetValue("NAME", out var n) ? n : Title;
            string players = mssp.TryGetValue("PLAYERS", out var pc) ? $" - {pc} players online" : "";
            AppendSystem($"server: {name}{players}");
        };

        // scripting: trigger/alias/timer script callbacks run on the session loop
        _scriptHost = new LuaScriptHost(new SessionWorldApi(_session));
        _session.ScriptDispatcher = (fn, wildcards) => _scriptHost.CallFunction(fn, wildcards.ToArray());
        _session.ScriptExecutor = code => _scriptHost.Execute(code);

        // debugger: the event bus fires on the session loop; enqueue there, drain on the UI timer.
        Debugger = new DebuggerViewModel(_session, AppendSystem);
        _session.Events.Emitted += Debugger.Enqueue;

        // replay: analysis re-runs recordings against this session's current rule set.
        // The engine is loop-owned, so the analysis callback is run there.
        Replay = new ReplayViewModel(run => _session.Post(() => run(_session.Automation)), AppendSystem);

        // command sequences: status strip driven by the session; controls route back to it.
        Sequence = new SequenceViewModel(_session.PauseSequence, _session.ResumeSequence,
                                         _session.StopSequence, _session.RunSequence);
        _session.SequenceStatusChanged += Sequence.Update;

        // HUD: plugins add declarative panels during load (below); this owns them.
        // Panel-button clicks are marshalled onto the session loop before hitting plugin Lua.
        // _plugins is assigned just below; the lambda only runs on a click, well after that.
        Hud = new HudViewModel(_session.GameState,
            (pluginId, actionId) => _session.Post(() => _plugins!.InvokeAction(pluginId, actionId)),
            // The invoke runs on the session loop; a context menu the callback returns (API
            // 1.18) is marshalled back to the UI thread through onMenu, where the widget's
            // view shows it at the pointer. The round-trip is a few milliseconds — the
            // pointer is still where the user right-clicked.
            (pluginId, actionId, col, row, ch, onMenu) =>
                _session.Post(() =>
                {
                    var menu = _plugins!.InvokeCellAction(pluginId, actionId, col, row, ch);
                    if (menu is { Count: > 0 } && onMenu is not null)
                        Avalonia.Threading.Dispatcher.UIThread.Post(() => onMenu(menu));
                }),
            (pluginId, actionId, text) =>
                _session.Post(() => _plugins!.InvokeSubmit(pluginId, actionId, text)),
            (pluginId, actionId, label, index, onMenu) =>
                _session.Post(() =>
                {
                    var menu = _plugins!.InvokeChoice(pluginId, actionId, label, index);
                    if (menu is { Count: > 0 } && onMenu is not null)
                        Avalonia.Threading.Dispatcher.UIThread.Post(() => onMenu(menu));
                }),
            // click= in widget text lands on the same handler as an MXP link from the MUD
            (command, prompt) => HandleCommandLink(command, prompt, IdleSource.PanelLink));

        // Restore dragged HUD-panel positions (loaded up-front: plugins add their panels
        // during construction below, before RestoreLayout runs), and persist on drag.
        Services.WorldLayout? savedLayout = Services.PaneLayoutStore.Load(profile.StorageName);   // also feeds RestoreLayout
        if (savedLayout is not null)
        {
            foreach (Services.HudPanelLayout h in savedLayout.HudPanels)
                if (!string.IsNullOrEmpty(h.Name)) _savedHud[h.Name] = (h.X, h.Y, h.W, h.H);
            foreach (string c in savedLayout.CollapsedHudPanels) _savedCollapsed.Add(c);
            // books: each page joins its book as its plugin adds the panel
            var books = new System.Collections.Generic.List<HudBookViewModel>();
            foreach (Services.HudBookLayout hb in savedLayout.HudBooks ?? new())
            {
                if (hb.Pages is null || hb.Pages.Count < 2) continue;
                var book = new HudBookViewModel(string.IsNullOrEmpty(hb.Id) ? Guid.NewGuid().ToString("N")[..12] : hb.Id)
                {
                    FrontKey = hb.Front, X = hb.X, Y = hb.Y,
                    W = hb.W > 0 ? hb.W : double.NaN, H = hb.H > 0 ? hb.H : double.NaN,
                    Collapsed = hb.Collapsed,
                };
                book.PageKeys.AddRange(hb.Pages);
                books.Add(book);
            }
            Hud.LoadBooks(books);
        }
        Hud.LoadPosition = key =>
        {
            lock (_savedHud) return _savedHud.TryGetValue(key, out (double, double, double, double) p) ? p : null;
        };
        Hud.LoadCollapsed = key => { lock (_savedHud) return _savedCollapsed.Contains(key); };
        Hud.PanelMoved = SaveLayout;
        Hud.PanePanels.CollectionChanged += (_, _) => { foreach (CapturePaneViewModel p in _allPanes) LinkPanePanels(p); };

        // find-in-scrollback: searches the rendered output buffer.
        Find = new FindViewModel(Scrollback);

        // capture panes: trigger-routed lines arrive on the session loop; enqueue,
        // drain on the UI flush timer alongside the main scrollback.
        _session.LineRouted += (pane, line) => _pendingRouted.Enqueue((pane, line));

        // game-state inspector: subscribes to StateStore.Changed here (pre-loop),
        // queues on the loop, drains on the UI flush timer below.
        StateInspector = new StateViewModel(_session.GameState);

        // plugins: discover the ones for this world, load them, and fan session events to them.
        var roots = new List<string>();
        // An extra folder from Global Settings goes FIRST, so a plugin worked on in place
        // overrides the bundled copy of the same id. Last would mean the bundled one silently
        // wins and the folder you pointed at appears to do nothing.
        string? extraRoot = PluginCatalog.NormaliseRoot(Services.PluginPreferences.ExtraRoot);
        if (extraRoot is not null) roots.Add(extraRoot);
        roots.Add(BundledPlugins.Find(AppContext.BaseDirectory));                               // bundled with Scrye
        roots.Add(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
            "Scrye", "plugins"));                                                               // user plugins
        // Past the extra folder, the NEWEST copy of an id loads (a tie goes to the bundled one):
        // a catalogue update of a bundled plugin lands in the user folder and must win, and a
        // later Scrye release whose bundled copy has overtaken it must win back.
        string bundledPluginRoot = roots[^2];
        string mudForPlugins = profile.Name;
        CatalogInstaller.SweepLeftovers(roots[^1]);   // an install that died mid-swap
        Func<IReadOnlyList<PluginDescriptor>> discoverPlugins = () =>
            PluginCatalog.AvailableForMudNewest(mudForPlugins, extraRoot, bundledPluginRoot, roots[^1]);
        // persistent scrye.store data, scoped per world: %APPDATA%/Scrye/plugin-data/<world>/<pluginId>.json
        var pluginData = new PluginDataStore(
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Scrye", "plugin-data"),
            profile.StorageName, AppendSystem);
        // MUD-shared scrye.shared data (API 1.14), scoped by HOST so every character/profile
        // on the same MUD reads one file: %APPDATA%/Scrye/plugin-shared/<host>/<pluginId>.json.
        // The 3Scapes map is the same for everyone, so a map built on one character should not
        // need rebuilding on the next. A profile with no host (rare) falls back to the profile
        // name, which degrades to per-profile - never to a collision between MUDs.
        string sharedScope = string.IsNullOrWhiteSpace(profile.Host)
            ? profile.Name : profile.Host.Trim().ToLowerInvariant();
        var pluginShared = new PluginDataStore(
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Scrye", "plugin-shared"),
            sharedScope, AppendSystem);
        // The host renders the line itself: it applies the plugin's inline colour markup and
        // prepends the "[id] " tag in PluginColour, so uncoloured plugins look exactly as before
        // and coloured ones arrive ready to enqueue. Token names resolve through HudColor, the
        // same table the HUD widget specs use.
        var host = new SessionPluginHost(_session,
            (id, line) => _pending.Enqueue(line),
            (id, spec) => Hud.AddPanel(id, spec),
            pluginData,
            HudColor.ResolveRgb,
            PluginColour,
            shared: pluginShared,
            exports: ExportFolder.Default());   // scrye.exports (1.21): %APPDATA%/Scrye/exports
        // The removable root is the USER one, wherever it landed in the list: a plugin under an
        // extra folder is yours and being edited, and "Remove" deleting it would be a surprise.
        string userPluginRoot = roots[^1];   // %APPDATA%/Scrye/plugins — writable, removable
        // Plugins are opt-in per character: the manager offers everything discovered for this
        // MUD but loads only what this character enabled (empty for quick-connect). Toggling in
        // the manager persists to the connected node's profile via PersistPluginEnable.
        _plugins = new PluginManager(
            discoverPlugins(),
            enabledPlugins ?? Array.Empty<string>(),
            host, AppendSystem,
            id => Hud.RemovePanels(id),                                  // drop a plugin's HUD panels on unload
            discoverPlugins,                                             // rescan disk for add/remove
            userPluginRoot,
            (id, enabled) => Dispatcher.UIThread.Post(() => PersistPluginEnable?.Invoke(id, enabled)),
            () => _session.GmcpReplay.Snapshot());                       // catch a late-loaded plugin up on GMCP
        // Say what the extra folder did. A configured folder that finds nothing is the one
        // failure mode with no symptom -- the plugin simply is not in the list, which looks
        // identical to never having set it. Name the folder and the count either way.
        if (extraRoot is not null)
        {
            if (!Directory.Exists(extraRoot))
                AppendSystem($"extra plugin folder: {extraRoot} — no such folder");
            else
            {
                int n = PluginCatalog.Discover(extraRoot).Count;
                AppendSystem(n > 0
                    ? $"extra plugin folder: {n} plugin{(n == 1 ? "" : "s")} from {extraRoot}"
                    : $"extra plugin folder: {extraRoot} — nothing in it. A plugin is a "
                      + "subfolder holding a plugin.json.");
            }
        }

        Plugins = new PluginsViewModel(
            () => _plugins.ListPlugins(),
            (id, done) => _session.Post(() => { _plugins.Reload(id); Dispatcher.UIThread.Post(() => { EnsureDeclaredPanes(); done(); }); }),
            (id, enable, done) => _session.Post(() =>
            {
                if (enable) _plugins.Enable(id); else _plugins.Disable(id);
                Dispatcher.UIThread.Post(() => { EnsureDeclaredPanes(); done(); });
            }),
            (id, done) => _session.Post(() => { _plugins.Remove(id); Dispatcher.UIThread.Post(done); }),
            done => _session.Post(() => { _plugins.Rescan(); Dispatcher.UIThread.Post(() => { EnsureDeclaredPanes(); done(); }); }),
            done => { ScaffoldNewPlugin(userPluginRoot); _session.Post(() => { _plugins.Rescan(); Dispatcher.UIThread.Post(done); }); },
            () => OpenPluginsFolder(userPluginRoot),
            () => _plugins.Diagnostics.Snapshot(),   // immutable snapshot — safe to read from the UI thread
            mudForPlugins,
            // the catalogue: read off the UI thread; an install downloads + verifies + swaps off
            // it too, and the manager's rescan (on the loop) then loads or reloads the new copy
            (skipped, ct) => Task.Run(() => Services.PluginCatalogClient.LoadAsync(
                Services.PluginPreferences.CatalogUrl, skipped, ct), ct),
            (index, entry) => Task.Run(async () =>
            {
                PluginDescriptor? have = discoverPlugins().FirstOrDefault(d =>
                    string.Equals(d.Id, entry.Id, StringComparison.OrdinalIgnoreCase));
                if (have is not null && extraRoot is not null
                    && Path.GetFullPath(have.FolderPath).StartsWith(Path.GetFullPath(extraRoot), StringComparison.OrdinalIgnoreCase))
                    throw new InvalidOperationException(
                        $"'{entry.Id}' is loaded from your extra plugin folder, which always wins - update it there");
                string target = CatalogInstaller.TargetFolder(entry, have, userPluginRoot);
                await CatalogInstaller.InstallAsync(index, entry, target, Services.PluginCatalogClient.FetchAsync);
                _session.Post(() => AppendSystem($"plugin catalogue: {entry.Id} v{entry.Version} from Scrye {index.Ref} -> {target}"));
            }),
            () => _session.Feed);

        CompanionPanel = new CompanionViewModel(
            () => CompanionControl,
            () => SessionId,
            // The rule list is loop-owned: copy it there (AllTriggers builds a fresh list) and
            // hand it back on the UI thread.
            deliver => _session.Post(() =>
            {
                var all = _session.Automation.AllTriggers;
                Dispatcher.UIThread.Post(() => deliver(all));
            }),
            CopyToClipboard,
            // Collect plugin.<id>.notify rows ON the session loop (the state store is
            // single-threaded there) and deliver back on the UI thread.
            deliver => _session.Post(() =>
            {
                var found = new System.Collections.Generic.List<(string, string)>();
                foreach (var kv in _session.GameState.Snapshot())
                {
                    const string prefix = "plugin.";
                    const string suffix = ".notify";
                    if (!kv.Key.StartsWith(prefix, StringComparison.Ordinal) ||
                        !kv.Key.EndsWith(suffix, StringComparison.Ordinal)) continue;
                    string id = kv.Key[prefix.Length..^suffix.Length];
                    // exactly plugin.<id>.notify — a nested path like plugin.x.notify.y is
                    // that plugin's own business, not a sources blob
                    if (id.Length == 0 || id.Contains('.')) continue;
                    if (kv.Value.Text.Length > 0) found.Add((id, kv.Value.Text));
                }
                Dispatcher.UIThread.Post(() => deliver(found));
            }),
            // Flipping a trigger's Notify: persist through the shell (it owns the profile
            // store), then re-apply so the change takes effect without a reconnect. Null for a
            // quick-connect world, which has no layer to write into — the panel greys those out.
            (def, on) =>
            {
                PersistTriggerNotify?.Invoke(def, on);
                _session.Post(() => _session.Automation.SetTriggerNotify(def, on));
            },
            () => PersistTriggerNotify is not null,
            // Toggle commands run the way typing them would (plugin aliases first). This is
            // panel-authored text from a local plugin, not MUD-authored, so the echo is honest.
            cmd => HandleCommandLink(cmd, prompt: false, IdleSource.PanelLink));
        // Plugins process each server line (onLine gag/rewrite + triggers) and user input
        // (aliases) via the session's filter hooks — so gagging actually suppresses display.
        _session.LineDisplayFilter = _plugins.ProcessLine;    // gag/rewrite + triggers + prompt hook
        _session.InputFilter = _plugins.ProcessInput;         // plugin aliases (a match consumes input)
        _session.GmcpReceived += (pkg, json) => _plugins.DispatchGmcp(pkg, json);
        // The Panes menu: follow every plugin.<id>.panes value. Registered on the loop, which
        // owns the state store; a plugin publishes its rows at load and again on each change.
        _session.Post(() =>
        {
            _session.GameState.Watch("plugin", (path, _) =>
            {
                if (path.EndsWith(".panes", StringComparison.Ordinal)) RefreshPaneOptions();
            });
            RefreshPaneOptions();
        });
        _session.ChannelMessage += (ch, msg) =>
        {
            _plugins.DispatchChannel(ch, msg);                        // MIP chat → scrye.onChannel
            // …and, when this world is allowed to, offer it to whichever tab is in front. The
            // shell decides whether anyone wants it; this only says "here is one, from me".
            if (!_session.Profile.ShouldRelay(ch)) return;
            if (ch.Equals("Tell", StringComparison.OrdinalIgnoreCase)
                && msg.StartsWith(Scrye.Core.Mip.MipProcessor.OutgoingTellPrefix, StringComparison.Ordinal))
                return;                                               // your own outgoing tell
            ChannelRelayed?.Invoke(this, ch, msg);
        };
        // plugin timers (scrye.after/every) - frozen while the idle guard holds plugins
        _session.Ticked += dt => { if (!_session.PluginsHeld) _plugins.Tick(dt); };
        // the Idle menu's status line: what last reset the guard, and the time left (once a
        // second while the guard is on - the tick itself is four a second)
        _session.IdleActivityNoted += () => Dispatcher.UIThread.Post(() => OnPropertyChanged(nameof(IdleStatus)));
        _session.Ticked += _ =>
        {
            if (++_idleStatusTicks % 4 != 0) return;
            UpdateIdleBar();   // the movable countdown bar (loop thread, which owns state and panels)
            if (_session.IdleGuard.Enabled)
                Dispatcher.UIThread.Post(() => OnPropertyChanged(nameof(IdleStatus)));
            if (_session.AntiIdle.Enabled)
                Dispatcher.UIThread.Post(() => OnPropertyChanged(nameof(AntiIdleStatus)));
        };
        _session.AntiIdleChanged += () => Dispatcher.UIThread.Post(() => OnPropertyChanged(nameof(AntiIdleStatus)));
        _session.CommandSent += _plugins.DispatchCommand;     // every outgoing command → scrye.onCommand (1.6)
        // scrye.emit lands back on the manager, which fans it out to every plugin's scrye.on
        // handlers (1.6). Set after the manager exists; both run on the session loop.
        host.PluginEventSink = _plugins.DispatchPluginEvent;
        _session.StateChanged += s =>                          // plugin lifecycle hooks
        {
            if (s == ConnectionState.Connected)
            {
                _plugins.DispatchConnect();
                // Hopped to the UI thread on purpose: _logging and _loggingDeclined are otherwise
                // only touched by the ".log" command, and keeping every write on one thread is
                // cheaper than reasoning about a race whose prize is a duplicate notice.
                Dispatcher.UIThread.Post(MaybeAutoLog);
            }
            else if (s == ConnectionState.Disconnected)
            {
                _plugins.DispatchDisconnect();
                _session.Post(() => _session.GmcpAudit.SaveShape());   // keep what this session learned
            }
        };

        // The reboot countdown: the session says when the text moves (about once a minute).
        _session.RebootStatusChanged += text => Dispatcher.UIThread.Post(() => RebootText = text);
        _session.UptimeStatusChanged += text => Dispatcher.UIThread.Post(() => UptimeText = text);

        // The idle guard. The session has already suspended its own timers and sequence by the
        // time this runs; all that is left is to say so where the user will see it and to hand
        // the news to plugins, which stop whatever they are driving.
        _session.IdleSignal += signal =>
        {
            if (signal == IdleGuardSignal.Warning)
            {
                AppendSystem($"idle guard: nothing from you for {IdleGuard.Describe(_session.IdleGuard.IdleSeconds)}"
                    + $" — automation stops in {IdleGuard.Describe(_session.IdleGuard.SecondsRemaining)}."
                    + " Type anything to reset.");
                return;
            }
            AppendSystem($"idle guard: idle {IdleGuard.Describe(_session.IdleGuard.IdleSeconds)}"
                + " — automation stopped. Timers restart when you type; anything a plugin was"
                + " driving needs starting again yourself.");
            _plugins.DispatchIdle();
        };

        SubmitCommand = new RelayCommand(Submit);
        ReconnectCommand = new RelayCommand(() => _ = ReconnectAsync());

        // bring back this world's saved pane setup (docks + timestamp toggle), then add any
        // pane a loaded plugin declares but the saved layout does not have yet — the fresh-
        // machine case, where there is no layout at all.
        RestoreLayout(savedLayout);
        EnsureDeclaredPanes();

        _flushTimer = new DispatcherTimer(DispatcherPriority.Background) { Interval = TimeSpan.FromMilliseconds(33) };
        _flushTimer.Tick += (_, _) => Flush();
        _flushTimer.Start();
    }

    /// <summary>Construct from a resolved profile: loads its triggers/aliases/timers/vars.</summary>
    public WorldViewModel(EffectiveProfile eff) : this(eff.World, eff.EnabledPlugins)
    {
        _session.LoadProfileData(eff);
        LoadMacros(eff.Macros);
        // Names come from the resolved profile rather than the live SequenceEngine: the engine's
        // registry is loop-owned, and this runs on the UI thread.
        Sequence.SetAvailable(eff.Sequences.Select(x => x.Name).Where(n => !string.IsNullOrWhiteSpace(n)));
        if (!string.IsNullOrWhiteSpace(eff.FontFamily)) OutputFontFamily = new Avalonia.Media.FontFamily(eff.FontFamily);
        if (eff.FontSize is > 0) OutputFontSize = eff.FontSize.Value;
        RestoreHistory();
    }

    // ---- commands and output kept across closing the tab ----------------------
    // A drop and a reconnect in the same tab never lost either; closing the tab or Scrye did.
    // Saved profiles only: a quick-connect tab is session-only by design.

    private readonly SecretInput _secrets = new();
    private bool _keepHistory = true;      // ".history on|off", kept with the layout
    private string? _historyFile;          // null on a quick-connect tab
    private Line? _historyMarker;          // our "end of saved output" line; never saved itself
    private bool _disposed;

    /// <summary>Put back what the last session left. Runs in the constructor, before the flush
    /// timer has ticked, so it lands ahead of anything the plugins printed while loading.</summary>
    private void RestoreHistory()
    {
        Scrye.Core.Model.WorldProfile p = _session.Profile;
        _historyFile = SessionHistory.PathFor(Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Scrye", "session-history"),
            p.Host.Trim(), p.StorageName);
        if (!_keepHistory || SessionHistory.Load(_historyFile) is not { } saved) return;
        foreach (string c in saved.Commands) { _history.Add(c); _completion.Observe(c); }
        if (saved.Lines.Count == 0) return;
        foreach (Line l in saved.Lines) _completion.Observe(l.PlainText);
        _historyMarker = Line.FromText(
            $"---- end of saved output, {saved.SavedUtc.ToLocalTime():yyyy-MM-dd HH:mm} ----", SystemColour);
        var lines = new List<Line>(saved.Lines) { _historyMarker };
        Scrollback.AddRange(lines);
    }

    /// <summary>Write the tail out. UI thread; on a disconnect and when the tab closes.</summary>
    private void SaveHistory()
    {
        if (_disposed || !_keepHistory || _historyFile is null) return;
        Flush();     // what has arrived but is not drawn yet belongs to it
        SessionHistory.Save(_historyFile, _history.Items, Scrollback, _secrets,
            _session.Profile.Password, DateTimeOffset.UtcNow, _historyMarker);
    }

    /// <summary><c>.history</c> - say whether they are kept; <c>on</c> / <c>off</c> switches it for
    /// this character, and off also deletes what was saved.</summary>
    private void HandleHistoryCommand(string arg)
    {
        if (_historyFile is null)
        {
            AppendSystem("history: a quick-connect tab keeps nothing when it closes - save the world as a profile for that");
            return;
        }
        switch (arg.Trim().ToLowerInvariant())
        {
            case "": break;
            case "on": _keepHistory = true; SaveLayout(); break;
            case "off":
                _keepHistory = false;
                SaveLayout();
                if (!SessionHistory.Delete(_historyFile))
                {
                    AppendSystem($"history: off, but the saved file could not be deleted: {_historyFile}");
                    return;
                }
                break;
            default: AppendSystem("usage: .history | .history on | .history off"); return;
        }
        AppendSystem(_keepHistory
            ? $"history: on - your commands and the last {SessionHistory.MaxLines} lines of output are saved when you "
              + "disconnect or close the tab, and come back next time (.history off stops it)"
            : "history: off - nothing is kept when the tab closes, and nothing is saved on disk (.history on starts it)");
    }

    /// <summary>Echo typed text locally, noting it as secret when the server asked for a password.</summary>
    private void EchoTyped(string prefix, string text)
    {
        Line echo = Line.FromText(prefix + text, EchoColour);
        _secrets.Typed(text, echo, s_broadcastingSecret);
        _pending.Enqueue(echo);
    }

    // ---- keyboard macros -----------------------------------------------------

    // Normalised gesture ("Ctrl+K", "F1", "NumPad1") → macro. Rebuilt on rule reload.
    private readonly Dictionary<string, Scrye.Core.Automation.MacroDef> _macros = new(StringComparer.Ordinal);

    private void LoadMacros(IReadOnlyList<Scrye.Core.Automation.MacroDef> macros)
    {
        _macros.Clear();
        foreach (Scrye.Core.Automation.MacroDef m in macros)
        {
            string key = Services.MacroKeys.Normalize(m.Key);
            if (key.Length > 0) _macros[key] = m;
        }
    }

    /// <summary>If the pressed key matches a macro, send its command(s) and return true.
    /// Called from the window's key handler; only eligible gestures reach the map.</summary>
    public bool TryFireMacro(Avalonia.Input.Key key, Avalonia.Input.KeyModifiers mods)
    {
        if (_macros.Count == 0 || !Services.MacroKeys.IsEligible(key, mods)) return false;
        string? gesture = Services.MacroKeys.FromEvent(key, mods);
        if (gesture is null || !_macros.TryGetValue(gesture, out Scrye.Core.Automation.MacroDef? m) || !m.Enabled)
            return false;

        // The expansion reads @variables, which the session loop owns and mutates (a plain
        // Dictionary), so the whole fire runs on the loop. The echo queue is concurrent and
        // Submit only queues a mailbox message, so both are fine from there; the order they
        // happen in is unchanged.
        string send = m.Send;
        _session.Post(() =>
        {
            string expanded = Scrye.Core.Automation.Template.Expand(send, null, _session.Variables);
            Scrye.Core.Automation.AutomationEngine.ForEachLine(expanded, line =>
            {
                _pending.Enqueue(Line.FromText("> " + line, EchoColour));   // local echo, like typing
                _session.Submit(line, IdleSource.Macro);
            });
        });
        return true;
    }

    public Task ConnectAsync()
    {
        _connectStarted = true;
        return _session.ConnectAsync();
    }

    /// <summary>Live-apply a re-resolved profile's rules to this connected session
    /// (triggers/aliases/timers replaced; runtime state untouched).</summary>
    public void ReloadRules(EffectiveProfile eff)
    {
        _session.ReloadAutomation(eff);
        _session.ReconnectEnabled = eff.World.AutoReconnect;   // ticked or unticked in the form: takes hold now
        LoadMacros(eff.Macros);   // keybindings re-resolve with the rest of the cascade
        Sequence.SetAvailable(eff.Sequences.Select(x => x.Name).Where(n => !string.IsNullOrWhiteSpace(n)));
    }

    /// <summary>The idle guard, as a bottom-bar toggle. It stops all automation when it fires,
    /// which is worth being able to see and switch without remembering ".idle" — the command
    /// stays for setting a limit, which a toggle cannot express.</summary>
    public bool IdleGuardEnabled
    {
        get => _session.IdleGuard.Enabled;
        set
        {
            if (_session.IdleGuard.Enabled == value) return;
            _session.IdleGuard.Enabled = value;
            OnPropertyChanged();
            OnPropertyChanged(nameof(IdleGuardTip));
            OnPropertyChanged(nameof(IdleStatus));
            PersistIdle();
            AppendSystem(value
                ? $"idle guard on — automation stops after {IdleGuard.Describe(_session.IdleGuard.Seconds)} with nothing from you"
                : "idle guard off");
        }
    }

    // ---- the anti-idle ---------------------------------------------------------------
    // The idle guard's opposite, with the same shape in the bottom bar: a toggle and an arrow
    // for its settings. It presses Enter when nothing has gone to the MUD for a while, so the
    // game does not count you as idle; with the away limit ticked it stands down once you have
    // done nothing yourself for that long, and starts again when you are back.

    /// <summary>The anti-idle, as a bottom-bar toggle.</summary>
    public bool AntiIdleEnabled
    {
        get => _session.AntiIdle.Enabled;
        set
        {
            if (_session.AntiIdle.Enabled == value) return;
            _session.AntiIdle.Enabled = value;
            AntiIdleChangedHere();
            AppendSystem(value ? "anti-idle on — " + AntiIdleSummary() : "anti-idle off");
        }
    }

    /// <summary>The interval in minutes, 0.5 to 30 (the anti-idle clamps to 30-1800 s).</summary>
    public decimal? AntiIdleMinutes
    {
        get => Math.Round(_session.AntiIdle.Seconds / 60m, 1);
        set
        {
            if (value is not { } m) return;
            int secs = Math.Clamp((int)Math.Round(m * 60m), AntiIdle.MinSeconds, AntiIdle.MaxSeconds);
            if (secs == _session.AntiIdle.Seconds) return;
            _session.AntiIdle.Seconds = secs;
            AntiIdleChangedHere();
        }
    }

    // The away limit the number box shows while the tick is off, so unticking and ticking
    // again gives back the number you had.
    private int _antiIdleAwayChoice = 30;

    /// <summary>Whether the away limit is in use.</summary>
    public bool AntiIdleAwayOn
    {
        get => _session.AntiIdle.AwayMinutes > 0;
        set
        {
            if (value == (_session.AntiIdle.AwayMinutes > 0)) return;
            if (!value) _antiIdleAwayChoice = _session.AntiIdle.AwayMinutes;
            _session.AntiIdle.AwayMinutes = value ? _antiIdleAwayChoice : 0;
            AntiIdleChangedHere();
        }
    }

    /// <summary>The away limit in minutes, 10 to 60. Shown (and kept) while the tick is off.</summary>
    public decimal? AntiIdleAwayMinutes
    {
        get => _session.AntiIdle.AwayMinutes > 0 ? _session.AntiIdle.AwayMinutes : _antiIdleAwayChoice;
        set
        {
            if (value is not { } m) return;
            int mins = Math.Clamp((int)Math.Round(m), AntiIdle.MinAwayMinutes, AntiIdle.MaxAwayMinutes);
            _antiIdleAwayChoice = mins;
            if (_session.AntiIdle.AwayMinutes == 0 || _session.AntiIdle.AwayMinutes == mins) return;
            _session.AntiIdle.AwayMinutes = mins;
            AntiIdleChangedHere();
        }
    }

    /// <summary>"Enter every 3m of silence, standing down after 30m with nothing from you".</summary>
    private string AntiIdleSummary()
    {
        AntiIdle a = _session.AntiIdle;
        return $"Enter is sent after {IdleGuard.Describe(a.Seconds)} with nothing going to the MUD"
            + (a.AwayMinutes > 0
                ? $"; it stands down after {a.AwayMinutes}m with nothing from you"
                : "; no away limit");
    }

    public string AntiIdleTip =>
        "Anti-idle: " + AntiIdleSummary() + ". Click to switch it on or off; the arrow opens its settings.";

    /// <summary>The menu's status: off, counting down to the next Enter, or standing down.</summary>
    public string AntiIdleStatus
    {
        get
        {
            AntiIdle a = _session.AntiIdle;
            if (!a.Enabled) return "Off.";
            if (_session.State != ConnectionState.Connected) return "On - waiting for a connection.";
            if (a.StoodDown)
                return $"Standing down: nothing from you for {a.AwayMinutes}m. It starts again when you do something.";
            var sb = new System.Text.StringBuilder();
            sb.Append($"On: next Enter in {IdleGuard.Describe(a.SecondsToNext)} unless something is sent first.");
            if (a.AwayMinutes > 0)
                sb.Append($"\nStands down in {IdleGuard.Describe(a.AwaySecondsRemaining)} unless you do something.");
            sb.Append($"\nSent so far: {a.SentCount}");
            return sb.ToString();
        }
    }

    /// <summary>After any change to the anti-idle's settings: refresh what shows them, and save.</summary>
    private void AntiIdleChangedHere()
    {
        OnPropertyChanged(nameof(AntiIdleEnabled));
        OnPropertyChanged(nameof(AntiIdleMinutes));
        OnPropertyChanged(nameof(AntiIdleAwayOn));
        OnPropertyChanged(nameof(AntiIdleAwayMinutes));
        OnPropertyChanged(nameof(AntiIdleTip));
        OnPropertyChanged(nameof(AntiIdleStatus));
        AntiIdle a = _session.AntiIdle;
        PersistAntiIdle?.Invoke(a.Enabled, a.Seconds, a.AwayMinutes);
    }

    /// <summary>
    /// <c>.antiidle</c> — read or change the anti-idle for this world: <c>on</c> / <c>off</c>,
    /// an interval (<c>180</c>, <c>3m</c>), and the away limit (<c>away 30</c>, <c>away off</c>).
    /// </summary>
    private void HandleAntiIdleCommand(string arg)
    {
        AntiIdle a = _session.AntiIdle;
        arg = arg.Trim().ToLowerInvariant();

        if (arg.Length == 0)
        {
            AppendSystem(a.Enabled ? "anti-idle on — " + AntiIdleSummary()
                                   : "anti-idle off (" + AntiIdleSummary() + ")");
            if (a.Enabled) foreach (string line in AntiIdleStatus.Split('\n')) AppendSystem(line);
            return;
        }

        if (arg is "on" or "off")
        {
            a.Enabled = arg == "on";
            AntiIdleChangedHere();
            AppendSystem(a.Enabled ? "anti-idle on — " + AntiIdleSummary() : "anti-idle off");
            return;
        }

        if (arg.StartsWith("away", StringComparison.Ordinal))
        {
            string v = arg[4..].Trim();
            if (v is "off" or "0" or "none")
            {
                a.AwayMinutes = 0;
                AntiIdleChangedHere();
                AppendSystem("anti-idle: no away limit - it keeps going until you switch it off");
                return;
            }
            if (int.TryParse(v.TrimEnd('m'), out int mins) && mins > 0)
            {
                a.AwayMinutes = mins;
                _antiIdleAwayChoice = a.AwayMinutes;
                AntiIdleChangedHere();
                AppendSystem($"anti-idle: stands down after {a.AwayMinutes}m with nothing from you"
                    + (mins != a.AwayMinutes
                        ? $" (clamped to {AntiIdle.MinAwayMinutes}-{AntiIdle.MaxAwayMinutes}m)" : ""));
                return;
            }
            AppendSystem("usage: .antiidle away <minutes> | .antiidle away off");
            return;
        }

        // "3m" and "180" both read naturally for an interval of this size
        int mult = arg.EndsWith('m') ? 60 : 1;
        if (int.TryParse(arg.TrimEnd('m', 's'), out int n) && n > 0)
        {
            a.Seconds = n * mult;
            a.Enabled = true;
            AntiIdleChangedHere();
            AppendSystem("anti-idle on — " + AntiIdleSummary()
                + (n * mult != a.Seconds ? $" (clamped to {AntiIdle.MinSeconds}-{AntiIdle.MaxSeconds}s)" : ""));
            return;
        }

        AppendSystem("usage: .antiidle | .antiidle on | .antiidle off | .antiidle <seconds> | .antiidle <n>m"
            + " | .antiidle away <minutes> | .antiidle away off");
    }

    // ---- reboot countdown (Mud.Status) -----------------------------------------

    private string _rebootText = "";
    /// <summary>"reboot in 9d 3h" from the session's <see cref="Scrye.Core.Gmcp.RebootClock"/>,
    /// or empty on a world that has not said. Shown in the status bar; the session raises it
    /// only when the text changes, so this is a minute-rate property, not a tick.</summary>
    public string RebootText
    {
        get => _rebootText;
        private set
        {
            if (!SetField(ref _rebootText, value)) return;
            OnPropertyChanged(nameof(HasRebootText));
        }
    }
    public bool HasRebootText => _rebootText.Length > 0;
    private string _uptimeText = "";
    /// <summary>"up 11h 44m" - how long the MUD has been up, from the same Mud.Status clock as
    /// the reboot countdown; empty on a world that has not said. The status bar shows the
    /// countdown beside the connection state and this in its tooltip (21 Dec 2026). A
    /// minute-rate property, like the countdown.</summary>
    public string UptimeText
    {
        get => _uptimeText;
        private set
        {
            if (!SetField(ref _uptimeText, value)) return;
            OnPropertyChanged(nameof(HasUptimeText));
            OnPropertyChanged(nameof(RebootBarTip));
        }
    }
    public bool HasUptimeText => _uptimeText.Length > 0;
    /// <summary>The tooltip of the status bar's countdown: what it is, and the uptime.</summary>
    public string RebootBarTip =>
        "Time until the next server reboot (GMCP Mud.Status)."
      + (HasUptimeText ? " The MUD has been " + _uptimeText + "." : "")
      + " A warning is shown - and notifies, so it reaches the phone - at 30 and at 5 minutes:"
      + " anything running unattended is cut off.";

    /// <summary>Tooltip for that toggle: the limit is the part a checkbox cannot show.</summary>
    public string IdleGuardTip =>
        $"Idle guard: stop automation after {IdleGuard.Describe(_session.IdleGuard.Seconds)} "
      + "with no input from you. Click to switch it on or off; the arrow opens its settings - the"
      + " limit, and what counts as you being here.";

    // ---- the Idle menu -----------------------------------------------------------------
    // The settings behind the Idle toggle's arrow: the limit and which kinds of activity reset
    // the guard. Each change applies to the running session at once (on the loop, which owns
    // the guard) and is saved to this world's own profile layer, like a plugin choice.

    private int _idleStatusTicks;

    /// <summary>The limit in minutes, 1 to 120 (the guard clamps to 60-7200 s).</summary>
    public decimal? IdleGuardMinutes
    {
        get => Math.Round(_session.IdleGuard.Seconds / 60m, 1);
        set
        {
            if (value is not { } m) return;
            int secs = (int)Math.Round(m * 60m);
            secs = Math.Clamp(secs, IdleGuard.MinSeconds, IdleGuard.MaxSeconds);
            if (secs == _session.IdleGuard.Seconds) return;
            _session.IdleGuard.Seconds = secs;   // as the toggle and .idle do: a plain value the loop reads each tick
            OnPropertyChanged();
            OnPropertyChanged(nameof(IdleStatus));
            OnPropertyChanged(nameof(IdleGuardTip));
            PersistIdle();
        }
    }

    private bool Counts(IdleSource s) => (_session.IdleGuard.Sources & s) != 0;
    private void SetCounts(IdleSource s, bool on, [System.Runtime.CompilerServices.CallerMemberName] string? name = null)
    {
        IdleSource now = _session.IdleGuard.Sources;
        IdleSource next = on ? now | s : now & ~s;
        if (next == now) return;
        _session.IdleGuard.Sources = next;   // a plain value the loop reads on the next input
        OnPropertyChanged(name);
        OnPropertyChanged(nameof(IdleStatus));
        PersistIdle();
    }

    public bool IdleCountsKeyboard   { get => Counts(IdleSource.Keyboard);   set => SetCounts(IdleSource.Keyboard, value); }
    public bool IdleCountsMacro      { get => Counts(IdleSource.Macro);      set => SetCounts(IdleSource.Macro, value); }
    public bool IdleCountsOutputLink { get => Counts(IdleSource.OutputLink); set => SetCounts(IdleSource.OutputLink, value); }
    public bool IdleCountsPanelLink  { get => Counts(IdleSource.PanelLink);  set => SetCounts(IdleSource.PanelLink, value); }
    public bool IdleCountsPhone      { get => Counts(IdleSource.Phone);      set => SetCounts(IdleSource.Phone, value); }
    public bool IdleCountsBroadcast  { get => Counts(IdleSource.Broadcast);  set => SetCounts(IdleSource.Broadcast, value); }

    /// <summary>The hard stop: when the guard fires, hold every plugin (timers frozen, sends
    /// dropped) until you are back.</summary>
    public bool IdleHoldPlugins
    {
        get => _session.IdleGuard.HoldPlugins;
        set
        {
            if (_session.IdleGuard.HoldPlugins == value) return;
            _session.IdleGuard.HoldPlugins = value;   // read when the guard next fires
            OnPropertyChanged();
            PersistIdle();
        }
    }

    /// <summary>The menu's status: on/off, time left, what last reset it and what was last
    /// ignored - so a guard that "reset by itself" names what reset it.</summary>
    public string IdleStatus
    {
        get
        {
            IdleGuard g = _session.IdleGuard;
            var sb = new System.Text.StringBuilder();
            if (!g.Enabled) sb.Append("Off.");
            else if (g.HasFired) sb.Append(_session.PluginsHeld
                ? "Fired - automation is stopped and plugins are held until you do something that counts."
                : "Fired - automation is stopped until you do something that counts.");
            else sb.Append($"On: {IdleGuard.Describe(g.SecondsRemaining)} left of {IdleGuard.Describe(g.Seconds)}.");
            if (g.LastCounted is { } c)
                sb.Append($"\nLast reset: {IdleSources.Describe(c.Source)} '{c.Detail}' at {c.At:HH:mm:ss}");
            if (g.LastIgnored is { } i)
                sb.Append($"\nIgnored: {IdleSources.Describe(i.Source)} '{i.Detail}' at {i.At:HH:mm:ss}");
            if ((g.Sources & IdleSource.All) == 0)
                sb.Append("\nNothing counts: the guard will fire however much you do.");
            return sb.ToString();
        }
    }

    // ---- the countdown bar -------------------------------------------------------------
    // While the guard is on, a small HUD panel shows the time left as a bar: an ordinary HUD
    // panel, so it is dragged, rolled up, put in a book and remembered where you left it like any
    // plugin's, and it reaches the phone with the rest of the HUD. Fed through the state store
    // (scrye.idle.*), which plugins and the State inspector can read too.

    private const string IdleBarOwner = "scrye-idle";
    private bool _idleBarShown;

    private static readonly PanelSpec IdleBarSpec = new()
    {
        Title = "Idle guard",
        Width = 200,
        Widgets = new[]
        {
            new WidgetSpec { Type = "gauge", Text = "Idle", Value = "scrye.idle.pct", Max = "100" },
            new WidgetSpec { Type = "value", Text = "", Bind = "scrye.idle.text" },
        },
    };

    /// <summary>Once a second on the session loop: publish the time left and show or hide the
    /// bar with the guard.</summary>
    private void UpdateIdleBar()
    {
        IdleGuard g = _session.IdleGuard;
        if (!g.Enabled)
        {
            if (_idleBarShown) { Hud.RemovePanels(IdleBarOwner); _idleBarShown = false; }
            return;
        }
        double left = g.SecondsRemaining;
        _session.GameState.Set("scrye.idle.left", Scrye.Core.State.StateValue.Num(Math.Round(left)));
        _session.GameState.Set("scrye.idle.pct", Scrye.Core.State.StateValue.Num(g.Seconds > 0 ? Math.Round(left * 100.0 / g.Seconds, 1) : 0));
        _session.GameState.Set("scrye.idle.text", Scrye.Core.State.StateValue.Str(g.HasFired
            ? "fired - automation stopped"
            : $"{IdleGuard.Describe(left)} left of {IdleGuard.Describe(g.Seconds)}"));
        if (!_idleBarShown) { Hud.AddPanel(IdleBarOwner, IdleBarSpec); _idleBarShown = true; }
    }

    private void PersistIdle()
    {
        IdleGuard g = _session.IdleGuard;
        PersistIdleGuard?.Invoke(g.Enabled, g.Seconds, g.Sources, g.HoldPlugins);
    }

    /// <summary>What a submitted line counts as for the idle guard, by where it came from.</summary>
    private static IdleSource SourceOf(CommandOrigin origin) =>
        origin.Source == CommandSource.Local ? IdleSource.Keyboard : IdleSource.Phone;

    // Set while THIS world sends a broadcast, so its own copy counts as typing here and every
    // other world's copy counts as a broadcast.
    private bool _broadcastingFromHere;
    [ThreadStatic] private static bool s_broadcastingSecret;   // the fan-out is one synchronous call

    private void BroadcastFromHere(string text)
    {
        _broadcastingFromHere = true;
        s_broadcastingSecret = _secrets.Expected;   // a password echoed in every tab is one in every tab
        try { Broadcast?.Invoke(text); }
        finally { _broadcastingFromHere = false; s_broadcastingSecret = false; }
    }

    public void AppendSystem(string text) => _pending.Enqueue(Line.FromText("* " + text, SystemColour));

    /// <summary>
    /// <c>.mip</c> — report whether the viking feed still has the shape the parsers assume.
    /// <c>.mip fields</c> — report what this character actually receives, which is the question
    /// you have to answer before writing a plugin for a guild nobody here plays.
    /// <c>.mip fields save</c> — the same, written to a markdown file you can hand to whoever
    /// is writing it.
    ///
    /// <para>The audit runs on the session loop as messages arrive, so this only reads its
    /// findings; the hop is because the report is a snapshot of loop-owned state.</para>
    /// </summary>
    private void HandleMipCommand(string arg)
    {
        string a = arg.Trim().ToLowerInvariant();
        if (a.Length == 0) { PostMipLines(s => s.MipAudit.Report()); return; }
        if (a is not ("fields" or "fields save" or "fields file"))
        {
            AppendSystem("usage: .mip | .mip fields | .mip fields save");
            return;
        }

        bool save = a != "fields";
        _session.Post(() =>
        {
            IReadOnlyList<(string, string?)> vitals = _session.MipVitalsSnapshot();
            IReadOnlyList<string> lines = _session.MipAudit.FieldReport(vitals, markdown: save);
            string? written = null, error = null;
            if (save)
            {
                try
                {
                    string dir = MudSession.DefaultLogDirectory();
                    Directory.CreateDirectory(dir);
                    // The world name is in it because the whole point is running this on several
                    // characters and comparing; a bare "mip-fields.md" would overwrite the last one.
                    string safe = string.Join("_", Title.Split(Path.GetInvalidFileNameChars()));
                    written = Path.Combine(dir,
                        $"mip-fields-{safe}-{DateTime.Now:yyyyMMdd-HHmmss}.md");
                    File.WriteAllLines(written, lines);
                }
                catch (Exception ex) { error = ex.Message; written = null; }
            }
            Dispatcher.UIThread.Post(() =>
            {
                if (!save) { foreach (string l in lines) AppendSystem(l); return; }
                if (written is not null) AppendSystem($"MIP field report written to {written}");
                else AppendSystem($"could not write the MIP field report: {error}");
            });
        });
    }

    private void PostMipLines(Func<MudSession, IReadOnlyList<string>> build)
    {
        _session.Post(() =>
        {
            IReadOnlyList<string> lines = build(_session);
            Dispatcher.UIThread.Post(() =>
            {
                foreach (string l in lines) AppendSystem(l);
            });
        });
    }

    /// <summary>A chat line from ANOTHER world, shown here because this is the tab in front.
    /// Raised by <see cref="ChannelRelayed"/> on the source world and routed by the shell.</summary>
    public event Action<WorldViewModel, string, string>? ChannelRelayed;

    /// <summary>Draw another world's chat line in this pane. It goes straight onto the pending
    /// queue, like <see cref="AppendSystem"/>: it is NOT MUD output, so it must not reach this
    /// world's triggers, its capture panes, or its session transcript — a foreign line matching
    /// a local trigger and firing automation would be a genuinely bad surprise.</summary>
    public void AppendRelay(string sourceWorld, string channel, string text)
    {
        string label = channel.Equals("Tell", StringComparison.OrdinalIgnoreCase)
            ? sourceWorld                                   // "[Aardwolf] Bob: hi" reads as a tell already
            : $"{sourceWorld}/{channel}";
        _pending.Enqueue(Line.FromText($"[{label}] {text}", RelayColour));
    }

    /// <summary>Take a chat line relayed from another world: draw it inline AND offer it to this
    /// world's plugins as <c>scrye.onRelay</c>, which is how it reaches a chat pane instead of
    /// scrolling away. The plugin half is posted to the session loop, because that is the only
    /// thread a plugin runtime may be entered on.</summary>
    public void ReceiveRelay(string sourceWorld, string channel, string text)
    {
        AppendRelay(sourceWorld, channel, text);
        _session.Post(() => _plugins.DispatchRelay(sourceWorld, channel, text));
    }

    private void Flush()
    {
        if (!_pending.IsEmpty)
        {
            _drainBuffer.Clear();
            while (_pending.TryDequeue(out Line? line))
                _drainBuffer.Add(line);
            Scrollback.AddRange(_drainBuffer);
            PublishToCompanion();
            // harvest words for tab-completion on the UI thread (engine isn't thread-safe)
            foreach (Line l in _drainBuffer) _completion.Observe(l.PlainText);
            if (!IsActive) Unread += _drainBuffer.Count;   // badge while another tab is up
            if (TtsEnabled && IsActive)
                foreach (Line l in _drainBuffer)
                    if (!l.IsPrompt && l.PlainText.Trim().Length > 0)
                        _speech.Speak(l.PlainText);
        }
        DrainRouted();
        Debugger.Drain();   // always drain events, even on a frame with no output lines
        StateInspector.Drain();
    }

    /// <summary>Capture panes and their scrollback, for companion snapshots. UI-thread
    /// state — read it through <c>AppSessionSource</c>, which marshals.</summary>
    public IReadOnlyList<CapturePaneViewModel> CapturePanes => _allPanes;

    /// <summary>Fire a plugin panel action, exactly as a click on the desktop HUD would.
    /// Posts onto the session loop first: plugin script is loop-thread-only.</summary>
    public bool InvokeHudAction(string pluginId, string actionId)
    {
        if (string.IsNullOrEmpty(pluginId) || string.IsNullOrEmpty(actionId)) return false;
        _session.Post(() => _plugins.InvokeAction(pluginId, actionId));
        return true;
    }

    /// <summary>Fire an input widget's submit callback with text entered on a companion
    /// device — the same path a desktop Enter takes.</summary>
    public bool InvokeHudSubmit(string pluginId, string actionId, string text)
    {
        if (string.IsNullOrEmpty(pluginId) || string.IsNullOrEmpty(actionId)) return false;
        _session.Post(() => _plugins.InvokeSubmit(pluginId, actionId, text ?? ""));
        return true;
    }

    /// <summary>Fire a colorgrid cell callback from a companion tap.</summary>
    public bool InvokeHudCell(string pluginId, string actionId, int col, int row, string ch)
    {
        if (string.IsNullOrEmpty(pluginId) || string.IsNullOrEmpty(actionId)) return false;
        _session.Post(() => _plugins.InvokeCellAction(pluginId, actionId, col, row, ch ?? ""));
        return true;
    }

    /// <summary>Send the lines just drained into scrollback on to any connected companion
    /// devices. Called from <see cref="Flush"/>, on the UI thread, immediately after
    /// <c>Scrollback.AddRange</c> — the 33 ms flush already is the batch window, so there is
    /// deliberately no second batcher here (companion design §3.1).
    ///
    /// <para>The first sequence is derived from <c>NextSequence</c> <em>after</em> the add,
    /// so it stays correct even when this same flush pushed the buffer past its cap and
    /// triggered a trim.</para></summary>
    private void PublishToCompanion()
    {
        if (Companion is not { } hub || _drainBuffer.Count == 0) return;

        long firstSequence = Scrollback.NextSequence - _drainBuffer.Count;
        var builder = new OutputBatchBuilder();
        builder.AddRange(_drainBuffer, firstSequence);
        hub.PublishOutput(builder.Build(SessionId));
    }

    /// <summary>Deliver trigger-routed lines to their capture panes (UI thread).
    /// Panes are created on first use; unselected panes accumulate unread counts.</summary>
    /// <summary>Capture-pane wrap measure, in characters — the width the MUD wraps its
    /// own output to, so the panes read like the main output instead of monitor-wide.</summary>
    private const int PaneWrapCols = 100;

    private void DrainRouted()
    {
        if (_pendingRouted.IsEmpty) return;
        bool created = false;
        // Group this tick's routed lines by pane so the companion gets one frame per pane
        // rather than one per line, matching how the main output stream batches (§3.1).
        Dictionary<string, OutputBatchBuilder>? companionBatches =
            Companion is null ? null : new Dictionary<string, OutputBatchBuilder>(StringComparer.Ordinal);

        while (_pendingRouted.TryDequeue(out (string Pane, Line Line) item))
        {
            CapturePaneViewModel? pane = FindPane(item.Pane);
            if (pane is null)
            {
                pane = CreatePane(item.Pane, PaneDock.Bottom);
                _closedPanes.Remove(item.Pane);   // traffic overrules an earlier close
                created = true;
            }
            // Wrap long chat lines to a readable measure BEFORE they hit the buffer: the
            // terminal renderer is one-buffer-line-per-row, so on a widescreen an unwrapped
            // tell runs the full monitor. ~100 columns matches the width the MUD wraps its
            // own output to; continuations carry a hanging indent and no timestamp.
            foreach (Line seg in item.Line.Wrap(PaneWrapCols))
            {
                pane.Buffer.Add(seg);
                if (companionBatches is not null)
                {
                    if (!companionBatches.TryGetValue(item.Pane, out OutputBatchBuilder? b))
                        companionBatches[item.Pane] = b = new OutputBatchBuilder();
                    // Each pane's buffer carries its own sequence space; read it after the add.
                    b.Add(seg, pane.Buffer.SequenceAt(pane.Buffer.Count - 1));
                }
            }
            bool visible = pane.Dock == PaneDock.Floating
                || ReferenceEquals(pane, SelectedBottomPane)
                || ReferenceEquals(pane, SelectedRightPane)
                || ReferenceEquals(pane, SelectedTopPane);
            if (!visible) pane.Unread++;
        }

        if (companionBatches is not null && Companion is { } hub)
        {
            foreach (KeyValuePair<string, OutputBatchBuilder> kv in companionBatches)
            {
                OutputBatchMessage built = kv.Value.Build(SessionId);
                hub.PublishPaneOutput(new PaneOutputMessage(SessionId, kv.Key, built.Styles, built.Lines));
            }
        }

        if (created) SaveLayout();
    }

    /// <summary>Up-arrow recall. <paramref name="current"/> is the box text (saved as draft).</summary>
    /// <summary>Up arrow. <paramref name="prefix"/> filters the walk — the text before the
    /// caret, or empty for the whole history.</summary>
    public string? HistoryPrevious(string current, string? prefix = null) => _history.Previous(current, prefix);

    /// <summary>The newest command starting with <paramref name="prefix"/> (inline suggestion).</summary>
    public string? HistorySuggest(string? prefix) => _history.Suggest(prefix);

    /// <summary>The user edited the input: the next Up should filter on what is there now.</summary>
    /// <summary>Down-arrow recall / draft restore.</summary>
    public string? HistoryNext(string current) => _history.Next(current);

    /// <summary>Tab-completion candidates for <paramref name="prefix"/> (most-recent first).</summary>
    public IReadOnlyList<string> Complete(string prefix) => _completion.Complete(prefix);

    /// <summary>Open the find bar (Ctrl+F).</summary>
    public void OpenFind() => Find.Open();

    /// <summary>An MXP command link was clicked: send it (with local echo), or put it
    /// in the input box when the link asked for a prompt.
    ///
    /// <para>Deliberately does NOT go through <see cref="SubmitText"/>. The action here was
    /// authored by the <em>MUD</em>, not the user, so it must never be prefix-dispatched:
    /// routing it through the normal pipeline would let a hostile MXP <c>&lt;SEND&gt;</c>
    /// smuggle a <c>/</c> Lua command into the console. It goes straight to the session as
    /// literal text, and a leading <c>/</c> is sent to the MUD rather than executed.
    /// A companion server handling a link tap must send it raw for the same reason.</para>
    ///
    /// <para>For the same reason it submits <em>literally</em>: the ';' command separator is
    /// something a person asks for by typing it, not something a link gets to claim on their
    /// behalf.</para></summary>
    public void HandleCommandLink(string command, bool prompt, IdleSource source = IdleSource.OutputLink)
    {
        if (string.IsNullOrWhiteSpace(command)) return;
        if (prompt) { Input = command; return; }
        _pending.Enqueue(Line.FromText("> " + command, EchoColour));
        _session.SubmitLiteral(command, source);   // one command, whatever separators the MUD put in it
    }

    /// <summary>Send MUD-authored text exactly as a desktop MXP link click does: local echo,
    /// then ONE literal command — no '.'/'/' prefix dispatch, no ';' splitting. For a companion
    /// device relaying a link tap (see <see cref="HandleCommandLink"/> for why). Safe from any
    /// thread: the echo queue is concurrent and the session call only queues a message.</summary>
    public void SubmitLiteral(string text) => HandleCommandLink(text, prompt: false);

    /// <summary>Run <paramref name="action"/> on this world's session loop — the only thread
    /// that may touch the state store, automation engine or plugin runtimes. Hop back with
    /// <c>Dispatcher.UIThread.Post</c> for anything UI-owned. Queued in FIFO order with the
    /// session's own work; silently dropped once the world has been disposed.</summary>
    public void PostToSession(Action action) => _session.Post(action);

    // ---- a paste of several lines ------------------------------------------------------
    private IReadOnlyList<string>? _heldPaste;

    /// <summary>Several lines were pasted into the command line. They are HELD, not sent: a
    /// paste is the one input that can be a mistake of two hundred lines, so it waits for an
    /// Enter on an empty command line (Esc drops it). A second paste replaces the first.</summary>
    public void HoldPaste(IReadOnlyList<string> lines)
    {
        if (lines.Count == 0) return;
        _heldPaste = lines;
        static string Show(string l) => l.Length > 60 ? l[..60] + "..." : l;
        AppendSystem($"paste: {lines.Count} lines held - Enter on an empty command line sends them as they are "
                     + "(no aliases, no ';' splitting), Esc drops them");
        AppendSystem("  first: " + Show(lines[0]));
        AppendSystem("  last:  " + Show(lines[^1]));
    }

    /// <summary>Drop a held paste. False when there was none, so Esc can go on to mean what it
    /// meant before.</summary>
    public bool DropPaste()
    {
        if (_heldPaste is null) return false;
        _heldPaste = null;
        AppendSystem("paste dropped");
        return true;
    }

    private bool SendHeldPaste()
    {
        if (_heldPaste is not { } lines) return false;
        _heldPaste = null;
        SendLines(lines);
        return true;
    }

    /// <summary>Text for the MUD as it stands - no aliases, no ';' splitting.</summary>
    private void SendLines(IReadOnlyList<string> lines)
    {
        foreach (string line in lines)
        {
            _pending.Enqueue(Line.FromText("> " + line, EchoColour));
            _session.SubmitVerbatim(line);
        }
    }

    /// <summary>The command line's Enter handler: take what is in the input box, record it
    /// for recall, and run it through the pipeline as local input.</summary>
    private void Submit()
    {
        string text = Input ?? "";
        if (text.Length == 0 && SendHeldPaste()) return;
        // "Keep the last command" leaves it in the box instead of clearing; the view then
        // selects it, so Enter alone repeats it and the next keystroke replaces it. An empty
        // submit has nothing to keep. Set BEFORE the command goes out, as the clear always was,
        // so nothing downstream can observe a box that still holds what is already on the wire.
        Input = Services.InputPreferences.KeepAfterSend && text.Length > 0 ? text : "";
        _history.Add(text);        // record for up/down recall (consecutive repeats collapse)
        _completion.Observe(text); // typed words feed completion too

        SubmitText(text, CommandOrigin.Local);
    }

    /// <summary>
    /// The single entry point for user-entered command text, whatever produced it. Applies
    /// the client-command and Lua-console prefixes, then aliases/triggers/logging by way of
    /// <c>MudSession.Submit</c> — so a command from a phone behaves exactly as one typed
    /// here (companion design §4).
    ///
    /// <para><paramref name="origin"/> carries the privilege decision, enforced here at the
    /// one place input enters the pipeline rather than in the UI — so a second entry point
    /// added later cannot bypass the check by forgetting about it (§7.3).</para>
    ///
    /// <para>Deliberately does NOT touch command history or tab completion: those belong to
    /// <em>this</em> input box, and a companion device keeps its own. Callers that represent
    /// a real input box (see <see cref="Submit"/>) record them first.</para>
    /// </summary>
    public CommandSubmitResult SubmitText(string text, CommandOrigin origin)
    {
        text ??= "";

        // "/..." is a local Lua console — arbitrary script on the session loop, not sent to
        // the MUD. e.g.  /world.AddAlias("greet", "hi *", "say hello %1")
        // This is the ONE privileged prefix and the only thing origin gates; everything
        // below is either ordinary MUD input or a pre-authored client command. Checked
        // before any echo, so a refused command leaves no trace of having half-run.
        bool isScript = CommandPrivilege.IsScriptConsole(text);
        if (isScript && !origin.MayRunScripts)
            return CommandSubmitResult.RejectedScriptingNotPermitted;

        // client "." commands (sequences, logging, tts); unknown dot-input falls through to
        // the MUD. Deliberately NOT gated: a sequence is a command list this desktop already
        // authored, and firing a walk route from a phone is a core companion use case.
        // '.' and '/' lines never reach the session's input pipeline, so they tell the idle
        // guard themselves - they are you as surely as "look" is
        if (TryClientCommand(text))
        {
            EchoTyped("", text);
            _session.NotePresence(SourceOf(origin), text);
            return CommandSubmitResult.Accepted;
        }

        if (isScript)
        {
            EchoTyped("", text);
            _session.NotePresence(SourceOf(origin), text);
            _session.RunScript(text[1..]);
            return CommandSubmitResult.Accepted;
        }

        // "All" toggle: plain commands fan out to every connected world (each echoes "» cmd").
        // Local input only — a companion device must not silently inherit a toggle it cannot
        // see, so "north" from a phone always means *this* world. Broadcasting from a
        // companion is a separate, explicit action (§4).
        if (origin.Source == CommandSource.Local
            && IsBroadcast && Broadcast is not null && text.Length > 0)
        {
            BroadcastFromHere(text);
            return CommandSubmitResult.Accepted;
        }

        EchoTyped("> ", text);   // local echo
        _session.Submit(text, SourceOf(origin));
        return CommandSubmitResult.Accepted;
    }

    /// <summary>Handle client "." commands. Returns false for unrecognized ones so they
    /// pass through to the MUD (some MUDs use "." commands too).</summary>
    private bool TryClientCommand(string text)
    {
        if (!text.StartsWith('.')) return false;
        string[] parts = text.Split(' ', 2);
        string arg = parts.Length > 1 ? parts[1].Trim() : "";
        switch (parts[0].ToLowerInvariant())
        {
            case ".walk":
                if (arg.Length > 0) _session.RunWalk(arg);
                else AppendSystem("usage: .walk north;north;east x3;wait 2");
                return true;
            case ".seq":
                if (arg.Length > 0) _session.RunSequence(arg);
                else AppendSystem("usage: .seq <name>");
                return true;
            case ".stop": _session.StopSequence(); return true;
            case ".pause": _session.PauseSequence(); return true;
            case ".resume": _session.ResumeSequence(); return true;
            case ".log": HandleLogCommand(arg); return true;
            case ".history": HandleHistoryCommand(arg); return true;
            case ".notes": ShowNotes = !ShowNotes; return true;
            case ".note": HandleNoteCommand(arg, shared: false); return true;
            case ".noteall": HandleNoteCommand(arg, shared: true); return true;
            case ".all":
                if (arg.Length == 0) { AppendSystem("usage: .all <command> — send to every connected world"); return true; }
                if (Broadcast is null) { AppendSystem("broadcast unavailable"); return true; }
                BroadcastFromHere(arg);
                return true;
            case ".idle": HandleIdleCommand(arg); return true;
            case ".antiidle": HandleAntiIdleCommand(arg); return true;
            case ".tts": HandleTtsCommand(arg); return true;
            case ".companion": HandleCompanionCommand(arg); return true;
            case ".mip": HandleMipCommand(arg); return true;
            case ".gmcp": HandleGmcpCommand(arg); return true;
            case ".mxp": HandleMxpCommand(arg); return true;
            case ".profile": HandleProfileCommand(arg); return true;
            case ".import": HandleImportCommand(arg); return true;
            case ".reconnect": _ = ReconnectAsync(); return true;
            case ".ts" or ".timestamps":
                ShowTimestamps = !ShowTimestamps;
                AppendSystem(ShowTimestamps ? "timestamps on" : "timestamps off");
                return true;
            default: return false;
        }
    }

    /// <summary>
    /// <c>.profile</c> — where the plugins' time goes: a line per plugin (script / client calls /
    /// pattern matching), then the costliest handlers, <c>scrye.*</c> calls and trigger patterns.
    /// <c>.profile 30</c> shows more rows, <c>.profile all</c> every row, <c>.profile 3s-map</c>
    /// or <c>.profile addPanel</c> only what matches; <c>.profile reset</c> starts the window
    /// over, <c>.profile off</c> / <c>on</c> stops and starts the measuring.
    ///
    /// <para>The numbers are since the world opened (or the last reset), so the way to read a
    /// fight is: <c>.profile reset</c>, fight, <c>.profile</c>.</para>
    /// </summary>
    private void HandleProfileCommand(string arg)
    {
        switch (arg.Trim().ToLowerInvariant())
        {
            case "on" or "off":
                bool on = arg.Trim().Equals("on", StringComparison.OrdinalIgnoreCase);
                _session.Post(() => _plugins.Diagnostics.Profiler.Enabled = on);
                AppendSystem(on ? "plugin profiling ON" : "plugin profiling off - '.profile' still shows what was gathered");
                return;
            case "reset":
                _session.Post(() => _plugins.Diagnostics.Profiler.Reset());
                AppendSystem("plugin profile cleared - measuring from now");
                return;
            case "help" or "?":
                AppendSystem("usage: .profile [rows|all] [text] | .profile reset | .profile on|off");
                return;
        }
        PluginProfiler.ParseReportArgs(arg, out int top, out string? filter);
        _session.Post(() =>
        {
            IReadOnlyList<string> lines = _plugins.Diagnostics.Profiler.Report(top, filter);
            Dispatcher.UIThread.Post(() => { foreach (string l in lines) AppendSystem(l); });
        });
    }

    /// <summary>
    /// <c>.mxp</c> — whether MXP was negotiated, which tags the server actually sends, and
    /// which of them Scrye strips. <c>.mxp raw on</c> echoes each tag as it arrives.
    ///
    /// <para>The stripped list is the point. Markup a client does not implement is thrown away
    /// silently, which is correct and which also means "the server sends something we ignore"
    /// and "the server sends nothing" read identically in the output pane.</para>
    /// </summary>
    private void HandleMxpCommand(string arg)
    {
        string a = arg.Trim().ToLowerInvariant();
        if (a is "raw on" or "raw off")
        {
            bool on = a.EndsWith("on");
            _session.Post(() => _session.MxpAudit.Raw = on);
            AppendSystem(on ? "MXP raw echo ON - every tag is printed as it arrives"
                            : "MXP raw echo off");
            return;
        }
        if (a is "bytes on" or "bytes off")
        {
            // the wire itself: every inbound chunk and every telnet reply, escaped, so a
            // protocol the server negotiates and then goes quiet on can be read byte by byte
            bool on = a.EndsWith("on");
            _session.Post(() => _session.ByteTrace = on);
            AppendSystem(on ? "byte trace ON - inbound chunks as [bytes <], Scrye's telnet replies as [bytes >]; '.mxp bytes off' stops it"
                            : "byte trace off");
            return;
        }
        if (a.Length > 0)
        {
            AppendSystem("usage: .mxp | .mxp raw on|off | .mxp bytes on|off");
            return;
        }
        _session.Post(() =>
        {
            IReadOnlyList<string> lines = _session.MxpAudit.Report();
            Dispatcher.UIThread.Post(() => { foreach (string l in lines) AppendSystem(l); });
        });
    }

    /// <summary>
    /// <c>.gmcp</c> — what was subscribed to, what the server said it supports, and what has
    /// actually arrived. <c>.gmcp &lt;package&gt;</c> prints the whole of that package's last
    /// payload; <c>.gmcp raw on</c> echoes every message as it lands; <c>.gmcp new</c> lists what
    /// is new since earlier sessions (and <c>.gmcp watch on|off</c> turns the live notice of it
    /// on and off; <c>.gmcp mute &lt;package&gt;</c> quiets one package); <c>.gmcp fields</c>
    /// writes a markdown report of every package and every field seen.
    ///
    /// <para>The first evening of a protocol going live is when this is worth the most, and it
    /// is also when nothing else can help: a package that is advertised but never sent, a name
    /// spelled a shade differently than a plugin expects, and a subscription that never landed
    /// all look identical from the output pane. Each needs a different fix.</para>
    /// </summary>
    private void HandleGmcpCommand(string arg)
    {
        string a = arg.Trim();
        string lower = a.ToLowerInvariant();

        if (lower is "raw on" or "raw off")
        {
            bool on = lower.EndsWith("on");
            _session.Post(() => _session.GmcpAudit.Raw = on);
            AppendSystem(on
                ? "GMCP raw echo ON - every package is printed as it arrives"
                : "GMCP raw echo off");
            return;
        }

        if (lower is "watch on" or "watch off")
        {
            bool on = lower.EndsWith("on");
            _session.Post(() => { _session.GmcpAudit.Shape.Watch = on; _session.GmcpAudit.SaveShape(); });
            AppendSystem(on
                ? "GMCP watch ON - GMCP notices are shown: the handshake, and a package or field never sent on this MUD before as it arrives"
                : "GMCP watch off (the default) - no GMCP notices in the output; new packages and fields are still remembered and '.gmcp new' lists them");
            return;
        }

        if (lower is "mute" or "muted" or "unmute"
            || lower.StartsWith("mute ", StringComparison.Ordinal) || lower.StartsWith("unmute ", StringComparison.Ordinal))
        {
            // Quiet one package (or 'Craft.*' for a family) that is changing too fast to be
            // news - a system being built on the live server. Its new fields are still learned
            // and it still reaches plugins and state; only the notices and the raw echo skip it.
            bool unmute = lower.StartsWith("unmute", StringComparison.Ordinal);
            string pattern = lower is "mute" or "muted" or "unmute" ? "" : a[(unmute ? 7 : 5)..].Trim();
            _session.Post(() =>
            {
                Scrye.Core.Gmcp.GmcpShapeMemory shape = _session.GmcpAudit.Shape;
                bool changed = pattern.Length > 0 && (unmute ? shape.Unmute(pattern) : shape.Mute(pattern));
                string? saveError = changed ? _session.GmcpAudit.SaveShape() : null;
                string list = shape.Muted.Count == 0 ? "none" : string.Join(", ", shape.Muted);
                Dispatcher.UIThread.Post(() =>
                {
                    if (pattern.Length == 0)
                    {
                        AppendSystem("GMCP muted packages: " + list);
                        AppendSystem("usage: .gmcp mute <package> | .gmcp mute Craft.* | .gmcp unmute <package> | .gmcp unmute *");
                    }
                    else if (!changed)
                        AppendSystem(unmute ? $"'{pattern}' is not muted (muted: {list})" : $"'{pattern}' is already muted");
                    else
                        AppendSystem((unmute
                            ? $"GMCP {pattern} unmuted - new fields in it are announced again"
                            : $"GMCP {pattern} muted - its new fields are still remembered but not announced, and raw echo skips it")
                            + (saveError is not null ? " (could not save: " + saveError + ")" : ""));
                });
            });
            return;
        }

        if (lower == "learn" || lower.StartsWith("learn ", StringComparison.Ordinal))
        {
            // Seed the shape memory from saved field reports, so a memory started today knows
            // what every earlier capture saw. Plain 'learn' reads this world's reports only
            // (named after it) - the log folder also holds other MUDs' reports, and 3K's
            // shape is not 3Scapes'. 'learn all' reads every report; 'learn <file>' one.
            string what = a.Length > 5 ? a[6..].Trim() : "";
            string safe = string.Join("_", Title.Split(Path.GetInvalidFileNameChars()));
            _session.Post(() =>
            {
                var files = new List<string>();
                string? error = null;
                try
                {
                    string dir = MudSession.DefaultLogDirectory();
                    if (what.Length > 0 && !what.Equals("all", StringComparison.OrdinalIgnoreCase))
                        files.Add(Path.IsPathRooted(what) ? what : Path.Combine(dir, what));
                    else if (Directory.Exists(dir))
                        files.AddRange(Directory.GetFiles(dir, what.Length > 0 ? "gmcp-fields-*.md" : $"gmcp-fields-{safe}-*.md")
                                                .OrderBy(f => f, StringComparer.Ordinal));
                }
                catch (Exception ex) { error = ex.Message; }
                int learned = 0, read = 0;
                var failed = new List<string>();
                foreach (string f in files)
                {
                    try { learned += _session.GmcpAudit.Shape.LearnFromReport(File.ReadAllText(f)); read++; }
                    catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { failed.Add(Path.GetFileName(f)); }
                }
                string? saveError = read > 0 ? _session.GmcpAudit.SaveShape() : null;
                Dispatcher.UIThread.Post(() =>
                {
                    if (error is not null) AppendSystem("could not list the field reports: " + error);
                    else if (files.Count == 0)
                        AppendSystem(what.Length > 0 ? $"no field report '{what}' found"
                                                     : $"no field reports for {Title} in the log folder ('.gmcp learn all' reads every report there)");
                    else
                        AppendSystem($"GMCP shape memory: read {read} report(s), {learned} package/field shape(s) learned"
                                     + (failed.Count > 0 ? "; could not read " + string.Join(", ", failed) : "")
                                     + (saveError is not null ? "; could not save: " + saveError : ""));
                });
            });
            return;
        }

        if (lower == "new")
        {
            _session.Post(() =>
            {
                IReadOnlyList<string> lines = _session.GmcpAudit.ChangesReport();
                Dispatcher.UIThread.Post(() =>
                {
                    foreach (string l in lines)
                        if (l.Length > 0 && !l.StartsWith("## ", StringComparison.Ordinal))
                            AppendSystem("  " + l.Replace("**", "").Replace("`", ""));
                });
            });
            return;
        }

        if (lower is "fields" or "fields save")
        {
            _session.Post(() =>
            {
                IReadOnlyList<string> lines = _session.GmcpAudit.FieldReport(Title);
                _session.GmcpAudit.SaveShape();
                string? written = null, error = null;
                try
                {
                    string dir = MudSession.DefaultLogDirectory();
                    Directory.CreateDirectory(dir);
                    // Named after the world for the same reason the MIP report is: the point is
                    // running it on more than one character and comparing.
                    string safe = string.Join("_", Title.Split(Path.GetInvalidFileNameChars()));
                    written = Path.Combine(dir, $"gmcp-fields-{safe}-{DateTime.Now:yyyyMMdd-HHmmss}.md");
                    File.WriteAllLines(written, lines);
                }
                catch (Exception ex) { error = ex.Message; written = null; }
                Dispatcher.UIThread.Post(() => AppendSystem(written is not null
                    ? $"GMCP field report written to {written}"
                    : $"could not write the GMCP field report: {error}"));
            });
            return;
        }

        if (a.Length == 0)
        {
            _session.Post(() =>
            {
                IReadOnlyList<string> lines = _session.GmcpAudit.Report(_session.GameState.MergeModeOf);
                Dispatcher.UIThread.Post(() => { foreach (string l in lines) AppendSystem(l); });
            });
            return;
        }

        // anything else is a package name
        _session.Post(() =>
        {
            Scrye.Core.Gmcp.GmcpPackageSeen? p = _session.GmcpAudit.Find(a);
            Dispatcher.UIThread.Post(() =>
            {
                if (p is null)
                {
                    AppendSystem($"no GMCP package '{a}' has arrived on this connection");
                    AppendSystem("usage: .gmcp | .gmcp <package> | .gmcp raw on|off | .gmcp fields | .gmcp new | .gmcp watch on|off | .gmcp mute|unmute <package> | .gmcp learn [all|<file>]");
                    return;
                }
                AppendSystem($"-- {p.Package} -- {p.Count} message(s), last {p.LastAt:HH:mm:ss}");
                foreach (string l in Scrye.Core.Gmcp.GmcpAudit.Pretty(p.Last).Split('\n'))
                    AppendSystem(l.TrimEnd('\r'));
            });
        });
    }

    /// <summary>
    /// <c>.import &lt;file&gt;</c> — read a MUSHclient world file (or an exported plugin) and
    /// say what would come across; <c>.import &lt;file&gt; apply</c> keeps it.
    ///
    /// <para>Two steps on purpose. A world file can hold hundreds of rules and several of them
    /// will not survive the crossing — script actions especially — so reading the list is
    /// cheaper than undoing the import afterwards. What is kept lands in a group named after
    /// the file, which makes it one collapsed header in Settings, and one thing to delete if
    /// you change your mind.</para>
    /// </summary>
    private void HandleImportCommand(string arg)
    {
        bool apply = arg.EndsWith(" apply", StringComparison.OrdinalIgnoreCase);
        string path = (apply ? arg[..^" apply".Length] : arg).Trim().Trim('"');
        if (path.Length == 0)
        {
            AppendSystem("usage: .import <path to a MUSHclient .mcl or plugin .xml> [apply]");
            return;
        }
        if (!System.IO.File.Exists(path)) { AppendSystem("no such file: " + path); return; }

        string group = System.IO.Path.GetFileNameWithoutExtension(path);
        Scrye.Core.Automation.MushclientImport import;
        try
        {
            import = Scrye.Core.Automation.MushclientImport.Parse(System.IO.File.ReadAllText(path), group);
        }
        catch (Exception ex)
        {
            AppendSystem($"could not read {path}: {ex.Message}");
            return;
        }

        foreach (string line in import.Report().Split('\n')) AppendSystem(line.TrimEnd());

        if (!apply)
        {
            AppendSystem(import.Count > 0
                ? $"nothing has changed yet — run  .import {path} apply  to keep this"
                : "nothing to import");
            return;
        }
        if (import.Count == 0) { AppendSystem("nothing to import"); return; }
        if (ImportRules is null)
        {
            AppendSystem("this tab has no saved profile to import into (quick-connect)");
            return;
        }
        AppendSystem(ImportRules(import)
            ? $"imported — look for the '{group}' group in Settings"
            : "the import could not be saved (see logs)");
    }

    /// <summary>
    /// <c>.idle</c> — read or change the dead-man's switch for this session. Takes effect at
    /// once; the profile's <c>idleGuard</c>/<c>idleGuardSeconds</c> supply the value it starts
    /// with, so this is the knob you reach for mid-session rather than the place it is stored.
    /// </summary>
    private void HandleIdleCommand(string arg)
    {
        IdleGuard guard = _session.IdleGuard;
        arg = arg.Trim().ToLowerInvariant();

        if (arg.Length == 0)
        {
            AppendSystem(guard.Enabled
                ? $"idle guard on, limit {IdleGuard.Describe(guard.Seconds)}"
                  + (guard.HasFired
                      ? " — fired; automation is stopped until you send something"
                      : $", {IdleGuard.Describe(guard.SecondsRemaining)} left")
                : $"idle guard off (limit would be {IdleGuard.Describe(guard.Seconds)})");
            AppendSystem("counts: " + IdleSources.Format(guard.Sources)
                + (guard.HoldPlugins ? "; firing also holds every plugin" : "; firing only tells plugins")
                + " (choose in the Idle button's menu)");
            if (guard.LastCounted is { } c)
                AppendSystem($"last reset: {IdleSources.Describe(c.Source)} '{c.Detail}' at {c.At:HH:mm:ss}");
            if (guard.LastIgnored is { } i)
                AppendSystem($"last ignored: {IdleSources.Describe(i.Source)} '{i.Detail}' at {i.At:HH:mm:ss}");
            return;
        }

        if (arg is "on" or "off")
        {
            guard.Enabled = arg == "on";
            OnPropertyChanged(nameof(IdleGuardEnabled));
            OnPropertyChanged(nameof(IdleStatus));
            PersistIdle();
            AppendSystem(guard.Enabled
                ? $"idle guard on — automation stops after {IdleGuard.Describe(guard.Seconds)} with nothing from you"
                : "idle guard off");
            return;
        }

        // "10m" and "600" both read naturally for a limit of this size
        int mult = arg.EndsWith('m') ? 60 : 1;
        if (int.TryParse(arg.TrimEnd('m', 's'), out int n) && n > 0)
        {
            guard.Seconds = n * mult;
            guard.Enabled = true;
            OnPropertyChanged(nameof(IdleGuardEnabled));
            OnPropertyChanged(nameof(IdleGuardTip));
            OnPropertyChanged(nameof(IdleGuardMinutes));
            OnPropertyChanged(nameof(IdleStatus));
            PersistIdle();
            AppendSystem($"idle guard on, limit {IdleGuard.Describe(guard.Seconds)}"
                + (n * mult != guard.Seconds
                    ? $" (clamped to {IdleGuard.MinSeconds}-{IdleGuard.MaxSeconds}s)" : ""));
            return;
        }

        AppendSystem("usage: .idle | .idle on | .idle off | .idle <seconds> | .idle <n>m");
    }

    /// <summary>Scaffold a new, editable plugin (plugin.json + starter main.lua) under the user
    /// plugins folder, so the user can edit it and Reload. Rescan (by the caller) picks it up.</summary>
    private void ScaffoldNewPlugin(string userRoot)
    {
        try
        {
            Directory.CreateDirectory(userRoot);
            string id = "my-plugin";
            for (int n = 2; Directory.Exists(Path.Combine(userRoot, id)); n++) id = "my-plugin-" + n;
            string dir = Path.Combine(userRoot, id);
            Directory.CreateDirectory(dir);
            // The scaffold is the documentation most authors actually read, so it declares an API
            // range and its permissions rather than leaving both to be discovered later.
            File.WriteAllText(Path.Combine(dir, "plugin.json"),
                "{\n" +
                "  \"id\": \"" + id + "\",\n" +
                "  \"name\": \"" + id + "\",\n" +
                "  \"version\": \"0.1.0\",\n" +
                "  \"mudIds\": [\"*\"],\n" +
                "  \"requires\": { \"scryeApi\": \">=" + Scrye.Core.Plugins.ScryeApi.CurrentText + " <2.0\" },\n" +
                "  \"permissions\": [\"output.read\", \"ui.panels\", \"state.write\"]\n" +
                "}\n");
            File.WriteAllText(Path.Combine(dir, "main.lua"),
                "-- New Scrye plugin. Edit this file, then click Reload in the Plugins panel.\n" +
                "scrye.print(\"" + id + " loaded\")\n\n" +
                "scrye.onLine(function(line)\n" +
                "    -- react to output here; return false to gag a line, a string to rewrite it\n" +
                "end)\n\n" +
                "-- A panel is data, not drawing: describe widgets and bind them to state paths.\n" +
                "-- Colours accept a #RRGGBB literal or a theme token (accent, dim, success,\n" +
                "-- warning, error, info, ...) -- prefer the token so your panel follows the\n" +
                "-- user's colour scheme and renders correctly on the mobile companion.\n" +
                "local P = \"plugin.\" .. scrye.id .. \".\"\n\n" +
                "scrye.setState(P .. \"rows\", \"Example\\tready\")\n\n" +
                "scrye.addPanel{\n" +
                "    title = \"" + id + "\", accent = \"accent\",\n" +
                "    widgets = {\n" +
                "        { type = \"label\", text = \"Hello from " + id + "\", color = \"dim\" },\n" +
                "        -- a list grows and shrinks with its bound value, unlike the fixed widget set\n" +
                "        { type = \"list\", bind = P .. \"rows\" },\n" +
                "    },\n" +
                "}\n");
            AppendSystem($"created plugin '{id}' — edit {Path.Combine(dir, "main.lua")}, then Reload");
        }
        catch (Exception ex) { AppendSystem("could not create plugin: " + ex.Message); }
    }

    /// <summary>Open the user plugins folder in the OS file manager (to drop in downloaded plugins).</summary>
    private void OpenPluginsFolder(string userRoot)
    {
        try
        {
            Directory.CreateDirectory(userRoot);
            System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo { FileName = userRoot, UseShellExecute = true });
        }
        catch (Exception ex) { AppendSystem("could not open plugins folder: " + ex.Message); }
    }

    /// <summary>Handle <c>.tts</c> (toggle) / <c>.tts off</c> / <c>.tts stop</c> / <c>.tts rate N</c>.</summary>
    private void HandleTtsCommand(string arg)
    {
        if (!Services.SpeechService.Supported) { AppendSystem("TTS is not available on this platform yet"); return; }
        string[] parts = arg.Trim().ToLowerInvariant().Split(' ', 2, StringSplitOptions.RemoveEmptyEntries);
        switch (parts.Length == 0 ? "" : parts[0])
        {
            case "":
                TtsEnabled = !TtsEnabled;
                AppendSystem(TtsEnabled ? "TTS on — speaking incoming lines" : "TTS off");
                break;
            case "on": TtsEnabled = true; AppendSystem("TTS on — speaking incoming lines"); break;
            case "off": TtsEnabled = false; AppendSystem("TTS off"); break;
            case "stop": _speech.Stop(); AppendSystem("TTS: stopped speaking"); break;
            case "rate":
                if (parts.Length > 1 && int.TryParse(parts[1], out int r))
                {
                    _speech.Rate = r;
                    AppendSystem($"TTS rate = {_speech.Rate} (-10 slow … +10 fast)");
                }
                else AppendSystem("usage: .tts rate <-10..10>");
                break;
            default: AppendSystem("usage: .tts [on|off|stop|rate N]"); break;
        }
    }

    /// <summary>Hook the app's companion controller up to this world, so <c>.companion</c>
    /// can drive it. Set by <c>MainWindowViewModel</c>; null in tests or if the feature is
    /// compiled out.</summary>
    public CompanionController? CompanionControl { get; set; }

    /// <summary><c>.companion [on|off|status|tailscale|notify]</c> — start or stop the mobile
    /// companion server and report its address.
    ///
    /// <para>The Companion panel in the bottom bar is now the main way in; this stays for
    /// muscle memory and because a keyboard-only path is genuinely quicker mid-session.</para>
    ///
    /// <para>It no longer prints the access token. It used to, and that was a real problem:
    /// scrollback is what session logging writes to disk, so every <c>.companion</c> put a
    /// live credential in a log file. The panel can show it without it ever entering
    /// scrollback, so the command points there instead.</para></summary>
    private void HandleCompanionCommand(string arg)
    {
        if (CompanionControl is not CompanionController c)
        {
            AppendSystem("companion server unavailable");
            return;
        }

        string a = arg.Trim().ToLowerInvariant();

        if (a is "off" or "stop")
        {
            if (!c.IsRunning) { AppendSystem("companion server is not running"); return; }
            _ = StopCompanionAsync(c);
            return;
        }

        if (a is "status")
        {
            AppendSystem(c.IsRunning
                ? $"companion server running at {c.Url}"
                : "companion server stopped");
            if (c.IsRunning && c.TrustedLogin is { } who)
                AppendSystem($"  tailnet login {who} connects without a token");
            if (c.IsRunning) AppendSystem("  token: see the Companion panel (bottom bar)");
            if (c.IsRunning) AppendSystem($"  push devices registered: {c.PushSubscriberCount}");
            AppendSystem($"  this world's sessionId: {SessionId}");
            _ = ReportTailscaleAsync(c);
            return;
        }

        if (a is "tailscale" or "remote")
        {
            _ = ReportTailscaleAsync(c, verbose: true);
            return;
        }

        if (a is "notify" or "push")
        {
            ReportNotifySources(c);
            return;
        }

        if (a is "notify test" or "push test" or "test")
        {
            if (!c.IsRunning) { AppendSystem("companion server is not running"); return; }
            if (c.PushSubscriberCount == 0)
            {
                AppendSystem("no devices registered for notifications");
                AppendSystem("  on the phone: ⋯ menu → Enable notifications");
                AppendSystem("  (iOS only allows this once Scrye is on the home screen)");
                return;
            }
            _ = TestNotifyAsync(c);
            return;
        }

        if (c.IsRunning)
        {
            AppendSystem($"companion server already running at {c.Url}");
            AppendSystem($"  this world's sessionId: {SessionId}");
            CompanionPanel.Open();
            return;
        }

        _ = StartCompanionAsync(c);
    }

    private async Task StartCompanionAsync(CompanionController c)
    {
        try
        {
            await c.StartAsync();
            AppendSystem($"companion server started at {c.Url}");
            if (c.TrustedLogin is { } login)
                AppendSystem($"  tailnet login {login} may connect WITHOUT a token");
            AppendSystem($"  this world's sessionId: {SessionId}");
            AppendSystem("  token and QR code: the Companion panel, opening now");
            AppendSystem("  usage: .companion status | tailscale | notify | notify test | off");
            CompanionPanel.Open();
        }
        catch (Exception ex)
        {
            // Most likely the port is already taken. Report it rather than failing silently.
            AppendSystem($"companion server failed to start: {ex.Message}");
        }
    }

    /// <summary>List everything that can raise a notification for this world.
    ///
    /// <para>Worth having as a command rather than only a per-trigger checkbox: once
    /// notifications reach a phone, "what will buzz my pocket?" is a question you want
    /// answered in one place, not by clicking through every rule.</para></summary>
    private void ReportNotifySources(CompanionController c)
    {
        // The trigger list is loop-owned (a reload replaces it there): copy it on the loop,
        // report on the UI thread, the same hop the .mip/.gmcp reports make.
        _session.Post(() =>
        {
            IReadOnlyList<(Scrye.Core.Automation.TriggerDef Def, bool Enabled)> notifying =
                _session.Automation.NotifyingTriggers;   // a fresh list: safe to hand over
            Dispatcher.UIThread.Post(() => ReportNotifySources(c, notifying));
        });
    }

    private void ReportNotifySources(CompanionController c,
        IReadOnlyList<(Scrye.Core.Automation.TriggerDef Def, bool Enabled)> notifying)
    {
        if (notifying.Count == 0)
        {
            AppendSystem("no triggers in this world are set to Notify");
        }
        else
        {
            AppendSystem($"{notifying.Count} trigger(s) set to Notify:");
            foreach ((Scrye.Core.Automation.TriggerDef def, bool enabled) in notifying)
            {
                string name = string.IsNullOrWhiteSpace(def.Name) ? "(unnamed)" : def.Name;
                string group = string.IsNullOrWhiteSpace(def.Group) ? "" : $" [{def.Group}]";
                string state = enabled ? "" : "  (DISABLED)";
                AppendSystem($"  {name}{group}: {def.Pattern}{state}");
            }
        }

        // Plugin code is arbitrary, so there is no honest way to enumerate its notify calls
        // — but saying nothing would make this list look complete when it is not.
        AppendSystem("plugins may also notify via scrye.notify(); those are not listed here");

        if (c.IsRunning)
        {
            AppendSystem($"phone devices registered: {c.PushSubscriberCount}");
            AppendSystem("  '.companion notify test' sends a test notification");
        }
        else
        {
            AppendSystem("companion server is stopped — notifications stay on this PC");
        }
    }

    private async Task TestNotifyAsync(CompanionController c)
    {
        AppendSystem($"sending a test notification to {c.PushSubscriberCount} device(s)...");
        try
        {
            var outcome = await c.TestNotifyAsync();
            AppendSystem(outcome.ToString());
            if (outcome.Delivered == 0 && outcome.Failed == 0 && outcome.Expired == 0)
                AppendSystem("no devices are registered — tap 'Enable notifications' in the companion app on the phone");
        }
        catch (Exception ex)
        {
            AppendSystem($"notification failed: {ex.Message}");
        }
    }

    /// <summary>Put text on the system clipboard.
    ///
    /// <para>Reached through the application lifetime rather than a visual, because a view
    /// model has no control to walk up from. Failures are swallowed: a clipboard that is
    /// locked by another process is a normal Windows occurrence and not worth an error
    /// dialog over a copy button.</para></summary>
    internal static void CopyToClipboard(string text)
    {
        try
        {
            if (Avalonia.Application.Current?.ApplicationLifetime
                is Avalonia.Controls.ApplicationLifetimes.IClassicDesktopStyleApplicationLifetime desktop
                && desktop.MainWindow?.Clipboard is { } clipboard)
            {
                _ = clipboard.SetTextAsync(text);
            }
        }
        catch
        {
            // Nothing useful to do; the value is still visible in the panel to copy by hand.
        }
    }

    private async Task StopCompanionAsync(CompanionController c)
    {
        try
        {
            await c.StopAsync();
            AppendSystem("companion server stopped");
            CompanionPanel.NotifyStateChanged();
        }
        catch (Exception ex)
        {
            AppendSystem($"companion server failed to stop cleanly: {ex.Message}");
        }
    }

    /// <summary>Report how a phone would reach this server from outside the machine.
    ///
    /// <para>Scrye stays bound to loopback and Tailscale's own proxy terminates TLS in front
    /// of it (companion design §5, §7.1). That keeps certificate <em>renewal</em> out of this
    /// codebase entirely — Let's Encrypt certs last 90 days, and a manually installed one
    /// would break the phone silently the day it lapsed.</para>
    ///
    /// <para>The serve command is printed, never run: it changes the user's tailnet
    /// configuration and its first invocation opens a browser consent page.</para></summary>
    private async Task ReportTailscaleAsync(CompanionController c, bool verbose = false)
    {
        Scrye.Companion.Server.Tailscale.TailscaleStatus ts =
            await Scrye.Companion.Server.Tailscale.TailscaleInfo.QueryAsync();

        if (!ts.Installed)
        {
            if (verbose)
            {
                AppendSystem("tailscale is not installed — it is what lets a phone reach this");
                AppendSystem("  see docs/Scrye-Companion-Setup.md for the walkthrough");
            }
            return;
        }

        if (!ts.Running || ts.DnsName is null)
        {
            AppendSystem($"tailscale: {ts.Detail}");
            return;
        }

        AppendSystem($"tailscale node: {ts.DnsName}");
        AppendSystem($"  phone URL (once serving): {ts.PublicUrl}");
        AppendSystem("  to start the TLS proxy, run in a terminal:");
        AppendSystem($"    {Scrye.Companion.Server.Tailscale.TailscaleInfo.ServeCommand(4747)}");
        if (verbose)
            AppendSystem($"    (stop it with: {Scrye.Companion.Server.Tailscale.TailscaleInfo.ServeOffCommand(4747)})");
    }

    /// <summary>Handle <c>.log</c> / <c>.log html</c> / <c>.log off</c>. Bare <c>.log</c> toggles.</summary>
    /// <summary>Start the automatic transcript on connect, when the profile asks for one.
    ///
    /// <para>Two deliberate restraints. It never restarts a log that is already running, so an
    /// auto-reconnect continues the same file rather than littering the folder with a fragment
    /// per dropped connection. And <c>.log off</c> stays off for the rest of the session —
    /// switching logging back on because the link blipped would ignore an explicit instruction,
    /// on a feature whose entire point is the user deciding what gets written to disk.</para></summary>
    private void MaybeAutoLog()
    {
        if (!_session.Profile.AutoLog || _logging || _loggingDeclined) return;
        try
        {
            string path = _session.StartLogging(_session.AutoLogFormat(), fileStem: _session.AutoLogStem());
            _logging = true;
            AppendSystem($"logging to {path}");
        }
        catch (System.Exception ex)
        {
            // A full disk or a read-only logs folder must not stop you playing.
            AppendSystem($"could not start the session log: {ex.Message}");
        }
    }

    /// <summary>Set once ".log off" is used, so auto-logging does not undo that on reconnect.</summary>
    private bool _loggingDeclined;

    private void HandleLogCommand(string arg)
    {
        string a = arg.Trim().ToLowerInvariant();
        if (a is "off" or "stop")
        {
            _loggingDeclined = true;          // and stay off, even across a reconnect
            if (_logging) { _session.StopLogging(); _logging = false; AppendSystem("logging stopped"); }
            else AppendSystem("not currently logging");
            return;
        }
        if (_logging && a.Length == 0)   // bare .log while logging → toggle off
        {
            _loggingDeclined = true;
            _session.StopLogging(); _logging = false; AppendSystem("logging stopped"); return;
        }
        LogFormat fmt = a.Contains("htm") ? LogFormat.Html : LogFormat.Text;
        _loggingDeclined = false;         // asking for it back re-arms auto-logging too
        string path;
        try { path = _session.StartLogging(fmt); }
        catch (System.Exception ex)
        {
            // a read-only or missing logs folder, a full disk - said, never thrown at the input box
            AppendSystem($"could not start logging: {ex.Message}");
            return;
        }
        _logging = true;
        AppendSystem($"logging ({fmt.ToString().ToLowerInvariant()}) to {path}");
    }

    public async ValueTask DisposeAsync()
    {
        _flushTimer.Stop();
        _notes?.Close();
        SaveHistory();        // first, before any await: app exit only waits so long
        _disposed = true;     // the Disconnected that the teardown raises has nothing to add
        _speech.Dispose();
        var floats = new List<Window>(_floatWindows.Values);
        _floatWindows.Clear();   // cleared first so Closed handlers don't re-dock during teardown
        foreach (Window w in floats) { try { w.Close(); } catch { } }
        Replay.Stop();
        _session.Events.Emitted -= Debugger.Enqueue;
        // Stop the session loop FIRST. Plugins, the script host and the HUD's state watchers
        // are all entered from the loop; freeing them while it may still be mid-callback
        // (closing a tab during a burst of output) would free a native Lua state under a
        // running call, or change collections the loop is iterating. Once this returns the
        // loop has exited, so the teardown below is single-threaded again. The await resumes
        // on the caller's (UI) thread, which Hud.Dispose and plugin panel removal need.
        await _session.DisposeAsync();
        _plugins.Dispose();
        _scriptHost.Dispose();   // frees the world-script Lua state (native since Phase 5)
        Hud.Dispose();
        _session.GmcpAudit.SaveShape();   // the loop has stopped: nothing else touches it now
    }
}

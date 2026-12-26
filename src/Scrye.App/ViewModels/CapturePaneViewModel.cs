using System;
using Scrye.Core.Text;

namespace Scrye.App.ViewModels;

/// <summary>Where a capture pane lives: tabbed under the output, tabbed on the
/// right side, floating in its own window, or tabbed above the output (Top - added last,
/// so the names stored in a saved layout keep meaning what they meant).</summary>
public enum PaneDock { Bottom, Right, Floating, Top }

/// <summary>
/// One named capture pane (created by a trigger's "capture to pane" or
/// <c>scrye.capture</c>). Owns its own scrollback; renders through the same
/// <c>TerminalPane</c> control wherever it is docked. <see cref="Unread"/> counts
/// lines that arrived while the tab wasn't selected — the badge on the tab header.
/// The move/close commands drive the tab's right-click menu; the world wires
/// <see cref="MoveRequested"/>/<see cref="CloseRequested"/> and does the actual work.
/// </summary>
public sealed class CapturePaneViewModel : ViewModelBase
{
    public string Name { get; }
    public ScrollbackBuffer Buffer { get; } = new();

    /// <summary>Set on the Notes pane, which docks and floats like a capture pane but holds text you
    /// type; nothing is captured into it.</summary>
    public NotesViewModel? Notes { get; init; }
    public bool IsNotes => Notes is not null;

    /// <summary>Where "Add to notes" on this pane's lines goes: the world's notes.</summary>
    public Controls.NoteTarget? NoteTarget { get; init; }

    /// <summary>Font settings mirrored from the world so the pane matches the main output.</summary>
    public Avalonia.Media.FontFamily FontFamily { get; }
    public double FontSize { get; }

    public Action<CapturePaneViewModel, PaneDock>? MoveRequested { get; set; }
    public Action<CapturePaneViewModel>? CloseRequested { get; set; }

    public RelayCommand MoveBottomCommand { get; }
    public RelayCommand MoveRightCommand { get; }
    public RelayCommand MoveTopCommand { get; }
    public RelayCommand FloatCommand { get; }
    public RelayCommand CloseCommand { get; }

    public CapturePaneViewModel(string name, Avalonia.Media.FontFamily fontFamily, double fontSize)
    {
        Name = name;
        FontFamily = fontFamily;
        FontSize = fontSize;
        MoveBottomCommand = new RelayCommand(() => MoveRequested?.Invoke(this, PaneDock.Bottom));
        MoveRightCommand = new RelayCommand(() => MoveRequested?.Invoke(this, PaneDock.Right));
        MoveTopCommand = new RelayCommand(() => MoveRequested?.Invoke(this, PaneDock.Top));
        FloatCommand = new RelayCommand(() => MoveRequested?.Invoke(this, PaneDock.Floating));
        CloseCommand = new RelayCommand(() => CloseRequested?.Invoke(this));
        ToggleSettingsCommand = new RelayCommand(() =>
        {
            // the gear on a tab that is not open opens it, with the settings
            bool wasOpen = IsOpen?.Invoke(this) ?? true;
            if (!wasOpen) OpenRequested?.Invoke(this);
            SettingsOpen = !wasOpen || !SettingsOpen;
        });
        CloseSettingsCommand = new RelayCommand(() => SettingsOpen = false);
        SettingsPanels.CollectionChanged += (_, _) => RaiseSettingsChanged();
    }

    private PaneDock _dock = PaneDock.Bottom;
    /// <summary>Current zone; set by the world's PlacePane (persisted in the layout).</summary>
    public PaneDock Dock { get => _dock; set { if (SetField(ref _dock, value)) RaiseSettingsChanged(); } }

    // ---- settings a plugin supplies for this pane (addPanel pane = "...", API 1.28) ------

    /// <summary>The panels docked into this pane; kept by the world (LinkPanePanels).</summary>
    public System.Collections.ObjectModel.ObservableCollection<HudPanelViewModel> SettingsPanels { get; } = new();

    /// <summary>A link in the pane's lines was clicked: (command, put it in the box only).</summary>
    public Action<string, bool>? LinkClicked { get; set; }
    public Func<CapturePaneViewModel, bool>? IsOpen { get; set; }
    public Action<CapturePaneViewModel>? OpenRequested { get; set; }
    public RelayCommand ToggleSettingsCommand { get; }
    public RelayCommand CloseSettingsCommand { get; }

    private bool _settingsOpen;
    public bool SettingsOpen
    {
        get => _settingsOpen;
        set { if (SetField(ref _settingsOpen, value)) RaiseSettingsChanged(); }
    }

    public bool HasSettings => SettingsPanels.Count > 0;
    public bool ShowSettings => HasSettings && _settingsOpen;
    public bool ShowFloatGear => HasSettings && _dock == PaneDock.Floating && !_settingsOpen;
    public string SettingsTitle => $"{Name} settings";
    public string SettingsTip => _settingsOpen ? $"Close the {Name} settings" : $"{Name} settings";

    // beside the lines where there is width for both; under them in the narrow right zone and in
    // a floating window, which is seldom wide enough to share
    private bool Under => _dock is PaneDock.Right or PaneDock.Floating;
    public Avalonia.Controls.Dock SettingsDock => Under ? Avalonia.Controls.Dock.Bottom : Avalonia.Controls.Dock.Right;
    public double SettingsWidth
    {
        get
        {
            if (Under) return double.NaN;
            double w = 0;
            foreach (HudPanelViewModel p in SettingsPanels) w = Math.Max(w, p.Width);
            return w + 30;                       // padding, edge and scroll bar
        }
    }
    public double SettingsMaxHeight => _dock == PaneDock.Right ? 340 : Under ? 220 : double.PositiveInfinity;
    public Avalonia.Thickness SettingsEdge => Under ? new(0, 1, 0, 0) : new(1, 0, 0, 0);

    internal void RaiseSettingsChanged()
    {
        foreach (string p in new[] { nameof(HasSettings), nameof(ShowSettings), nameof(ShowFloatGear), nameof(SettingsTip),
                                     nameof(SettingsDock), nameof(SettingsWidth), nameof(SettingsMaxHeight), nameof(SettingsEdge) })
            OnPropertyChanged(p);
    }

    /// <summary>The zone it was last docked in (not Floating): where closing its float window
    /// puts it back - a pane floated from the top goes back to the top. Session only.</summary>
    public PaneDock LastDocked { get; set; } = PaneDock.Bottom;

    private int _unread;
    public int Unread
    {
        get => _unread;
        set
        {
            if (SetField(ref _unread, value)) OnPropertyChanged(nameof(HasUnread));
        }
    }

    public bool HasUnread => _unread > 0;

    private bool _showTimestamps;
    /// <summary>Mirrors the world's timestamp toggle (".ts").</summary>
    public bool ShowTimestamps { get => _showTimestamps; set => SetField(ref _showTimestamps, value); }
}

using System.Collections.ObjectModel;
using Scrye.Core.Automation;
using Scrye.Core.Profiles;

namespace Scrye.App.ViewModels;

/// <summary>Backs the layer settings form: the scalar connection fields plus the
/// layer's triggers, aliases, and timers (edited as master/detail lists). Edits ONE
/// <see cref="ProfileLayer"/> — a MUD, an account, or a character — identified by
/// <see cref="TargetKind"/> + <see cref="ParentMud"/>/<see cref="ParentAccount"/>;
/// empty scalar fields stay null and inherit from the parent layers.</summary>
public sealed class WorldEditorViewModel : ViewModelBase
{
    private readonly ProfileLayer _layer;

    // Both settable, because Save no longer closes the form. A second save of the same open
    // editor must not re-create the layer or try to rename it from a name that is now stale:
    // after the first save this IS the layer called OriginalName, and it is no longer new.
    public bool IsNew { get; private set; }
    public string OriginalName { get; private set; }

    /// <summary>Called after a successful save so the still-open form describes what is now on
    /// disk. Saving twice, or renaming twice in a row, then behaves like saving once.</summary>
    public void MarkSaved(string savedName)
    {
        bool wasNew = IsNew;
        IsNew = false;
        OriginalName = savedName;
        Name = savedName;                       // a blank name fell back to "New MUD" etc.
        if (wasNew) OnPropertyChanged(nameof(Title));   // "New MUD" becomes "Edit MUD"
    }

    public LayerKind TargetKind { get; }
    /// <summary>The MUD this account/character belongs to (null when editing a MUD).</summary>
    public string? ParentMud { get; }
    /// <summary>The account this character belongs to (null = directly on the MUD).</summary>
    public string? ParentAccount { get; }

    private string KindLabel => TargetKind switch
    {
        LayerKind.Account => "Account",
        LayerKind.Character => "Character",
        _ => "MUD",
    };

    public string Title => (IsNew ? "New " : "Edit ") + KindLabel;

    public string Subtitle => TargetKind switch
    {
        LayerKind.Account =>
            $"Account on {ParentMud} — settings and rules here are shared by every character in this account. Empty fields inherit from the MUD.",
        LayerKind.Character => ParentAccount is null
            ? $"Character on {ParentMud} — empty fields inherit from the MUD."
            : $"Character in {ParentAccount} on {ParentMud} — empty fields inherit from the account and MUD.",
        _ => "Connection, shared triggers and rules for everyone on this MUD.",
    };

    private string _name;
    public string Name { get => _name; set => SetField(ref _name, value); }
    private string _host;
    public string Host { get => _host; set => SetField(ref _host, value); }
    private string _port;
    public string Port { get => _port; set => SetField(ref _port, value); }
    private string _username;
    public string Username { get => _username; set => SetField(ref _username, value); }

    /// <summary>New password to store for auto-login. Never pre-filled; blank = keep the
    /// existing stored secret. Saved to the OS credential store, not the profile json.</summary>
    private string _password = "";
    public string Password { get => _password; set => SetField(ref _password, value); }

    /// <summary>The layer's existing credential-store key (null = none stored yet).</summary>
    public string? ExistingPasswordRef { get; }

    public string PasswordHint => ExistingPasswordRef is not null
        ? "a password is stored — leave blank to keep it"
        : !CredentialStore.Available
            ? "can't be saved on this system — you'll be asked at login"
            : System.OperatingSystem.IsWindows()
                ? "stored in Windows Credential Manager, not in the profile file"
                : "stored in your keyring (Secret Service), not in the profile file";
    private string _encoding;
    public string Encoding { get => _encoding; set => SetField(ref _encoding, value); }
    private bool _useTls;
    public bool UseTls { get => _useTls; set => SetField(ref _useTls, value); }
    private bool _acceptSelfSigned;
    /// <summary>Accept a certificate that does not verify (only with TLS). Was implied by TLS
    /// until 1.10.7; a profile saved before then loads with it ticked, so nothing changes
    /// under it until you untick it.</summary>
    public bool AcceptSelfSigned { get => _acceptSelfSigned; set => SetField(ref _acceptSelfSigned, value); }
    private bool _enableMip;
    public bool EnableMip { get => _enableMip; set => SetField(ref _enableMip, value); }

    // Default ON, and stored as null when on, so a world that never thought about GMCP still
    // gets it: the option is negotiation-gated, so it costs nothing where the server is silent.
    private bool _enableGmcp = true;
    public bool EnableGmcp { get => _enableGmcp; set => SetField(ref _enableGmcp, value); }
    private bool _enableMxp;
    public bool EnableMxp { get => _enableMxp; set => SetField(ref _enableMxp, value); }
    private bool _enableMsp;
    public bool EnableMsp { get => _enableMsp; set => SetField(ref _enableMsp, value); }
    // What every telnet TTYPE ask is answered with. Blank = the MTTS cycle (Scrye / XTERM /
    // MTTS). Some MUDs choose what to send by the client name they recognise.
    private string _terminalType = "";
    public string TerminalType { get => _terminalType; set => SetField(ref _terminalType, value); }

    /// <summary>Connect again by itself after a drop. The form shows what is in EFFECT, so on an
    /// account or character that says nothing itself this is the MUD's choice; only a value that
    /// differs from the inherited one is stored.</summary>
    private bool _autoReconnect;
    private readonly bool _inheritedAutoReconnect;
    public bool AutoReconnect { get => _autoReconnect; set => SetField(ref _autoReconnect, value); }

    /// <summary>Write a transcript automatically whenever this world connects.</summary>
    private bool _autoLog;
    public bool AutoLog { get => _autoLog; set => SetField(ref _autoLog, value); }

    /// <summary>True for HTML (colours preserved), false for plain text.</summary>
    private bool _autoLogHtml;
    public bool AutoLogHtml { get => _autoLogHtml; set => SetField(ref _autoLogHtml, value); }

    /// <summary>Chat channels this world may relay into whichever tab is in front: a
    /// comma-separated list, "*" for all, blank for none. Empty here means "inherit"; the
    /// resolved default is "Tell". See WorldProfile.RelayChannels.</summary>
    private string _relayChannels = "";
    public string RelayChannels { get => _relayChannels; set => SetField(ref _relayChannels, value); }

    // ---- rule collections (master/detail) ----
    public ObservableCollection<TriggerRowViewModel> Triggers { get; } = new();
    public ObservableCollection<AliasRowViewModel> Aliases { get; } = new();
    public ObservableCollection<TimerRowViewModel> Timers { get; } = new();
    public ObservableCollection<SequenceRowViewModel> Sequences { get; } = new();

    // Sorted / filterable / grouped views over the collections above — display only, so the
    // saved order is untouched. Same shape as the global settings dialog.
    public RuleListViewModel TriggerList { get; }
    public RuleListViewModel AliasList { get; }
    public RuleListViewModel TimerList { get; }
    public RuleListViewModel SequenceList { get; }

    public TriggerRowViewModel? SelectedTrigger
    { get => TriggerList.SelectedRow as TriggerRowViewModel; set => TriggerList.Select(value); }
    public AliasRowViewModel? SelectedAlias
    { get => AliasList.SelectedRow as AliasRowViewModel; set => AliasList.Select(value); }
    public TimerRowViewModel? SelectedTimer
    { get => TimerList.SelectedRow as TimerRowViewModel; set => TimerList.Select(value); }
    public SequenceRowViewModel? SelectedSequence
    { get => SequenceList.SelectedRow as SequenceRowViewModel; set => SequenceList.Select(value); }

    public RelayCommand AddTriggerCommand { get; }
    public RelayCommand RemoveTriggerCommand { get; }
    /// <summary>The selected trigger as plugin Lua, on the clipboard (Scrye.Core.Automation.RuleLua).</summary>
    public RelayCommand CopyTriggerLuaCommand { get; }
    public RelayCommand AddAliasCommand { get; }
    public RelayCommand RemoveAliasCommand { get; }
    /// <summary>The selected alias as plugin Lua, on the clipboard (Scrye.Core.Automation.RuleLua).</summary>
    public RelayCommand CopyAliasLuaCommand { get; }
    public RelayCommand AddTimerCommand { get; }
    public RelayCommand RemoveTimerCommand { get; }
    /// <summary>The selected timer as plugin Lua, on the clipboard (Scrye.Core.Automation.RuleLua).</summary>
    public RelayCommand CopyTimerLuaCommand { get; }
    public RelayCommand AddSequenceCommand { get; }
    public RelayCommand RemoveSequenceCommand { get; }

    /// <summary>The "Move to…" picker shared by every rule tab (RuleMoveBox). The host fills its
    /// targets when it opens the form, and applies what it queued when the form is saved.</summary>
    public RuleMoveBox Moves { get; } = new();
    public RelayCommand MoveTriggerCommand { get; }
    public RelayCommand MoveAliasCommand { get; }
    public RelayCommand MoveTimerCommand { get; }
    public RelayCommand MoveSequenceCommand { get; }

    /// <summary>The layer this form edits, as a move target - null while it is new (it has no
    /// file yet, so it is not among the targets either).</summary>
    public RuleHome? Home => IsNew ? null : TargetKind switch
    {
        LayerKind.Mud => new RuleHome(LayerKind.Mud, OriginalName),
        LayerKind.Account => new RuleHome(LayerKind.Account, ParentMud, OriginalName),
        _ => new RuleHome(LayerKind.Character, ParentMud, ParentAccount, OriginalName),
    };

    public WorldEditorViewModel(string name, ProfileLayer? layer, bool isNew,
                                LayerKind kind = LayerKind.Mud,
                                string? parentMud = null, string? parentAccount = null,
                                bool inheritedAutoReconnect = true)
    {
        IsNew = isNew;
        OriginalName = name;
        TargetKind = kind;
        ParentMud = parentMud;
        ParentAccount = parentAccount;
        _layer = layer ?? new ProfileLayer { Kind = kind };
        ExistingPasswordRef = _layer.PasswordRef;
        _name = name;
        _host = _layer.Host ?? "";
        // MUD layers get a concrete default port; deeper layers stay blank = inherit.
        _port = _layer.Port?.ToString() ?? (kind == LayerKind.Mud ? "23" : "");
        _username = _layer.Username ?? "";
        _encoding = _layer.EncodingName ?? (kind == LayerKind.Mud ? "utf-8" : "");
        _useTls = _layer.UseTls ?? false;
        _acceptSelfSigned = _layer.AcceptInvalidCertificates ?? false;
        _enableMip = _layer.EnableMip ?? false;
        _enableGmcp = _layer.EnableGmcp ?? true;
        _enableMxp = _layer.EnableMxp ?? true;   // on by default; negotiation-gated anyway
        _enableMsp = _layer.EnableMsp ?? true;   // on by default; !!SOUND lines are unambiguous
        _terminalType = _layer.TerminalType ?? "";
        _relayChannels = _layer.RelayChannels ?? "";   // blank = inherit (resolves to "Tell")
        _inheritedAutoReconnect = inheritedAutoReconnect;
        _autoReconnect = _layer.AutoReconnect ?? inheritedAutoReconnect;
        _autoLog = _layer.AutoLog ?? false;
        _autoLogHtml = (_layer.AutoLogFormat ?? "").StartsWith("htm", StringComparison.OrdinalIgnoreCase);

        foreach (TriggerDef t in _layer.Triggers) Triggers.Add(new TriggerRowViewModel(t));
        foreach (AliasDef a in _layer.Aliases) Aliases.Add(new AliasRowViewModel(a));
        foreach (TimerDef tm in _layer.Timers) Timers.Add(new TimerRowViewModel(tm));
        foreach (SequenceSpec s in _layer.Sequences) Sequences.Add(new SequenceRowViewModel(s));

        TriggerList  = new RuleListViewModel(Triggers,  o => ((TriggerRowViewModel)o).Name,
                                             o => ((TriggerRowViewModel)o).Pattern,
                                             o => ((TriggerRowViewModel)o).Group);
        AliasList    = new RuleListViewModel(Aliases,   o => ((AliasRowViewModel)o).Name,
                                             o => ((AliasRowViewModel)o).Pattern,
                                             o => ((AliasRowViewModel)o).Group);
        TimerList    = new RuleListViewModel(Timers,    o => ((TimerRowViewModel)o).Name,
                                             o => ((TimerRowViewModel)o).Send,
                                             o => ((TimerRowViewModel)o).Group);
        SequenceList = new RuleListViewModel(Sequences, o => ((SequenceRowViewModel)o).Name,
                                             o => ((SequenceRowViewModel)o).Source);

        AddTriggerCommand = new RelayCommand(() =>
        {
            var row = new TriggerRowViewModel { Name = UniqueName("trigger", Triggers, r => r.Name), Pattern = "*" };
            Triggers.Add(row); SelectedTrigger = row;
        });
        RemoveTriggerCommand = new RelayCommand(() => { if (SelectedTrigger is not null) Triggers.Remove(SelectedTrigger); });
        CopyTriggerLuaCommand = new RelayCommand(() =>
        {
            if (SelectedTrigger is not null)
                WorldViewModel.CopyToClipboard(Scrye.Core.Automation.RuleLua.Trigger(SelectedTrigger.ToDef()));
        });

        AddAliasCommand = new RelayCommand(() =>
        {
            var row = new AliasRowViewModel { Name = UniqueName("alias", Aliases, r => r.Name), Pattern = "" };
            Aliases.Add(row); SelectedAlias = row;
        });
        RemoveAliasCommand = new RelayCommand(() => { if (SelectedAlias is not null) Aliases.Remove(SelectedAlias); });
        CopyAliasLuaCommand = new RelayCommand(() =>
        {
            if (SelectedAlias is not null)
                WorldViewModel.CopyToClipboard(Scrye.Core.Automation.RuleLua.Alias(SelectedAlias.ToDef()));
        });

        AddTimerCommand = new RelayCommand(() =>
        {
            var row = new TimerRowViewModel { Name = UniqueName("timer", Timers, r => r.Name), IntervalText = "5" };
            Timers.Add(row); SelectedTimer = row;
        });
        RemoveTimerCommand = new RelayCommand(() => { if (SelectedTimer is not null) Timers.Remove(SelectedTimer); });
        CopyTimerLuaCommand = new RelayCommand(() =>
        {
            if (SelectedTimer is not null)
                WorldViewModel.CopyToClipboard(Scrye.Core.Automation.RuleLua.Timer(SelectedTimer.ToDef()));
        });

        AddSequenceCommand = new RelayCommand(() =>
        {
            var row = new SequenceRowViewModel { Name = UniqueName("walk", Sequences, r => r.Name), Source = "north; north; east" };
            Sequences.Add(row); SelectedSequence = row;
        });
        RemoveSequenceCommand = new RelayCommand(() => { if (SelectedSequence is not null) Sequences.Remove(SelectedSequence); });

        // Move: off this form now, onto the picked layer when the form is saved. The list keeps
        // a removed row as its selection (the detail pane would go on showing it), so the row
        // must still BE in the list - a second press must not queue it twice - and the
        // selection is cleared once it is gone.
        MoveTriggerCommand = new RelayCommand(() =>
        {
            if (SelectedTrigger is { } r && Triggers.Contains(r) && Moves.Queue(r.ToDef(), "trigger", r.Name))
            { Triggers.Remove(r); SelectedTrigger = null; }
        });
        MoveAliasCommand = new RelayCommand(() =>
        {
            if (SelectedAlias is { } r && Aliases.Contains(r) && Moves.Queue(r.ToDef(), "alias", r.Name))
            { Aliases.Remove(r); SelectedAlias = null; }
        });
        MoveTimerCommand = new RelayCommand(() =>
        {
            if (SelectedTimer is { } r && Timers.Contains(r) && Moves.Queue(r.ToDef(), "timer", r.Name))
            { Timers.Remove(r); SelectedTimer = null; }
        });
        MoveSequenceCommand = new RelayCommand(() =>
        {
            if (SelectedSequence is { } r && Sequences.Contains(r) && Moves.Queue(r.ToSpec(), "sequence", r.Name))
            { Sequences.Remove(r); SelectedSequence = null; }
        });
    }

    private static string UniqueName<T>(string stem, ObservableCollection<T> rows, System.Func<T, string> nameOf)
    {
        var taken = new HashSet<string>(System.StringComparer.OrdinalIgnoreCase);
        foreach (T r in rows) taken.Add(nameOf(r));
        for (int i = 1; ; i++)
        {
            string candidate = $"{stem}{i}";
            if (!taken.Contains(candidate)) return candidate;
        }
    }

    /// <summary>Fold every edited field — scalars and rule lists — back into the layer.</summary>
    public ProfileLayer ToLayer()
    {
        int.TryParse(Port, out int port);
        _layer.Kind = TargetKind;
        _layer.Name = Name;
        _layer.Host = string.IsNullOrWhiteSpace(Host) ? null : Host.Trim();
        // Blank port on an account/character layer stays null and inherits.
        _layer.Port = port > 0 ? port : (TargetKind == LayerKind.Mud ? 23 : null);
        _layer.Username = string.IsNullOrWhiteSpace(Username) ? null : Username.Trim();
        _layer.EncodingName = string.IsNullOrWhiteSpace(Encoding) ? null : Encoding.Trim();
        _layer.UseTls = UseTls ? true : null;
        _layer.AcceptInvalidCertificates = UseTls && AcceptSelfSigned ? true : null;
        _layer.EnableMip = EnableMip ? true : null;
        _layer.EnableGmcp = EnableGmcp ? null : false;   // on is the default; only "off" is a choice
        _layer.EnableMxp = EnableMxp ? null : false;   // default-on: only an explicit OFF is stored
        _layer.EnableMsp = EnableMsp ? null : false;   // same default-on rule
        _layer.TerminalType = string.IsNullOrWhiteSpace(TerminalType) ? null : TerminalType.Trim();
        // Blank means inherit, so it stores null. "none" is how you say an explicit OFF that a
        // shallower layer cannot un-say — an empty string would read as "inherit" on reload.
        // Off is the inherited default, so only an explicit ON is stored; the format only
        // matters when logging is on, so it is not written otherwise.
        _layer.AutoReconnect = AutoReconnect == _inheritedAutoReconnect ? null : AutoReconnect;
        _layer.AutoLog = AutoLog ? true : null;
        _layer.AutoLogFormat = AutoLog ? (AutoLogHtml ? "html" : "text") : null;
        _layer.RelayChannels = string.IsNullOrWhiteSpace(RelayChannels)
            ? null
            : (RelayChannels.Trim().Equals("none", StringComparison.OrdinalIgnoreCase)
                ? "" : RelayChannels.Trim());

        _layer.Triggers = BuildTriggers();
        _layer.Aliases = BuildAliases();
        _layer.Timers = BuildTimers();
        _layer.Sequences = BuildSequences();
        return _layer;
    }

    private System.Collections.Generic.List<SequenceSpec> BuildSequences()
    {
        var list = new System.Collections.Generic.List<SequenceSpec>();
        foreach (SequenceRowViewModel r in Sequences)
            if (!string.IsNullOrWhiteSpace(r.Name)) list.Add(r.ToSpec());
        return list;
    }

    private System.Collections.Generic.List<TriggerDef> BuildTriggers()
    {
        var list = new System.Collections.Generic.List<TriggerDef>();
        foreach (TriggerRowViewModel r in Triggers)
            if (!string.IsNullOrWhiteSpace(r.Name)) list.Add(r.ToDef());
        return list;
    }

    private System.Collections.Generic.List<AliasDef> BuildAliases()
    {
        var list = new System.Collections.Generic.List<AliasDef>();
        foreach (AliasRowViewModel r in Aliases)
            if (!string.IsNullOrWhiteSpace(r.Name)) list.Add(r.ToDef());
        return list;
    }

    private System.Collections.Generic.List<TimerDef> BuildTimers()
    {
        var list = new System.Collections.Generic.List<TimerDef>();
        foreach (TimerRowViewModel r in Timers)
            if (!string.IsNullOrWhiteSpace(r.Name)) list.Add(r.ToDef());
        return list;
    }
}

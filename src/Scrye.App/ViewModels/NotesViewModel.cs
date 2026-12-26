using System;
using System.Collections.Generic;
using System.ComponentModel;
using Avalonia.Threading;
using Scrye.Core.Session;
using Scrye.Core.Text;

namespace Scrye.App.ViewModels;

/// <summary>One page of the Notes pane, over the file it is kept in.</summary>
public sealed class NotesPageViewModel : ViewModelBase
{
    private readonly NotesViewModel _owner;
    public NoteFile File { get; }
    public string Name { get; }
    public string Tip { get; }

    public NotesPageViewModel(NotesViewModel owner, string name, string tip, NoteFile file)
    {
        _owner = owner;
        Name = name;
        File = file;
        Tip = tip + Environment.NewLine + file.FilePath;
        File.PropertyChanged += OnFileChanged;
    }

    /// <summary>Two-way with the text box.</summary>
    public string Text { get => File.Text; set => File.Text = value; }

    private bool _isSelected;
    /// <summary>Two-way with the page's button. A press on the page already shown would pop its
    /// button out, so that is put back - after the press, or the button does not notice.</summary>
    public bool IsSelected
    {
        get => _isSelected;
        set
        {
            if (!SetField(ref _isSelected, value)) return;
            if (value) _owner.Selected = this;
            else if (ReferenceEquals(_owner.Selected, this)) Dispatcher.UIThread.Post(SyncSelected);
        }
    }
    internal void SyncSelected() => IsSelected = ReferenceEquals(_owner.Selected, this);

    /// <summary>Send marked text to the MUD, a line at a time.</summary>
    public void Send(string text) => _owner.Send(text);

    private void OnFileChanged(object? sender, PropertyChangedEventArgs e)
    {
        if (e.PropertyName == nameof(NoteFile.Text)) { OnPropertyChanged(nameof(Text)); _owner.SaveSoon(); }
        else _owner.RaiseStatus();
    }

    internal void Detach() => File.PropertyChanged -= OnFileChanged;
}

/// <summary>
/// The Notes pane's content: free text for this character and for every character on the MUD.
/// It saves itself about a second after a change, and when the tab closes.
/// </summary>
public sealed class NotesViewModel : ViewModelBase
{
    private readonly Action<IReadOnlyList<string>> _send;
    private readonly Action<string> _say;
    private readonly DispatcherTimer _timer;
    private string? _saidError;

    public IReadOnlyList<NotesPageViewModel> Pages { get; }
    public NotesPageViewModel Shared { get; }

    /// <param name="character">Null on a tab without one (a quick connect): the shared page only.</param>
    public NotesViewModel(string root, string host, string? character,
                          Action<IReadOnlyList<string>> send, Action<string> say)
    {
        _send = send;
        _say = say;
        _timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(1) };
        _timer.Tick += (_, _) => Save();
        var pages = new List<NotesPageViewModel>();
        if (character is not null)
            pages.Add(new NotesPageViewModel(this, character, $"Notes for {character} only",
                                             NoteFile.Open(NoteFile.PathFor(root, host, character))));
        Shared = new NotesPageViewModel(this, "Shared", $"Notes for every character on {host}",
                                        NoteFile.Open(NoteFile.PathFor(root, host, null)));
        pages.Add(Shared);
        Pages = pages;
        _selected = pages[0];
        _selected.SyncSelected();
    }

    private NotesPageViewModel _selected;
    public NotesPageViewModel Selected
    {
        get => _selected;
        set
        {
            if (!SetField(ref _selected, value)) return;
            foreach (NotesPageViewModel p in Pages) p.SyncSelected();
            RaiseStatus();
        }
    }

    public string Status => _selected.File.Error ?? (_selected.File.Dirty ? "" : "saved");
    internal void RaiseStatus() => OnPropertyChanged(nameof(Status));

    /// <summary>Started by the first change and not pushed back by the next, so a long stretch of
    /// typing is saved as it goes.</summary>
    internal void SaveSoon()
    {
        if (!_timer.IsEnabled) _timer.Start();
    }

    public void Save()
    {
        _timer.Stop();
        string? error = null;
        foreach (NotesPageViewModel p in Pages)
        {
            if (!p.File.Save(DateTime.Now, out string? aside)) error = p.File.Error;
            if (aside is not null)
                _say($"notes: {p.Name} was changed outside this window too; that version is in {aside}");
        }
        if (error is not null && error != _saidError) _say(error);
        _saidError = error;
    }

    /// <summary>Take in what another program changed in the files.</summary>
    public void Refresh()
    {
        foreach (NotesPageViewModel p in Pages) p.File.Refresh();
    }

    internal void Send(string text)
    {
        IReadOnlyList<string> lines = PasteText.Lines(text);
        if (lines.Count > 0) _send(lines);
    }

    public void Close()
    {
        Save();
        foreach (NotesPageViewModel p in Pages) p.Detach();
    }
}

using System.ComponentModel;
using Scrye.Core.Plugins;

namespace Scrye.Core.Session;

/// <summary>
/// A page of the user's own notes: a plain text file, edited in the Notes pane and by
/// <c>.note</c>. One page per character and one for all the characters on a MUD:
/// <c>&lt;root&gt;/&lt;host&gt;/&lt;character&gt;.txt</c> and <c>&lt;root&gt;/&lt;host&gt;/_shared.txt</c>.
///
/// <para>Two open tabs on one MUD show the same shared page, so <see cref="Open"/> hands out one
/// object per file: what is typed in one is in the other at once. The file can also be changed
/// by something else (another program, a second Scrye); such a change is never
/// written over - see <see cref="Refresh"/> and <see cref="Save"/>.</para>
///
/// <para>UI thread only. IO errors end up in <see cref="Error"/>, never thrown.</para>
/// </summary>
public sealed class NoteFile : INotifyPropertyChanged
{
    private static readonly Dictionary<string, NoteFile> Opened = new(StringComparer.OrdinalIgnoreCase);

    private string _text = "";
    private string? _onDisk;      // what the file held when we last read or wrote it; null = no file
    private bool _unread;         // it is there but could not be read: never write over it
    private string? _error;

    public string FilePath { get; }

    private NoteFile(string path) => FilePath = path;

    public static string PathFor(string root, string host, string? character) =>
        Path.Combine(root, PluginDataStore.Sanitize(host.ToLowerInvariant()),
            (character is null ? "_shared" : PluginDataStore.Sanitize(character)) + ".txt");

    /// <summary>The page kept in <paramref name="path"/>, read from disk (again).</summary>
    public static NoteFile Open(string path)
    {
        string full = Path.GetFullPath(path);
        if (!Opened.TryGetValue(full, out NoteFile? note)) Opened[full] = note = new NoteFile(full);
        note.Refresh();
        return note;
    }

    public event PropertyChangedEventHandler? PropertyChanged;
    private void Raise(string name) => PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(name));

    public string Text
    {
        get => _text;
        set
        {
            if (value is null || value == _text) return;
            _text = value;
            Raise(nameof(Text));
            Raise(nameof(Dirty));
        }
    }

    /// <summary>There is something here the file does not have.</summary>
    public bool Dirty => _text != (_onDisk ?? "");

    /// <summary>Why the last read or save failed, or null.</summary>
    public string? Error
    {
        get => _error;
        private set { if (_error != value) { _error = value; Raise(nameof(Error)); } }
    }

    /// <summary>Add a line at the end.</summary>
    public void Append(string line) =>
        Text = _text + (_text.Length > 0 && !_text.EndsWith('\n') ? Environment.NewLine : "") + line + Environment.NewLine;

    /// <summary>Take in what another program wrote. Does nothing while there are unsaved words
    /// here: those stay, and <see cref="Save"/> deals with the difference.</summary>
    public void Refresh()
    {
        if (Dirty) return;
        try
        {
            string? disk = File.Exists(FilePath) ? File.ReadAllText(FilePath) : null;
            _unread = false;
            Error = null;
            _onDisk = disk;
            Text = disk ?? "";
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            _unread = true;
            Error = "could not read the notes: " + ex.Message;
        }
    }

    /// <summary>Write the page if it changed. When the file was changed by something else in the
    /// meantime, that version is put beside it first and its path returned in
    /// <paramref name="setAside"/>. False when it could not be saved.</summary>
    public bool Save(DateTime now, out string? setAside)
    {
        setAside = null;
        if (!Dirty) return true;
        try
        {
            string? disk = File.Exists(FilePath) ? File.ReadAllText(FilePath) : null;
            if (disk is { Length: > 0 } && disk != _text && (_unread || disk != _onDisk))
            {
                string stem = Path.Combine(Path.GetDirectoryName(FilePath)!,
                    $"{Path.GetFileNameWithoutExtension(FilePath)} (changed elsewhere {now:yyyy-MM-dd HHmmss}");
                string copy = stem + ").txt";
                for (int i = 2; File.Exists(copy); i++) copy = $"{stem} {i}).txt";
                File.Copy(FilePath, copy);
                setAside = copy;
            }
            Directory.CreateDirectory(Path.GetDirectoryName(FilePath)!);
            string tmp = FilePath + ".tmp";      // swapped in, so a crash mid-write keeps the old file
            File.WriteAllText(tmp, _text);
            File.Move(tmp, FilePath, overwrite: true);
            _onDisk = _text;
            _unread = false;
            Error = null;
            Raise(nameof(Dirty));
            return true;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            Error = "notes not saved: " + ex.Message;
            return false;
        }
    }
}

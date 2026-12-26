using System;
using System.Collections.Generic;
using System.IO;
using System.Text.Json;

namespace Scrye.App.Services;

/// <summary>One pane's saved placement.</summary>
public sealed class PaneLayoutEntry
{
    public string Name { get; set; } = "";
    public string Dock { get; set; } = "Bottom";   // Bottom | Right | Floating | Top
}

/// <summary>A dragged HUD panel's saved placement (canvas coordinates, plus the
/// user-resized size — 0 means never resized, i.e. the panel auto-sizes).</summary>
public sealed class HudPanelLayout
{
    public string Name { get; set; } = "";   // pluginId + "|" + panel title
    public double X { get; set; }
    public double Y { get; set; }
    public double W { get; set; }            // absent in pre-resize layout files -> 0
    public double H { get; set; }
}

/// <summary>A book of HUD panels (pages shown one at a time): its pages by panel key in tab
/// order, the page on show, and the place and size every page takes. W/H 0 = auto-size.</summary>
public sealed class HudBookLayout
{
    public string Id { get; set; } = "";
    public List<string> Pages { get; set; } = new();
    public string? Front { get; set; }
    public double X { get; set; }
    public double Y { get; set; }
    public double W { get; set; }
    public double H { get; set; }
    public bool Collapsed { get; set; }
}

/// <summary>A world's saved pane setup (plus the timestamp toggle).</summary>
public sealed class WorldLayout
{
    public List<PaneLayoutEntry> Panes { get; set; } = new();
    public bool ShowTimestamps { get; set; }

    /// <summary>Keep the typed commands and the tail of the output across closing the tab
    /// (<c>.history on|off</c>). On unless turned off - also for a file from before it existed.</summary>
    public bool KeepHistory { get; set; } = true;
    public List<HudPanelLayout> HudPanels { get; set; } = new();

    /// <summary>The Notes pane: open or not, and where it was last (a <c>PaneDock</c> name). Not
    /// one of <see cref="Panes"/> - a trigger may capture into a pane called Notes.</summary>
    public bool NotesOpen { get; set; }
    public string NotesDock { get; set; } = "Bottom";

    /// <summary>Panes the user closed by hand. A plugin that declares a pane in its manifest
    /// gets it created on load — but not if the name is in here, or closing the Chats pane
    /// would be undone every restart. Real traffic still wins: a line routed to a closed pane
    /// recreates it, because at that point the pane has something in it to read.</summary>
    public List<string> ClosedPanes { get; set; } = new();

    /// <summary>HUD panels the user rolled up to their title strip, by <c>pluginId|title</c>.
    ///
    /// <para>A list of names rather than a flag on <see cref="HudPanelLayout"/>, because a panel
    /// can be collapsed without ever having been dragged — and those entries are only written
    /// when a panel HAS a position, since X/Y are NaN until it is placed and System.Text.Json
    /// refuses to serialise NaN. Keeping the two apart means neither has to know that.</para></summary>
    public List<string> CollapsedHudPanels { get; set; } = new();

    /// <summary>Books of HUD panels (absent in older layout files, which simply have none).</summary>
    public List<HudBookLayout> HudBooks { get; set; } = new();
}

/// <summary>
/// Persists each world's pane arrangement under %APPDATA%/Scrye/layouts/&lt;world&gt;.json,
/// so "your setup" survives reconnects and restarts. Load returns null when no
/// layout was saved yet; Save never throws (layout loss must not break the client).
/// </summary>
public static class PaneLayoutStore
{
    private static string Dir() =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Scrye", "layouts");

    private static string PathFor(string world)
    {
        var sb = new System.Text.StringBuilder(world.Length);
        foreach (char c in world)
            sb.Append(Array.IndexOf(Path.GetInvalidFileNameChars(), c) >= 0 ? '_' : c);
        string name = sb.Length == 0 ? "world" : sb.ToString();
        return Path.Combine(Dir(), name + ".json");
    }

    public static WorldLayout? Load(string world)
    {
        try
        {
            string path = PathFor(world);
            if (!File.Exists(path)) return null;
            return JsonSerializer.Deserialize<WorldLayout>(File.ReadAllText(path));
        }
        catch { return null; }
    }

    public static void Save(string world, WorldLayout layout)
    {
        try
        {
            Directory.CreateDirectory(Dir());
            // Write beside the target and swap it in, so a crash or full disk mid-write leaves
            // the previous layout intact rather than a truncated file that Load turns into null.
            string path = PathFor(world);
            string tmp = path + ".tmp";
            File.WriteAllText(tmp,
                JsonSerializer.Serialize(layout, new JsonSerializerOptions { WriteIndented = true }));
            File.Move(tmp, path, overwrite: true);
        }
        catch { /* a failed layout save must never break the session */ }
    }
}

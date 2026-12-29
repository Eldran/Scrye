using Scrye.Core.Plugins;
using Scrye.Scripting.Lua;
using Scrye.Scripting.Plugins;
using Xunit;

namespace Scrye.Core.Tests;

/// <summary>
/// The shipped 3S Necromancer in the REAL native-Lua runtime, on a host that speaks plugin API
/// 1.26: the panel it builds is made of the drawn widgets, and the rows it writes for them are
/// read back by the same <see cref="HudRows"/> the desktop's controls use. The Lua harness pins
/// the plugin's logic against a fake host; this is the seam between the two.
/// </summary>
public sealed class DrawnPanelPluginTests
{
    private static string PluginFolder(string id)
    {
        var dir = new DirectoryInfo(AppContext.BaseDirectory);
        while (dir is not null && !File.Exists(Path.Combine(dir.FullName, "Scrye.sln")))
            dir = dir.Parent!;
        Assert.NotNull(dir);
        string folder = Path.Combine(dir!.FullName, "src", "Scrye.App", "plugins", id);
        Assert.True(File.Exists(Path.Combine(folder, "main.lua")), $"{id} not found at {folder}");
        return folder;
    }

    private sealed class FakeHost : IPluginHost
    {
        public readonly List<PanelSpec> Panels = new();
        public readonly Dictionary<string, string> State = new(StringComparer.Ordinal);

        public void Send(string text) { }
        public void Print(string pluginId, string text) { }
        public string? GetVariable(string name) => null;
        public void SetVariable(string name, string value) { }
        public string GetState(string path) => State.TryGetValue(path, out string? v) ? v : "";
        public void SetState(string path, string value) => State[path] = value;
        public IDisposable WatchState(string path, Action<string, string> onChange) => new Nothing();
        public void AddPanel(string pluginId, PanelSpec panel) => Panels.Add(panel);
        public readonly Dictionary<string, string> Stored = new(StringComparer.Ordinal), Shared = new(StringComparer.Ordinal);
        public string? StoreGet(string pluginId, string key) => Stored.GetValueOrDefault(key);
        public void StoreSet(string pluginId, string key, string value) => Stored[key] = value;
        public void StoreDelete(string pluginId, string key) => Stored.Remove(key);
        public string[] StoreKeys(string pluginId) => Stored.Keys.ToArray();
        public string? SharedGet(string pluginId, string key) => Shared.GetValueOrDefault(key);
        public void SharedSet(string pluginId, string key, string value) => Shared[key] = value;
        private sealed class Nothing : IDisposable { public void Dispose() { } }
    }

    [Fact]
    public void TheChatPanelBelongsToTheChatsPane()       // API 1.28: its settings, behind the gear
    {
        var host = new FakeHost();
        const string id = "3s-chat";
        IPluginRuntime rt = new KeraLuaPluginRuntime(new PluginDescriptor(
            new PluginManifest { Id = id, Name = id }, PluginFolder(id)), host);
        rt.Load();
        Assert.Equal("Chats", Assert.Single(host.Panels).Pane);
        rt.Dispose();
    }

    [Fact]
    public void TheNecromancerPanelIsDrawnOnAHostThatSpeaks126()
    {
        Assert.True(ScryeApi.Current >= new Version(1, 26));
        var host = new FakeHost();
        const string id = "3s-necromancer";
        IPluginRuntime rt = new KeraLuaPluginRuntime(new PluginDescriptor(
            new PluginManifest { Id = id, Name = id }, PluginFolder(id)), host);
        rt.Load();

        PanelSpec panel = Assert.Single(host.Panels);
        Assert.Equal(new[] { "Status", "Powers", "Undead", "Setup" }, panel.Tabs.Select(t => t.Title).ToArray());
        IReadOnlyList<WidgetSpec> status = panel.Tabs[0].Widgets;
        Assert.Contains(status, w => w.Type == "meters");
        Assert.Contains(status, w => w.Type == "stats" && w.Style == "compact");
        Assert.Contains(status, w => w.Type == "entries" && w.Style == "card");
        WidgetSpec fight = Assert.Single(status, w => w.Type == "section" && w.Text == "Fight");
        Assert.Equal($"plugin.{id}.s.fighting", fight.Value);      // the heading follows the fight

        // the guild's feed, as it comes: the rows the widgets are bound to parse as rows
        rt.DispatchGmcp("Guild.Info", """{ "guild": "necromancer", "title": "Biffen the Neophyte", "circle": 2, "circle_pct": "400.00" }""");
        rt.DispatchGmcp("Guild.State", """{ "guild": "necromancer", "full": 1, "np": 1, "np_max": 10, "teleports": 0, "teleports_max": 1, "reagents": { "ginseng": 0, "goldenrod": 3 } }""");
        rt.DispatchGmcp("Guild.Combat", """{ "guild": "necromancer", "enemy": "Huge glutton", "enemy_condition": "bleeding" }""");
        for (int i = 0; i < 8; i++) rt.Tick(0.25);                // the plugin gathers a second before it draws

        string S(string key) => host.State.TryGetValue($"plugin.{id}.{key}", out string? v) ? v : "";

        EntryRow who = Assert.Single(HudRows.Entries(S("s.who")));
        Assert.Equal("Biffen the Neophyte", who.Title);
        Assert.Equal("Can advance x4", who.Badge);

        MeterRow np = Assert.Single(HudRows.Meters(S("s.bars")), m => m.Label == "Necro points");
        Assert.Equal(0.1, np.Fraction, 6);
        Assert.Equal("1 / 10", np.Caption);
        Assert.NotNull(np.From);
        Assert.NotNull(np.To);

        StatRow teleports = Assert.Single(Assert.Single(HudRows.Stats(S("s.charges"))));
        Assert.Equal((0, 1), (teleports.PipsHave, teleports.PipsOf));

        EntryRow enemy = Assert.Single(HudRows.Entries(S("s.fight")));
        Assert.Equal(new EntryRow("Huge glutton", "", "bleeding", "warning", "error"), enemy);
        Assert.Equal("1", S("s.fighting"));

        var reagents = Assert.Single(HudRows.Stats(S("s.reagents")));
        Assert.Equal(new[] { "ginseng", "goldenrod" }, reagents.Select(r => r.Label).ToArray());
        Assert.Equal("error", reagents[0].Color);                  // run out
        Assert.Null(reagents[1].Color);
        Assert.Equal("1 out", S("s.reagents_note"));
    }

    [Fact]
    public void AWorldEventIsACardWithItsTextUnderIt()
    {
        var host = new FakeHost();
        const string id = "3s-worldevents";
        IPluginRuntime rt = new KeraLuaPluginRuntime(new PluginDescriptor(
            new PluginManifest { Id = id, Name = id }, PluginFolder(id)), host);
        rt.Load();
        string S(string key) => host.State.TryGetValue($"plugin.{id}.{key}", out string? v) ? v : "";
        PanelSpec panel = Assert.Single(host.Panels);
        Assert.Equal(new[] { "Events", "Map" }, panel.Tabs.Select(t => t.Title).ToArray());
        Assert.Contains(panel.Tabs[0].Widgets, w => w.Type == "entries" && w.Style == "card");
        Assert.Contains(panel.Tabs[1].Widgets, w => w.Type == "colorgrid" && w.Style == "rooms");
        Assert.NotEqual("", S("note"));

        for (int i = 0; i < 8; i++) rt.Tick(0.25);                // past the replay at load
        rt.DispatchGmcp("WorldEvent.Announce", """{ "full": 1, "theme": "undead_tower", "realm": "Fantasy", "difficulty": "Normal", "lines": [ "A dark gateway manifests, leading to a tower of undeath!" ] }""");
        EntryRow now = HudRows.Entries(S("now"))[0];
        Assert.Equal("Undead tower", now.Title);
        Assert.Equal("Fantasy", now.Badge);
        Assert.Contains("tower of undeath", S("now"));
        Assert.Equal("", S("note"));
        Assert.Equal($"plugin.{id}.attention", panel.Attention);  // what lights its tab in a book
        Assert.NotEqual("", S("attention"));

        // stepped in, and one step on: two rooms, the exits not taken, the server's own figures
        rt.DispatchGmcp("Room.Info", """{ "exits": { "e": 0, "portal": 0, "se": 0 }, "area": "Unknown", "name": "Ancient Dungeon - Level 1", "num": 51667 }""");
        rt.DispatchGmcp("WorldEvent.Status", """{ "inside": 1, "type": "dungeon", "modifiers": [ "no_escape" ], "theme": "elven_ruins", "enemies": 59, "full": 1, "depth": 2, "remaining": 20892, "difficulty": "easy" }""");
        rt.DispatchCommand("e");
        rt.DispatchGmcp("Room.Info", """{ "exits": { "w": 0, "n": 0, "sw": 0 }, "area": "Unknown", "name": "Crumbling stone intersection - Level 1", "num": 51667 }""");
        var tiles = HudRows.Stats(S("map_tiles")).SelectMany(r => r).ToDictionary(r => r.Label, r => r.Value);
        Assert.Equal("1 of 2", tiles["Floor"]);
        Assert.Equal("2", tiles["Rooms"]);
        Assert.Equal("59", tiles["Enemies"]);
        Assert.Contains("E-@", S("map"));
        Assert.Equal("inside", HudRows.Entries(S("map_head"))[0].Badge);
        rt.Dispose();
    }
}

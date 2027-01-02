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
    public void ThePriestPanelIsDrawnFromTheGuildsFeed()
    {
        var host = new FakeHost();
        const string id = "3s-priest";
        IPluginRuntime rt = new KeraLuaPluginRuntime(new PluginDescriptor(
            new PluginManifest { Id = id, Name = id }, PluginFolder(id)), host);
        rt.Load();
        Assert.Equal(new[] { "Status", "Effects", "Spells", "Reagents", "Setup" },
                     Assert.Single(host.Panels).Tabs.Select(t => t.Title).ToArray());

        rt.DispatchGmcp("Guild.Progress", """{ "full": 1, "guild": "priest", "guild_level": 79, "guild_level_max": 125, "gxp_pct": 42.020004716981134 }""");
        rt.DispatchGmcp("Guild.State", """{ "full": 1, "guild": "priest", "mana": 2486, "mana_max": 2550, "mends": { "current": 14, "reset_pct": 18, "max": 14 }, "cleansing": { "beseech": 3, "beseech_max": 3, "reset_pct": 28 } }""");
        // the guild's own pages: "souls" begins at the end of one and ends at the start of the next
        rt.DispatchGmcp("Guild.Abilities", """{ "attack1": [ "acidspray", "Celestial", 55, 75, 0, "", "armageddon", "Celestial", 55, 125, 0, "", "chilltouch", "Combat", 30, 80, 0, "", "earthquake", "Partic", 53, 50, 0, "clay, dirt, pebble", "ffire", "Weather", 3, 50, 0, "foxfire", "firestorm", "Partic", 54, 100, 0, "", "flamestrike", "Combat", 43, 80, 0, "", "hammer", "Combat", 6, 40, 0, "tiny hammer", "lstrike", "Weather", 50, 60, 0, "", "mstone", "Combat", 2, 20, 0, "pebble", "paralyze", "Charcom", 32, 60, 0, "dung, lead, silver", "phold", "Celestial", 55, 75, 0, "iron rod", "smite", "Combat", 17, 35, 0, "", "souls", "Combat" ], "full": 1, "pages": 2, "guild": "priest", "page": 1 }""");
        rt.DispatchGmcp("Guild.Abilities", """{ "attack1": [ 48, 100, 0, "", "sunray", "Weather", 54, 80, 0, "", "twister", "Weather", 53, 80, 0, "", "vtouch", "Mortic", 54, 40, 30, "", "word", "Combat", 10, 50, 0, "" ], "full": 1, "pages": 2, "guild": "priest", "page": 2 }""");
        for (int i = 0; i < 8; i++) rt.Tick(0.25);

        string S(string key) => host.State.TryGetValue($"plugin.{id}.{key}", out string? v) ? v : "";
        Assert.Equal("guild level 79 of 125", Assert.Single(HudRows.Entries(S("s.who"))).Note);
        Assert.Equal("2,486 / 2,550", Assert.Single(HudRows.Meters(S("s.bars")), m => m.Label == "Mana").Caption);
        Assert.Equal("42.02%", Assert.Single(HudRows.Meters(S("s.bars")), m => m.Label == "Next level").Caption);
        IReadOnlyList<StatRow> charges = Assert.Single(HudRows.Stats(S("s.charges")));
        Assert.Equal(("14/14", 0), (charges[0].Value, charges[0].PipsOf));
        Assert.Equal((3, 3), (charges[1].PipsHave, charges[1].PipsOf));
        EntryRow souls = Assert.Single(HudRows.Entries(S("p.list")), e => e.Title == "souls");
        Assert.Equal(("Combat", "100 sp"), (souls.Note, souls.Badge));
        rt.Dispose();
    }

    [Fact]
    public void TheWarderPanelIsDrawnFromTheGuildsFeed()
    {
        var host = new FakeHost();
        const string id = "3s-warder";
        IPluginRuntime rt = new KeraLuaPluginRuntime(new PluginDescriptor(
            new PluginManifest { Id = id, Name = id }, PluginFolder(id)), host);
        rt.Load();
        Assert.Equal(new[] { "Status", "Skills", "Guild" },
                     Assert.Single(host.Panels).Tabs.Select(t => t.Title).ToArray());

        rt.DispatchGmcp("Guild.Info", """{ "gp2_name": "Voids", "next_reset": 81, "voids": { "current": 3, "max": 3 }, "gxp": { "total": 482747511, "gtnl": 4835604, "spent": 247749815, "to_spend": 10164396 }, "cstrat": "assist balefire", "boils": { "current": 10, "max": 10 }, "gp1_name": "Focus", "full": 1, "guild": "warder" }""");
        rt.DispatchGmcp("Guild.State", """{ "bars": { "gp1_max": 850, "gp2_max": 3, "gp1": 743, "gp2": 0 }, "focus": { "current": 743, "delta": -107, "max": 850 }, "skills": { "blade": 20, "dodge": 10, "speed": 5, "sedai_healing": 10 }, "guild": "warder" }""");
        for (int i = 0; i < 8; i++) rt.Tick(0.25);

        string S(string key) => host.State.TryGetValue($"plugin.{id}.{key}", out string? v) ? v : "";
        Assert.Equal("743 / 850   -107", Assert.Single(HudRows.Meters(S("s.bars")), m => m.Label == "Focus").Caption);
        IReadOnlyList<StatRow> pools = Assert.Single(HudRows.Stats(S("s.tiles")));
        Assert.Equal(("0/3", 0, 3), (pools[0].Value, pools[0].PipsHave, pools[0].PipsOf));
        Assert.Equal((10, 10), (pools[1].PipsHave, pools[1].PipsOf));
        Assert.Equal(new[] { 3, 1 }, HudRows.Stats(S("k.skills")).Select(g => g.Count).ToArray());   // three to a row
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

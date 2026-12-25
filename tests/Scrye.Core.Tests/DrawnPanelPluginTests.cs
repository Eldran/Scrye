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
        public string? StoreGet(string pluginId, string key) => null;
        public void StoreSet(string pluginId, string key, string value) { }
        public void StoreDelete(string pluginId, string key) { }
        public string[] StoreKeys(string pluginId) => Array.Empty<string>();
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
}

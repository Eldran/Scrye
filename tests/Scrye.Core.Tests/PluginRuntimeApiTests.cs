using Scrye.Core.Plugins;
using Scrye.Scripting.Lua;
using Scrye.Scripting.Plugins;
using Xunit;

namespace Scrye.Core.Tests;

/// <summary>
/// Plugin API 1.6 runtime behaviour — <c>scrye.onCommand</c>, <c>scrye.json</c>,
/// <c>scrye.store.setMany</c>, <c>scrye.emit</c>/<c>scrye.on</c>, sub-second timers and the
/// colorgrid <c>onHover</c> callback — exercised through REAL native-Lua/Jint runtimes loading
/// real scripts from disk, because these are behaviours of the script binding, not shapes a
/// contract test can see.
/// </summary>
public sealed class PluginRuntimeApiTests : IDisposable
{
    private readonly string _dir = Path.Combine(Path.GetTempPath(), "scrye-rt-tests-" + Guid.NewGuid().ToString("N"));

    public void Dispose()
    {
        try { Directory.Delete(_dir, recursive: true); } catch (IOException) { }
    }

    /// <summary>An IPluginHost that records everything and routes state through a dictionary,
    /// mirroring what SessionPluginHost does against a live session.</summary>
    private sealed class FakeHost : IPluginHost
    {
        public readonly List<string> Sent = new();
        public readonly List<string> Printed = new();
        public readonly Dictionary<string, string> State = new(StringComparer.Ordinal);
        public readonly Dictionary<string, string> Store = new(StringComparer.Ordinal);
        public readonly List<IReadOnlyDictionary<string, string>> Batches = new();
        public readonly List<PanelSpec> Panels = new();
        public Action<string, string, string>? EventSink;   // (sourceId, name, data)

        public void Send(string text) => Sent.Add(text);
        public void Print(string pluginId, string text) => Printed.Add(text);
        public string? GetVariable(string name) => null;
        public void SetVariable(string name, string value) { }
        public string GetState(string path) => State.TryGetValue(path, out string? v) ? v : "";
        public void SetState(string path, string value) => State[path] = value;
        public IDisposable WatchState(string path, Action<string, string> onChange) => new Nothing();
        public void AddPanel(string pluginId, PanelSpec panel) => Panels.Add(panel);
        public string? StoreGet(string pluginId, string key) => Store.TryGetValue(key, out string? v) ? v : null;
        public void StoreSet(string pluginId, string key, string value) => Store[key] = value;
        public void StoreSetMany(string pluginId, IReadOnlyDictionary<string, string> values)
        {
            Batches.Add(new Dictionary<string, string>(values));
            foreach (KeyValuePair<string, string> kv in values) Store[kv.Key] = kv.Value;
        }
        public void EmitEvent(string sourceId, string name, string data) => EventSink?.Invoke(sourceId, name, data);

        public ExportFolder? Exports;                       // null = the interface default (refuses)
        public string ExportWrite(string pluginId, string name, string text) =>
            Exports is null ? ((IPluginHost)new Nothingness()).ExportWrite(pluginId, name, text) : Exports.Write(name, text);
        public string ExportRead(string pluginId, string name) =>
            Exports is null ? ((IPluginHost)new Nothingness()).ExportRead(pluginId, name) : Exports.Read(name);
        public string[] ExportList(string pluginId) => Exports?.List().ToArray() ?? Array.Empty<string>();

        // a host that implements only what it must, to reach the interface's defaults
        private sealed class Nothingness : IPluginHost
        {
            public void Send(string text) { }
            public void Print(string pluginId, string text) { }
            public string? GetVariable(string name) => null;
            public void SetVariable(string name, string value) { }
            public string GetState(string path) => "";
            public void SetState(string path, string value) { }
            public IDisposable WatchState(string path, Action<string, string> onChange) => new Nothing();
            public void AddPanel(string pluginId, PanelSpec panel) { }
        }

        private sealed class Nothing : IDisposable { public void Dispose() { } }
    }

    private PluginDescriptor WritePlugin(string id, string script, string lang = "lua")
    {
        string folder = Path.Combine(_dir, id);
        Directory.CreateDirectory(folder);
        string entry = lang == "js" ? "main.js" : "main.lua";
        File.WriteAllText(Path.Combine(folder, entry), script);
        return new PluginDescriptor(
            new PluginManifest { Id = id, Name = id, Lang = lang, Entry = entry }, folder);
    }

    private IPluginRuntime LoadLua(string id, string script, FakeHost host)
    {
        IPluginRuntime rt = PluginRuntimeFactory.Create(WritePlugin(id, script), host);
        rt.Load();
        return rt;
    }

    // ---- scrye.onCommand ------------------------------------------------------

    [Fact]
    public void OnCommandHooksSeeEveryDispatchedCommand()
    {
        var host = new FakeHost();
        IPluginRuntime rt = LoadLua("cmd", """
            scrye.onCommand(function(c) scrye.setState("last", c) end)
            """, host);

        rt.DispatchCommand("north");
        Assert.Equal("north", host.State["last"]);
        rt.DispatchCommand("kill troll");
        Assert.Equal("kill troll", host.State["last"]);
    }

    [Fact]
    public void RuntimeWithoutOnCommandHooksIgnoresDispatchQuietly()
    {
        var host = new FakeHost();
        IPluginRuntime rt = LoadLua("nocmd", "-- registers nothing", host);
        rt.DispatchCommand("north");   // must not throw or print
        Assert.Empty(host.Printed);
    }

    // ---- scrye.json -----------------------------------------------------------

    [Fact]
    public void JsonEncodesArraysObjectsAndIntegersDistinctly()
    {
        var host = new FakeHost();
        LoadLua("json1", """
            scrye.setState("arr", scrye.json.encode({1, 2, 3}))
            scrye.setState("obj", scrye.json.encode({x = 3, y = -2}))
            scrye.setState("int", scrye.json.encode(42))
            scrye.setState("empty", scrye.json.encode({}))
            """, host);

        Assert.Equal("[1,2,3]", host.State["arr"]);
        Assert.Equal("42", host.State["int"]);                   // no trailing ".0"
        Assert.Equal("{}", host.State["empty"]);                  // empty table -> object
        Assert.Contains("\"x\":3", host.State["obj"]);
        Assert.Contains("\"y\":-2", host.State["obj"]);
    }

    [Fact]
    public void JsonRoundTripsANestedRoomGraph()
    {
        var host = new FakeHost();
        LoadLua("json2", """
            local area = { name = "sybarus", rooms = { { x = 0, y = 0, exits = { "n", "e" } },
                                                      { x = 0, y = 1, exits = { "s" } } } }
            local t = scrye.json.decode(scrye.json.encode(area))
            scrye.setState("name", t.name)
            scrye.setState("r2x", tostring(t.rooms[2].x))
            scrye.setState("r1e2", t.rooms[1].exits[2])
            scrye.setState("count", tostring(#t.rooms))
            """, host);

        Assert.Equal("sybarus", host.State["name"]);
        Assert.Equal("0", host.State["r2x"]);
        Assert.Equal("e", host.State["r1e2"]);
        Assert.Equal("2", host.State["count"]);
    }

    [Fact]
    public void JsonDecodeMalformedReturnsNilAndError()
    {
        var host = new FakeHost();
        LoadLua("json3", """
            local v, err = scrye.json.decode("{not json")
            scrye.setState("v", tostring(v))
            scrye.setState("err", err or "")
            """, host);

        Assert.Equal("nil", host.State["v"]);
        Assert.StartsWith("json.decode:", host.State["err"]);
    }

    [Fact]
    public void JsonEncodeRejectsFunctionsWithNilAndError()
    {
        var host = new FakeHost();
        LoadLua("json4", """
            local v, err = scrye.json.encode({ f = function() end })
            scrye.setState("v", tostring(v))
            scrye.setState("err", err or "")
            """, host);

        Assert.Equal("nil", host.State["v"]);
        Assert.Contains("function", host.State["err"]);
    }

    // ---- scrye.store.setMany --------------------------------------------------

    [Fact]
    public void SetManyReachesTheHostAsOneBatch()
    {
        var host = new FakeHost();
        LoadLua("batch", """
            scrye.store.setMany{ ["map:town"] = "a|b", ["map:sewers"] = "c", count = 2 }
            """, host);

        IReadOnlyDictionary<string, string> batch = Assert.Single(host.Batches);
        Assert.Equal(3, batch.Count);
        Assert.Equal("a|b", host.Store["map:town"]);
        Assert.Equal("2", host.Store["count"]);   // numbers stringified like set()
    }

    [Fact]
    public void DataStoreSetManyWritesOnceAndSkipsCleanBatches()
    {
        var store = new PluginDataStore(_dir, "3Scapes");
        var batch = new Dictionary<string, string> { ["a"] = "1", ["b"] = "2" };
        store.SetMany("mapper", batch);
        Assert.Equal("1", store.Get("mapper", "a"));

        // A clean (no-change) batch must not write: delete the backing file, re-apply the same
        // batch, and the file staying gone is the proof no save happened.
        string file = Directory.GetFiles(Path.Combine(_dir, "3Scapes"))[0];
        File.Delete(file);
        store.SetMany("mapper", batch);
        Assert.False(File.Exists(file));

        // A dirty batch saves — and a fresh store instance sees the whole set.
        store.SetMany("mapper", new Dictionary<string, string> { ["b"] = "3" });
        var reloaded = new PluginDataStore(_dir, "3Scapes");
        Assert.Equal("3", reloaded.Get("mapper", "b"));
        Assert.Equal("1", reloaded.Get("mapper", "a"));
    }

    // ---- scrye.emit / scrye.on ------------------------------------------------

    [Fact]
    public void EmitFansOutThroughTheManagerToOtherPluginsAndSelf()
    {
        var host = new FakeHost();
        PluginDescriptor listener = WritePlugin("listener", """
            scrye.on("mapper.moved", function(data, name, source)
              scrye.setState("heard", source .. ">" .. name .. ">" .. data)
            end)
            """);
        PluginDescriptor talker = WritePlugin("talker", """
            scrye.on("mapper.moved", function(data) scrye.setState("self", data) end)
            scrye.onCommand(function(c) scrye.emit("mapper.moved", c) end)
            """);

        var manager = new PluginManager(new[] { listener, talker }, new[] { "listener", "talker" },
                                        host, _ => { });
        host.EventSink = manager.DispatchPluginEvent;   // what WorldViewModel wires

        manager.DispatchCommand("e");
        Assert.Equal("talker>mapper.moved>e", host.State["heard"]);
        Assert.Equal("e", host.State["self"]);          // the emitter hears its own event
    }

    [Fact]
    public void EmitCyclesAreCutByTheDepthGuardNotAStackOverflow()
    {
        var host = new FakeHost();
        var reports = new List<string>();
        PluginDescriptor loop = WritePlugin("loop", """
            scrye.on("ping", function(d) scrye.emit("ping", d) end)
            """);
        var manager = new PluginManager(new[] { loop }, new[] { "loop" }, host, reports.Add);
        host.EventSink = manager.DispatchPluginEvent;

        manager.DispatchPluginEvent("test", "ping", "x");   // completes instead of recursing forever
        Assert.Contains(reports, r => r.Contains("dropped"));
    }

    // ---- sub-second timers ----------------------------------------------------

    [Fact]
    public void FractionalTimersFireAtTickResolution()
    {
        var host = new FakeHost();
        IPluginRuntime rt = LoadLua("timers", """
            local n = 0
            scrye.after(0.25, function() scrye.setState("quick", "fired") end)
            scrye.every(0.5, function() n = n + 1; scrye.setState("n", tostring(n)) end)
            """, host);

        rt.Tick(0.25);
        Assert.Equal("fired", host.State["quick"]);
        Assert.False(host.State.ContainsKey("n"));   // 0.5s repeat needs two ticks
        rt.Tick(0.25);
        Assert.Equal("1", host.State["n"]);
        rt.Tick(0.25); rt.Tick(0.25);
        Assert.Equal("2", host.State["n"]);
    }

    // ---- API 1.26: section / meters / stats / entries, and `style` ----------------

    [Fact]
    public void TheWidgetsOf126ReachTheHostWithTheirStyleAndRowClick()
    {
        var host = new FakeHost();
        IPluginRuntime rt = LoadLua("look", """
            scrye.addPanel{
              title = "Guild",
              widgets = {
                { type = "section", text = "Charges", bind = "note", color = "warning" },
                { type = "meters", bind = "bars" },
                { type = "stats", bind = "tiles", style = "compact" },
                { type = "entries", bind = "rows", style = "card",
                  onRowClick = function(label, index) scrye.setState("picked", label .. "#" .. index) end,
                  onRowMenu = function(label, index) return { { text = "Poke " .. label, command = "poke " .. index } } end },
                { type = "entries", bind = "who" },
              },
            }
            """, host);

        PanelSpec panel = Assert.Single(host.Panels);
        Assert.Equal(new[] { "section", "meters", "stats", "entries", "entries" },
                     panel.Widgets.Select(w => w.Type).ToArray());
        Assert.Equal("Charges", panel.Widgets[0].Text);
        Assert.Equal("note", panel.Widgets[0].Bind);
        Assert.Equal("warning", panel.Widgets[0].Color);
        Assert.Null(panel.Widgets[1].Style);
        Assert.Equal("compact", panel.Widgets[2].Style);
        Assert.Equal("card", panel.Widgets[3].Style);
        Assert.Null(panel.Widgets[4].Style);
        Assert.Null(panel.Widgets[4].Action);
        // a right-click menu rides on the same slot a table's does (the Farmer's roster)
        Assert.False(string.IsNullOrEmpty(panel.Widgets[3].ContextAction));
        Assert.NotEqual(panel.Widgets[3].Action, panel.Widgets[3].ContextAction);
        Assert.Null(panel.Widgets[4].ContextAction);

        // a row click comes back through the choice path, as a list's does: (title, index)
        string action = panel.Widgets[3].Action!;
        Assert.False(string.IsNullOrEmpty(action));
        rt.InvokeChoice(action, "Bert the quarin", 2);
        Assert.Equal("Bert the quarin#2", host.State["picked"]);
    }

    // ---- colorgrid onHover ----------------------------------------------------

    [Fact]
    public void HoverGetsItsOwnActionIdAlongsideClick()
    {
        var host = new FakeHost();
        IPluginRuntime rt = LoadLua("hover", """
            scrye.addPanel{
              title = "Map",
              widgets = { { type = "colorgrid", bind = "g",
                            onClick = function(c, r, ch) scrye.setState("click", c .. "," .. r .. "," .. ch) end,
                            onHover = function(c, r, ch) scrye.setState("hover", c .. "," .. r .. "," .. ch) end } },
            }
            """, host);

        PanelSpec panel = Assert.Single(host.Panels);
        WidgetSpec grid = Assert.Single(panel.Widgets);
        Assert.False(string.IsNullOrEmpty(grid.Action));
        Assert.False(string.IsNullOrEmpty(grid.HoverAction));
        Assert.NotEqual(grid.Action, grid.HoverAction);

        rt.InvokeCellAction(grid.HoverAction!, 3, 1, "@");
        Assert.Equal("3,1,@", host.State["hover"]);
        Assert.False(host.State.ContainsKey("click"));   // hover never triggers the click fn

        rt.InvokeCellAction(grid.Action!, 2, 2, "#");
        Assert.Equal("2,2,#", host.State["click"]);

        // the leave signal: (-1, -1, "") so a plugin can clear its preview line
        rt.InvokeCellAction(grid.HoverAction!, -1, -1, "");
        Assert.Equal("-1,-1,", host.State["hover"]);
    }

    // ---- colorgrid onDrag / onWheel (API 1.25) -------------------------------

    /// <summary>A drag and a wheel are callbacks of their own, each with its own id beside the
    /// click and the hover, called with the tiles moved and with the notch's cell and way.</summary>
    [Fact]
    public void DragAndWheelGetTheirOwnActionIds()
    {
        var host = new FakeHost();
        IPluginRuntime rt = LoadLua("dragwheel", """
            scrye.addPanel{
              title = "Map",
              widgets = { { type = "colorgrid", bind = "g", weave = true,
                            onClick = function(c, r, ch) scrye.setState("click", c .. "," .. r) end,
                            onHover = function(c, r, ch) scrye.setState("hover", c .. "," .. r) end,
                            onDrag  = function(dc, dr) scrye.setState("drag", dc .. "," .. dr) end,
                            onWheel = function(c, r, way) scrye.setState("wheel", c .. "," .. r .. "," .. way) end } },
            }
            """, host);

        WidgetSpec grid = Assert.Single(Assert.Single(host.Panels).Widgets);
        Assert.False(string.IsNullOrEmpty(grid.DragAction));
        Assert.False(string.IsNullOrEmpty(grid.WheelAction));
        Assert.Equal(4, new[] { grid.Action, grid.HoverAction, grid.DragAction, grid.WheelAction }.Distinct().Count());

        rt.InvokeCellAction(grid.DragAction!, -2, 4, "");
        Assert.Equal("-2,4", host.State["drag"]);
        rt.InvokeCellAction(grid.WheelAction!, 6, 2, "+");
        Assert.Equal("6,2,+", host.State["wheel"]);
        Assert.False(host.State.ContainsKey("click"));   // neither one is a click
        Assert.False(host.State.ContainsKey("hover"));

        // a grid without them has neither - an older plugin's grid is untouched
        var plain = new FakeHost();
        LoadLua("plaingrid", """scrye.addPanel{ title = "M", widgets = { { type = "colorgrid", bind = "g" } } }""", plain);
        WidgetSpec g2 = Assert.Single(Assert.Single(plain.Panels).Widgets);
        Assert.Null(g2.DragAction);
        Assert.Null(g2.WheelAction);
    }

    /// <summary>The JS runtime reads them the same way.</summary>
    [Fact]
    public void JsDragAndWheel()
    {
        var host = new FakeHost();
        IPluginRuntime rt = PluginRuntimeFactory.Create(WritePlugin("jsdrag", """
            scrye.addPanel({
              title: "Map",
              widgets: [ { type: "colorgrid", bind: "g",
                           onDrag: function (dc, dr) { scrye.setState("drag", dc + "," + dr); },
                           onWheel: function (c, r, way) { scrye.setState("wheel", c + "," + r + "," + way); } } ],
            });
            """, lang: "js"), host);
        rt.Load();

        WidgetSpec grid = Assert.Single(Assert.Single(host.Panels).Widgets);
        rt.InvokeCellAction(grid.DragAction!, 1, -1, "");
        Assert.Equal("1,-1", host.State["drag"]);
        rt.InvokeCellAction(grid.WheelAction!, -1, -1, "-");
        Assert.Equal("-1,-1,-", host.State["wheel"]);
    }

    // ---- colorgrid image tiles (API 1.17) -------------------------------------

    /// <summary>The `images` map reaches the WidgetSpec with each path resolved against the
    /// plugin's OWN folder — and only those: an absolute path or a ".." climb out of the
    /// folder is dropped, never resolved, because the spec is the only thing standing
    /// between a script and the host drawing arbitrary files from disk.</summary>
    [Fact]
    public void ColorgridImagesResolveInsideThePluginFolderOnly()
    {
        var host = new FakeHost();
        LoadLua("tiles", """
            scrye.addPanel{
              title = "War",
              widgets = { { type = "colorgrid", bind = "board",
                            images = { T = "tiles/tower.png",
                                       E = "../other-plugin/steal.png",
                                       A = "/etc/passwd" } } },
            }
            """, host);

        PanelSpec panel = Assert.Single(host.Panels);
        WidgetSpec grid = Assert.Single(panel.Widgets);
        Assert.NotNull(grid.Images);
        KeyValuePair<string, string> only = Assert.Single(grid.Images!);
        Assert.Equal("T", only.Key);
        string root = Path.GetFullPath(Path.Combine(_dir, "tiles"));
        Assert.Equal(Path.Combine(root, "tiles", "tower.png"), only.Value);
        Assert.True(Path.IsPathRooted(only.Value));
    }

    /// <summary>A grid that declares no images carries a null map — the field is additive,
    /// so every existing colorgrid spec is untouched by 1.17.</summary>
    [Fact]
    public void ColorgridWithoutImagesCarriesNoMap()
    {
        var host = new FakeHost();
        LoadLua("noimg", """
            scrye.addPanel{ title = "Map", widgets = { { type = "colorgrid", bind = "g" } } }
            """, host);
        Assert.Null(Assert.Single(Assert.Single(host.Panels).Widgets).Images);
    }

    // ---- right-click context menus (API 1.18) ---------------------------------

    /// <summary>An onRightClick that returns a menu table hands it back as MenuEntry rows:
    /// labels and commands intact, `{ "-" }` a separator, a command-less label an entry with
    /// a null command. The callback still RAN (its side effect is visible), because a menu
    /// is a return value, not a replacement for acting.</summary>
    [Fact]
    public void RightClickCallbackMayReturnAMenu()
    {
        var host = new FakeHost();
        IPluginRuntime rt = LoadLua("menu", """
            scrye.addPanel{
              title = "Map",
              widgets = { { type = "colorgrid", bind = "g",
                            onRightClick = function(c, r, ch)
                              scrye.setState("saw", c .. "," .. r .. "," .. ch)
                              return { { "Walk there", "mapg go 42" },
                                       { "-" },
                                       { "just a caption" },
                                       { "Details", "mapg room 42" } }
                            end } },
            }
            """, host);

        WidgetSpec grid = Assert.Single(Assert.Single(host.Panels).Widgets);
        IReadOnlyList<MenuEntry>? menu = rt.InvokeCellAction(grid.ContextAction!, 3, 1, "@");

        Assert.Equal("3,1,@", host.State["saw"]);          // the callback ran normally
        Assert.NotNull(menu);
        Assert.Equal(4, menu!.Count);
        Assert.Equal(new MenuEntry("Walk there", "mapg go 42"), menu[0]);
        Assert.True(menu[1].IsSeparator);
        Assert.Equal(new MenuEntry("just a caption", null), menu[2]);
        Assert.Equal(new MenuEntry("Details", "mapg room 42"), menu[3]);
    }

    /// <summary>A pre-1.18 callback — one that returns nothing — produces no menu, and so
    /// does one returning junk: null is the answer, never an empty or invented menu.</summary>
    [Fact]
    public void CallbacksWithoutAMenuReturnNull()
    {
        var host = new FakeHost();
        IPluginRuntime rt = LoadLua("nomenu", """
            scrye.addPanel{
              title = "Map",
              widgets = { { type = "colorgrid", bind = "g",
                            onRightClick = function() scrye.setState("hit", "yes") end },
                          { type = "colorgrid", bind = "h",
                            onRightClick = function() return "not a table" end } },
            }
            """, host);

        PanelSpec panel = Assert.Single(host.Panels);
        Assert.Null(rt.InvokeCellAction(panel.Widgets[0].ContextAction!, 0, 0, "x"));
        Assert.Equal("yes", host.State["hit"]);
        Assert.Null(rt.InvokeCellAction(panel.Widgets[1].ContextAction!, 0, 0, "x"));
    }

    /// <summary>onRowMenu is the row flavour of the same slot: it registers under
    /// ContextAction, fires through the choice path with (label, index), and its return
    /// rides back as the menu.</summary>
    [Fact]
    public void RowMenuRegistersAsContextAndReturnsThroughTheChoicePath()
    {
        var host = new FakeHost();
        IPluginRuntime rt = LoadLua("rowmenu", """
            scrye.addPanel{
              title = "Maps",
              widgets = { { type = "table", bind = "maplist", columns = { "Map", "Rooms" },
                            onRowClick = function(label, index) scrye.setState("walk", label) end,
                            onRowMenu = function(label, index)
                              return { { "Walk to " .. label, "mapg go " .. index } }
                            end } },
            }
            """, host);

        WidgetSpec table = Assert.Single(Assert.Single(host.Panels).Widgets);
        Assert.False(string.IsNullOrEmpty(table.Action));          // the click kept its slot
        Assert.False(string.IsNullOrEmpty(table.ContextAction));   // the menu got its own
        Assert.NotEqual(table.Action, table.ContextAction);

        IReadOnlyList<MenuEntry>? menu = rt.InvokeChoice(table.ContextAction!, "Smurfland", 3);
        Assert.Equal(new MenuEntry("Walk to Smurfland", "mapg go 3"),
                     Assert.Single(menu!));
        Assert.False(host.State.ContainsKey("walk"));              // the click fn never fired
    }

    /// <summary>The JS runtime speaks the same contract: an array of [label, command] arrays
    /// comes back as the menu, anything else as null.</summary>
    [Fact]
    public void JsRightClickMenuRidesTheSameContract()
    {
        var host = new FakeHost();
        IPluginRuntime rt = PluginRuntimeFactory.Create(WritePlugin("jsmenu", """
            scrye.addPanel({
              title: "Map",
              widgets: [ { type: "colorgrid", bind: "g",
                           onRightClick: function(c, r, ch) {
                             return [ ["Walk there", "mapg go 42"], ["-"] ];
                           } } ],
            });
            """, lang: "js"), host);
        rt.Load();

        WidgetSpec grid = Assert.Single(Assert.Single(host.Panels).Widgets);
        IReadOnlyList<MenuEntry>? menu = rt.InvokeCellAction(grid.ContextAction!, 1, 1, "x");
        Assert.NotNull(menu);
        Assert.Equal(2, menu!.Count);
        Assert.Equal(new MenuEntry("Walk there", "mapg go 42"), menu[0]);
        Assert.True(menu[1].IsSeparator);
    }

    // ---- list/table onRowClick (API 1.15) -------------------------------------

    /// <summary>A table with <c>onRowClick</c> registers the callback under the widget's
    /// Action id, and the choice invoke path delivers (first cell, 1-based row index) to it —
    /// no new runtime surface, which is the whole design.</summary>
    [Fact]
    public void TableRowClickRidesTheChoicePath()
    {
        var host = new FakeHost();
        IPluginRuntime rt = LoadLua("rows", """
            scrye.addPanel{
              title = "Maps",
              widgets = { { type = "table", bind = "maplist", columns = { "Map", "Rooms" },
                            onRowClick = function(label, index) scrye.setState("picked", label .. "@" .. index) end } },
            }
            """, host);

        PanelSpec panel = Assert.Single(host.Panels);
        WidgetSpec table = Assert.Single(panel.Widgets);
        Assert.Equal("table", table.Type);
        Assert.False(string.IsNullOrEmpty(table.Action));

        rt.InvokeChoice(table.Action!, "Smurfland", 3);
        Assert.Equal("Smurfland@3", host.State["picked"]);
    }

    /// <summary>The same widget through the Jint runtime: onRowClick lands in Action and the
    /// choice invoke reaches the JS function with the same (label, index) pair.</summary>
    [Fact]
    public void JsTableRowClickRidesTheChoicePath()
    {
        var host = new FakeHost();
        IPluginRuntime rt = PluginRuntimeFactory.Create(WritePlugin("jsrows", """
            scrye.addPanel({
              title: "Maps",
              widgets: [ { type: "table", bind: "maplist",
                           onRowClick: function (label, index) { scrye.setState("picked", label + "@" + index); } } ],
            });
            """, lang: "js"), host);
        rt.Load();

        PanelSpec panel = Assert.Single(host.Panels);
        WidgetSpec table = Assert.Single(panel.Widgets);
        Assert.False(string.IsNullOrEmpty(table.Action));

        rt.InvokeChoice(table.Action!, "Smurfland 2", 5);
        Assert.Equal("Smurfland 2@5", host.State["picked"]);
    }

    // ---- scene3d (API 1.24) ---------------------------------------------------

    /// <summary>A scene3d widget reaches the host with its height, its palette, its 2D stand-in
    /// as the one child, and three callbacks that ride the CHOICE path with a point's id - so
    /// a right-click can still answer with a menu. And scrye.api says which API this is, which
    /// is how a plugin knows to offer the widget at all.</summary>
    [Fact]
    public void Scene3DCarriesItsStandInHeightAndCallbacks()
    {
        var host = new FakeHost();
        IPluginRuntime rt = LoadLua("scene", """
            scrye.setState("api", tostring(scrye.api))
            scrye.addPanel{
              title = "Map",
              widgets = { { type = "scene3d", bind = "plugin.scene.scene3d", height = 240,
                            palette = { ["#"] = "#808080" },
                            onClick = function(id, i) scrye.setState("click", id .. "@" .. i) end,
                            onHover = function(id, i) scrye.setState("hover", id .. "@" .. i) end,
                            onRightClick = function(id) return { { "Walk to " .. id, "go " .. id } } end,
                            widgets = { { type = "colorgrid", bind = "plugin.scene.grid", weave = true } } } },
            }
            """, host);

        Assert.Equal(ScryeApi.CurrentText, host.State["api"]);
        WidgetSpec w = Assert.Single(Assert.Single(host.Panels).Widgets);
        Assert.Equal("scene3d", w.Type);
        Assert.Equal(240, w.Height);
        Assert.Equal("plugin.scene.scene3d", w.Bind);
        Assert.Equal("#808080", w.Palette!["#"]);
        WidgetSpec standIn = Assert.Single(w.Children!);
        Assert.Equal("colorgrid", standIn.Type);
        Assert.True(standIn.Weave);

        rt.InvokeChoice(w.Action!, "4021", 1);
        Assert.Equal("4021@1", host.State["click"]);
        rt.InvokeChoice(w.HoverAction!, "", 0);
        Assert.Equal("@0", host.State["hover"]);
        IReadOnlyList<MenuEntry>? menu = rt.InvokeChoice(w.ContextAction!, "4021", 1);
        Assert.Equal(new MenuEntry("Walk to 4021", "go 4021"), Assert.Single(menu!));
    }

    [Fact]
    public void AWidgetWithoutAHeightCarriesZero()
    {
        var host = new FakeHost();
        LoadLua("noheight", """scrye.addPanel{ title = "M", widgets = { { type = "scene3d", bind = "s" } } }""", host);
        WidgetSpec w = Assert.Single(Assert.Single(host.Panels).Widgets);
        Assert.Equal(0, w.Height);
        Assert.Null(w.Children);
    }

    /// <summary>The JS runtime speaks it too: height, the stand-in from <c>widgets</c>, and
    /// scrye.api.</summary>
    [Fact]
    public void JsScene3DCarriesItsStandInAndHeight()
    {
        var host = new FakeHost();
        IPluginRuntime rt = PluginRuntimeFactory.Create(WritePlugin("jsscene", """
            scrye.setState("api", String(scrye.api));
            scrye.addPanel({
              title: "Map",
              widgets: [ { type: "scene3d", bind: "s.scene3d", height: 200,
                           onClick: function (id, i) { scrye.setState("click", id + "@" + i); },
                           widgets: [ { type: "colorgrid", bind: "g" } ] } ],
            });
            """, lang: "js"), host);
        rt.Load();

        Assert.Equal(ScryeApi.CurrentText, host.State["api"]);
        WidgetSpec w = Assert.Single(Assert.Single(host.Panels).Widgets);
        Assert.Equal(200, w.Height);
        Assert.Equal("colorgrid", Assert.Single(w.Children!).Type);
        rt.InvokeChoice(w.Action!, "7", 1);
        Assert.Equal("7@1", host.State["click"]);
    }

    // ---- JS parity ------------------------------------------------------------

    [Fact]
    public void JsRuntimeSpeaksTheSame16Surface()
    {
        var host = new FakeHost();
        PluginDescriptor desc = WritePlugin("js16", """
            scrye.onCommand(function (c) { scrye.setState("last", c); });
            scrye.on("ping", function (data, name, source) { scrye.setState("heard", source + ">" + data); });
            scrye.store.setMany({ a: "1", b: "2" });
            var t = scrye.json.decode('{"x": 3, "list": [1, 2]}');
            scrye.setState("jx", scrye.json.encode(t.list));
            """, lang: "js");
        var rt = new JsPluginRuntime(desc, host);
        rt.Load();

        rt.DispatchCommand("sw");
        Assert.Equal("sw", host.State["last"]);

        rt.DispatchPluginEvent("ping", "hi", "other");
        Assert.Equal("other>hi", host.State["heard"]);

        IReadOnlyDictionary<string, string> batch = Assert.Single(host.Batches);
        Assert.Equal("1", batch["a"]);
        Assert.Equal("[1,2]", host.State["jx"]);
    }

    // ---- multi-line triggers ------------------------------------------------------

    [Fact]
    public void APluginTriggerOverTwoLinesFiresOnceAsTheSecondArrives()
    {
        var host = new FakeHost();
        IPluginRuntime rt = LoadLua("ml1", """
            local n = 0
            scrye.addTrigger{ pattern = "A * bars your way.\n* snarls.", run = function(who, again)
                n = n + 1
                scrye.setState("hit", n .. ":" .. who .. "/" .. again)
            end }
            """, host);

        rt.ProcessLine("A wiremouth guard bars your way.");
        Assert.False(host.State.ContainsKey("hit"));
        rt.ProcessLine("The guard snarls.");
        Assert.Equal("1:wiremouth guard/The guard", host.State["hit"]);
        rt.ProcessLine("You wait.");                                     // the block is still in view
        Assert.Equal("1:wiremouth guard/The guard", host.State["hit"]);  // ... and does not fire again
    }

    [Fact]
    public void APluginTriggerLooksBackOnlyAsFarAsItsLines()
    {
        var host = new FakeHost();
        IPluginRuntime rt = LoadLua("ml2", """
            scrye.addTrigger{ pattern = [[^Begin$[\s\S]*^End (\d+)$]], regex = true, lines = 4,
                              run = function(n) scrye.setState("four", n) end }
            scrye.addTrigger{ pattern = [[^Begin$[\s\S]*^End (\d+)$]], regex = true, lines = 3,
                              run = function(n) scrye.setState("three", n) end }
            scrye.addTrigger{ pattern = "End *", run = function(n) scrye.setState("one", n) end }
            """, host);

        foreach (string line in new[] { "Begin", "x", "y", "End 7" }) rt.ProcessLine(line);

        Assert.Equal("7", host.State["four"]);        // Begin..End is four lines
        Assert.False(host.State.ContainsKey("three")); // three lines back never reach Begin
        Assert.Equal("7", host.State["one"]);         // a one-line trigger beside them is untouched
    }

    [Fact]
    public void JsPluginTriggersTakeLinesToo()
    {
        var host = new FakeHost();
        var rt = new JsPluginRuntime(WritePlugin("mljs", """
            scrye.addTrigger({ pattern: "one\ntwo", run: function () { scrye.setState("pair", "yes"); } });
            scrye.addTrigger({ pattern: "^one$[\\s\\S]*^three$", regex: true, lines: 3,
                               run: function () { scrye.setState("span", "yes"); } });
            """, lang: "js"), host);
        rt.Load();

        rt.ProcessLine("one");
        rt.ProcessLine("two");
        Assert.Equal("yes", host.State["pair"]);
        rt.ProcessLine("three");
        Assert.Equal("yes", host.State["span"]);
    }

    // ---- rescan picks up a new version ----------------------------------------------

    [Fact]
    public void RescanReloadsARunningPluginWhoseVersionChangedOnDisk()
    {
        var host = new FakeHost();
        var said = new List<string>();
        string folder = Path.Combine(_dir, "upd");
        void Write(string version)
        {
            Directory.CreateDirectory(folder);
            File.WriteAllText(Path.Combine(folder, "plugin.json"),
                "{ \"id\": \"upd\", \"version\": \"" + version + "\" }");
            File.WriteAllText(Path.Combine(folder, "main.lua"), "scrye.setState(\"ran\", \"" + version + "\")");
        }
        Write("1.0.0");
        using var mgr = new PluginManager(PluginCatalog.Discover(_dir), new[] { "upd" }, host, said.Add,
                                          rediscover: () => PluginCatalog.Discover(_dir), userRoot: _dir);
        Assert.Equal("1.0.0", host.State["ran"]);

        Write("1.1.0");                                  // what a catalogue update does to the folder
        mgr.Rescan();

        Assert.Equal("1.1.0", host.State["ran"]);
        Assert.Equal("1.1.0", Assert.Single(mgr.ListPlugins()).Version);
        Assert.Contains(said, s => s.Contains("changed on disk"));

        host.State.Remove("ran");
        mgr.Rescan();                                    // nothing changed: no reload
        Assert.False(host.State.ContainsKey("ran"));
    }

    // ---- scrye.exports (1.21) ---------------------------------------------------------

    [Fact]
    public void ExportsWriteReadAndListThroughTheOneFolder()
    {
        var host = new FakeHost { Exports = new ExportFolder(Path.Combine(_dir, "exports")) };
        LoadLua("exp", """
            local path, err = scrye.exports.write("exp-test.json", '{"a":1}')
            scrye.setState("path", tostring(path)); scrye.setState("err", tostring(err))
            scrye.setState("back", scrye.exports.read("exp-test.json") or "nil")
            scrye.setState("list", table.concat(scrye.exports.list(), ","))
            local bad, why = scrye.exports.write("../escape.json", "x")
            scrye.setState("bad", tostring(bad)); scrye.setState("why", tostring(why))
            local gone, why2 = scrye.exports.read("never.json")
            scrye.setState("gone", tostring(gone)); scrye.setState("why2", tostring(why2))
            """, host);

        Assert.EndsWith("exp-test.json", host.State["path"]);
        Assert.Equal("nil", host.State["err"]);
        Assert.Equal("{\"a\":1}", host.State["back"]);
        Assert.Equal("exp-test.json", host.State["list"]);
        Assert.Equal("nil", host.State["bad"]);                  // refused, not thrown
        Assert.Contains("escape.json", host.State["why"]);
        Assert.Equal("nil", host.State["gone"]);
        Assert.Contains("never.json", host.State["why2"]);
        Assert.False(File.Exists(Path.Combine(_dir, "escape.json")));
    }

    [Fact]
    public void AHostWithoutAnExportsFolderSaysSo()
    {
        var host = new FakeHost();
        LoadLua("noexp", """
            local path, err = scrye.exports.write("x.json", "{}")
            scrye.setState("r", tostring(path) .. "|" .. tostring(err))
            """, host);
        Assert.Equal("nil|this Scrye has no exports folder", host.State["r"]);
    }

    // ---- .profile: what the runtimes report to the profiler ---------------------

    private static ProfileRow? ProfileRowOf(PluginDiagnostics d, string id, ProfileKind kind, string what, string? detail = null)
    {
        foreach (ProfileRow r in d.Profiler.Rows())
            if (r.PluginId == id && r.Kind == kind && r.What == what && r.Detail == detail) return r;
        return null;
    }

    [Fact]
    public void LuaHandlersApiCallsAndPatternsEachGetAProfileRow()
    {
        var host = new FakeHost();
        var diag = new PluginDiagnostics(_ => { });
        IPluginRuntime rt = PluginRuntimeFactory.Create(WritePlugin("prof", """
            scrye.onLine(function(l) scrye.setState("line", l) end)
            scrye.onGmcp(function(json, pkg) scrye.store.set("k", pkg) end)
            scrye.addTrigger{ pattern = "^You kill (\\w+)", regex = true, run = function(who) scrye.send("loot " .. who) end }
            scrye.addTrigger{ pattern = "never matches *", send = "x" }
            scrye.addAlias{ pattern = "gg", run = function() scrye.send("grin") end }
            scrye.on("tick", function() end)
            scrye.after(0.25, function() scrye.print("late") end)
            """), host, diag);
        rt.Load();

        rt.ProcessLine("You kill orc");
        rt.ProcessLine("nothing here");
        rt.DispatchGmcp("Char.Vitals", "{}");
        rt.DispatchGmcp("Room.Info", "{}");
        rt.DispatchGmcp("Room.Info", "{}");
        rt.ProcessInput("gg");
        rt.DispatchPluginEvent("tick", "", "other");
        rt.Tick(0.3);
        Assert.Equal(new[] { "loot orc", "grin" }, host.Sent);

        Assert.Equal(1, ProfileRowOf(diag, "prof", ProfileKind.Handler, "load")!.Value.Calls);
        Assert.Equal(2, ProfileRowOf(diag, "prof", ProfileKind.Handler, "onLine")!.Value.Calls);
        Assert.Equal(1, ProfileRowOf(diag, "prof", ProfileKind.Handler, "onGmcp", "Char.Vitals")!.Value.Calls);
        Assert.Equal(2, ProfileRowOf(diag, "prof", ProfileKind.Handler, "onGmcp", "Room.Info")!.Value.Calls);
        Assert.Equal(1, ProfileRowOf(diag, "prof", ProfileKind.Handler, "trigger", "^You kill (\\w+)")!.Value.Calls);
        Assert.Equal(1, ProfileRowOf(diag, "prof", ProfileKind.Handler, "alias", "gg")!.Value.Calls);
        Assert.Equal(1, ProfileRowOf(diag, "prof", ProfileKind.Handler, "on:tick")!.Value.Calls);
        Assert.Equal(1, ProfileRowOf(diag, "prof", ProfileKind.Handler, "after", "0.25s")!.Value.Calls);
        // every pattern is tried on every line, matching or not; a send-only rule has no handler row
        Assert.Equal(2, ProfileRowOf(diag, "prof", ProfileKind.Match, "trigger", "^You kill (\\w+)")!.Value.Calls);
        Assert.Equal(2, ProfileRowOf(diag, "prof", ProfileKind.Match, "trigger", "never matches *")!.Value.Calls);
        Assert.Null(ProfileRowOf(diag, "prof", ProfileKind.Handler, "trigger", "never matches *"));
        Assert.Equal(1, ProfileRowOf(diag, "prof", ProfileKind.Match, "alias", "gg")!.Value.Calls);
        // scrye.* calls, sub-tables by their full name
        Assert.Equal(2, ProfileRowOf(diag, "prof", ProfileKind.Api, "setState")!.Value.Calls);
        Assert.Equal(3, ProfileRowOf(diag, "prof", ProfileKind.Api, "store.set")!.Value.Calls);
        Assert.Equal(2, ProfileRowOf(diag, "prof", ProfileKind.Api, "send")!.Value.Calls);
        Assert.Equal(2, ProfileRowOf(diag, "prof", ProfileKind.Api, "addTrigger")!.Value.Calls);
        Assert.Equal(1, ProfileRowOf(diag, "prof", ProfileKind.Api, "print")!.Value.Calls);

        // a handler's total holds the calls it made; its own time does not
        ProfileRow line = ProfileRowOf(diag, "prof", ProfileKind.Handler, "onLine")!.Value;
        ProfileRow set = ProfileRowOf(diag, "prof", ProfileKind.Api, "setState")!.Value;
        Assert.True(line.TotalMs >= set.TotalMs);
        Assert.Equal(line.TotalMs - set.TotalMs, line.SelfMs, 6);
    }

    [Fact]
    public void AnEmitThatRunsAnotherPluginsHandlerIsThatPluginsTime()
    {
        var host = new FakeHost();
        var diag = new PluginDiagnostics(_ => { });
        IPluginRuntime a = PluginRuntimeFactory.Create(WritePlugin("pa", """
            scrye.onCommand(function(c) scrye.emit("work", c) end)
            """), host, diag);
        IPluginRuntime b = PluginRuntimeFactory.Create(WritePlugin("pb", """
            scrye.on("work", function() local n = 0 for i = 1, 200000 do n = n + i end scrye.setState("n", tostring(n)) end)
            """), host, diag);
        a.Load();
        b.Load();
        host.EventSink = (source, name, data) => b.DispatchPluginEvent(name, data, source);

        // The first dispatch pays for things that are nobody's script: the JIT compiling the
        // emit path, the first trip through the event sink. On a cold Windows CI runner that
        // once cost pa more than pb's whole loop (run #166, 11 Dec 2026), so the comparison
        // of whose time it is is made on the calls after it.
        a.DispatchCommand("go");
        Assert.True(host.State.ContainsKey("n"));
        ProfileRow cmd0 = ProfileRowOf(diag, "pa", ProfileKind.Handler, "onCommand")!.Value;
        ProfileRow emit0 = ProfileRowOf(diag, "pa", ProfileKind.Api, "emit")!.Value;
        ProfileRow work0 = ProfileRowOf(diag, "pb", ProfileKind.Handler, "on:work")!.Value;

        for (int i = 0; i < 5; i++) a.DispatchCommand("go");

        ProfileRow cmd = ProfileRowOf(diag, "pa", ProfileKind.Handler, "onCommand")!.Value;
        ProfileRow emit = ProfileRowOf(diag, "pa", ProfileKind.Api, "emit")!.Value;
        ProfileRow work = ProfileRowOf(diag, "pb", ProfileKind.Handler, "on:work")!.Value;
        Assert.Equal(6, cmd.Calls);
        Assert.True(cmd.TotalMs >= emit.TotalMs && emit.TotalMs >= work.TotalMs);
        // the loop is pb's: pa's own time (script + the emit call itself) excludes it
        Assert.Equal(emit.TotalMs - work.TotalMs, emit.SelfMs, 6);
        Assert.True(work.SelfMs - work0.SelfMs > (cmd.SelfMs - cmd0.SelfMs) + (emit.SelfMs - emit0.SelfMs));
    }

    [Fact]
    public void AFailingHandlerStillClosesItsProfileSpan()
    {
        var host = new FakeHost();
        var diag = new PluginDiagnostics(_ => { });
        IPluginRuntime rt = PluginRuntimeFactory.Create(WritePlugin("bad", """
            scrye.onCommand(function(c) if c == "boom" then error("no") end scrye.setState("ok", c) end)
            """), host, diag);
        rt.Load();

        rt.DispatchCommand("boom");
        rt.DispatchCommand("fine");

        Assert.Equal(2, ProfileRowOf(diag, "bad", ProfileKind.Handler, "onCommand")!.Value.Calls);
        Assert.Equal(0, diag.Profiler.Enter());   // nothing left open
    }

    [Fact]
    public void ProfilingOffAddsNoRowsAndARuntimeWithoutDiagnosticsStillRuns()
    {
        var host = new FakeHost();
        var diag = new PluginDiagnostics(_ => { });
        diag.Profiler.Enabled = false;
        IPluginRuntime rt = PluginRuntimeFactory.Create(WritePlugin("quiet", """
            scrye.onLine(function(l) scrye.setState("line", l) end)
            scrye.addTrigger{ pattern = "x", run = function() end }
            """), host, diag);
        rt.Load();
        rt.ProcessLine("x");
        Assert.Empty(diag.Profiler.Rows());

        IPluginRuntime bare = LoadLua("bare", """
            scrye.onLine(function(l) scrye.setState("bare", l) end)
            scrye.addTrigger{ pattern = "x", run = function() scrye.send("y") end }
            """, host);
        bare.ProcessLine("x");
        Assert.Equal("x", host.State["bare"]);
        Assert.Contains("y", host.Sent);
    }

    [Fact]
    public void JsHandlersAndPatternsGetProfileRows()
    {
        var host = new FakeHost();
        var diag = new PluginDiagnostics(_ => { });
        IPluginRuntime rt = PluginRuntimeFactory.Create(WritePlugin("jsprof", """
            scrye.onLine(function (l) { scrye.setState("line", l); });
            scrye.onGmcp(function (json, pkg) { scrye.setState("pkg", pkg); });
            scrye.addTrigger({ pattern: "hello", run: function () { scrye.send("hi"); } });
            """, "js"), host, diag);
        rt.Load();

        rt.ProcessLine("hello");
        rt.DispatchGmcp("Char.Vitals", "{}");

        Assert.Equal(1, ProfileRowOf(diag, "jsprof", ProfileKind.Handler, "onLine")!.Value.Calls);
        Assert.Equal(1, ProfileRowOf(diag, "jsprof", ProfileKind.Handler, "onGmcp", "Char.Vitals")!.Value.Calls);
        Assert.Equal(1, ProfileRowOf(diag, "jsprof", ProfileKind.Handler, "trigger", "hello")!.Value.Calls);
        Assert.Equal(1, ProfileRowOf(diag, "jsprof", ProfileKind.Match, "trigger", "hello")!.Value.Calls);
    }
}

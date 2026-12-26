using Scrye.Core.Automation;
using Scrye.Core.Plugins;
using Scrye.Core.Session;
using Scrye.Core.Text;

namespace Scrye.Scripting.Plugins;

/// <summary>
/// Binds <see cref="IPluginHost"/> to a live <see cref="MudSession"/>. Actions go
/// through the session's <see cref="IWorldActions"/> (so they run on the loop);
/// state reads/watches hit the session's <see cref="MudSession.GameState"/>; local
/// output is routed through the supplied print sink.
///
/// <para><b>Colour.</b> <see cref="Print"/> and <see cref="Capture"/> run their text through
/// <see cref="Markup"/>, so a plugin can colour individual runs the way MUSHclient's
/// ColourNote did (plugin API 1.2). Sinks that cannot show colour — <see cref="Log"/> and
/// <see cref="Notify"/> — strip the markup instead, so a plugin that colours a line never
/// leaks "@{accent}" into its log file or a desktop toast.</para>
/// </summary>
public sealed class SessionPluginHost : IPluginHost
{
    private readonly MudSession _session;
    private readonly IWorldActions _actions;
    private readonly Action<string, Line> _print;               // (pluginId, rendered line)
    private readonly Action<string, PanelSpec> _addPanel;       // (pluginId, panel) → App builds the HUD VM
    private readonly PluginDataStore? _data;                    // persistent scrye.store backing (optional)
    private readonly PluginDataStore? _shared;                  // MUD-shared scrye.shared backing (optional, 1.14)
    private readonly ExportFolder? _exports;                    // scrye.exports backing (optional, 1.21)
    private readonly Func<string, Rgb?>? _resolveColour;        // theme-token lookup for markup
    private readonly Rgb _printFore;                            // default colour for plugin output

    /// <param name="print">Receives the rendered line. It arrives already coloured and already
    /// tagged with the plugin id, so the App only has to enqueue it.</param>
    /// <param name="resolveColour">Resolves a theme-token name to a colour for
    /// <see cref="Markup"/>. Null means hex literals still work but token names do not —
    /// fine for headless hosts, but the Avalonia host should pass its theme lookup.</param>
    /// <param name="printFore">Colour for uncoloured plugin output (the App's plugin green).</param>
    public SessionPluginHost(MudSession session, Action<string, Line> print, Action<string, PanelSpec> addPanel,
                             PluginDataStore? data = null, Func<string, Rgb?>? resolveColour = null,
                             Rgb? printFore = null, PluginDataStore? shared = null, ExportFolder? exports = null)
    {
        _session = session;
        _actions = session;   // MudSession implements IWorldActions
        _print = print;
        _addPanel = addPanel;
        _data = data;
        _shared = shared;
        _exports = exports;
        _resolveColour = resolveColour;
        _printFore = printFore ?? Rgb.DefaultFore;
    }

    // Through the session, which drops it while the idle guard is holding plugins.
    public void Send(string text) => _session.SendFromPlugin(text);

    /// <summary>Echo a line to local output. The "[id] " tag is always the plugin colour; the
    /// rest of the line honours <see cref="Markup"/> and falls back to the same colour.</summary>
    public void Print(string pluginId, string text)
    {
        var runs = new List<StyledRun> { new($"[{pluginId}] ", _printFore, Rgb.DefaultBack, RunFlags.None) };
        foreach (StyledRun r in Markup.Parse(text, _resolveColour, _printFore)) runs.Add(r);
        _print(pluginId, new Line(runs, isPrompt: false, DateTimeOffset.UtcNow));
    }

    public string? GetVariable(string name) => _actions.GetVariable(name);
    public void SetVariable(string name, string value) => _actions.SetVariable(name, value);

    public string GetState(string path) => _session.GameState.Get(path).Text;

    public void SetState(string path, string value) =>
        _session.GameState.Set(path, Scrye.Core.State.StateValue.Str(value));

    public IDisposable WatchState(string path, Action<string, string> onChange) =>
        _session.GameState.Watch(path, (p, v) => onChange(p, v.Text));

    public void AddPanel(string pluginId, PanelSpec panel) => _addPanel(pluginId, panel);

    /// <summary>Route a line into a capture pane, honouring <see cref="Markup"/> — this is how
    /// the chat plugin gets its per-channel colours back.</summary>
    public void Capture(string pluginId, string pane, string text) =>
        _session.RoutePane(pane, Markup.ToLine(text, _resolveColour));

    public void PlaySound(string sound) => _session.RequestSound(sound);

    // Toasts are plain text (and reach the phone as a push), so markup is stripped, not rendered.
    public void Notify(string pluginId, string text) =>
        _session.RequestNotify(Line.FromText($"[{pluginId}] {Markup.Strip(text)}"));

    // ---- per-plugin log file (scrye.log) --------------------------------------
    // Appends to %APPDATA%/Scrye/logs/plugins/<world>/<id>.log - a folder per character, the
    // way plugin-data is, so two characters never write into one file. Best-effort: a
    // logging failure must never take down a plugin, so all IO errors are swallowed.
    private static readonly string LogDir = System.IO.Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Scrye", "logs", "plugins");

    /// <summary>Where a plugin's log lives for one world/character.</summary>
    public static string LogPath(string root, string worldName, string pluginId) =>
        System.IO.Path.Combine(root, PluginDataStore.Sanitize(worldName),
            string.Join("_", pluginId.Split(System.IO.Path.GetInvalidFileNameChars())) + ".log");

    public void Log(string pluginId, string text)
    {
        try
        {
            string path = LogPath(LogDir, _session.Profile.StorageName, pluginId);
            System.IO.Directory.CreateDirectory(System.IO.Path.GetDirectoryName(path)!);
            // strip markup: a log file is plain text, and "@{accent}" in it helps nobody
            System.IO.File.AppendAllText(path, Markup.Strip(text) + Environment.NewLine);
        }
        catch { /* logging is best-effort; never surface IO errors to the plugin */ }
    }

    // ---- persistent per-plugin storage (scrye.store) --------------------------

    public string? StoreGet(string pluginId, string key) => _data?.Get(pluginId, key);

    // ---- MUD-shared storage (scrye.shared, 1.14): the same store class, a different root,
    // so every profile on one MUD shares the file (see WorldViewModel for the scoping) ----
    public string ExportWrite(string pluginId, string name, string text) =>
        (_exports ?? throw new NotSupportedException("this Scrye has no exports folder")).Write(name, text);
    public string ExportRead(string pluginId, string name) =>
        (_exports ?? throw new NotSupportedException("this Scrye has no exports folder")).Read(name);
    public string[] ExportList(string pluginId) => _exports?.List().ToArray() ?? Array.Empty<string>();

    public string? SharedGet(string pluginId, string key) => _shared?.Get(pluginId, key);
    public void SharedSet(string pluginId, string key, string value) => _shared?.Set(pluginId, key, value);
    public void SharedDelete(string pluginId, string key) => _shared?.Delete(pluginId, key);
    public string[] SharedKeys(string pluginId) => _shared?.Keys(pluginId) ?? Array.Empty<string>();
    public void SharedSetMany(string pluginId, IReadOnlyDictionary<string, string> values) =>
        _shared?.SetMany(pluginId, values);
    public void StoreSet(string pluginId, string key, string value) => _data?.Set(pluginId, key, value);
    public void StoreDelete(string pluginId, string key) => _data?.Delete(pluginId, key);
    public string[] StoreKeys(string pluginId) => _data?.Keys(pluginId) ?? Array.Empty<string>();

    /// <summary>Batched store write: one file save for the whole batch (API 1.6).</summary>
    public void StoreSetMany(string pluginId, IReadOnlyDictionary<string, string> values) =>
        _data?.SetMany(pluginId, values);

    // ---- inter-plugin events (scrye.emit / scrye.on, API 1.6) ------------------

    /// <summary>
    /// Where <c>scrye.emit</c> lands: the App points this at
    /// <c>PluginManager.DispatchPluginEvent</c> once the manager exists (the host is
    /// constructed first, so the property is settable rather than a ctor argument).
    /// An emit while the sink is unset — i.e. from a plugin's own load script, before the
    /// manager finishes constructing — is dropped; register handlers at load, emit from hooks.
    /// </summary>
    public Action<string, string, string>? PluginEventSink { get; set; }

    public void EmitEvent(string sourceId, string name, string data) =>
        PluginEventSink?.Invoke(sourceId, name, data);
}

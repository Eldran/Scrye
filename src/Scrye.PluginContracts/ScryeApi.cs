namespace Scrye.Core.Plugins;

/// <summary>
/// The version of the plugin-facing contract — the <c>scrye.*</c> script surface, the
/// widget vocabulary in <see cref="PanelSpec"/>, the manifest schema, and the state-path
/// conventions plugins bind to.
///
/// <para>This is deliberately NOT the application version. Scrye 2.4 and Scrye 3.1 can
/// both speak plugin API 1.3; a plugin declares what it needs and the host decides whether
/// it can load. Semantic versioning applies to the API, not the client:</para>
/// <list type="bullet">
/// <item><b>Minor</b> bump — additions only. New <c>scrye.*</c> functions, new widget types,
/// new optional manifest fields. Every existing plugin keeps working.</item>
/// <item><b>Major</b> bump — something was removed or changed meaning. Plugins written for
/// the previous major are expected to break.</item>
/// </list>
///
/// <para><b>When you change the API, change this.</b> Adding a widget type or a
/// <c>scrye.*</c> function without bumping <see cref="Current"/> means a plugin that
/// requires the new feature cannot express that requirement, and gets a runtime error deep
/// inside its script instead of a clear refusal at load.</para>
/// </summary>
public static class ScryeApi
{
    /// <summary>The plugin API version this build implements.</summary>
    /// <remarks>
    /// History:
    /// <list type="bullet">
    /// <item><c>1.0</c> — the original surface: output/input, state + watches, variables,
    /// hooks, timers, rules, store, panels with label/value/text/gauge/progress/button/
    /// buttonrow/input/colorgrid/barlist widgets.</item>
    /// <item><c>1.1</c> — semantic theme tokens accepted anywhere a <c>#RRGGBB</c> colour is,
    /// the <c>list</c> and <c>table</c> widgets, and the <c>requires</c>/<c>permissions</c>
    /// manifest fields.</item>
    /// </list>
    /// </remarks>
    // 1.2 — inline colour markup (Scrye.Core.Text.Markup) is honoured by scrye.print and
    //       scrye.capture. Additive: a 1.1 plugin's plain strings are unaffected, since a
    //       string with no '@' is passed through untouched.
    // 1.3 — text widgets honour the same markup; colorgrid gains `labels` (draw these chars
    //       on their tiles); buttonrow gains a bound form (`bind` + `onClick(label, index)`)
    //       whose buttons come from state. All additive.
    // 1.4 — a plugin may declare data files in its manifest ("data": { key: file }); the host
    //       reads them from the plugin folder and publishes them as scrye.data.<key>. Additive:
    //       a plugin that declares none gets an empty scrye.data table.
    // 1.5 — scrye.onIdle(fn): the client's idle guard fired, so stop whatever this plugin is
    //       driving. The guard is off unless the profile turns it on, so a plugin that never
    //       registers a handler is unaffected.
    // 1.6 — the automapper batch (all additive):
    //       * scrye.onCommand(fn) — observe (never veto) every command sent to the MUD,
    //         whatever sent it: typed input, macros, sequences, triggers, plugins.
    //       * scrye.json.encode/decode — a host-provided JSON codec, so plugins stop
    //         hand-rolling serialization for scrye.store and data interchange.
    //       * scrye.store.setMany{...} — N keys, one disk write.
    //       * scrye.emit(name, data) / scrye.on(name, fn) — inter-plugin events.
    //       * colorgrid onHover(col, row, ch) — pointer-over cell callbacks (desktop only;
    //         touch devices never fire it).
    //       * sub-second timers: scrye.after/every now honour fractional seconds; the
    //         scheduler ticks at 250 ms, so that is the effective resolution and floor.
    // 1.7 — colorgrid `weave = true`: even cells render as full tiles, odd cells as thin
    //       connector lines ('-', '|', '/', '\', 'x' in their palette colour) — a map draws
    //       rooms on even cells and the exits between them on the odd cells they share.
    //       Additive: an unwoven grid renders exactly as before, and text-rendering hosts
    //       (the companion) ignore the flag and show the same characters as an ASCII map.
    // ---- engine note (no version bump): between 1.7 builds the Lua ENGINE changed from
    //      MoonSharp (Lua 5.2-ish, managed) to native Lua 5.4 via KeraLua
    //      (docs/Plan-KeraLua-Migration.md). The scrye.* surface is identical, which is why
    //      Current did not move — but scripts may now use 5.3/5.4 language features
    //      (integer division //, bitwise operators, goto, utf8, integer subtype), and
    //      string.format("%d", x) now errors when x has a fractional part.
    // 1.8 — colorgrid `icons = { ["char"] = "glyph", ... }`: micro-icons. An iconed cell
    //       draws a muted tile of its palette colour with a tiny host-drawn vector glyph on
    //       top (vocabulary: water dashes grass hill tree pine mountain house tower gate
    //       ruin star person ship anchor flag bolt crown hammer cross dot). Icons beat
    //       `labels` letters for the same character; cells under 8 px fall back to plain
    //       tiles, then the letter rules. Additive: unknown names render as plain tiles and
    //       text-rendering hosts (the companion) ignore the map. Also colorgrid `cell = N`:
    //       raises the 12 px cell-size ceiling (clamped 3-64) for charts whose icons
    //       deserve room; cells still shrink to fit the panel width. And the `row`
    //       container widget (`{ type = "row", widgets = {...} }`): children laid out
    //       side by side, each at its measured width -- a chart with its notes beside
    //       it instead of below. Hosts that can't lay out rows may stack or skip them.
    // 1.9 — `onRightClick` on colorgrid, button and buttonrow widgets: a SECOND, distinct
    //       callback, never a variant of onClick. On a grid it receives the same
    //       (col, row, ch) as onClick; on a button it takes no arguments, like onClick.
    //       Additive: a widget that declares none behaves exactly as before.
    //
    //       Note this also FIXES a bug rather than only adding to the surface — colorgrid
    //       cell clicks used to fire on any pointer button, so a right-click silently ran
    //       onClick. Left click now runs onClick and nothing else. A plugin that relied on
    //       the old behaviour was relying on an accident, but it is a behaviour change.
    //
    //       Unlike onHover, this is NOT desktop-only and so may gate real actions: the
    //       companion maps a ~500 ms long-press onto it, so anything reachable by
    //       right-click on the desktop is reachable by touch on the phone.
    // 1.10 — scrye.onRelay(fn) / scrye.onRelay("Tell", fn): chat arriving from ANOTHER open
    //        world, because this world's tab is the one in front. Handlers get
    //        (sourceWorld, channel, message) — same filtered-hook shape as onChannel, one extra
    //        leading argument. Which channels a world relays is its own RelayChannels setting,
    //        tells only by default.
    //
    //        It is a SEPARATE hook rather than more onChannel traffic because a plugin that
    //        treated foreign chat as its own would notify twice (the source world already did),
    //        write another MUD's lines into its own log, and fold them into its own history.
    //        Additive: a plugin that registers no handler never sees a relay.
    // 1.11 — manifest "panes": ["Chats"]. Capture panes a plugin writes to, created when it
    //        loads instead of the first time a line happens to be routed into one.
    //
    //        Lazy creation reads as a bug on a fresh machine: enable the chat plugin, see
    //        nothing, and the pane only turns up when somebody eventually speaks. Declaring it
    //        makes "this plugin has a Chats pane" true at load.
    //
    //        Additive both ways: an older host ignores the field, and a pane the user closed by
    //        hand is not resurrected (the world layout remembers which). Traffic still wins - a
    //        line routed to a closed pane recreates it, because then it has content to show.
    // 1.12 — a barlist row may carry a seventh field: "qty,pct;qty,pct;..." rawest first.
    //        The fill is then drawn as one segment per quality stage — width from the
    //        quantity, colour from where that quality lands on the raw->refined ramp —
    //        instead of the single amber/green split the fifth field implies.
    //
    //        That split was always an average: a refinery holding 120 raw and 30 finished
    //        units drew the same bar as one holding 150 units all half-done. The stages are
    //        what the player is actually watching, so the bar now shows them.
    //
    //        Additive: a row without the field renders exactly as it did before, and a host
    //        that predates it ignores the extra column. Ordering carries the meaning as much
    //        as hue does — rawest is always leftmost — so the ramp is never the only encoding.
    //
    // 1.13 A `button` (and a `buttonrow` child) may carry a `color`, which paints its label.
    //
    //      A bot you cannot read the state of at a glance is a bot you prod to find out.
    //      The chaos-sea panel had four buttons that looked identical whether it was armed,
    //      auto-exploring or paused, and the answer was in a status line above them.
    //
    //      Additive, and the same shape a label already uses: the colour drives a `.wc`
    //      class rather than binding Foreground directly, because a NULL brush on a Button
    //      paints its text with nothing. A host that predates it ignores the field.
    // 1.14 scrye.shared - the scrye.store surface (get/set/setMany/delete/keys), scoped to
    //      the MUD instead of the profile: every character on the same host reads and writes
    //      one file (%APPDATA%/Scrye/plugin-shared/<host>/<pluginId>.json). World-truth goes
    //      here - a mapper's rooms are the same map for every character - while per-character
    //      truth (the chaos-sea bot's sea is generated per character) stays in scrye.store.
    //      The split is the plugin author's call, key by key.
    //
    //      Additive, with a fallback idiom: on a pre-1.14 host scrye.shared is absent, so a
    //      plugin that wants to run on both writes `local ST = scrye.shared or scrye.store`
    //      and reads/writes through ST - degrading to per-profile storage, never breaking.
    // 1.15 A `list` or `table` widget may set an `onRowClick` function, and its rows become
    //      clickable: the callback gets (first cell text, 1-based row index) - the same
    //      shape a bound buttonrow reports, because a clickable row IS a choice from a
    //      dynamic set. The header row is structure, not content, and never fires it.
    //
    //      The mapper's Maps tab is why: a table of maps you can read but not act on turns
    //      "click the name and walk there" into a command to type. No new runtime surface -
    //      the id rides WidgetSpec.Action and the existing choice invoke - so a host that
    //      predates it renders the same inert table it always did.
    // 1.16 The text markup gains `rclick=`: a second command on the same clickable run, fired
    //      by the right button (the same two-action idea onClick/onRightClick already gives
    //      colorgrid/button/buttonrow, brought to report text). The last verb in a spec takes
    //      its command verbatim to the closing brace; an earlier verb's command ends at the
    //      next verb. Plugins emit rclick= BEFORE click= so a pre-1.16 host reads it as an
    //      unknown flag and keeps the left click working - additive, no fallback idiom needed.
    //      The right button also stops falling through to click= on runs without an rclick=.
    //
    //      The Trade tab's floor-by-right-click is why: left click holds a good, right click
    //      floors it, one row.
    // 1.17 A colorgrid may set `images = { ["char"] = "tiles/tower.png" }`: the character's
    //      cell draws that bitmap AS the tile (nearest-neighbour, so pixel art keeps its fat
    //      pixels), winning over icons and labels. Paths are plugin-folder-relative; the
    //      runtime resolves them and drops any that escape the folder, so hosts only ever
    //      see paths into the declaring plugin's own files. A missing/unreadable file or a
    //      too-small cell falls back to the palette tile then the letter rules - a lost PNG
    //      costs the art, never the map. Additive: a pre-1.17 host ignores the field and
    //      renders the coloured grid it always did, which is also the companion's behaviour.
    //
    //      Hand-drawn tiles on the settlement Plan grid (and the war board, when the war
    //      payloads ship) are why: a kingdom should look like one, not like a heatmap.
    // 1.18 A right-click callback may RETURN a context menu: a list of { label, command }
    //      entries ({ "-" } = separator, command omitted = disabled caption) that the host
    //      shows as a native menu at the pointer. Covers colorgrid `onRightClick` and the
    //      new list/table `onRowMenu` (the row flavour of the same slot, fired through the
    //      choice path with (label, index)). A chosen entry's command runs AS IF TYPED — the
    //      plugin's aliases get first refusal, same philosophy as click= markup, which is
    //      why entries carry command strings and never callbacks. Returning nothing keeps
    //      the pre-1.18 act-directly behaviour, so every existing callback is untouched;
    //      hosts that cannot show menus (the companion) ignore the return.
    //
    //      Right-click was one action per surface (1.9, 1.16) and the surfaces kept wanting
    //      three: a map row wants walk/route/details, a war-map tile wants orders. One
    //      command per button does not scale; a menu does.
    // 1.19 The text markup gains `menu=`: 1.18's context menu for report text, parsed once
    //      at markup time. Entries 'Label|command' separated by ';' ('-' = separator, bare
    //      label = disabled caption); the menu wins the right button over rclick=. Emit
    //      menu= FIRST with a comma-free value and keep rclick=/click= after it: a pre-1.19
    //      host reads menu= as unknown flags and falls back to the rclick=, a pre-1.16 host
    //      to the click= - three generations, one string. The spec cap rose 256 -> 512 so a
    //      real menu fits. Chosen entries run as if typed, like every link action.
    //
    //      The Trade tab is why: a good's name wanted hold, set-floor and clear-floor at
    //      once, and 1.16 could offer exactly one of them.
    // 1.20 scrye.addTrigger takes `lines = N`: the trigger matches over the last N lines of
    //      output, newest last, and a pattern with a newline in it (or a regex with \n)
    //      spans that many lines without being told. It fires once, as the block's last line
    //      arrives - the same multi-line matching user triggers got in the same release.
    //
    //      A score screen or a two-line kill message is one fact spread over lines, and a
    //      plugin had to stitch them itself with an onLine hook and a state machine.
    //      Additive: a pre-1.20 host ignores the field and matches the pattern against one
    //      line, so a plugin that needs the block should declare requires.scryeApi >= 1.20.
    // 1.21 scrye.exports: write(name, text) / read(name) / list() in ONE folder the user can
    //      see, %APPDATA%/Scrye/exports - a file NAME, never a path; .json .svg .txt .csv .md
    //      .html only; 16 MB. Lua returns nil, err on a refusal; JS returns null and says why
    //      in lastError(). Declared as the files.export permission.
    //
    //      The mapper is why: a map took hours of walking and could not leave the machine it
    //      was walked on, nor be looked at outside the HUD. Plugins stay without a
    //      filesystem; this is one door, and nothing written through it can run.
    //      Additive: on an older host scrye.exports is absent, and a plugin checks for it.
    // 1.22 Books: the user can stack HUD panels into a book that shows one at a time, with a
    //      tab per page (dragging a panel's title onto another's). A panel may say `solo = true`
    //      to stay out of books - a chat window you type into must stay in view.
    //
    //      Nothing else changes for a plugin: a page that is not on show is still bound and
    //      updating, it is only not drawn. Additive: an older host ignores `solo`.
    // 1.23 `input` takes `width = N`: the field is N characters wide and sits next to its Set
    //      button instead of stretching across the row, and the labels of a panel's sized
    //      inputs share one column so a stack of settings lines up. The Trade Auto tab is why:
    //      a dozen number boxes each the full width of the panel. Additive: an older host
    //      ignores the field and stretches as before.
    // 1.24 The `scene3d` widget: a map in 3D - points and links the user turns, tilts, zooms
    //      and pans - bound to a JSON scene, coloured by a palette like a colorgrid, `height`
    //      pixels tall, with a 2D stand-in as its one child (`widgets = { colorgrid }`). The
    //      stand-in is drawn whenever the scene is empty, which is the plugin's 2D/3D switch,
    //      and always on the companion. Clicks, hovers and right-clicks report a point's id
    //      through the choice path; a right-click may return a menu. State at a path ending in
    //      `.scene3d` stays off the companion's wire. And `scrye.api`, the API version this
    //      host speaks ("1.24"), so a plugin can build the new widget where it exists and its
    //      old panel where it does not - an older host has no scrye.api at all.
    //
    //      The mapper is why: a level is a flat grid, and an ant hole is floors on floors.
    //      Additive: a pre-1.24 host would draw an unknown widget as a blank label, so plugins
    //      check scrye.api before using it.
    // 1.25 colorgrid `onDrag(dcol, drow)` and `onWheel(col, row, "+"|"-")`: a left-drag over a
    //      grid reports how far it moved in whole tiles (in the grid's own indices, so a weave
    //      grid's steps come in twos), and each wheel notch reports which way and over which
    //      cell. A grid with onDrag clicks on release, and only if the pointer stayed put; a
    //      grid with onWheel keeps the wheel instead of scrolling the panel. Desktop only, like
    //      onHover. The mapper's flat map is why: drag it to look around, wheel to zoom.
    //      Additive: an older host ignores both fields and the grid behaves as before.
    // 1.26 four widgets for panels that should not be one block of monospace text, each bound
    //      to one state path like list / table / barlist: `section` (a heading with a rule and
    //      an optional note at the right), `meters` (labelled bars with the caption beside the
    //      bar and an optional two-colour gradient), `stats` (tiles of a label over a value, a
    //      blank line starting a new row, optional dots) and `entries` (title / note / badge
    //      rows as a heading, cards or a striped list). And `style` on a widget, a named
    //      variant of its look. The row formats live in Scrye.Core.Plugins.HudRows. A field
    //      of a stats or entries row may carry the text widget's markup (colour, click=,
    //      rclick=, menu=), and an entries line may be a group heading ("# ") or a sub-row
    //      ("> ") - what the Crafting panel needed to leave text without losing a link - or
    //      a line of text under the row above ("| "), which is how the Compendium still
    //      opens a monster's whole entry under its row.
    //      Additive: an older host draws an unknown widget as a label of its raw bound text,
    //      so plugins check scrye.api before using them and keep their text panel otherwise.
    // 1.27 `style = "rooms"` on a weave colorgrid: a map drawn as rooms with borders and coloured
    //      connectors, on a framed ground, instead of flat tiles. '.', '?' and '@' have a shape
    //      of their own there (a dot, a dashed outline, a ringed tile). Cells, clicks, labels
    //      and icons are unchanged. The same style on a scene3d draws rooms as slabs on a floor
    //      per level, with the widget's `labels` and `icons` on them (a scene3d had neither),
    //      and a scene's `yaw` (degrees) is the turn its view starts and resets at.
    //      Additive: an older host ignores all of it.
    // 1.28 `pane = "Chats"` on scrye.addPanel: the panel is drawn inside that capture pane, behind a
    //      gear on its tab, instead of floating on the HUD. The chat plugin's panel is why: it
    //      held nothing but settings, and sat rolled up among the panels you do look at.
    //      Additive: an older host ignores the field and floats the panel; the companion shows
    //      it among the panels as before.
    // 1.29 the client's own packages on scrye.onGmcp, decoded from 3Kingdoms' MIP: "Mip.Room" (BAH:
    //      room number, name, exits), "Mip.Thing" (HAA: one per thing in a room, after
    //      '3klient HAA on') and "Mip.Exits" (DDD) and "Mip.XP" (BCA, rounded by the server). Shapes in
    //      Scrye.Core.Mip.MipRoomFrames. And `feeds` in the manifest: what the plugin reads,
    //      for the plugins list to fold by. Additive: an older host never fires the packages
    //      and ignores the field.
    // 1.30 `attention = "<state path>"` on scrye.addPanel: a new non-empty value there lights the
    //      panel's tab while it is behind another page of a book (or its title while it is rolled
    //      up), until it is opened. A world event was announced in a panel nobody could see.
    //      Additive: an older host ignores the field.
    public static readonly Version Current = new(1, 30);

    /// <summary>The API version as it appears in manifests and diagnostics ("1.5").</summary>
    public static string CurrentText => $"{Current.Major}.{Current.Minor}";

    /// <summary>
    /// Can this build load a plugin with the given manifest? True when it declares no
    /// <c>requires.scryeApi</c> (the original case — everything loads) or when the declared range
    /// admits <see cref="Current"/>. On false, <paramref name="reason"/> is a message fit to show
    /// the user verbatim.
    ///
    /// <para>A malformed range is a refusal, not a shrug: an author who wrote a constraint meant
    /// something by it, and guessing which direction they meant is worse than saying it didn't
    /// parse.</para>
    ///
    /// <para>This lives here rather than on the host's plugin descriptor so the rule and the
    /// version it checks against stay in the same assembly — the one a plugin author references.</para>
    /// </summary>
    public static bool IsCompatible(PluginManifest manifest, out string reason)
    {
        reason = "";
        string? spec = manifest.Requires?.ScryeApi;
        if (!ApiRange.TryParse(spec, out ApiRange? range, out string error))
        {
            reason = $"its manifest requires scryeApi \"{spec}\", which is not a valid range ({error})";
            return false;
        }
        if (range is null) return true;                       // no constraint declared
        if (range.Allows(Current)) return true;

        reason = $"it requires plugin API {range.Text} and this build provides {CurrentText}";
        return false;
    }
}

/// <summary>
/// A version range from a manifest's <c>requires.scryeApi</c>, e.g. <c>"&gt;=1.1 &lt;2.0"</c>.
///
/// <para>Grammar: space-separated constraints, all of which must hold. Each constraint is an
/// operator (<c>&gt;=</c>, <c>&gt;</c>, <c>&lt;=</c>, <c>&lt;</c>, <c>=</c>) followed by a
/// version, or a bare version (treated as <c>&gt;=</c>). A version is <c>major</c> or
/// <c>major.minor</c>. Examples:</para>
/// <list type="bullet">
/// <item><c>"1.1"</c> — API 1.1 or newer (including 2.x; add an upper bound if you care).</item>
/// <item><c>"&gt;=1.1 &lt;2.0"</c> — the usual shape: needs a 1.1 feature, expects 2.0 to break it.</item>
/// <item><c>"=1.1"</c> — exactly 1.1. Rarely what you want.</item>
/// </list>
///
/// <para>An absent <c>requires</c> block means "no constraint" — every plugin written before
/// this existed keeps loading, which is why <see cref="TryParse"/> maps null/empty to a null
/// range rather than an error.</para>
/// </summary>
public sealed class ApiRange
{
    private readonly List<(string Op, Version Version)> _constraints;

    /// <summary>The original text, for diagnostics.</summary>
    public string Text { get; }

    private ApiRange(string text, List<(string, Version)> constraints)
    {
        Text = text;
        _constraints = constraints;
    }

    /// <summary>
    /// Parse a range. Returns true for a well-formed spec (with <paramref name="range"/> set)
    /// AND for a null/whitespace spec (with <paramref name="range"/> null, meaning "unconstrained").
    /// Returns false only for a spec that was supplied but is malformed — that is a manifest
    /// bug the author should hear about, not something to silently ignore.
    /// </summary>
    public static bool TryParse(string? spec, out ApiRange? range, out string error)
    {
        range = null;
        error = "";
        if (string.IsNullOrWhiteSpace(spec)) return true;   // no constraint declared

        var constraints = new List<(string, Version)>();
        foreach (string token in spec.Split(new[] { ' ', ',' }, StringSplitOptions.RemoveEmptyEntries))
        {
            string t = token.Trim();
            string op = ">=";
            int i = 0;
            if (t.StartsWith(">=", StringComparison.Ordinal) || t.StartsWith("<=", StringComparison.Ordinal))
            {
                op = t[..2];
                i = 2;
            }
            else if (t.Length > 0 && (t[0] == '>' || t[0] == '<' || t[0] == '='))
            {
                op = t[..1];
                i = 1;
            }

            string versionText = t[i..].Trim();
            if (!TryParseVersion(versionText, out Version? v))
            {
                error = $"'{token}' is not a version constraint";
                return false;
            }
            constraints.Add((op, v!));
        }

        if (constraints.Count == 0)
        {
            error = "empty range";
            return false;
        }
        range = new ApiRange(spec.Trim(), constraints);
        return true;
    }

    /// <summary>Accepts "1", "1.2" and "1.2.3"; normalises to a two-or-more component Version.</summary>
    private static bool TryParseVersion(string s, out Version? version)
    {
        version = null;
        if (s.Length == 0) return false;
        if (!s.Contains('.')) s += ".0";              // "1" -> "1.0"
        if (!Version.TryParse(s, out Version? v)) return false;
        // Version.TryParse leaves Build/Revision at -1 when absent; normalise so comparisons
        // between "1.1" and "1.1.0" don't surprise anyone.
        version = new Version(v.Major, v.Minor);
        return true;
    }

    /// <summary>Does <paramref name="candidate"/> satisfy every constraint?</summary>
    public bool Allows(Version candidate)
    {
        var c = new Version(candidate.Major, candidate.Minor);
        foreach ((string op, Version v) in _constraints)
        {
            bool ok = op switch
            {
                ">=" => c >= v,
                ">" => c > v,
                "<=" => c <= v,
                "<" => c < v,
                "=" => c == v,
                _ => true,
            };
            if (!ok) return false;
        }
        return true;
    }

    public override string ToString() => Text;
}

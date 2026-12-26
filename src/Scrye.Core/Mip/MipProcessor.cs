using System.Text.RegularExpressions;
using Scrye.Core.Automation;

namespace Scrye.Core.Mip;

/// <summary>
/// Decodes MIP frames into game state and display events. FFF composite vitals
/// (hp/sp/gold/enemy/glines) and BBE map data are written into the world's
/// <see cref="VariableStore"/> (so aliases/triggers/scripts and a future HUD can
/// read <c>${hp}</c> etc.); tells/channels/notices are surfaced for display.
/// Port of the 3Scapes MIP plugin's tag handling.
/// </summary>
public sealed class MipProcessor
{
    private readonly VariableStore _vars;
    public MipProcessor(VariableStore vars) => _vars = vars;

    /// <summary>Raised after vitals/map variables change.</summary>
    public event Action? VitalsUpdated;
    /// <summary>A BBE viking-feed key/value pair arrived (raised per key, before
    /// <see cref="VitalsUpdated"/>). The session maps these into the state tree.</summary>
    public event Action<string, string>? VikingData;
    /// <summary>A MIP special notice (BAA) to display.</summary>
    public event Action<string>? Notice;
    /// <summary>A tell (BAB), pre-formatted for display.</summary>
    public event Action<string>? Tell;
    /// <summary>A broadcast-channel message (CAA): (channel, message).</summary>
    public event Action<string, string>? Channel;

    /// <summary>A room, a thing in it, or XP (BAH, DDD, HAA, BCA), as a <c>Mip.*</c> package:
    /// (package, json). See <see cref="MipRoomFrames"/>.</summary>
    public event Action<string, string>? Package;

    /// <summary>
    /// Every message that arrives, decoded or not: (tag, data, handled). <c>handled</c> is false
    /// for a tag nothing above understands.
    ///
    /// <para>It exists because a MUD adds tags. When 3Scapes gives another guild its own feed,
    /// the frames start arriving immediately and this decoder ignores them — which used to mean
    /// the only trace was a raw line in the event log, gone as soon as it scrolled. Reporting
    /// every tag is what makes "what does this guild actually send?" answerable, and it is the
    /// question you have to answer before you can write a plugin for it.</para>
    /// </summary>
    public event Action<string, string, bool>? TagSeen;

    public void Handle(MipMessage m)
    {
        bool handled = true;
        switch (m.Tag)
        {
            case "FFF": HandleFFF(m.Data); break;
            case "BBE": HandleBBE(m.Data); break;
            case "AAC": _vars.Set("reboot", m.Data); break;
            case "AAF": _vars.Set("uptime", m.Data); break;
            case "BAE": _vars.Set("lag", m.Data); break;
            case "BAA": Notice?.Invoke(m.Data); break;
            case "BAB": HandleBAB(m.Data); break;
            case "CAA": HandleCAA(m.Data); break;
            case "BAH": case "HAA": case "BCA": case "DDD":
                (string Package, string Json)? packed = MipRoomFrames.Decode(m.Tag, m.Data);
                handled = packed is not null;
                if (packed is { } p) Package?.Invoke(p.Package, p.Json);
                break;
            default: handled = false; break;
        }
        TagSeen?.Invoke(m.Tag, m.Data, handled);
    }

    // FFF: FLAG~VALUE~FLAG~VALUE~... (single-tilde). Composite vitals.
    private void HandleFFF(string data)
    {
        string[] toks = data.Split('~');
        for (int i = 0; i + 1 < toks.Length; i += 2)
        {
            string flag = toks[i], val = toks[i + 1];
            if (flag.Length != 1) continue;
            switch (flag[0])
            {
                case 'A': _vars.Set("hp", val); break;
                case 'B': _vars.Set("hpmax", val); break;
                case 'C': _vars.Set("sp", val); break;
                case 'D': _vars.Set("spmax", val); break;
                case 'E': _vars.Set("gp1", val); break;
                case 'F': _vars.Set("gp1max", val); break;
                case 'G': _vars.Set("gp2", val); break;
                case 'H': _vars.Set("gp2max", val); break;
                // Both forms, because they are for different readers. The stripped one is what
                // you display. The RAW one is the only structure a gline-only guild gives you:
                // 3Scapes colours the labels and the values differently, so
                // "<yEmit> : <r16>  <gForm>: <cTime>(<r1550>)" carries field boundaries that
                // "Emit : 16  Form: Time(1550)" does not — and some guilds (the elemental one,
                // measured) send no BBE keys at all, so their glines are all a plugin has.
                case 'I': _vars.Set("gline1", ColorConv(val)); _vars.Set("gline1_raw", val); break;
                case 'J': _vars.Set("gline2", ColorConv(val)); _vars.Set("gline2_raw", val); break;
                case 'K':
                    if (val.Length > 0) _vars.Set("enemy_name", val);
                    else { _vars.Set("enemy_name", ""); _vars.Set("enemy_hp", ""); }
                    break;
                case 'L': _vars.Set("enemy_hp", val); break;
                case 'N': _vars.Set("round", val); break;
            }
        }
        VitalsUpdated?.Invoke();
    }

    // BBE: KEY^^VALUE^^KEY^^VALUE... (Viking map / vmip feed).
    //
    // Over-long values arrive split as KEY_<n>of<m> chunks (e.g. SHIPS_1of4). We buffer
    // the pieces and, once all m are in, stitch them back into the base KEY — the chunk
    // keys themselves are never stored, so the base key always holds the CURRENT whole
    // value and no stale chunks accumulate. (An older KEY_<n> format also exists in the
    // wild; those are ignored.) Faithful port of the reference ThreeS_MIP plugin.
    private static readonly Regex ChunkKey = new(@"^(.+)_(\d+)of(\d+)$", RegexOptions.CultureInvariant);
    private static readonly Regex OldChunkKey = new(@"_\d+$", RegexOptions.CultureInvariant);
    private readonly Dictionary<string, (int Total, string?[] Parts)> _chunks = new(StringComparer.Ordinal);

    private void HandleBBE(string data)
    {
        string[] t = data.Split("^^");
        for (int i = 0; i + 1 < t.Length; i += 2)
        {
            string key = t[i], val = t[i + 1];

            // A stray caret in the stream leaks into the next key: an extra '^' before the
            // separator makes "^^^THRALLS^^" split into a key literally named "^THRALLS". Seen
            // live — the shape audit reported THRALLS and ^THRALLS side by side with identical
            // shapes. Left alone it is worse than cosmetic: the two are different state keys, so
            // every caret-prefixed arrival updates a key nothing reads and leaves vmip_THRALLS
            // holding the previous value. No MIP key legitimately starts with one.
            key = key.TrimStart('^');

            if (key.Length == 0) continue;

            Match cm = ChunkKey.Match(key);
            if (cm.Success && int.TryParse(cm.Groups[2].Value, out int n)
                           && int.TryParse(cm.Groups[3].Value, out int m) && m > 0 && n >= 1 && n <= m)
            {
                string baseKey = cm.Groups[1].Value;
                // a new transmission (different chunk count, or part 1) restarts the buffer
                if (!_chunks.TryGetValue(baseKey, out (int Total, string?[] Parts) buf) || buf.Total != m || n == 1)
                    _chunks[baseKey] = buf = (m, new string?[m]);
                buf.Parts[n - 1] = val;

                bool complete = true;
                for (int j = 0; j < m; j++) if (buf.Parts[j] is null) { complete = false; break; }
                if (complete)
                {
                    _chunks.Remove(baseKey);
                    SetVikingKey(baseKey, string.Concat(buf.Parts));
                }
            }
            else if (OldChunkKey.IsMatch(key))
            {
                // stale old-format (KEY_n) chunk: ignore
            }
            else
            {
                SetVikingKey(key, val);
            }
        }
        VitalsUpdated?.Invoke();
    }

    private void SetVikingKey(string key, string val)
    {
        // freshness stamp for the live map: consumers compare vmaph_time to now
        if (key == "VMAPH" && _vars.Get("vmip_VMAPH") != val)
            _vars.Set("vmaph_time", DateTimeOffset.UtcNow.ToUnixTimeSeconds().ToString());
        _vars.Set("vmip_" + key, val);
        VikingData?.Invoke(key, val);
    }

    /// <summary>Prefix the tell text carries when the message is one YOU sent rather than one you
    /// received. Public because the cross-world relay filters on it: echoing your own outgoing
    /// tells into another world's pane is noise. Kept here, beside the one place that writes it,
    /// so the two cannot drift apart.</summary>
    public const string OutgoingTellPrefix = "To ";

    // BAB: marker~source~message
    private void HandleBAB(string data)
    {
        string[] p = data.Split('~', 3);
        if (p.Length < 3) return;
        string marker = p[0], source = p[1], msg = p[2];
        if (source is "0" or "") return;
        msg = UnwrapChatText(msg);
        Tell?.Invoke(marker == "x" ? $"{OutgoingTellPrefix}{source}: {msg}" : $"{source}: {msg}");
    }

    // CAA: command~channel~source~message
    private void HandleCAA(string data)
    {
        if (data.Contains("[PARTY] GOLD divvy called by") || data.Contains("[PARTY] All gold divvied")
            || data.Contains("[PARTY] coins called by") || data.Contains("[PARTY] Divvy of")) return;
        string[] p = data.Split('~', 4);
        if (p.Length < 4) return;
        string channel = p[1], msg = UnwrapChatText(p[3]);
        if (msg.Length == 0) return;
        if (IsPartyCoinNotice(channel, msg)) return;
        Channel?.Invoke(channel, msg);
    }

    /// <summary>
    /// A long tell reaches the chat feed already wrapped for an 80-column terminal: the server
    /// breaks the line and indents the continuation, and what arrives is the break as a run of
    /// eight or nine spaces in mid-sentence ("the traces of        my steps", capture of
    /// 25 Nov 2026). A pane wraps for itself, so the server's wrap is undone: a line break with
    /// its indent, or any run of three or more blanks, becomes one space. Two spaces are left
    /// alone - that is somebody's typing after a full stop, not a wrap.
    /// </summary>
    public static string UnwrapChatText(string text)
        => text.IndexOf("   ", StringComparison.Ordinal) < 0 && text.IndexOfAny(WrapChars) < 0
            ? text
            : Regex.Replace(text, @"[ \t]*[\r\n]+[ \t]*|[ \t]{3,}", " ").Trim();

    private static readonly char[] WrapChars = { '\r', '\n', '\t' };

    /// <summary>
    /// The party's coin bookkeeping ("Divvy of 2550 coins called by Elifas.") - one line per
    /// kill in a farming party, which buries the talk in a chat pane. Both chat feeds ask here,
    /// because the first filter only knew the MIP frame's "[PARTY] ..." spelling and the GMCP
    /// feed sends the same notice as channel "ptell" with a bare text (seen 1 Dec 2026).
    /// The notice has to START the line: a player who types "divvy of" on the party channel
    /// arrives as "Name: divvy of ...", and is talk.
    /// </summary>
    public static bool IsPartyCoinNotice(string channel, string text)
    {
        const string tag = "[PARTY]";
        string t = text.TrimStart();
        if (t.StartsWith(tag, StringComparison.OrdinalIgnoreCase)) t = t[tag.Length..].TrimStart();
        else if (!channel.Trim().Equals("ptell", StringComparison.OrdinalIgnoreCase)) return false;
        return t.StartsWith("Divvy of", StringComparison.Ordinal)
            || t.StartsWith("GOLD divvy called by", StringComparison.Ordinal)
            || t.StartsWith("All gold divvied", StringComparison.Ordinal)
            || t.StartsWith("coins called by", StringComparison.Ordinal);
    }

    // strip 3k gline colour tags like "<r", "<g", ">" and "red:" colour-words
    private static string ColorConv(string s)
    {
        s = Regex.Replace(s, "[<]([bcgrsvwy])", "");
        s = s.Replace(">", "");
        s = Regex.Replace(s, "gre[ya]y?:", "");
        s = s.Replace("red:", "").Replace("green:", "").Replace("blue:", "").Replace("yellow:", "");
        return s;
    }
}

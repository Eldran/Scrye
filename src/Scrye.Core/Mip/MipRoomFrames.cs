using System.Globalization;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;

namespace Scrye.Core.Mip;

/// <summary>
/// The frames 3Kingdoms describes a room and your XP with, decoded into the JSON a plugin
/// hears through <c>scrye.onGmcp</c> as the client's own <c>Mip.*</c> packages (plugin API 1.29):
/// <list type="bullet">
/// <item><c>Mip.Room</c>, from BAH <c>room_id~room_short</c>:
/// <c>{ "num": 29370, "name": "A Lonely Highway", "exits": { "e": 0, "w": 0 } }</c>. The shape of
/// GMCP's Room.Info without an area; every destination is 0, "there is a way and the server
/// does not say where", which is all MIP tells.</item>
/// <item><c>Mip.Thing</c>, from HAA <c>kind~key~name~actions</c>, one per thing in a room:
/// <c>{ "type": "monster", "key": "Knight", "name": "An Honorable Knight" }</c>. Only sent after
/// <c>3klient HAA on</c>; the handshake turns it off.</item>
/// <item><c>Mip.Exits</c>, from DDD <c>n~s~portal</c> or <c>n s e</c>: <c>{ "exits": { "n": 0 } }</c>.
/// Sent when a room is looked at, walking in included, and again on the heartbeat. Its use is
/// noticing a room that has no number, which sends no BAH at all; a dark room sends no exits.</item>
/// <item><c>Mip.XP</c>, from BCA <c>total~start~end~level</c>, where start and end are the XP the
/// level begins and ends at. The server rounds these, so they are not exact.</item>
/// </list>
/// <para>Format: https://3k.org/resources/mip-reference/. Fields are split at '~', and a '~' inside
/// one is sent as '^^'.</para>
/// </summary>
public static class MipRoomFrames
{
    private static readonly Regex Ansi = new(@"\x1b\[[0-9;]*[A-Za-z]", RegexOptions.CultureInvariant);
    // the LAST bracket on the line is the exit list: "Shop (closed) (n,s)"
    private static readonly Regex ExitList = new(@"^(.*?)\s*\(([^()]*)\)[\s.]*$", RegexOptions.CultureInvariant);
    private static readonly Regex ExitWord = new(@"^[A-Za-z][A-Za-z0-9_'-]*$", RegexOptions.CultureInvariant);

    /// <summary>The package a frame becomes, or null when it is not one of these or does not
    /// have the expected shape.</summary>
    public static (string Package, string Json)? Decode(string tag, string data)
    {
        data = Ansi.Replace(data, "");
        return tag switch { "BAH" => Room(data), "HAA" => Thing(data), "DDD" => Exits(data), "BCA" => Xp(data), _ => null };
    }

    private static string Field(string s) => s.Replace("^^", "~").Trim();

    private static (string, string)? Exits(string data)
    {
        var exits = new JsonObject();
        // some areas send every exit in one field, a space between; 3Scapes ends with the room number
        foreach (string w in data.Split(new[] { '~', ' ' }, StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries))
            if (ExitWord.IsMatch(w)) exits[w.ToLowerInvariant()] = 0;
        return ("Mip.Exits", new JsonObject { ["exits"] = exits }.ToJsonString());
    }

    private static (string, string)? Room(string data)
    {
        string[] p = data.Split('~', 2);
        if (p.Length < 2 || !long.TryParse(p[0].Trim(), NumberStyles.None, CultureInfo.InvariantCulture, out long num))
            return null;
        string name = Field(p[1]);
        var exits = new JsonObject();
        Match m = ExitList.Match(name);
        if (m.Success)
        {
            string[] words = m.Groups[2].Value.Split(',', StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries);
            // a bracket holding anything but exit words is part of the name
            if (Array.TrueForAll(words, w => ExitWord.IsMatch(w)))
            {
                name = m.Groups[1].Value;
                foreach (string w in words)
                    if (!w.Equals("none", StringComparison.OrdinalIgnoreCase)) exits[w.ToLowerInvariant()] = 0;
            }
        }
        return ("Mip.Room", new JsonObject { ["num"] = num, ["name"] = name, ["exits"] = exits }.ToJsonString());
    }

    private static (string, string)? Thing(string data)
    {
        string[] p = data.Split('~', 4);
        if (p.Length < 3) return null;
        string? type = p[0].Trim() switch { "npc" => "monster", "player" => "player", "item" => "item", _ => null };
        string key = Field(p[1]), name = Field(p[2]);
        if (type is null || (key.Length == 0 && name.Length == 0)) return null;
        return ("Mip.Thing", JsonSerializer.Serialize(new { type, key, name = name.Length > 0 ? name : key }));
    }

    private static (string, string)? Xp(string data)
    {
        string[] p = data.Split('~');
        if (p.Length < 4) return null;
        var n = new double[4];
        for (int i = 0; i < 4; i++)
            if (!double.TryParse(p[i].Trim(), NumberStyles.Float, CultureInfo.InvariantCulture, out n[i]) || !double.IsFinite(n[i]))
                return null;
        return ("Mip.XP", JsonSerializer.Serialize(new { xp = n[0], start = n[1], next = n[2], level = n[3] }));
    }
}

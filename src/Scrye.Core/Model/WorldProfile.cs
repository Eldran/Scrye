using System.Text;

namespace Scrye.Core.Model;

/// <summary>
/// Serializable per-world configuration. Deliberately separate from the live
/// <c>MudSession</c>: this is data, the session is behaviour. Persisted as
/// JSON/TOML. (Will become a layer in the Global->MUD->Account->Character
/// cascade — see the profile-model doc.)
/// </summary>
public sealed class WorldProfile
{
    public string Name { get; set; } = "New World";
    /// <summary>What saved data is filed under when that is not <see cref="Name"/>: two
    /// characters can share a name on two MUDs. Null for anything but a character's profile.</summary>
    public string? DataName { get; set; }
    /// <summary>The folder or file name for anything kept for this world on disk.</summary>
    public string StorageName => string.IsNullOrWhiteSpace(DataName) ? Name : DataName;
    public string Host { get; set; } = "";
    public int Port { get; set; } = 23;

    public bool UseTls { get; set; } = false;
    /// <summary>Accept self-signed / otherwise-invalid TLS certificates (common on MUDs).</summary>
    public bool AcceptInvalidCertificates { get; set; } = false;

    /// <summary>Character encoding of the stream. Common MUD choices: UTF-8, Latin-1, CP437.</summary>
    public string EncodingName { get; set; } = "utf-8";

    /// <summary>Terminal size reported via NAWS (until the UI supplies the live size).</summary>
    public int TerminalColumns { get; set; } = 120;
    public int TerminalRows { get; set; } = 40;

    /// <summary>Auto-login: sent in reply to a name/login prompt after connect.
    /// Resolved from the profile cascade (typically the Account layer). Empty = off.</summary>
    public string Username { get; set; } = "";

    /// <summary>Auto-login password, injected at runtime from the OS credential store
    /// via the layer's PasswordRef. NEVER serialized — this type is runtime data.</summary>
    public string Password { get; set; } = "";

    /// <summary>Connect again by itself when the connection drops (and then log in again, when
    /// auto-login is set up). Off leaves the tab down until Reconnect is pressed.</summary>
    public bool AutoReconnect { get; set; } = true;

    /// <summary>Accept MXP (telnet option 91: clickable links + inline markup) when the
    /// server offers it. Harmless when the server doesn't — negotiation-gated.</summary>
    public bool EnableMxp { get; set; } = true;

    /// <summary>What to answer every telnet TTYPE request with, instead of the normal
    /// client-name / terminal / MTTS cycle. Empty = the cycle. Some MUDs choose what to send
    /// (MXP, colour depth) by the client name they recognise; "MUSHclient" is the usual key.</summary>
    public string TerminalType { get; set; } = "";

    /// <summary>Consume in-band MSP lines (<c>!!SOUND(…)</c>/<c>!!MUSIC(…)</c>) and play them.
    /// Harmless when the server never sends them.</summary>
    public bool EnableMsp { get; set; } = true;

    /// <summary>Accept GMCP (telnet option 201: out-of-band JSON — vitals, room, combat, chat)
    /// and subscribe to it when the server offers it. On by default and harmless when the server
    /// does not speak it, since nothing happens until the option is negotiated.
    ///
    /// <para>Worth being able to turn OFF on 3Scapes specifically: GMCP and MIP carry much the
    /// same data, and having a switch is what makes it possible to tell which one a HUD or a
    /// plugin is actually being driven by.</para></summary>
    public bool EnableGmcp { get; set; } = true;

    /// <summary>Enable the 3Kingdoms/3Scapes in-band MIP protocol (handshake + frame parsing).</summary>
    public bool EnableMip { get; set; } = false;
    /// <summary>5-digit MIP client id (generated on first connect if empty; persisted with the profile).</summary>
    public string MipClientId { get; set; } = "";

    /// <summary>Start a transcript automatically when this world connects, without having to
    /// remember ".log". Off unless asked for. Resolved through the cascade like any other
    /// setting, so putting it on a Character layer is what makes it per-character — which is
    /// also what makes the file name meaningful, since the log is named after the character.</summary>
    public bool AutoLog { get; set; } = false;

    /// <summary>Format for the automatic transcript: "text" (default) or "html", the latter
    /// keeping the MUD's colours. Anything unrecognised reads as text.</summary>
    public string AutoLogFormat { get; set; } = "text";

    /// <summary>
    /// Which of this world's chat channels are relayed into whatever world tab is in FRONT, so a
    /// tell to a character on another MUD is not missed while you are playing elsewhere. A
    /// comma-separated list of channel names as <c>ChannelMessage</c> reports them —
    /// <c>"Tell"</c> for direct messages, otherwise the MUD's own channel name.
    ///
    /// <para><c>"*"</c> relays every channel; empty relays nothing. The default relays tells
    /// only: channel chatter from a MUD you are not looking at is noise, but a tell is the one
    /// thing worth interrupting you.</para>
    ///
    /// <para>This is a property of the SOURCE world — "what may this world interrupt me with" —
    /// which is why it resolves through the cascade like any other setting rather than being one
    /// app-wide switch. Set it once on the Global layer for a default across every world.</para>
    /// </summary>
    public string RelayChannels { get; set; } = "Tell";

    /// <summary>True when <paramref name="channel"/> is one this world may relay. Case-insensitive,
    /// tolerant of spaces around the commas, and never true for a blank channel name.</summary>
    public bool ShouldRelay(string? channel)
    {
        if (string.IsNullOrWhiteSpace(channel)) return false;
        if (string.IsNullOrWhiteSpace(RelayChannels)) return false;

        string wanted = channel.Trim();
        foreach (string raw in RelayChannels.Split(','))
        {
            string entry = raw.Trim();
            if (entry.Length == 0) continue;
            if (entry == "*") return true;
            if (string.Equals(entry, wanted, StringComparison.OrdinalIgnoreCase)) return true;
        }
        return false;
    }

    public Encoding ResolveEncoding()
    {
        try { return Encoding.GetEncoding(EncodingName); }
        catch { return Encoding.UTF8; }
    }
}

using Scrye.Core.Text;

namespace Scrye.Core.Session;

/// <summary>
/// Knows which typed text was an answer to a password prompt, so that it is left out when a
/// tab's history is written to disk (<see cref="SessionHistory"/>). Two signs, either is enough:
/// the server has taken over echo (telnet WILL ECHO - how a MUD hides what you type), or the
/// last line it sent reads like a password prompt.
///
/// <para>Thread-safe: the prompt side is fed from the session loop, the typed side from the UI
/// thread or a companion device.</para>
/// </summary>
public sealed class SecretInput
{
    private readonly object _gate = new();
    private readonly HashSet<string> _commands = new(StringComparer.Ordinal);
    private readonly HashSet<Line> _lines = new(ReferenceEqualityComparer.Instance);
    private bool _serverEcho, _promptAsked;

    /// <summary>The server is waiting for something that must not be kept.</summary>
    public bool Expected { get { lock (_gate) return _serverEcho || _promptAsked; } }

    public void ServerEcho(bool on) { lock (_gate) _serverEcho = on; }

    /// <summary>A connection opened or closed: whatever was being asked no longer is.</summary>
    public void Reset() { lock (_gate) { _serverEcho = false; _promptAsked = false; } }

    /// <summary>A line arrived. Blank lines (the break some servers send behind a prompt) and
    /// the client's own "* ..." notices leave a standing prompt standing.</summary>
    public void Observe(string text)
    {
        if (string.IsNullOrWhiteSpace(text) || text.StartsWith("* ", StringComparison.Ordinal)) return;
        lock (_gate) _promptAsked = AutoLogin.IsPasswordPrompt(text);
    }

    /// <summary>A command was submitted; <paramref name="echo"/> is its local echo. Text typed
    /// again when nothing secret is asked is an ordinary command after all.
    /// <paramref name="secret"/>: it is known to be one from elsewhere - a password typed in
    /// another world and broadcast to this one.</summary>
    public void Typed(string command, Line echo, bool secret = false)
    {
        if (command.Length == 0) return;
        lock (_gate)
        {
            if (secret || _serverEcho || _promptAsked) { _commands.Add(command); _lines.Add(echo); }
            else _commands.Remove(command);
        }
    }

    public bool IsSecret(string command) { lock (_gate) return _commands.Contains(command); }
    public bool IsSecret(Line line) { lock (_gate) return _lines.Contains(line); }
}

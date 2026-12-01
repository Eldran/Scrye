using System.Text.RegularExpressions;

namespace Scrye.Core.Session;

/// <summary>
/// Some MUDs stop at a "press Enter" line between the connect banner and the login prompt.
/// 3Scapes prints <c>&lt;Entering 3Scapes.  Enter your character name or press enter to
/// continue&gt;</c> and waits there (the line as Joakim pasted it, 1 Dec 2026). Every connect
/// began with the user pressing Enter at it by hand. This answers it for them - once per
/// connection, and only while the connection is still at its front door:
/// <list type="bullet">
/// <item>the line has to SAY that Enter carries on: either it is nothing but the press-Enter
/// phrase, or it holds the words "press enter to continue". "Enter your name, or press return
/// for a new character:" asks a question, and an empty answer to it is a choice nobody made;</item>
/// <item>it closes for good at the first thing the user sends, at the first login reply, and
/// after <see cref="MaxLines"/> non-empty lines - a pager's "press return" an hour into play
/// is not this.</item>
/// </list>
/// Pure, like <see cref="AutoLogin"/>: the session feeds it lines and sends the Enter itself.
/// </summary>
public sealed class ConnectGate
{
    /// <summary>Non-empty lines examined before giving up.</summary>
    public const int MaxLines = 60;

    private static readonly Regex PressEnter = new(
        @"^\W*(please\s+)?(press|hit|push)\s+(the\s+)?[\[<(]?(enter|return)[\]>)]?(\s+key)?"
        + @"(\s+to\s+(continue|begin|start|proceed|connect|enter|play|log\s?in))?\W*$",
        RegexOptions.IgnoreCase | RegexOptions.Compiled);

    // "...or press enter to continue" inside a longer line: the line itself says what Enter does
    private static readonly Regex EnterContinues = new(
        @"\b(press|hit|push)\s+(the\s+)?[\[<(]?(enter|return)[\]>)]?(\s+key)?\s+to\s+continue\b",
        RegexOptions.IgnoreCase | RegexOptions.Compiled);

    /// <summary>Is this line a MUD waiting for Enter?</summary>
    public static bool IsPressEnterPrompt(string text)
    {
        string t = text.Trim();
        if (t.Length == 0 || t.Length > 120) return false;
        if (EnterContinues.IsMatch(t)) return true;
        return t.Length <= 60
            && (t.Equals("<ENTERING>", StringComparison.OrdinalIgnoreCase) || PressEnter.IsMatch(t));
    }

    private int _fed;

    /// <summary>True once it has answered, been closed, or given up.</summary>
    public bool Done { get; private set; }

    /// <summary>The user or the login has spoken: the front door is behind us.</summary>
    public void Close() => Done = true;

    /// <summary>Examine one incoming line; true when the session should send an Enter now.</summary>
    public bool Feed(string text)
    {
        if (Done) return false;
        if (text.Trim().Length == 0) return false;
        if (IsPressEnterPrompt(text)) { Done = true; return true; }
        if (++_fed >= MaxLines) Done = true;
        return false;
    }
}

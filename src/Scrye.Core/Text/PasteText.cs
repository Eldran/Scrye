namespace Scrye.Core.Text;

/// <summary>
/// What a paste into the command line is made of. A single-line box takes one line; a note for
/// a board is twenty. This turns clipboard text into the lines to send: any of the three line
/// endings splits, a blank line INSIDE the text is kept (it is a paragraph break in the note),
/// and blank lines at the very end are dropped - a block copied from an editor nearly always
/// ends in a line break nobody meant to send.
/// </summary>
public static class PasteText
{
    public static IReadOnlyList<string> Lines(string? clipboard)
    {
        if (string.IsNullOrEmpty(clipboard)) return Array.Empty<string>();
        var lines = new List<string>(
            clipboard.Replace("\r\n", "\n").Replace('\r', '\n').Split('\n'));
        while (lines.Count > 0 && lines[^1].Trim().Length == 0) lines.RemoveAt(lines.Count - 1);
        return lines;
    }
}

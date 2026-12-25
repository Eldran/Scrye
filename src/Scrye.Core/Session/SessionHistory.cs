using System.Text.Json;
using System.Text.Json.Serialization;
using Scrye.Core.Plugins;
using Scrye.Core.Text;

namespace Scrye.Core.Session;

/// <summary>
/// The tail of a tab - the commands typed and the last lines of output - kept on disk so that
/// closing the tab or Scrye does not lose it. One file per character:
/// <c>&lt;root&gt;/&lt;host&gt;/&lt;character&gt;.json</c>. The host is part of the path because
/// the same character name on two MUDs is two different scrollbacks.
///
/// <para>Text and colours are kept. MXP links are not: a link is a command the server offered
/// at that moment (web addresses are found in the text again, so those stay clickable).</para>
///
/// <para>Nothing here throws on IO: losing the tail must never break a session.</para>
/// </summary>
public static class SessionHistory
{
    /// <summary>Output lines kept.</summary>
    public const int MaxLines = 1000;

    public sealed record Saved(IReadOnlyList<string> Commands, IReadOnlyList<Line> Lines, DateTimeOffset SavedUtc);

    private sealed class FileDto
    {
        [JsonPropertyName("saved")] public long Saved { get; set; }
        [JsonPropertyName("commands")] public List<string> Commands { get; set; } = new();
        [JsonPropertyName("lines")] public List<LineDto> Lines { get; set; } = new();
    }

    private sealed class LineDto
    {
        [JsonPropertyName("t")] public long Time { get; set; }
        [JsonPropertyName("p")] public bool Prompt { get; set; }
        [JsonPropertyName("r")] public List<RunDto> Runs { get; set; } = new();
    }

    private sealed class RunDto
    {
        [JsonPropertyName("t")] public string Text { get; set; } = "";
        [JsonPropertyName("f")] public string? Fore { get; set; }   // null = the default colour
        [JsonPropertyName("b")] public string? Back { get; set; }
        [JsonPropertyName("s")] public int Flags { get; set; }
    }

    private static readonly JsonSerializerOptions Options = new()
    {
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingDefault,
    };

    public static string PathFor(string root, string host, string character) =>
        Path.Combine(root, PluginDataStore.Sanitize(host.ToLowerInvariant()), PluginDataStore.Sanitize(character) + ".json");

    /// <summary>Write the newest <see cref="MaxLines"/> lines and all the commands, leaving out
    /// what <paramref name="secrets"/> knows to be a password, the profile's own
    /// <paramref name="password"/>, and the lines in <paramref name="skip"/> (the client's own
    /// "end of saved output" marker). Returns false when the file could not be written.</summary>
    public static bool Save(string path, IReadOnlyList<string> commands, ScrollbackBuffer output,
        SecretInput secrets, string? password, DateTimeOffset now, Line? skip = null)
    {
        try
        {
            bool Secret(string c) => secrets.IsSecret(c) || (!string.IsNullOrEmpty(password) && c == password);

            var dto = new FileDto { Saved = now.ToUnixTimeMilliseconds() };
            foreach (string c in commands)
                if (!Secret(c)) dto.Commands.Add(c);

            string? passwordEcho = string.IsNullOrEmpty(password) ? null : "> " + password;
            for (int i = output.Count - 1; i >= 0 && dto.Lines.Count < MaxLines; i--)
            {
                Line line = output[i];
                if (ReferenceEquals(line, skip) || secrets.IsSecret(line)) continue;
                if (passwordEcho is not null && line.PlainText == passwordEcho) continue;
                dto.Lines.Add(ToDto(line));
            }
            dto.Lines.Reverse();

            Directory.CreateDirectory(Path.GetDirectoryName(path)!);
            string tmp = path + ".tmp";      // swapped in, so a crash mid-write keeps the old file
            File.WriteAllText(tmp, JsonSerializer.Serialize(dto, Options));
            File.Move(tmp, path, overwrite: true);
            return true;
        }
        catch { return false; }
    }

    /// <summary>What was saved, or null: no file, or one that cannot be read.</summary>
    public static Saved? Load(string path)
    {
        try
        {
            if (!File.Exists(path)) return null;
            FileDto? dto = JsonSerializer.Deserialize<FileDto>(File.ReadAllText(path), Options);
            if (dto is null) return null;
            var lines = new List<Line>(dto.Lines.Count);
            foreach (LineDto l in dto.Lines) lines.Add(FromDto(l));
            return new Saved(dto.Commands, lines, DateTimeOffset.FromUnixTimeMilliseconds(dto.Saved));
        }
        catch { return null; }
    }

    /// <summary>Forget what is saved. True when no file is left behind.</summary>
    public static bool Delete(string path)
    {
        try { if (File.Exists(path)) File.Delete(path); return true; }
        catch { return false; }
    }

    private static LineDto ToDto(Line line)
    {
        var d = new LineDto { Time = line.ReceivedUtc.ToUnixTimeMilliseconds(), Prompt = line.IsPrompt };
        foreach (StyledRun r in line.Runs)
            d.Runs.Add(new RunDto
            {
                Text = r.Text,
                Fore = r.Fore == Rgb.DefaultFore ? null : r.Fore.ToHex(),
                Back = r.Back == Rgb.DefaultBack ? null : r.Back.ToHex(),
                Flags = (int)r.Flags,
            });
        return d;
    }

    private static Line FromDto(LineDto d)
    {
        var runs = new List<StyledRun>(d.Runs.Count);
        foreach (RunDto r in d.Runs)
            runs.Add(new StyledRun(r.Text,
                Rgb.TryParseHex(r.Fore, out Rgb f) ? f : Rgb.DefaultFore,
                Rgb.TryParseHex(r.Back, out Rgb b) ? b : Rgb.DefaultBack,
                (RunFlags)r.Flags));
        return new Line(runs, d.Prompt, DateTimeOffset.FromUnixTimeMilliseconds(d.Time));
    }
}

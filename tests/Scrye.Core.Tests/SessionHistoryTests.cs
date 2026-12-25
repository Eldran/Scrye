using Scrye.Core.Session;
using Scrye.Core.Text;
using Xunit;

namespace Scrye.Core.Tests;

/// <summary>The commands and output kept across closing a tab - and the passwords that are not.</summary>
public sealed class SessionHistoryTests : IDisposable
{
    private readonly string _dir = Path.Combine(Path.GetTempPath(), "scrye-hist-" + Guid.NewGuid().ToString("N"));
    private readonly DateTimeOffset _now = DateTimeOffset.FromUnixTimeMilliseconds(1_798_000_000_000);
    private string File1 => SessionHistory.PathFor(_dir, "3scapes.org", "Keyser");

    public void Dispose() { try { Directory.Delete(_dir, true); } catch { } }

    private static ScrollbackBuffer Buffer(params Line[] lines)
    {
        var b = new ScrollbackBuffer();
        b.AddRange(lines);
        return b;
    }

    [Fact]
    public void CommandsTextColoursAndTimesComeBack()
    {
        var red = new Rgb(1, 2, 3);
        var line = new Line(new[]
        {
            new StyledRun("a ", Rgb.DefaultFore, Rgb.DefaultBack, RunFlags.None),
            new StyledRun("wolf", red, new Rgb(9, 8, 7), RunFlags.Bold | RunFlags.Underline),
        }, isPrompt: true, _now);
        Assert.True(SessionHistory.Save(File1, new[] { "look", "north" }, Buffer(line), new SecretInput(), null, _now));

        SessionHistory.Saved s = SessionHistory.Load(File1)!;
        Assert.Equal(new[] { "look", "north" }, s.Commands);
        Assert.Equal(_now, s.SavedUtc);
        Line back = Assert.Single(s.Lines);
        Assert.Equal(line.Runs, back.Runs);
        Assert.True(back.IsPrompt);
        Assert.Equal(_now, back.ReceivedUtc);
    }

    [Fact]
    public void OnlyTheNewestLinesAreKeptInOrder()
    {
        var lines = Enumerable.Range(0, SessionHistory.MaxLines + 5).Select(i => Line.FromText("l" + i)).ToArray();
        SessionHistory.Save(File1, Array.Empty<string>(), Buffer(lines), new SecretInput(), null, _now);
        SessionHistory.Saved s = SessionHistory.Load(File1)!;
        Assert.Equal(SessionHistory.MaxLines, s.Lines.Count);
        Assert.Equal("l5", s.Lines[0].PlainText);
        Assert.Equal("l" + (SessionHistory.MaxLines + 4), s.Lines[^1].PlainText);
    }

    [Theory]
    [InlineData(true)]    // telnet echo taken over
    [InlineData(false)]   // only the wording of the prompt
    public void ATypedPasswordNeverReachesTheFile(bool byEcho)
    {
        var secrets = new SecretInput();
        if (byEcho) secrets.ServerEcho(true);
        else { secrets.Observe("Password: "); secrets.Observe(""); secrets.Observe("* a client notice"); }
        Line echo = Line.FromText("> hunter2");
        secrets.Typed("hunter2", echo);
        secrets.ServerEcho(false);
        secrets.Observe("Welcome back!");
        Line look = Line.FromText("> look");
        secrets.Typed("look", look);

        SessionHistory.Save(File1, new[] { "hunter2", "look" }, Buffer(echo, look), secrets, null, _now);
        Assert.DoesNotContain("hunter2", File.ReadAllText(File1));
        Assert.Equal(new[] { "look" }, SessionHistory.Load(File1)!.Commands);
        Assert.Equal("> look", Assert.Single(SessionHistory.Load(File1)!.Lines).PlainText);
    }

    [Fact]
    public void TheProfilesPasswordIsLeftOutWhereverItWasTyped()
    {
        SessionHistory.Save(File1, new[] { "hunter2" }, Buffer(Line.FromText("> hunter2")), new SecretInput(), "hunter2", _now);
        Assert.DoesNotContain("hunter2", File.ReadAllText(File1));
    }

    [Fact]
    public void ACommandTypedAgainOutsideAPromptIsOrdinary()
    {
        var secrets = new SecretInput();
        secrets.Observe("Bob: what is the password?");
        secrets.Typed("north", Line.FromText("> north"));
        Assert.True(secrets.IsSecret("north"));
        secrets.Observe("A forest.");
        secrets.Typed("north", Line.FromText("> north"));
        Assert.False(secrets.IsSecret("north"));
    }

    [Fact]
    public void APasswordBroadcastFromAnotherWorldIsSecretHere()
    {
        var secrets = new SecretInput();
        secrets.Typed("hunter2", Line.FromText("» hunter2"), secret: true);
        Assert.True(secrets.IsSecret("hunter2"));
    }

    [Fact]
    public void ResetForgetsAStandingPrompt()
    {
        var secrets = new SecretInput();
        secrets.ServerEcho(true);
        secrets.Observe("Password:");
        secrets.Reset();
        Assert.False(secrets.Expected);
    }

    [Fact]
    public void TheMarkerIsNotSavedSoItDoesNotPileUp()
    {
        Line marker = Line.FromText("---- end ----");
        SessionHistory.Save(File1, Array.Empty<string>(), Buffer(Line.FromText("a"), marker, Line.FromText("b")),
            new SecretInput(), null, _now, marker);
        Assert.Equal(new[] { "a", "b" }, SessionHistory.Load(File1)!.Lines.Select(l => l.PlainText));
    }

    [Fact]
    public void ACorruptOrMissingFileIsNoHistory()
    {
        Assert.Null(SessionHistory.Load(File1));
        Directory.CreateDirectory(Path.GetDirectoryName(File1)!);
        File.WriteAllText(File1, "{ not json");
        Assert.Null(SessionHistory.Load(File1));
        Assert.True(SessionHistory.Delete(File1));
        Assert.False(File.Exists(File1));
    }

    [Fact]
    public void TheSameNameOnTwoMudsIsTwoFiles() =>
        Assert.NotEqual(File1, SessionHistory.PathFor(_dir, "3k.org", "Keyser"));
}

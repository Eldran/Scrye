using System.Reflection;
using System.Text;
using System.Threading.Channels;
using Scrye.Core.Model;
using Scrye.Core.Session;
using Scrye.Core.Text;
using Xunit;

namespace Scrye.Core.Tests;

public class ConnectGateTests
{
    [Theory]
    [InlineData("<Entering 3Scapes.  Enter your character name or press enter to continue>")]   // the real one
    [InlineData("--More-- (hit return to continue)")]
    [InlineData("<ENTERING>")]
    [InlineData("  <entering>  ")]
    [InlineData("Press ENTER to continue")]
    [InlineData("[Press Return]")]
    [InlineData("Hit return to continue...")]
    [InlineData("Please press the [ENTER] key to begin.")]
    public void A_line_that_is_only_a_wait_for_Enter_is_one(string line)
        => Assert.True(ConnectGate.IsPressEnterPrompt(line));

    [Theory]
    [InlineData("")]
    [InlineData("Enter your name, or press return for a new character:")]   // a question
    [InlineData("What is your name:")]
    [InlineData("Press enter after each line of your description, and ** to finish.")]
    [InlineData("You press the button and enter the vault.")]
    [InlineData("<ENTERING> the realm of 3Scapes")]
    [InlineData("Enter your character name or press enter for a guest:")]
    public void A_line_that_says_more_is_not(string line)
        => Assert.False(ConnectGate.IsPressEnterPrompt(line));

    [Fact]
    public void It_answers_once_and_never_again()
    {
        var g = new ConnectGate();
        Assert.False(g.Feed("Welcome to 3Scapes"));
        Assert.False(g.Feed(""));
        Assert.True(g.Feed("<ENTERING>"));
        Assert.True(g.Done);
        Assert.False(g.Feed("<ENTERING>"));
    }

    [Fact]
    public void It_is_shut_by_the_user_and_by_a_long_banner()
    {
        var typed = new ConnectGate();
        typed.Close();
        Assert.False(typed.Feed("<ENTERING>"));

        var late = new ConnectGate();
        for (int i = 0; i < ConnectGate.MaxLines; i++) Assert.False(late.Feed("banner line " + i));
        Assert.False(late.Feed("Press return to continue"));   // a pager, an hour into play
    }

    // ---- in the session ------------------------------------------------------

    private static List<string> Wire(MudSession s)
    {
        var mailbox = (Channel<SessionMessage>)typeof(MudSession)
            .GetField("_mailbox", BindingFlags.NonPublic | BindingFlags.Instance)!.GetValue(s)!;
        var sent = new List<string>();
        while (mailbox.Reader.TryRead(out SessionMessage? msg))
            if (msg is SessionMessage.SendBytes b) sent.Add(Encoding.UTF8.GetString(b.Bytes));
        return sent;
    }

    private static void Arrives(MudSession s, string text) =>
        typeof(MudSession).GetMethod("OnLineCompleted", BindingFlags.NonPublic | BindingFlags.Instance)!
            .Invoke(s, new object[] { Line.FromText(text) });

    private static MudSession AtTheDoor()
    {
        var s = new MudSession(new WorldProfile { Host = "localhost", Port = 1 });
        typeof(MudSession).GetField("_frontDoor", BindingFlags.NonPublic | BindingFlags.Instance)!
            .SetValue(s, new ConnectGate());
        return s;
    }

    [Fact]
    public void The_session_presses_Enter_at_the_door_once()
    {
        MudSession s = AtTheDoor();
        Arrives(s, "Welcome to 3Scapes");
        Assert.Empty(Wire(s));
        Arrives(s, "<ENTERING>");
        Assert.Equal(new[] { "\r\n" }, Wire(s));
        Arrives(s, "<ENTERING>");
        Assert.Empty(Wire(s));
    }

    [Fact]
    public void The_3Scapes_door_is_answered_from_the_bytes_on_the_wire()
    {
        // The whole way in: the Pueblo greeting, then the door (as pasted, 1 Dec 2026) with no
        // line break after it - a tag-shaped line the parser has to keep as text, and a hanging prompt the
        // idle flush has to hand over before the gate ever sees it.
        MudSession s = AtTheDoor();
        typeof(MudSession).GetMethod("ProcessTelnetChunk", BindingFlags.NonPublic | BindingFlags.Instance)!
            .Invoke(s, new object[] { Encoding.ASCII.GetBytes("This world is Pueblo 1.10 enhanced.\r\n<Entering 3Scapes.  Enter your character name or press enter to continue>") });
        Assert.Empty(Wire(s));                                   // still hanging: no line yet
        var ansi = (AnsiParser)typeof(MudSession)
            .GetField("_ansi", BindingFlags.NonPublic | BindingFlags.Instance)!.GetValue(s)!;
        Assert.True(ansi.TryFlushIdlePrompt());
        Assert.Equal(new[] { "\r\n" }, Wire(s));
    }

    [Fact]
    public void Once_the_user_has_typed_the_Enter_is_theirs()
    {
        MudSession s = AtTheDoor();
        typeof(MudSession).GetMethod("HandleInput", BindingFlags.NonPublic | BindingFlags.Instance)!
            .Invoke(s, new object[] { "look", true, IdleSource.Keyboard });
        Arrives(s, "Press return to continue");
        Assert.Empty(Wire(s));
    }
}

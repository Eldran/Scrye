using System.Net;
using System.Net.Sockets;
using System.Text;
using Scrye.Core.Model;
using Scrye.Core.Session;
using Scrye.Core.Text;
using Xunit;

namespace Scrye.Core.Tests;

/// <summary>
/// A prompt sent with neither a newline nor GA/EOR reached triggers, onPrompt and auto-login
/// only when more text arrived. The idle flush (1.10.7) shows it after a quiet spell - only
/// when it looks like a prompt, and without changing the lines that come after it.
/// </summary>
public class IdleFlushTests
{
    private static (AnsiParser p, List<Line> lines) Parser()
    {
        var p = new AnsiParser();
        var lines = new List<Line>();
        p.LineCompleted += lines.Add;
        return (p, lines);
    }

    [Fact]
    public void A_waiting_prompt_is_emitted_and_the_newline_after_it_adds_no_blank_line()
    {
        (AnsiParser p, List<Line> lines) = Parser();
        p.Feed("> ");
        Assert.True(p.TryFlushIdlePrompt());
        p.Feed("\r\nYou see a room.\r\n");

        Assert.Equal(new[] { "> ", "You see a room." }, lines.Select(l => l.PlainText));
        Assert.True(lines[0].IsPrompt);
        Assert.False(lines[1].IsPrompt);
    }

    [Fact]
    public void Colour_codes_before_the_newline_do_not_bring_the_blank_line_back()
    {
        (AnsiParser p, List<Line> lines) = Parser();
        p.Feed("\x1b[32mWhat is your name:\x1b[0m ");
        Assert.True(p.TryFlushIdlePrompt());
        p.Feed("\x1b[0m\nWelcome.\n");

        Assert.Equal(new[] { "What is your name: ", "Welcome." }, lines.Select(l => l.PlainText));
    }

    [Fact]
    public void Only_one_newline_is_swallowed()
    {
        (AnsiParser p, List<Line> lines) = Parser();
        p.Feed("> ");
        p.TryFlushIdlePrompt();
        p.Feed("\n\nafter a blank\n");

        Assert.Equal(new[] { "> ", "", "after a blank" }, lines.Select(l => l.PlainText));
    }

    [Fact]
    public void Text_that_does_not_look_like_a_prompt_is_never_cut()
    {
        (AnsiParser p, List<Line> lines) = Parser();
        p.Feed("You think about it");
        Assert.False(p.TryFlushIdlePrompt());
        p.Feed(" for a while.\n");

        Assert.Equal(new[] { "You think about it for a while." }, lines.Select(l => l.PlainText));
    }

    [Fact]
    public void Nothing_is_flushed_in_the_middle_of_an_escape_sequence()
    {
        (AnsiParser p, List<Line> lines) = Parser();
        p.Feed("> \x1b[3");
        Assert.False(p.TryFlushIdlePrompt());
        p.Feed("1mred\n");
        Assert.Single(lines);
    }

    [Fact]
    public void A_line_that_carries_on_after_the_flush_starts_a_new_line()
    {
        (AnsiParser p, List<Line> lines) = Parser();
        p.Feed("HP: 100 >");
        p.TryFlushIdlePrompt();
        p.Feed("You hit the rat.\n");
        Assert.Equal(new[] { "HP: 100 >", "You hit the rat." }, lines.Select(l => l.PlainText));
    }

    // ---- a prompt the next text ran into (after 1.11.2) ----------------------------------------
    // Verbatim from a 3Scapes log of 13 Dec 2026: the pet a step behind its owner, its line
    // arriving before the prompt in front of it had been quiet for the idle window.

    private static (AnsiParser p, List<Line> lines) Splitting()
    {
        (AnsiParser p, List<Line> lines) = Parser();
        p.SplitBarePrompt = true;
        return (p, lines);
    }

    [Fact]
    public void Text_that_runs_into_a_waiting_bare_prompt_leaves_the_prompt_its_own_line()
    {
        (AnsiParser p, List<Line> lines) = Splitting();
        p.Feed("> Erm arrives, following Akida.\r\n");

        Assert.Equal(new[] { "> ", "Erm arrives, following Akida." }, lines.Select(l => l.PlainText));
        Assert.True(lines[0].IsPrompt);
        Assert.False(lines[1].IsPrompt);
    }

    [Fact]
    public void It_is_the_same_two_lines_the_idle_flush_gives_when_it_wins_the_race()
    {
        (AnsiParser a, List<Line> ran) = Splitting();
        a.Feed("> ");
        a.Feed("Erm arrives, following Akida.\r\n");

        (AnsiParser b, List<Line> flushed) = Splitting();
        b.Feed("> ");
        b.TryFlushIdlePrompt();
        b.Feed("Erm arrives, following Akida.\r\n");

        Assert.Equal(flushed.Select(l => (l.PlainText, l.IsPrompt)), ran.Select(l => (l.PlainText, l.IsPrompt)));
    }

    [Fact]
    public void Two_prompts_and_then_text_are_two_prompts()
    {
        (AnsiParser p, List<Line> lines) = Splitting();
        p.Feed("> > There is no mutant here.\n");

        Assert.Equal(new[] { "> ", "> ", "There is no mutant here." }, lines.Select(l => l.PlainText));
        Assert.Equal(new[] { true, true, false }, lines.Select(l => l.IsPrompt));
    }

    [Fact]
    public void A_colour_code_between_the_prompt_and_the_text_changes_nothing()
    {
        (AnsiParser p, List<Line> lines) = Splitting();
        p.Feed("\x1b[0m> \x1b[32mA wraith arrives.\x1b[0m\n");

        Assert.Equal(new[] { "> ", "A wraith arrives." }, lines.Select(l => l.PlainText));
        Assert.True(lines[0].IsPrompt);
    }

    [Fact]
    public void A_prompt_followed_by_its_newline_is_left_exactly_as_it_was()
    {
        (AnsiParser p, List<Line> lines) = Splitting();
        p.Feed("> \r\nYou see a room.\r\n");

        Assert.Equal(new[] { "> ", "You see a room." }, lines.Select(l => l.PlainText));
        Assert.False(lines[0].IsPrompt);       // a whole line: the lone-">" rule covers it, as before
    }

    [Theory]
    [InlineData(">text straight after it")]            // no space: not the prompt's shape
    [InlineData("HP: 100 > You hit the rat.")]         // a longer prompt is not guessed at
    [InlineData(">> quoted")]
    [InlineData("a > b")]
    [InlineData("-> an arrow")]
    public void Only_the_bare_prompt_is_split(string text)
    {
        (AnsiParser p, List<Line> lines) = Splitting();
        p.Feed(text + "\n");

        Line only = Assert.Single(lines);
        Assert.Equal(text, only.PlainText);
        Assert.False(only.IsPrompt);
    }

    [Fact]
    public void Off_unless_asked_for()
    {
        (AnsiParser p, List<Line> lines) = Parser();
        p.Feed("> Erm arrives, following Akida.\n");

        Assert.Equal("> Erm arrives, following Akida.", Assert.Single(lines).PlainText);
    }

    [Fact]
    public void Spaces_after_the_prompt_stay_with_the_prompt()
    {
        (AnsiParser p, List<Line> lines) = Splitting();
        p.Feed(">   Erm arrives.\n");

        Assert.Equal(new[] { ">   ", "Erm arrives." }, lines.Select(l => l.PlainText));
    }

    [Fact]
    public void A_link_that_opens_right_behind_the_prompt_is_not_cut_from_its_line()
    {
        (AnsiParser p, List<Line> lines) = Splitting();
        p.EnablePueblo();                              // every line trusted: the link alone decides
        p.Feed("> <a xch_cmd=\"north\">north</a>\n");

        Line only = Assert.Single(lines);
        Assert.Equal("> north", only.PlainText);
        Assert.Contains(only.Runs, r => r.Link is not null);
    }

    [Fact]
    public void A_line_mode_set_behind_the_prompt_keeps_its_line()
    {
        (AnsiParser p, List<Line> lines) = Splitting();
        p.MxpEnabled = true;
        p.Feed("> \x1b[1z<b>bold</b> text\n");       // secure for THIS line: ending it would drop the mode

        Assert.Equal("> bold text", Assert.Single(lines).PlainText);
    }

    [Fact]
    public void A_one_tag_secure_mode_behind_the_prompt_keeps_its_line()
    {
        (AnsiParser p, List<Line> lines) = Splitting();
        p.MxpEnabled = true;
        p.Feed("> \x1b[4zx<b>bold</b>\n");

        Assert.Single(lines);
    }

    [Theory]
    [InlineData("> ", true)]
    [InlineData("Password:", true)]
    [InlineData("Continue? ", true)]
    [InlineData("[HP 100/100]", true)]
    [InlineData("(more)", true)]
    [InlineData("You think", false)]
    [InlineData("   ", false)]
    public void What_looks_like_a_prompt(string text, bool expected) =>
        Assert.Equal(expected, AnsiParser.LooksLikePrompt(text));

    // ---- in a running session --------------------------------------------------------------

    private static async Task WaitFor(Func<bool> cond, int ms = 3000)
    {
        var sw = System.Diagnostics.Stopwatch.StartNew();
        while (!cond() && sw.ElapsedMilliseconds < ms) await Task.Delay(20);
    }

    private static async Task<(MudSession s, TcpClient server, TcpListener l, List<Line> lines)> Live()
    {
        var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        int port = ((IPEndPoint)listener.LocalEndpoint).Port;
        var s = new MudSession(new WorldProfile { Host = "127.0.0.1", Port = port }) { ReconnectEnabled = false };
        var lines = new List<Line>();
        s.LineReady += l => { lock (lines) lines.Add(l); };
        Task<TcpClient> accept = listener.AcceptTcpClientAsync();
        await s.ConnectAsync();
        return (s, await accept, listener, lines);
    }

    [Fact]
    public async Task A_login_prompt_without_newline_or_GA_shows_up_on_its_own()
    {
        (MudSession s, TcpClient server, TcpListener l, List<Line> lines) = await Live();
        try
        {
            await server.GetStream().WriteAsync(Encoding.ASCII.GetBytes("Welcome!\r\nWhat is your name: "));
            await WaitFor(() => { lock (lines) return lines.Any(x => x.PlainText.StartsWith("What is your name")); });

            lock (lines)
            {
                Line prompt = Assert.Single(lines, x => x.PlainText.StartsWith("What is your name"));
                Assert.True(prompt.IsPrompt);
            }
        }
        finally { await s.DisposeAsync(); l.Stop(); }
    }

    [Fact]
    public async Task A_line_still_arriving_is_not_flushed_before_the_quiet_window()
    {
        // pieces 200 ms apart - quicker than IdleFlushMs, slower than the 250 ms tick, so a
        // flush that ignored the quiet window would cut it (and mark it a prompt)
        (MudSession s, TcpClient server, TcpListener l, List<Line> lines) = await Live();
        try
        {
            NetworkStream ns = server.GetStream();
            await ns.WriteAsync(Encoding.ASCII.GetBytes("Score: "));
            await Task.Delay(200);
            await ns.WriteAsync(Encoding.ASCII.GetBytes("[42]"));
            await Task.Delay(200);
            await ns.WriteAsync(Encoding.ASCII.GetBytes("\r\n"));
            await WaitFor(() => { lock (lines) return lines.Any(x => x.PlainText.Contains("Score")); });

            lock (lines)
            {
                Line only = Assert.Single(lines, x => x.PlainText.Contains("Score"));
                Assert.Equal("Score: [42]", only.PlainText);
                Assert.False(only.IsPrompt);
            }
        }
        finally { await s.DisposeAsync(); l.Stop(); }
    }

    [Fact]
    public async Task Text_sent_right_behind_a_bare_prompt_does_not_swallow_it()
    {
        (MudSession s, TcpClient server, TcpListener l, List<Line> lines) = await Live();
        try
        {
            await server.GetStream().WriteAsync(Encoding.ASCII.GetBytes("A room.\r\n> Erm arrives, following Akida.\r\n"));
            await WaitFor(() => { lock (lines) return lines.Any(x => x.PlainText.StartsWith("Erm arrives")); });

            lock (lines)
            {
                Assert.Equal(new[] { "A room.", "> ", "Erm arrives, following Akida." }, lines.Select(x => x.PlainText));
                Assert.True(lines[1].IsPrompt);
            }
        }
        finally { await s.DisposeAsync(); l.Stop(); }
    }

    [Fact]
    public async Task With_the_idle_flush_switched_off_lines_are_left_whole_too()
    {
        (MudSession s, TcpClient server, TcpListener l, List<Line> lines) = await Live();
        try
        {
            s.IdleFlushEnabled = false;
            await server.GetStream().WriteAsync(Encoding.ASCII.GetBytes("> Erm arrives, following Akida.\r\n"));
            await WaitFor(() => { lock (lines) return lines.Any(x => x.PlainText.Contains("Erm arrives")); });

            lock (lines) Assert.Contains(lines, x => x.PlainText == "> Erm arrives, following Akida.");
        }
        finally { await s.DisposeAsync(); l.Stop(); }
    }

    [Fact]
    public async Task A_server_that_marks_its_prompts_with_GA_keeps_its_lines_whole()
    {
        (MudSession s, TcpClient server, TcpListener l, List<Line> lines) = await Live();
        try
        {
            NetworkStream ns = server.GetStream();
            await ns.WriteAsync(new byte[] { (byte)'>', (byte)' ', 255, 249 });          // "> " IAC GA
            await WaitFor(() => { lock (lines) return lines.Any(x => x.PlainText == "> "); });
            await ns.WriteAsync(Encoding.ASCII.GetBytes("\r\n> a quoted line\r\n"));
            await WaitFor(() => { lock (lines) return lines.Any(x => x.PlainText.Contains("quoted")); });

            lock (lines) Assert.Contains(lines, x => x.PlainText == "> a quoted line" && !x.IsPrompt);
        }
        finally { await s.DisposeAsync(); l.Stop(); }
    }

    [Fact]
    public async Task A_server_that_sends_GA_is_left_to_mark_its_own_prompts()
    {
        (MudSession s, TcpClient server, TcpListener l, List<Line> lines) = await Live();
        try
        {
            NetworkStream ns = server.GetStream();
            await ns.WriteAsync(new byte[] { (byte)'>', (byte)' ', 255, 249 });          // "> " IAC GA
            await WaitFor(() => { lock (lines) return lines.Any(x => x.PlainText == "> "); });
            await ns.WriteAsync(Encoding.ASCII.GetBytes("\r\nHalf a line: "));            // no GA this time
            await Task.Delay(1200);                                                       // > 2 idle windows

            lock (lines) Assert.DoesNotContain(lines, x => x.PlainText.StartsWith("Half a line"));
        }
        finally { await s.DisposeAsync(); l.Stop(); }
    }
}

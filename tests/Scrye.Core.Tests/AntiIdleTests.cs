using System;
using System.Collections.Generic;
using System.Reflection;
using System.Threading.Channels;
using Scrye.Core.Model;
using Scrye.Core.Profiles;
using Scrye.Core.Session;
using Xunit;

namespace Scrye.Core.Tests;

/// <summary>
/// The anti-idle (Joakim, 17 Dec 2026): in a party you rarely type and the MUD stops your guild
/// experience after a few quiet minutes, so the client presses Enter every three - and, if you
/// ask it to, turns itself off once you have done nothing yourself for 10 to 60 minutes.
/// </summary>
public class AntiIdleTests
{
    private static int TicksUntil(AntiIdle a, AntiIdleSignal wanted, int max = 100_000)
    {
        for (int i = 1; i <= max; i++) if (a.Tick(1.0) == wanted) return i;
        return -1;
    }

    // ---- the clock on its own ------------------------------------------------------------

    [Fact]
    public void Off_by_default_and_silent_while_off()
    {
        var a = new AntiIdle();
        Assert.False(a.Enabled);
        Assert.Equal(-1, TicksUntil(a, AntiIdleSignal.Send, 10_000));
    }

    [Fact]
    public void Sends_once_every_interval_of_silence()
    {
        var a = new AntiIdle { Enabled = true };
        Assert.Equal(180, AntiIdle.DefaultSeconds);
        Assert.Equal(180, TicksUntil(a, AntiIdleSignal.Send));
        Assert.Equal(180, TicksUntil(a, AntiIdleSignal.Send));   // and again, a whole interval later
        Assert.Equal(2, a.SentCount);
    }

    [Fact]
    public void Anything_sent_to_the_mud_restarts_the_interval()
    {
        var a = new AntiIdle { Enabled = true, Seconds = 60 };
        for (int i = 0; i < 59; i++) Assert.Equal(AntiIdleSignal.None, a.Tick(1.0));
        a.NoteSent();
        Assert.Equal(60, TicksUntil(a, AntiIdleSignal.Send));
    }

    [Fact]
    public void The_interval_is_clamped()
    {
        var a = new AntiIdle { Seconds = 1 };
        Assert.Equal(AntiIdle.MinSeconds, a.Seconds);
        a.Seconds = 99_999;
        Assert.Equal(AntiIdle.MaxSeconds, a.Seconds);
    }

    [Fact]
    public void With_no_away_limit_it_never_stands_down()
    {
        var a = new AntiIdle { Enabled = true };
        Assert.Equal(0, a.AwayMinutes);
        Assert.Equal(-1, TicksUntil(a, AntiIdleSignal.StoodDown, 6 * 3600));
        Assert.Equal(6 * 3600 / 180, a.SentCount);
    }

    [Fact]
    public void The_away_limit_is_ten_to_sixty_minutes_or_none()
    {
        var a = new AntiIdle { AwayMinutes = 3 };
        Assert.Equal(10, a.AwayMinutes);
        a.AwayMinutes = 500;
        Assert.Equal(60, a.AwayMinutes);
        a.AwayMinutes = 0;
        Assert.Equal(0, a.AwayMinutes);
        a.AwayMinutes = -4;
        Assert.Equal(0, a.AwayMinutes);
    }

    [Fact]
    public void Stands_down_at_the_away_limit_and_then_sends_nothing()
    {
        var a = new AntiIdle { Enabled = true, AwayMinutes = 10 };
        int sends = 0, stood = -1;
        for (int i = 1; i <= 3600; i++)
        {
            AntiIdleSignal s = a.Tick(1.0);
            if (s == AntiIdleSignal.Send) sends++;
            if (s == AntiIdleSignal.StoodDown) { Assert.Equal(-1, stood); stood = i; }
        }
        Assert.Equal(600, stood);
        Assert.Equal(3, sends);          // at 3, 6 and 9 minutes; nothing after the 10th
        Assert.True(a.StoodDown);
    }

    [Fact]
    public void Something_from_you_keeps_it_going_past_the_limit()
    {
        var a = new AntiIdle { Enabled = true, AwayMinutes = 10 };
        for (int i = 1; i <= 3600; i++)
        {
            if (i % 500 == 0) Assert.False(a.NoteYou());   // not standing down: nothing to announce
            Assert.NotEqual(AntiIdleSignal.StoodDown, a.Tick(1.0));
        }
        Assert.Equal(20, a.SentCount);   // you counted as presence, not as a command sent
    }

    [Fact]
    public void A_bots_commands_do_not_count_as_you()
    {
        var a = new AntiIdle { Enabled = true, AwayMinutes = 10 };
        int stood = -1;
        for (int i = 1; i <= 700 && stood < 0; i++)
        {
            a.NoteSent();                                  // a plugin talks every second
            AntiIdleSignal s = a.Tick(1.0);
            Assert.NotEqual(AntiIdleSignal.Send, s);       // nothing to add while it does
            if (s == AntiIdleSignal.StoodDown) stood = i;
        }
        Assert.Equal(600, stood);
    }

    [Fact]
    public void Coming_back_starts_it_again_with_a_fresh_interval()
    {
        var a = new AntiIdle { Enabled = true, AwayMinutes = 10 };
        Assert.Equal(600, TicksUntil(a, AntiIdleSignal.StoodDown));
        Assert.Equal(-1, TicksUntil(a, AntiIdleSignal.Send, 5000));
        Assert.True(a.NoteYou());
        Assert.False(a.StoodDown);
        Assert.Equal(180, TicksUntil(a, AntiIdleSignal.Send));
    }

    [Fact]
    public void A_long_step_stands_down_rather_than_sending()
    {
        var a = new AntiIdle { Enabled = true, AwayMinutes = 30 };
        Assert.Equal(AntiIdleSignal.StoodDown, a.Tick(8 * 3600));   // the laptop woke up
    }

    [Fact]
    public void Switching_on_starts_from_now()
    {
        var a = new AntiIdle { Enabled = true, AwayMinutes = 10 };
        TicksUntil(a, AntiIdleSignal.StoodDown);
        a.Enabled = false;
        a.Enabled = true;
        Assert.False(a.StoodDown);
        Assert.Equal(180, TicksUntil(a, AntiIdleSignal.Send));
    }

    // ---- wired into the session ------------------------------------------------------------

    private static readonly BindingFlags Priv = BindingFlags.NonPublic | BindingFlags.Instance;

    private static (MudSession Session, List<string> Echoes) Fresh(int awayMinutes = 0)
    {
        var session = new MudSession(new WorldProfile { Name = "t", Host = "localhost", Port = 1 });
        session.AntiIdle.Seconds = 60;
        session.AntiIdle.AwayMinutes = awayMinutes;
        session.AntiIdle.Enabled = true;
        var echoes = new List<string>();
        session.LineReady += l => echoes.Add(l.PlainText);
        Drain(session);
        return (session, echoes);
    }

    private static void Tick(MudSession s, int seconds, bool connected = true)
    {
        MethodInfo tick = typeof(MudSession).GetMethod("TickAntiIdle", Priv)!;
        for (int i = 0; i < seconds; i++) tick.Invoke(s, new object[] { connected });
    }

    /// <summary>What reached the mailbox for the wire, emptying it: commands as text, raw bytes
    /// as their text in angle brackets.</summary>
    private static List<string> Drain(MudSession s)
    {
        var mailbox = (Channel<SessionMessage>)typeof(MudSession).GetField("_mailbox", Priv)!.GetValue(s)!;
        var sent = new List<string>();
        while (mailbox.Reader.TryRead(out SessionMessage? m))
        {
            if (m is SessionMessage.SendText t) sent.Add(t.Text);
            if (m is SessionMessage.SendBytes b) sent.Add("<" + System.Text.Encoding.ASCII.GetString(b.Bytes) + ">");
        }
        return sent;
    }

    private static void Type(MudSession s, string text, IdleSource source = IdleSource.Keyboard) =>
        typeof(MudSession).GetMethod("HandleInput", Priv)!.Invoke(s, new object[] { text, true, source });

    [Fact]
    public void The_session_sends_a_bare_Enter_and_not_a_command()
    {
        var (s, echoes) = Fresh();
        Tick(s, 59);
        Assert.Empty(Drain(s));
        Tick(s, 1);
        Assert.Equal(new[] { "<\r\n>" }, Drain(s));   // raw: no transcript line, no onCommand
        Assert.Empty(echoes);                          // and nothing said about it in the output
    }

    [Fact]
    public void Nothing_is_sent_while_disconnected_and_a_connection_starts_the_clock()
    {
        var (s, _) = Fresh();
        Tick(s, 500, connected: false);
        Assert.Empty(Drain(s));
        Tick(s, 59);
        Assert.Empty(Drain(s));
        Tick(s, 1);
        Assert.Single(Drain(s));
    }

    [Fact]
    public void It_does_not_poke_the_idle_guard()
    {
        var (s, _) = Fresh();
        s.IdleGuard.Seconds = IdleGuard.MinSeconds;
        s.IdleGuard.Enabled = true;
        MethodInfo guardTick = typeof(MudSession).GetMethod("TickIdleGuard", Priv)!;
        for (int i = 0; i < 59; i++) { guardTick.Invoke(s, null); Tick(s, 1); }
        Tick(s, 1);                                    // the Enter goes out at 60 s...
        guardTick.Invoke(s, null);
        Assert.True(s.IdleGuard.HasFired);             // ...and the guard still fires at 60 s
    }

    [Fact]
    public void It_keeps_going_while_the_idle_guard_holds_plugins()
    {
        var (s, _) = Fresh();
        s.IdleGuard.Seconds = IdleGuard.MinSeconds;
        s.IdleGuard.Enabled = true;
        MethodInfo guardTick = typeof(MudSession).GetMethod("TickIdleGuard", Priv)!;
        for (int i = 0; i < 60; i++) guardTick.Invoke(s, null);
        Assert.True(s.PluginsHeld);
        Drain(s);
        Tick(s, 60);
        Assert.Equal(new[] { "<\r\n>" }, Drain(s));
    }

    [Fact]
    public void The_session_says_when_it_stands_down_and_when_you_are_back()
    {
        var (s, echoes) = Fresh(awayMinutes: 10);
        Tick(s, 600);
        Assert.Equal(9, Drain(s).Count);               // one a minute for nine minutes
        Assert.Contains(echoes, e => e.Contains("[anti-idle]") && e.Contains("standing down"));
        Tick(s, 600);
        Assert.Empty(Drain(s));                        // stood down: silent

        Type(s, "look");
        Assert.Contains(echoes, e => e.Contains("[anti-idle]") && e.Contains("you are back"));
        Assert.Equal(new[] { "look" }, Drain(s));
        Tick(s, 60);
        Assert.Equal(new[] { "<\r\n>" }, Drain(s));
    }

    [Fact]
    public void Activity_the_idle_menu_does_not_count_is_not_you_here_either()
    {
        var (s, _) = Fresh(awayMinutes: 10);
        s.IdleGuard.Sources = IdleSource.Keyboard;
        Tick(s, 599);
        Type(s, "north", IdleSource.Phone);            // switched off in the Idle menu
        Tick(s, 1);
        Assert.True(s.AntiIdle.StoodDown);
        Type(s, "north", IdleSource.Phone);
        Assert.True(s.AntiIdle.StoodDown);
        Type(s, "north");
        Assert.False(s.AntiIdle.StoodDown);
    }

    [Fact]
    public void A_plugins_command_is_not_you()
    {
        var (s, _) = Fresh(awayMinutes: 10);
        for (int i = 0; i < 600; i++) { s.SendFromPlugin("kill rat"); Tick(s, 1); }
        Assert.True(s.AntiIdle.StoodDown);
    }

    // ---- the profile -------------------------------------------------------------------------

    [Fact]
    public void A_profile_layer_round_trips_resolves_and_reaches_the_session()
    {
        var mud = new ProfileLayer { AntiIdle = true, AntiIdleSeconds = 240 };
        var character = new ProfileLayer { AntiIdleAwayMinutes = 45 };
        string json = ProfileStore.Serialize(mud);
        Assert.Contains("antiIdleSeconds", json);
        ProfileLayer back = ProfileStore.Deserialize(json);
        Assert.Equal(true, back.AntiIdle);
        Assert.Equal(240, back.AntiIdleSeconds);
        Assert.Null(back.AntiIdleAwayMinutes);

        EffectiveProfile eff = ProfileResolver.Resolve(new[] { back, character });
        Assert.True(eff.AntiIdleEnabled);
        Assert.Equal(240, eff.AntiIdleSeconds);
        Assert.Equal(45, eff.AntiIdleAwayMinutes);

        var session = new MudSession(eff.World);
        session.LoadProfileData(eff);
        Assert.True(session.AntiIdle.Enabled);
        Assert.Equal(240, session.AntiIdle.Seconds);
        Assert.Equal(45, session.AntiIdle.AwayMinutes);
    }

    [Fact]
    public void A_profile_that_says_nothing_leaves_it_off()
    {
        EffectiveProfile eff = ProfileResolver.Resolve(new[] { new ProfileLayer() });
        Assert.False(eff.AntiIdleEnabled);
        Assert.Equal(AntiIdle.DefaultSeconds, eff.AntiIdleSeconds);
        Assert.Equal(0, eff.AntiIdleAwayMinutes);
    }
}

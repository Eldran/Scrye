namespace Scrye.Core.Session;

/// <summary>What an <see cref="AntiIdle.Tick"/> decided this second.</summary>
public enum AntiIdleSignal
{
    /// <summary>Nothing to do.</summary>
    None,
    /// <summary>Nothing has gone to the MUD for a whole interval: press Enter now.</summary>
    Send,
    /// <summary>You have done nothing yourself for the away limit: the anti-idle has just
    /// stood down and sends nothing more until you are back.</summary>
    StoodDown,
}

/// <summary>
/// Keeps the MUD from counting you as idle while you are at the keyboard but not typing - in a
/// party, say, where the others do the commands and the game stops your guild experience after
/// a few quiet minutes. When nothing has gone to the MUD for <see cref="Seconds"/> it asks for
/// one empty line, exactly as if you had pressed Enter.
///
/// <para><b>It is the idle guard's opposite, and it does not fight it.</b> The guard stops bots
/// when nobody is there; this keeps a person who IS there from looking absent. So that it cannot
/// turn into the thing the guard exists to end - a character kept awake all night - it has its
/// own optional limit (<see cref="AwayMinutes"/>): after that long with nothing from you it
/// stands down, and it starts again the moment you do something. What counts as "you" is the
/// guard's own list (<see cref="IdleGuard.Sources"/>), so there is one definition of presence.</para>
///
/// <para><b>Two clocks.</b> The quiet clock is reset by ANYTHING that goes to the MUD, a
/// plugin's command included, because the game's own idle timer is reset by it too - there is
/// nothing to add while a bot is talking. The away clock is reset only by you.</para>
///
/// <para>Pure and clock-free like <see cref="IdleGuard"/>: it advances only when
/// <see cref="Tick"/> is called.</para>
/// </summary>
public sealed class AntiIdle
{
    /// <summary>Floor for <see cref="Seconds"/>: below half a minute it is just noise on the wire.</summary>
    public const int MinSeconds = 30;

    /// <summary>Ceiling for <see cref="Seconds"/> - half an hour.</summary>
    public const int MaxSeconds = 1800;

    /// <summary>Three minutes.</summary>
    public const int DefaultSeconds = 180;

    /// <summary>Shortest away limit, in minutes. Shorter than this and it would stand down while
    /// you read a long help file.</summary>
    public const int MinAwayMinutes = 10;

    /// <summary>Longest away limit, in minutes.</summary>
    public const int MaxAwayMinutes = 60;

    private int _seconds = DefaultSeconds;
    private int _awayMinutes;
    private bool _enabled;
    private double _quiet;
    private double _away;
    private bool _stoodDown;

    /// <summary>Whether it runs. Off by default. Switching it on starts both clocks from zero.</summary>
    public bool Enabled
    {
        get => _enabled;
        set
        {
            if (_enabled == value) return;
            _enabled = value;
            Reset();
        }
    }

    /// <summary>How long nothing may go to the MUD before an Enter is sent, in seconds, clamped
    /// to [<see cref="MinSeconds"/>, <see cref="MaxSeconds"/>].</summary>
    public int Seconds
    {
        get => _seconds;
        set => _seconds = value < MinSeconds ? MinSeconds : value > MaxSeconds ? MaxSeconds : value;
    }

    /// <summary>
    /// The away limit in minutes: with nothing from you for this long, stand down. 0 (the
    /// default) is no limit; anything else is clamped to [<see cref="MinAwayMinutes"/>,
    /// <see cref="MaxAwayMinutes"/>]. Changing it lifts a stand-down, because that was judged
    /// against the old limit.
    /// </summary>
    public int AwayMinutes
    {
        get => _awayMinutes;
        set
        {
            int v = value <= 0 ? 0
                : value < MinAwayMinutes ? MinAwayMinutes
                : value > MaxAwayMinutes ? MaxAwayMinutes : value;
            if (v == _awayMinutes) return;
            _awayMinutes = v;
            _stoodDown = false;
        }
    }

    /// <summary>True between standing down and the next thing you do.</summary>
    public bool StoodDown => _stoodDown;

    /// <summary>Seconds since anything went to the MUD.</summary>
    public double QuietSeconds => _quiet;

    /// <summary>Seconds since you last did anything yourself.</summary>
    public double AwaySeconds => _away;

    /// <summary>Seconds until the next Enter, if nothing else is sent first.</summary>
    public double SecondsToNext => Math.Max(0, _seconds - _quiet);

    /// <summary>Seconds until it stands down, or 0 when there is no limit or it already has.</summary>
    public double AwaySecondsRemaining =>
        _awayMinutes == 0 || _stoodDown ? 0 : Math.Max(0, _awayMinutes * 60.0 - _away);

    /// <summary>How many Enters it has sent since it was last switched on or the world connected.</summary>
    public int SentCount { get; private set; }

    /// <summary>Something went to the MUD (your command, a plugin's, a trigger's, or the
    /// anti-idle's own Enter): the game's idle timer has just been reset, so ours is too.</summary>
    public void NoteSent() => _quiet = 0;

    /// <summary>You did something. Resets the away clock; returns true when that ended a
    /// stand-down, so the caller can say it is running again.</summary>
    public bool NoteYou()
    {
        _away = 0;
        if (!_stoodDown) return false;
        _stoodDown = false;
        _quiet = 0;   // a fresh interval from the moment you are back
        return true;
    }

    /// <summary>Both clocks to zero and any stand-down lifted - a new connection, or switched on.</summary>
    public void Reset()
    {
        _quiet = 0;
        _away = 0;
        _stoodDown = false;
        SentCount = 0;
    }

    /// <summary>
    /// Advance by <paramref name="dtSeconds"/>. Returns <see cref="AntiIdleSignal.Send"/> when an
    /// Enter is due (and restarts the interval), <see cref="AntiIdleSignal.StoodDown"/> once when
    /// the away limit is crossed.
    /// </summary>
    public AntiIdleSignal Tick(double dtSeconds)
    {
        if (!_enabled) { _quiet = 0; _away = 0; _stoodDown = false; return AntiIdleSignal.None; }
        if (_stoodDown) return AntiIdleSignal.None;
        if (dtSeconds > 0) { _quiet += dtSeconds; _away += dtSeconds; }

        // The away limit first: after a large step (a laptop waking up) the right outcome is to
        // stand down, not to send one more Enter for someone who has been gone for hours.
        if (_awayMinutes > 0 && _away >= _awayMinutes * 60.0)
        {
            _stoodDown = true;
            return AntiIdleSignal.StoodDown;
        }
        if (_quiet >= _seconds)
        {
            _quiet = 0;
            SentCount++;
            return AntiIdleSignal.Send;
        }
        return AntiIdleSignal.None;
    }
}

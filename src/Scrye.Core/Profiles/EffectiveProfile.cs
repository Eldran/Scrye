using Scrye.Core.Automation;
using Scrye.Core.Model;

namespace Scrye.Core.Profiles;

/// <summary>The flat, resolved configuration a <c>MudSession</c> consumes — the
/// output of folding a layer chain. The engine never sees layers.</summary>
public sealed class EffectiveProfile
{
    public WorldProfile World { get; init; } = new();

    public IReadOnlyList<TriggerDef> Triggers { get; init; } = Array.Empty<TriggerDef>();
    public IReadOnlyList<AliasDef> Aliases { get; init; } = Array.Empty<AliasDef>();
    public IReadOnlyList<TimerDef> Timers { get; init; } = Array.Empty<TimerDef>();
    public IReadOnlyList<SequenceSpec> Sequences { get; init; } = Array.Empty<SequenceSpec>();
    public IReadOnlyList<MacroDef> Macros { get; init; } = Array.Empty<MacroDef>();

    /// <summary>Plugin ids enabled for this world (opt-in; union across the layer chain,
    /// minus any dropped via <see cref="ProfileLayer.Suppress"/>). Empty = no plugins load.</summary>
    public IReadOnlyList<string> EnabledPlugins { get; init; } = Array.Empty<string>();
    public IReadOnlyDictionary<string, string> Variables { get; init; } = new Dictionary<string, string>();

    public string? FontFamily { get; init; }
    public double? FontSize { get; init; }
    public string? Theme { get; init; }

    /// <summary>Whether the idle guard runs. See <see cref="Scrye.Core.Session.IdleGuard"/>.</summary>
    public bool IdleGuardEnabled { get; init; }

    /// <summary>Idle limit in seconds; the guard clamps it to its own bounds.</summary>
    public int IdleGuardSeconds { get; init; } = Scrye.Core.Session.IdleGuard.DefaultSeconds;

    /// <summary>Which kinds of activity reset the idle guard.</summary>
    public Scrye.Core.Session.IdleSource IdleGuardSources { get; init; } = Scrye.Core.Session.IdleSource.All;

    /// <summary>Whether the idle guard's firing also holds every plugin.</summary>
    public bool IdleGuardHoldPlugins { get; init; } = true;

    /// <summary>Whether the anti-idle runs. See <see cref="Scrye.Core.Session.AntiIdle"/>.</summary>
    public bool AntiIdleEnabled { get; init; }

    /// <summary>How long nothing may go to the MUD before the anti-idle presses Enter, in
    /// seconds; it clamps this to its own bounds.</summary>
    public int AntiIdleSeconds { get; init; } = Scrye.Core.Session.AntiIdle.DefaultSeconds;

    /// <summary>Minutes with nothing from you before the anti-idle stands down; 0 is no limit.</summary>
    public int AntiIdleAwayMinutes { get; init; }
    public string? Username { get; init; }
    public string? PasswordRef { get; init; }
}

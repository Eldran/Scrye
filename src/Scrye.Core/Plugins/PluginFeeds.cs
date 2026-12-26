namespace Scrye.Core.Plugins;

/// <summary>What a MUD tells the client things over.</summary>
public enum MudFeed { Unknown, Gmcp, Mip }

/// <summary>
/// Sorts plugins by the feed they read (a manifest's <c>feeds</c>), so the plugin list can fold
/// away the ones this MUD sends nothing to: 3Kingdoms speaks MIP only, 3Scapes GMCP.
/// </summary>
public static class PluginFeeds
{
    /// <summary>Belongs in the fold: it says what it reads, and this MUD's feed is not in it. A
    /// plugin that declares nothing is never folded, and nothing is while the feed is unknown.</summary>
    public static bool IsForAnother(IReadOnlyCollection<string>? feeds, MudFeed current) =>
        current != MudFeed.Unknown && feeds is { Count: > 0 }
        && !feeds.Contains(current == MudFeed.Gmcp ? "gmcp" : "mip", StringComparer.OrdinalIgnoreCase);

    /// <summary>"GMCP", "MIP", "GMCP + MIP", or "" when nothing is declared.</summary>
    public static string Label(IEnumerable<string>? feeds) =>
        string.Join(" + ", (feeds ?? Array.Empty<string>()).Where(f => !string.IsNullOrWhiteSpace(f))
            .Select(f => f.Trim().ToUpperInvariant()).Distinct().OrderBy(f => f, StringComparer.Ordinal));

    /// <summary>The fold's heading, on a MUD that speaks <paramref name="current"/>.</summary>
    public static string FoldTitle(MudFeed current, int count) =>
        (current == MudFeed.Gmcp ? "MIP plugins, for 3Kingdoms" : "GMCP plugins, for 3Scapes") + $" ({count})";

    /// <summary>The feed a world's address tells, before anything has arrived. Both MUDs live on
    /// 3k.org: 3Kingdoms on port 3000, 3Scapes on 3200
    /// (https://3k.org/resources/mip-reference/).</summary>
    public static MudFeed FromAddress(string? host, int port)
    {
        string h = (host ?? "").Trim().TrimEnd('.').ToLowerInvariant();
        if (h.Contains("3scapes", StringComparison.Ordinal)) return MudFeed.Gmcp;
        bool threeK = h == "3k.org" || h.EndsWith(".3k.org", StringComparison.Ordinal) || h.Contains("3kingdoms", StringComparison.Ordinal);
        return !threeK ? MudFeed.Unknown : port switch { 3200 => MudFeed.Gmcp, 3000 => MudFeed.Mip, _ => MudFeed.Unknown };
    }
}

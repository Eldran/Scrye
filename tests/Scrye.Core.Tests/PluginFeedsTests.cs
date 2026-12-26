using System.Reflection;
using System.Text.Json;
using Scrye.Core.Mip;
using Scrye.Core.Model;
using Scrye.Core.Net;
using Scrye.Core.Plugins;
using Scrye.Core.Session;
using Xunit;

namespace Scrye.Core.Tests;

/// <summary>Which plugins the list folds away, and how the client knows which MUD it is on.</summary>
public class PluginFeedsTests
{
    [Theory]
    [InlineData("gmcp", MudFeed.Gmcp, false)]
    [InlineData("gmcp", MudFeed.Mip, true)]
    [InlineData("mip", MudFeed.Gmcp, true)]
    [InlineData("MIP", MudFeed.Mip, false)]
    [InlineData("gmcp,mip", MudFeed.Gmcp, false)]
    [InlineData("gmcp,mip", MudFeed.Mip, false)]
    [InlineData("", MudFeed.Mip, false)]            // says nothing: never hidden
    [InlineData("gmcp", MudFeed.Unknown, false)]    // not known where we are: nothing is
    public void OnlyTheOtherMudsPluginsFold(string feeds, MudFeed current, bool folded) =>
        Assert.Equal(folded, PluginFeeds.IsForAnother(feeds.Split(',', StringSplitOptions.RemoveEmptyEntries), current));

    [Theory]
    [InlineData("3k.org", 3200, MudFeed.Gmcp)]
    [InlineData("3k.org", 3000, MudFeed.Mip)]
    [InlineData("WWW.3K.ORG", 3000, MudFeed.Mip)]
    [InlineData("3scapes.org", 3200, MudFeed.Gmcp)]
    [InlineData("3k.org", 23, MudFeed.Unknown)]
    [InlineData("notthe3k.org", 3000, MudFeed.Unknown)]
    [InlineData("aardmud.org", 3000, MudFeed.Unknown)]
    [InlineData(null, 3000, MudFeed.Unknown)]
    public void TheAddressTellsBeforeConnecting(string? host, int port, MudFeed feed) =>
        Assert.Equal(feed, PluginFeeds.FromAddress(host, port));

    [Fact]
    public void WhatArrivesDecidesWhereTheAddressDoesNot()
    {
        MudSession At(string host, int port, bool gmcp = true) =>
            new(new WorldProfile { Host = host, Port = port, EnableMip = true, EnableGmcp = gmcp });
        void Hear(MudSession s, string pkg)
        {
            var telnet = typeof(MudSession).GetField("_telnet", BindingFlags.NonPublic | BindingFlags.Instance)!.GetValue(s)!;
            ((Action<string, string>)typeof(TelnetLayer).GetField("GmcpReceived", BindingFlags.NonPublic | BindingFlags.Instance)!
                .GetValue(telnet)!)(pkg, "{}");
        }

        MudSession s = At("localhost", 4000);
        Assert.Equal(MudFeed.Unknown, s.Feed);
        Hear(s, "Core.Hello");                       // negotiating is not a feed
        Assert.Equal(MudFeed.Unknown, s.Feed);
        typeof(MudSession).GetField("_mipGotData", BindingFlags.NonPublic | BindingFlags.Instance)!.SetValue(s, true);
        Assert.Equal(MudFeed.Mip, s.Feed);
        Hear(s, "Char.Vitals");                      // 3Scapes sends both: GMCP wins
        Assert.Equal(MudFeed.Gmcp, s.Feed);

        Assert.Equal(MudFeed.Mip, At("3k.org", 3000).Feed);
        Assert.Equal(MudFeed.Gmcp, At("3k.org", 3200).Feed);
        Assert.Equal(MudFeed.Mip, At("3k.org", 3200, gmcp: false).Feed);   // GMCP switched off in the profile
    }

    [Fact]
    public void EveryShippedPluginSaysWhatItReads()
    {
        var dir = new DirectoryInfo(AppContext.BaseDirectory);
        while (!File.Exists(Path.Combine(dir!.FullName, "Scrye.sln"))) dir = dir.Parent;
        var both = new List<string>();
        foreach (string f in Directory.GetFiles(Path.Combine(dir.FullName, "src", "Scrye.App", "plugins"), "plugin.json", SearchOption.AllDirectories))
        {
            var m = JsonSerializer.Deserialize<PluginManifest>(File.ReadAllText(f), new JsonSerializerOptions { PropertyNameCaseInsensitive = true })!;
            Assert.True(m.Feeds.Length > 0, $"{m.Id} declares no feeds");
            Assert.All(m.Feeds, x => Assert.Contains(x, new[] { "gmcp", "mip" }));
            if (m.Feeds.Length == 2) both.Add(m.Id);
            else Assert.Equal(m.Id.StartsWith("3k-") ? "mip" : "gmcp", m.Feeds[0]);
        }
        Assert.Equal(new[] { "3s-chat", "3s-pathfinder", "3s-stepper" }, both.Order());
    }
}

using Scrye.Core.Model;
using Scrye.Core.Profiles;
using Scrye.Core.Session;
using Xunit;

namespace Scrye.Core.Tests;

/// <summary>Two characters of one name on two MUDs keep their saved data apart
/// (Joakim, 26 Dec 2026: Keyser's 3Scapes chat history turned up on his 3Kingdoms Keyser).</summary>
public sealed class DataNameTests : IDisposable
{
    private readonly string _root = Path.Combine(Path.GetTempPath(), "scrye-dataname-" + Guid.NewGuid().ToString("N"));
    private readonly ProfileStore _store;
    public DataNameTests() => _store = new ProfileStore(_root);
    public void Dispose() { if (Directory.Exists(_root)) Directory.Delete(_root, true); }

    private void Add(string mud, string character, string[]? plugins = null, string? account = null, string? dataName = null)
    {
        if (_store.LoadMud(mud) is null) _store.SaveMud(mud, new ProfileLayer { Host = "3k.org" });
        if (account is not null && _store.LoadAccount(mud, account) is null) _store.SaveAccount(mud, account, new ProfileLayer());
        _store.SaveCharacter(mud, account, character, new ProfileLayer { Plugins = (plugins ?? Array.Empty<string>()).ToList(), DataName = dataName });
    }

    private static readonly string[] Saved = { "3s-chat", "3s-map-gmcp", "3s-farmer", "3s-vitals" };
    private string NameOf(string mud, string character, string? account = null) =>
        _store.DataNameFor(mud, account, character, n => n.Equals("Keyser", StringComparison.OrdinalIgnoreCase) ? Saved : Array.Empty<string>());

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public void TheSharedDataStaysWithTheOneWhosePluginsWroteIt(bool threeKFirst)
    {
        Add("3K", "Keyser", new[] { "3k-map", "3s-chat" });                    // the older profile, but not the data's
        Add("3Scapes", "Keyser", new[] { "3s-map-gmcp", "3s-chat", "3s-farmer" });

        string[] order = threeKFirst ? new[] { "3K", "3Scapes" } : new[] { "3Scapes", "3K" };
        var got = order.ToDictionary(m => m, m => NameOf(m, "Keyser"));

        Assert.Equal("Keyser", got["3Scapes"]);
        Assert.Equal("Keyser (3K)", got["3K"]);
        Assert.Equal("Keyser (3K)", NameOf("3K", "Keyser"));                   // and stays so
        Assert.Equal("Keyser", NameOf("3Scapes", "Keyser"));
    }

    [Fact]
    public void ACharacterWithANameOfItsOwnKeepsItsData()
    {
        Add("3Scapes", "Goran");
        Add("3K", "Keyser");
        Assert.Equal("Goran", NameOf("3Scapes", "Goran"));
        Assert.Equal("Keyser", NameOf("3K", "Keyser"));
    }

    [Fact]
    public void TheNameSurvivesARenameOfTheCharacterOrItsMud()
    {
        Add("3Scapes", "Keyser", new[] { "3s-map-gmcp" });
        Add("3K", "Keyser");
        Assert.Equal("Keyser (3K)", NameOf("3K", "Keyser"));
        _store.RenameMud("3K", "3Kingdoms");
        Assert.Equal("Keyser (3K)", NameOf("3Kingdoms", "Keyser"));
        _store.RenameCharacter("3Kingdoms", null, "Keyser", "Biffen");
        Assert.Equal("Keyser (3K)", NameOf("3Kingdoms", "Biffen"));
        Add("3Kingdoms", "Goran");
        Assert.Equal("Goran", NameOf("3Kingdoms", "Goran"));
    }

    [Fact]
    public void AFormOpenedEarlierDoesNotDropItAndACopyDoesNotShareIt()
    {
        Add("3K", "Keyser");
        Assert.Equal("Keyser", NameOf("3K", "Keyser"));
        _store.SaveCharacter("3K", null, "Keyser", new ProfileLayer { Username = "keyser" });
        Assert.Equal("Keyser", _store.LoadCharacter("3K", null, "Keyser")!.DataName);
        Add("3Scapes", "Keyser", dataName: "Keyser");                          // the folder copied by hand
        Assert.Equal("Keyser (3Scapes)", NameOf("3Scapes", "Keyser"));
    }

    [Fact]
    public void TwoOnOneMudUnderTwoAccounts()
    {
        Add("3K", "Keyser", new[] { "3s-chat" }, "one");
        Add("3K", "Keyser", null, "two");
        Add("3K", "Keyser", null, "three");
        Assert.Equal("Keyser", NameOf("3K", "Keyser", "one"));
        Assert.Equal("Keyser (3K)", NameOf("3K", "Keyser", "two"));
        Assert.Equal("Keyser (3K, three)", NameOf("3K", "Keyser", "three"));
    }

    [Fact]
    public void TheTranscriptIsFiledUnderItToo()
    {
        var session = new MudSession(new WorldProfile { Name = "Keyser", DataName = "Keyser (3K)" });
        Assert.EndsWith("-Keyser (3K)", session.AutoLogStem());
        Assert.Equal("Keyser", new WorldProfile { Name = "Keyser" }.StorageName);
    }
}

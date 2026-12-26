using System.Reflection;
using System.Text.Json;
using Scrye.Core.Mip;
using Scrye.Core.Plugins;
using Scrye.Core.Session;
using Xunit;

namespace Scrye.Core.Tests;

/// <summary>3Kingdoms' room (BAH), contents (HAA) and XP (BCA) frames, and the Mip.* packages
/// they reach plugins as.</summary>
public class MipRoomFramesTests
{
    private static string? Json(string tag, string data) => MipRoomFrames.Decode(tag, data)?.Json;

    [Theory]
    [InlineData("29370~A Lonely Highway (e,w,ne)", """{"num":29370,"name":"A Lonely Highway","exits":{"e":0,"w":0,"ne":0}}""")]
    [InlineData("12~Shop (closed) (N,detach)", """{"num":12,"name":"Shop (closed)","exits":{"n":0,"detach":0}}""")]
    [InlineData("12~A cell ()", """{"num":12,"name":"A cell","exits":{}}""")]
    [InlineData("12~A cell", """{"num":12,"name":"A cell","exits":{}}""")]
    [InlineData("12~Hall (of the kings)", """{"num":12,"name":"Hall (of the kings)","exits":{}}""")]
    [InlineData("12~\x1b[1mHall\x1b[0m (n)", """{"num":12,"name":"Hall","exits":{"n":0}}""")]
    [InlineData("12~The ^^ river (n)", """{"num":12,"name":"The ~ river","exits":{"n":0}}""")]     // '~' is sent as '^^'
    [InlineData("48213~Open Field (n,e,s)", """{"num":48213,"name":"Open Field","exits":{"n":0,"e":0,"s":0}}""")]
    [InlineData("28180~Entrance Building to Pinnacle (jump)", """{"num":28180,"name":"Entrance Building to Pinnacle","exits":{"jump":0}}""")]   // captured
    [InlineData("29370", null)]
    [InlineData("x~Hall (n)", null)]
    public void ARoomIsItsNumberNameAndExits(string data, string? json) => Assert.Equal(json, Json("BAH", data));

    [Theory]
    [InlineData("npc~Knight~An Honorable Knight~exa #N/kill #N", """{"type":"monster","key":"Knight","name":"An Honorable Knight"}""")]
    [InlineData("player~bob~~exa #N", """{"type":"player","key":"bob","name":"bob"}""")]
    [InlineData("npc~Johney the Little Boy~Johney the little boy (Pinnacle)~exa #N/say hi, #N/consider #N/kill #N",
                """{"type":"monster","key":"Johney the Little Boy","name":"Johney the little boy (Pinnacle)"}""")]              // captured
    [InlineData("noun~litter~litter~exa #N", null)]
    [InlineData("npc", null)]
    public void AThingIsItsKindWordAndName(string data, string? json) => Assert.Equal(json, Json("HAA", data));

    [Theory]
    [InlineData("n s e", """{"exits":{"n":0,"s":0,"e":0}}""")]
    [InlineData("n~s~portal", """{"exits":{"n":0,"s":0,"portal":0}}""")]
    [InlineData("n~s~portal~4821", """{"exits":{"n":0,"s":0,"portal":0}}""")]     // 3Scapes adds the number
    [InlineData("", """{"exits":{}}""")]                                           // a dark room
    public void ExitsComeInEitherSpelling(string data, string json) => Assert.Equal(json, Json("DDD", data));

    /// <summary>The frames exactly as https://3k.org/resources/mip-reference/ prints them.</summary>
    [Fact]
    public void TheReferencesOwnFramesAreRead()
    {
        var parser = new MipParser();
        var got = new List<string?>();
        parser.MessageReceived += m => got.Add(MipRoomFrames.Decode(m.Tag, m.Data)?.Json);
        string shown = parser.Process("#K%12345027BAH48213~Open Field (n,e,s)\r\n#K%12345063HAAnpc~guard~A town guard~exa #N/say hi, #N/consider #N/kill #N\r\n"
            + "#K%12345032BCA61250000~54929979~62482435~45\r\n");
        Assert.Equal("", shown);
        Assert.Equal(new[]
        {
            """{"num":48213,"name":"Open Field","exits":{"n":0,"e":0,"s":0}}""",
            """{"type":"monster","key":"guard","name":"A town guard"}""",
            """{"xp":61250000,"start":54929979,"next":62482435,"level":45}""",
        }, got);
    }

    [Fact]
    public void TheLengthCountsBytesAndMayHaveFourDigits()
    {
        var parser = new MipParser();
        var got = new List<MipMessage>();
        parser.MessageReceived += got.Add;
        Assert.Equal("shown\r\n", parser.Process("#K%12345013BAH7~Café (n)shown\r\n".Replace("013", "014")));
        string big = "npc~x~" + new string('y', 1200);
        Assert.Equal("", parser.Process($"#K%12345{big.Length + 3}HAA{big}\r\n"));
        Assert.Equal(new[] { "7~Café (n)", big }, got.Select(m => m.Data));
        Assert.Equal("HAA", got[1].Tag);
    }

    [Fact]
    public void XpIsTheTotalAndTheLevelsBounds()
    {
        Assert.Equal("""{"xp":1500000,"start":1000000,"next":2000000,"level":23}""", Json("BCA", "1500000~1000000~2000000~23"));
        Assert.Null(Json("BCA", "1500000~1000000"));
        Assert.Null(Json("BCA", "a~b~c~d"));
    }

    private static string Frame(string tag, string data) => $"#K%12345{data.Length + 3:D3}{tag}{data}";

    [Fact]
    public void TextBehindARoomFrameOnTheSameLineIsShown()
    {
        var parser = new MipParser();
        var got = new List<MipMessage>();
        parser.MessageReceived += got.Add;

        string shown = parser.Process("> " + Frame("BAH", "7~Hall (n)") + Frame("HAA", "npc~Knight~A Knight~exa #N") + "A Knight\r\n");

        Assert.Equal("> A Knight\r\n", shown);
        Assert.Equal(new[] { "7~Hall (n)", "npc~Knight~A Knight~exa #N" }, got.Select(m => m.Data));
    }

    [Fact]
    public void EveryOtherFrameStillRunsToTheEndOfItsLine()      // their lengths are not relied on
    {
        var parser = new MipParser();
        string data = "";
        parser.MessageReceived += m => data = m.Data;
        Assert.Equal("", parser.Process("#K%12345004BAAlonger than it says\r\n"));
        Assert.Equal("longer than it says", data);
    }

    [Fact]
    public void ASessionHandsThemToPluginsAndReplaysAllButTheThings()
    {
        var session = new MudSession(new Scrye.Core.Model.WorldProfile { Host = "localhost", Port = 1, EnableMip = true });
        var heard = new List<string>();
        session.GmcpReceived += (pkg, _) => heard.Add(pkg);
        var proc = (MipProcessor)typeof(MudSession).GetField("_mipProc", BindingFlags.NonPublic | BindingFlags.Instance)!.GetValue(session)!;

        proc.Handle(new MipMessage("12345", "BAH", "7~Hall (n)"));
        proc.Handle(new MipMessage("12345", "HAA", "npc~Knight~A Knight~exa #N"));
        proc.Handle(new MipMessage("12345", "BCA", "5~0~10~2"));

        Assert.Equal(new[] { "Mip.Room", "Mip.Thing", "Mip.XP" }, heard);
        Assert.Equal("7", session.GameState.Get("mip.room.num").ToString());
        Assert.DoesNotContain(session.GmcpReplay.Snapshot(), m => m.ToString()!.Contains("Knight"));
        Assert.Equal(2, session.GmcpReplay.PackageCount);
    }

    /// <summary>The generated pair loads in the real runtime under its own manifest: permissions,
    /// API range and all.</summary>
    [Theory]
    [InlineData("3k-map")]
    [InlineData("3k-farmer")]
    public void TheManifestAdmitsThisApi(string id)
    {
        var dir = new DirectoryInfo(AppContext.BaseDirectory);
        while (!File.Exists(Path.Combine(dir!.FullName, "Scrye.sln"))) dir = dir.Parent;
        string json = File.ReadAllText(Path.Combine(dir.FullName, "src", "Scrye.App", "plugins", id, "plugin.json"));
        var manifest = JsonSerializer.Deserialize<PluginManifest>(json, new JsonSerializerOptions { PropertyNameCaseInsensitive = true })!;
        Assert.Equal(id, manifest.Id);
        Assert.True(ScryeApi.IsCompatible(manifest, out string why), why);
    }
}

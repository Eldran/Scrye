using Scrye.Core.Plugins;
using Xunit;

namespace Scrye.Core.Tests;

/// <summary>A wrong answer here is quiet: Scrye starts, connects, and simply has no plugins.</summary>
public sealed class BundledPluginsTests : IDisposable
{
    private readonly string _root = Directory.CreateTempSubdirectory("scrye-bundled-").FullName;

    public void Dispose() => Directory.Delete(_root, recursive: true);

    private string Make(params string[] parts) =>
        Directory.CreateDirectory(Path.Combine([_root, .. parts])).FullName;

    [Fact]
    public void PluginsNextToTheExecutableAreUsed()
    {
        string plugins = Make("scrye", "plugins");
        // AppContext.BaseDirectory ends in a separator, so ask the way the app does.
        Assert.Equal(plugins, BundledPlugins.Find(Path.Combine(_root, "scrye") + Path.DirectorySeparatorChar));
    }

    [Fact]
    public void InAMacAppTheyAreInResources()
    {
        string exe = Make("Scrye.app", "Contents", "MacOS");
        string plugins = Make("Scrye.app", "Contents", "Resources", "plugins");
        Assert.Equal(plugins, BundledPlugins.Find(exe + Path.DirectorySeparatorChar));
    }

    [Fact]
    public void AnOrdinaryFolderWithNoPluginsNeverLooksOutsideItself()
    {
        string exe = Make("scrye");
        Make("Resources", "plugins");
        Assert.Equal(Path.Combine(exe, "plugins"), BundledPlugins.Find(exe));
    }
}

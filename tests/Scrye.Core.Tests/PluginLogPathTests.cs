using Scrye.Scripting.Plugins;
using Xunit;

namespace Scrye.Core.Tests;

/// <summary>scrye.log keeps one file per plugin PER CHARACTER, laid out like plugin-data.</summary>
public sealed class PluginLogPathTests
{
    [Fact]
    public void EachCharacterHasItsOwnLogFile()
    {
        string keyser = SessionPluginHost.LogPath("logs", "Keyser", "3s-chat");
        Assert.Equal(Path.Combine("logs", "Keyser", "3s-chat.log"), keyser);
        Assert.NotEqual(keyser, SessionPluginHost.LogPath("logs", "Goran", "3s-chat"));
    }

    [Fact]
    public void ANameThatIsNoFolderNameStaysOneFolder()
    {
        Assert.Equal(Path.Combine("logs", "a_b", "3s-chat.log"), SessionPluginHost.LogPath("logs", "a/b", "3s-chat"));
        Assert.Equal(Path.Combine("logs", "_", "3s-chat.log"), SessionPluginHost.LogPath("logs", " ", "3s-chat"));
    }
}

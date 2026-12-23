namespace Scrye.Core.Plugins;

/// <summary>
/// Where the plugins that ship with Scrye are. Next to the executable on Windows and Linux,
/// and in any build run from the output folder. In a macOS <c>.app</c> the executable is in
/// <c>Contents/MacOS</c>, which code signing expects to hold only code, so there they are in
/// <c>Contents/Resources/plugins</c> instead.
/// </summary>
public static class BundledPlugins
{
    /// <summary>The folder for an app whose executable is in <paramref name="baseDirectory"/>
    /// (<see cref="AppContext.BaseDirectory"/>). It need not exist: a copy with its plugins
    /// deleted gets the usual path back, and discovery finds nothing in it.</summary>
    public static string Find(string baseDirectory)
    {
        string dir = Path.TrimEndingDirectorySeparator(Path.GetFullPath(baseDirectory));
        string beside = Path.Combine(dir, "plugins");
        if (Directory.Exists(beside)) return beside;

        string? contents = Path.GetDirectoryName(dir);
        if (contents is null || Path.GetFileName(dir) != "MacOS" || Path.GetFileName(contents) != "Contents")
            return beside;
        return Path.Combine(contents, "Resources", "plugins");
    }
}

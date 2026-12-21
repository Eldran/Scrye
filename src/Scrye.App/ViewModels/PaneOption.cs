namespace Scrye.App.ViewModels;

/// <summary>
/// One row of the Panes menu (the ▾ beside the Panes toggle): an optional capture pane a
/// plugin offers, with whether it is on and the command that flips it.
///
/// <para>The rows come from a plugin's <c>plugin.&lt;id&gt;.panes</c> state value, the same
/// tab-separated shape as the Companion's <c>plugin.&lt;id&gt;.notify</c> rows -
/// <c>label \t detail \t on|off \t command</c>, one row a line. The command is the plugin's
/// own alias ("chat pane tells off"), run the way a panel link runs, so the host never has
/// to know what a tells pane is. A row whose state is not literally on or off, or that has no
/// command, is not shown: there would be nothing for the button to do.</para>
/// </summary>
public sealed record PaneOption(string Label, string Detail, bool IsOn, RelayCommand Toggle)
{
    public bool IsOff => !IsOn;
    public bool HasDetail => Detail.Length > 0;
}

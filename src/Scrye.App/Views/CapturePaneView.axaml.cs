using Avalonia.Controls;
using Scrye.App.ViewModels;

namespace Scrye.App.Views;

/// <summary>A capture pane's content: its lines, and its settings while they are open.</summary>
public partial class CapturePaneView : UserControl
{
    public CapturePaneView()
    {
        InitializeComponent();
        // A link in a pane runs as if typed. The pane knows its world, so this works in a
        // floating window too, where there is no world to find by walking up the tree.
        Terminal.CommandLinkClicked += (_, e) =>
            (DataContext as CapturePaneViewModel)?.LinkClicked?.Invoke(e.Command, e.Prompt);
    }
}

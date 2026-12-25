using Avalonia.Controls;
using Avalonia.Input;
using Scrye.App.ViewModels;

namespace Scrye.App.Views;

/// <summary>The inside of a plugin panel; see the markup.</summary>
public partial class HudPanelBody : UserControl
{
    public HudPanelBody() => InitializeComponent();

    /// <summary>Enter in a plugin HUD input widget submits its value (mirrors the command line;
    /// a KeyBinding proved unreliable inside the widget DataTemplate).</summary>
    private void OnInputWidgetKeyDown(object? sender, KeyEventArgs e)
    {
        if (sender is not TextBox box || box.DataContext is not InputWidgetViewModel vm) return;
        if (e.Key == Key.Enter)
        {
            vm.Text = box.Text ?? "";        // commit the latest keystrokes before submitting
            vm.SubmitCommand.Execute(null);
            e.Handled = true;
        }
    }
}

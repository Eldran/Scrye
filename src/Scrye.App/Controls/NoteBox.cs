using System;
using Avalonia.Controls;
using Scrye.App.ViewModels;
using Scrye.Core.Text;

namespace Scrye.App.Controls;

/// <summary>A page of notes: a text box whose right-click menu can also send to the MUD - what
/// is marked, or the line the caret is on.</summary>
public sealed class NoteBox : TextBox
{
    protected override Type StyleKeyOverride => typeof(TextBox);

    public NoteBox()
    {
        MenuItem Item(string header, Action act)
        {
            var mi = new MenuItem { Header = header };
            mi.Click += (_, _) => act();
            return mi;
        }
        MenuItem cut = Item("Cut", Cut), copy = Item("Copy", Copy), paste = Item("Paste", Paste);
        string sending = "";
        MenuItem send = Item("", () => (DataContext as NotesPageViewModel)?.Send(sending));
        var menu = new MenuFlyout();
        foreach (object o in new object[] { cut, copy, paste, Item("Select all", SelectAll), new Separator(), send })
            menu.Items.Add(o);
        menu.Opening += (_, _) =>
        {
            // taken when the menu opens, so what goes out is what its text said
            bool marked = !string.IsNullOrEmpty(SelectedText);
            sending = marked ? SelectedText : CaretLine();
            int n = PasteText.Lines(sending).Count;
            send.Header = !marked ? "Send this line to the MUD" : n == 1 ? "Send selection to the MUD" : $"Send {n} lines to the MUD";
            send.IsEnabled = n > 0;
            cut.IsEnabled = copy.IsEnabled = marked;
            paste.IsEnabled = CanPaste;
        };
        ContextFlyout = menu;
    }

    private string CaretLine()
    {
        string t = Text ?? "";
        int at = Math.Clamp(CaretIndex, 0, t.Length);
        int from = at == 0 ? 0 : t.LastIndexOfAny(['\r', '\n'], at - 1) + 1;
        int to = t.IndexOfAny(['\r', '\n'], at);
        return to < 0 ? t[from..] : t[from..to];
    }
}

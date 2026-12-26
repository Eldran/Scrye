using Scrye.Core.Session;
using Xunit;

namespace Scrye.Core.Tests;

/// <summary>The Notes pane's pages: nothing typed is lost, here or by another program.</summary>
public sealed class NoteFileTests : IDisposable
{
    private readonly string _dir = Path.Combine(Path.GetTempPath(), "scrye-notes-" + Guid.NewGuid().ToString("N"));
    private readonly DateTime _now = new(2026, 12, 26, 14, 50, 0);
    private string Mine => NoteFile.PathFor(_dir, "3Scapes.org", "Keyser");

    public void Dispose() { try { Directory.Delete(_dir, true); } catch { } }

    private void Elsewhere(string text)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(Mine)!);
        File.WriteAllText(Mine, text);
    }

    [Fact]
    public void EachCharacterHasAPageAndTheMudHasOne()
    {
        Assert.Equal(Path.Combine(_dir, "3scapes.org", "Keyser.txt"), Mine);
        Assert.Equal(Path.Combine(_dir, "3scapes.org", "_shared.txt"), NoteFile.PathFor(_dir, "3scapes.org", null));
        Assert.Equal("a_b.txt", Path.GetFileName(NoteFile.PathFor(_dir, "h", "a/b")));
    }

    [Fact]
    public void WhatIsTypedIsSavedAsPlainText()
    {
        NoteFile n = NoteFile.Open(Mine);
        Assert.False(n.Dirty);
        Assert.False(File.Exists(Mine));           // opening alone leaves nothing behind
        n.Text = "åäö\nkey under the mat";
        Assert.True(n.Dirty);
        Assert.True(n.Save(_now, out string? aside));
        Assert.Null(aside);
        Assert.False(n.Dirty);
        Assert.Equal("åäö\nkey under the mat", File.ReadAllText(Mine));
        n.Text = "";                               // cleared is saved too
        Assert.True(n.Save(_now, out _));
        Assert.Equal("", File.ReadAllText(Mine));
    }

    [Fact]
    public void TwoTabsShareOnePage()
    {
        NoteFile a = NoteFile.Open(Mine);
        a.Text = "unsaved";
        Assert.Same(a, NoteFile.Open(Mine));
        Assert.Equal("unsaved", a.Text);           // the second open did not read over it
    }

    [Fact]
    public void AppendStartsALineOfItsOwn()
    {
        NoteFile n = NoteFile.Open(Mine);
        n.Append("one");
        n.Text += "two";
        n.Append("three");
        string nl = Environment.NewLine;
        Assert.Equal($"one{nl}two{nl}three{nl}", n.Text);
    }

    [Fact]
    public void AnEditInAnotherProgramIsTakenIn()
    {
        Elsewhere("old");
        NoteFile n = NoteFile.Open(Mine);
        Elsewhere("new");
        n.Refresh();
        Assert.Equal("new", n.Text);
        Assert.False(n.Dirty);
    }

    [Fact]
    public void WhenBothChangedBothAreKept()
    {
        Elsewhere("old");
        NoteFile n = NoteFile.Open(Mine);
        n.Text = "mine";
        Elsewhere("theirs");
        n.Refresh();
        Assert.Equal("mine", n.Text);
        Assert.True(n.Save(_now, out string? aside));
        Assert.Equal("mine", File.ReadAllText(Mine));
        Assert.Equal("Keyser (changed elsewhere 2026-12-26 145000).txt", Path.GetFileName(aside));
        Assert.Equal("theirs", File.ReadAllText(aside!));
        n.Text = "mine again";                     // and only the once
        Assert.True(n.Save(_now, out aside));
        Assert.Null(aside);
    }

    [Fact]
    public void ASaveThatFailsSaysSoAndKeepsTheText()
    {
        Directory.CreateDirectory(_dir);
        File.WriteAllText(Path.Combine(_dir, "h"), "a file where the folder should be");
        NoteFile n = NoteFile.Open(NoteFile.PathFor(_dir, "h", "Keyser"));
        n.Text = "keep me";
        Assert.False(n.Save(_now, out _));
        Assert.NotNull(n.Error);
        Assert.True(n.Dirty);
        Assert.Equal("keep me", n.Text);
        File.Delete(Path.Combine(_dir, "h"));
        Assert.True(n.Save(_now, out _));
        Assert.Null(n.Error);
    }
}

using Scrye.Core.Plugins;
using Xunit;

namespace Scrye.Core.Tests;

/// <summary>The row formats of the API 1.26 widgets (<c>meters</c>, <c>stats</c>,
/// <c>entries</c>): what a plugin writes into one state path, as the desktop's controls read
/// it. Nothing a plugin writes may throw - a bad row costs a bar or a colour, not the panel.</summary>
public sealed class HudRowsTests
{
    [Fact]
    public void AMeterRowIsLabelValueMaxCaptionAndItsColours()
    {
        var rows = HudRows.Meters("Necro points\t1\t10\t1 / 10\t#1F5A3C\t#7FE0A8\terror\nRepower\t0\t100\t0%");
        Assert.Equal(2, rows.Count);
        Assert.Equal("Necro points", rows[0].Label);
        Assert.Equal(0.1, rows[0].Fraction, 6);
        Assert.Equal("1 / 10", rows[0].Caption);
        Assert.Equal("#1F5A3C", rows[0].From);
        Assert.Equal("#7FE0A8", rows[0].To);
        Assert.Equal("error", rows[0].CaptionColor);
        Assert.Null(rows[1].From);
        Assert.Null(rows[1].To);
        Assert.Equal(0, rows[1].Fraction);
    }

    [Fact]
    public void AMeterOverItsMaximumIsAFullBarAndABadNumberAnEmptyOne()
    {
        var rows = HudRows.Meters("To next\t400\t100\t400%\n\nBroken\tlots\t-5\t?\r\nShort");
        Assert.Equal(3, rows.Count);                      // the blank line is not a bar
        Assert.Equal(1, rows[0].Fraction);
        Assert.Equal(0, rows[1].Fraction);
        Assert.Equal(100, rows[1].Max);                   // a maximum that is not above zero is 100
        Assert.Equal("?", rows[1].Caption);               // the \r of a CRLF row is not kept
        Assert.Equal("Short", rows[2].Label);
        Assert.Equal("", rows[2].Caption);
        Assert.Empty(HudRows.Meters(null));
        Assert.Empty(HudRows.Meters(""));
    }

    [Fact]
    public void ABlankLineStartsANewRowOfTiles()
    {
        var groups = HudRows.Stats("Fuse HP\t0/100\nRegen\t+785\tsuccess\n\nWorth\t100\n \nVeil\t0\n\n");
        Assert.Equal(3, groups.Count);
        Assert.Equal(2, groups[0].Count);
        Assert.Equal("Regen", groups[0][1].Label);
        Assert.Equal("+785", groups[0][1].Value);
        Assert.Equal("success", groups[0][1].Color);
        Assert.Null(groups[0][0].Color);
        Assert.False(groups[0][0].HasPips);               // "0/100" is the VALUE here, not the dots
        Assert.Equal("Worth", Assert.Single(groups[1]).Label);
        Assert.Equal("Veil", Assert.Single(groups[2]).Label);
        Assert.Empty(HudRows.Stats(null));
    }

    [Theory]
    [InlineData("1/1", 1, 1)]
    [InlineData("0/5", 0, 5)]
    [InlineData("9/5", 5, 5)]            // never more filled than there are
    [InlineData("3/4000", 3, 12)]        // capped: a count is not a reason to draw thousands
    [InlineData("x/5", 0, 0)]
    [InlineData("-1/5", 0, 0)]
    [InlineData("2/0", 0, 0)]
    [InlineData("", 0, 0)]
    public void DotsAreHaveOverOf(string field, int have, int of)
    {
        StatRow tile = Assert.Single(Assert.Single(HudRows.Stats("Glamors\t0/5\twarning\t" + field)));
        Assert.Equal(have, tile.PipsHave);
        Assert.Equal(of, tile.PipsOf);
        Assert.Equal(of > 0, tile.HasPips);
        Assert.Equal(HudRows.MaxPips, 12);
    }

    [Fact]
    public void AnEntryIsTitleNoteBadgeAndTwoColours()
    {
        var rows = HudRows.Entries("Huge glutton\t\tbleeding\twarning\terror\n\nInvoke Prime\t2 charges\tready\tsuccess\nBert");
        Assert.Equal(3, rows.Count);
        Assert.Equal(new EntryRow("Huge glutton", "", "bleeding", "warning", "error"), rows[0]);
        Assert.Equal(new EntryRow("Invoke Prime", "2 charges", "ready", "success", null), rows[1]);
        Assert.Equal(new EntryRow("Bert", "", "", null, null), rows[2]);
        Assert.Empty(HudRows.Entries(null));
    }

    [Fact]
    public void AHashLineIsAHeadingAndAnAngleLineASubRow()
    {
        var rows = HudRows.Entries("# Science\t11 of 13 built\nAlloy Works\tstages 1-4 of 10\n> Smart Alloy\tT1\t100%\tsuccess\n#NotAHeading\n>NotASub");
        Assert.Equal(new[] { EntryKind.Heading, EntryKind.Row, EntryKind.Sub, EntryKind.Row, EntryKind.Row },
                     rows.Select(r => r.Kind).ToArray());
        Assert.Equal("Science", rows[0].Title);                // the mark is not part of the title
        Assert.Equal("11 of 13 built", rows[0].Note);
        Assert.Equal("Smart Alloy", rows[2].Title);
        Assert.Equal("100%", rows[2].Badge);
        Assert.Equal("#NotAHeading", rows[3].Title);           // the mark needs its space
        Assert.Equal(">NotASub", rows[4].Title);
    }

    [Fact]
    public void ABarLineIsTextUnderTheRowAboveKeptAsWritten()
    {
        var rows = HudRows.Entries("Wiremouth\tseen 5x\t12 kills\n|    @{dim}  3x@{}  @{accent,click=mapg path 42}The Pit@{}\tnot a field\n|\n| ");
        Assert.Equal(2, rows.Count);                            // "|" alone and "| " with nothing are blank
        Assert.Equal(EntryKind.Text, rows[1].Kind);
        // the indent and the tab are the line's own: it is one piece of markup, not fields
        Assert.Equal("   @{dim}  3x@{}  @{accent,click=mapg path 42}The Pit@{}\tnot a field", rows[1].Title);
        Assert.Equal("", rows[1].Note);
    }

    private static Scrye.Core.Text.Rgb? Tokens(string name) =>
        name == "warning" ? new Scrye.Core.Text.Rgb(0xE0, 0xA8, 0x30) : null;

    [Fact]
    public void AFieldWithNoMarkupComesBackAsItIs()
    {
        RichField f = HudRows.Field("Strip Mines", Tokens);
        Assert.Equal(new RichField("Strip Mines", null, false, null), f);
        Assert.Equal("", HudRows.Field(null, Tokens).Text);
        Assert.Equal("", HudRows.Field("", null).Text);
    }

    [Fact]
    public void AFieldsMarkupGivesItsColourWeightAndLink()
    {
        RichField f = HudRows.Field(
            "@{#5FA8F5,bold,menu=Upgrade Strip Mines to T3|cbuild build strip mines confirm,click=cbuild info strip mines}Strip Mines@{}", Tokens);
        Assert.Equal("Strip Mines", f.Text);
        Assert.Equal(new Scrye.Core.Text.Rgb(0x5F, 0xA8, 0xF5), f.Colour);
        Assert.True(f.Bold);
        Assert.NotNull(f.Link);
        Assert.Equal("cbuild info strip mines", f.Link!.Action);
        var entry = Assert.Single(f.Link.Menu!);
        Assert.Equal("Upgrade Strip Mines to T3", entry.Label);
        Assert.Equal("cbuild build strip mines confirm", entry.Command);

        // a theme token resolves through the host; plain words before a link keep no colour
        RichField warn = HudRows.Field("@{warning}pending T2@{}@{dim}, need 800@{}", Tokens);
        Assert.Equal("pending T2, need 800", warn.Text);
        Assert.Equal(new Scrye.Core.Text.Rgb(0xE0, 0xA8, 0x30), warn.Colour);
        Assert.False(warn.Bold);
        Assert.Null(warn.Link);

        RichField later = HudRows.Field("T1  @{#5FA8F5,click=crefine}Smart Alloy@{}", Tokens);
        Assert.Equal("T1  Smart Alloy", later.Text);
        Assert.Null(later.Colour);                              // the first words decide the colour
        Assert.Equal("crefine", later.Link!.Action);            // the first link is the field's link
    }

    [Fact]
    public void AnAtSignFromTheGameStaysAnAtSign()
    {
        Assert.Equal("Armour@smartalloy", HudRows.Field("Armour@@smartalloy", Tokens).Text);
        Assert.Equal("a @ b", HudRows.Field("a @ b", Tokens).Text);            // a stray one is itself
        Assert.Equal("@{oops", HudRows.Field("@{oops", Tokens).Text);          // broken markup is shown, not eaten
    }
    [Fact]
    public void AFieldInOneStyleHasNoSpansAndOneInSeveralKeepsEachStretch()
    {
        // one colour throughout: nothing to add to what the first run says
        Assert.Null(HudRows.Field("@{#30C060}460d@{}", Tokens).Spans);
        Assert.Null(HudRows.Field("plain words", Tokens).Spans);
        Assert.Null(HudRows.Field("@{#30C060}460d@{}  @{#30C060}10 timber@{}", Tokens).Spans);

        // what is covered in green, what is missing in red and bold: both are kept
        RichField cost = HudRows.Field("@{#30C060}1,104d@{}  @{#E05050,bold}10 timber@{}", Tokens);
        Assert.Equal("1,104d  10 timber", cost.Text);
        Assert.NotNull(cost.Colour);                       // the first run still names the field's colour
        Assert.NotNull(cost.Spans);
        Assert.Equal(2, cost.Spans!.Count);
        Assert.Equal((0, 6), (cost.Spans[0].Start, cost.Spans[0].Length));
        Assert.Equal((8, 9), (cost.Spans[1].Start, cost.Spans[1].Length));
        Assert.Equal("10 timber", cost.Text.Substring(cost.Spans[1].Start, cost.Spans[1].Length));
        Assert.NotEqual(cost.Spans[0].Colour, cost.Spans[1].Colour);
        Assert.False(cost.Spans[0].Bold);
        Assert.True(cost.Spans[1].Bold);

        // plain words beside coloured ones: the plain stretch has no colour of its own
        RichField note = HudRows.Field("7,600@{warning}   stored@{}", Tokens);
        Assert.Equal("7,600   stored", note.Text);
        Assert.Null(note.Colour);
        Assert.NotNull(note.Spans);
        Assert.Null(note.Spans![0].Colour);
        Assert.NotNull(note.Spans[1].Colour);

        // leading space the field loses moves the spans with the words
        RichField lead = HudRows.Field("  @{warning}slot 1  @{}pig x1", Tokens);
        Assert.Equal("slot 1  pig x1", lead.Text);
        Assert.Equal("slot 1  ", lead.Text.Substring(lead.Spans![0].Start, lead.Spans[0].Length));
        Assert.Equal("pig x1", lead.Text.Substring(lead.Spans[1].Start, lead.Spans[1].Length));
    }
}

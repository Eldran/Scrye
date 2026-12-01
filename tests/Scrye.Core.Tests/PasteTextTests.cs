using Scrye.Core.Text;
using Xunit;

namespace Scrye.Core.Tests;

public class PasteTextTests
{
    [Fact]
    public void One_line_stays_one_line()
        => Assert.Equal(new[] { "say hello" }, PasteText.Lines("say hello"));

    [Fact]
    public void A_trailing_line_break_does_not_make_a_second_line()
        => Assert.Equal(new[] { "say hello" }, PasteText.Lines("say hello\r\n"));

    [Fact]
    public void Every_line_ending_splits_and_a_blank_line_inside_is_kept()
        => Assert.Equal(new[] { "Title", "", "first", "second", "third" },
                        PasteText.Lines("Title\r\n\r\nfirst\nsecond\rthird\n\n  \n"));

    [Fact]
    public void Leading_spaces_of_a_line_are_kept()
        => Assert.Equal(new[] { "  indented", "x" }, PasteText.Lines("  indented\nx"));

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("\r\n\r\n")]
    public void Nothing_to_paste_is_no_lines(string? text)
        => Assert.Empty(PasteText.Lines(text));
}

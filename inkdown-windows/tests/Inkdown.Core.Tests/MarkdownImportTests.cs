using Inkdown.Core;

namespace Inkdown.Core.Tests;

public class MarkdownImportTests
{
    [Fact]
    public void ExtractsFrontmatterAndBody()
    {
        var imported = MarkdownImport.Parse("""
        ---
        title: "A note"
        tags:
          - one
          - two
        nested:
          key: value
        summary: >
          A folded
          summary
        ---
        # Heading

        Body text.
        """);
        Assert.Equal("A note", imported.Title);
        Assert.Equal("one, two", imported.Frontmatter!["tags"]);
        Assert.Equal("value", imported.Frontmatter["nested.key"]);
        Assert.Equal("A folded summary", imported.Frontmatter["summary"]);
        Assert.Equal("# Heading\n\nBody text.", imported.Body);
        Assert.DoesNotContain("title:", imported.Body);
    }

    [Fact]
    public void LeavesFilesWithoutFrontmatterAlone()
    {
        var source = "# Plain\n\nNo properties here.";
        var imported = MarkdownImport.Parse(source);
        Assert.Null(imported.Title);
        Assert.Null(imported.Frontmatter);
        Assert.Equal(source, imported.Body);
    }

    [Fact]
    public void UnterminatedFrontmatterIsTreatedAsBody()
    {
        var source = "---\ntitle: Unclosed\n\nText";
        var imported = MarkdownImport.Parse(source);
        Assert.Equal(source, imported.Body);
        Assert.Null(imported.Title);
    }
}

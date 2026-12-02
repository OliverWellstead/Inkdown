namespace Inkdown.Core;

public enum DiffLineKind
{
    Same,
    Added,
    Removed,
}

public sealed record DiffLine(DiffLineKind Kind, string Text, int? OldLine, int? NewLine);

/// <summary>Line diff for version history. LCS on a bounded middle section.</summary>
public static class TextDiff
{
    public static List<DiffLine> Lines(string oldText, string newText)
    {
        var oldLines = (oldText ?? "").Replace("\r\n", "\n").Replace('\r', '\n').Split('\n');
        var newLines = (newText ?? "").Replace("\r\n", "\n").Replace('\r', '\n').Split('\n');
        var result = new List<DiffLine>();

        var prefix = 0;
        while (prefix < oldLines.Length && prefix < newLines.Length
               && oldLines[prefix] == newLines[prefix]) prefix++;
        var suffix = 0;
        while (suffix < oldLines.Length - prefix && suffix < newLines.Length - prefix
               && oldLines[^(suffix + 1)] == newLines[^(suffix + 1)]) suffix++;

        for (var index = 0; index < prefix; index++)
            result.Add(new DiffLine(DiffLineKind.Same, oldLines[index], index + 1, index + 1));

        var oldMiddle = oldLines.Skip(prefix).Take(oldLines.Length - prefix - suffix).ToArray();
        var newMiddle = newLines.Skip(prefix).Take(newLines.Length - prefix - suffix).ToArray();
        var diff = Lcs(oldMiddle, newMiddle);
        var oldLineNumber = prefix + 1;
        var newLineNumber = prefix + 1;
        foreach (var (kind, text) in diff)
        {
            switch (kind)
            {
                case DiffLineKind.Same:
                    result.Add(new DiffLine(kind, text, oldLineNumber++, newLineNumber++));
                    break;
                case DiffLineKind.Removed:
                    result.Add(new DiffLine(kind, text, oldLineNumber++, null));
                    break;
                default:
                    result.Add(new DiffLine(kind, text, null, newLineNumber++));
                    break;
            }
        }

        for (var index = 0; index < suffix; index++)
        {
            var oldIndex = oldLines.Length - suffix + index;
            var newIndex = newLines.Length - suffix + index;
            result.Add(new DiffLine(DiffLineKind.Same, oldLines[oldIndex], oldIndex + 1, newIndex + 1));
        }
        return result;
    }

    private static List<(DiffLineKind Kind, string Text)> Lcs(string[] oldLines, string[] newLines)
    {
        // Bound the quadratic table so a huge note cannot freeze the UI.
        const int maximum = 1200;
        if (oldLines.Length > maximum || newLines.Length > maximum)
        {
            var fallback = new List<(DiffLineKind, string)>();
            foreach (var line in oldLines) fallback.Add((DiffLineKind.Removed, line));
            foreach (var line in newLines) fallback.Add((DiffLineKind.Added, line));
            return fallback;
        }
        var lengths = new int[oldLines.Length + 1, newLines.Length + 1];
        for (var i = oldLines.Length - 1; i >= 0; i--)
        {
            for (var j = newLines.Length - 1; j >= 0; j--)
            {
                lengths[i, j] = oldLines[i] == newLines[j]
                    ? lengths[i + 1, j + 1] + 1
                    : Math.Max(lengths[i + 1, j], lengths[i, j + 1]);
            }
        }
        var output = new List<(DiffLineKind, string)>();
        var x = 0;
        var y = 0;
        while (x < oldLines.Length && y < newLines.Length)
        {
            if (oldLines[x] == newLines[y])
            {
                output.Add((DiffLineKind.Same, oldLines[x]));
                x++;
                y++;
            }
            else if (lengths[x + 1, y] >= lengths[x, y + 1])
            {
                output.Add((DiffLineKind.Removed, oldLines[x]));
                x++;
            }
            else
            {
                output.Add((DiffLineKind.Added, newLines[y]));
                y++;
            }
        }
        while (x < oldLines.Length) output.Add((DiffLineKind.Removed, oldLines[x++]));
        while (y < newLines.Length) output.Add((DiffLineKind.Added, newLines[y++]));
        return output;
    }

    public static string PlainText(CanvasDocument document) => DocumentExport.Markdown(document);
}

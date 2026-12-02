using System.Globalization;
using System.Text;
using Inkdown.Core;
using SkiaSharp;

namespace Inkdown.Windows.Services;

/// <summary>A line of text placed on the rendered page, in page pixels.</summary>
public sealed record PdfTextRun(string Text, double X, double BaselineY, double FontSize);

/// <summary>
/// Writes the rendered paper surface to a paginated PDF. A4, Letter, and A3
/// use their PostScript point sizes; the infinite canvas prints on A4.
///
/// Each page carries an image of the paper plus an invisible text layer, so
/// text can be selected and searched even though the visual layout is the same
/// native renderer used on screen.
/// </summary>
public static class PdfExport
{
    public static void Write(byte[] pagePng, CanvasPageSize pageSize, string destination) =>
        Write(pagePng, pageSize, destination, Array.Empty<PdfTextRun>());

    public static void Write(byte[] pagePng, CanvasPageSize pageSize, string destination,
        IReadOnlyList<PdfTextRun> text)
    {
        using var bitmap = SKBitmap.Decode(pagePng)
            ?? throw new InvalidDataException("The page image could not be read.");
        var (paperWidth, paperHeight) = pageSize switch
        {
            CanvasPageSize.Letter => (612f, 792f),
            CanvasPageSize.A3 => (842f, 1191f),
            _ => (595f, 842f),
        };
        const float margin = 42f;
        var contentWidth = paperWidth - margin * 2;
        var contentHeight = paperHeight - margin * 2;
        var scale = contentWidth / bitmap.Width;
        var totalHeight = bitmap.Height * scale;

        using var output = new MemoryStream();
        var offsets = new List<long> { 0 };
        void Ascii(string value)
        {
            var bytes = Encoding.Latin1.GetBytes(value);
            output.Write(bytes);
        }
        void Object(int id, string body)
        {
            offsets.Add(output.Position);
            Ascii($"{id} 0 obj\n{body}\nendobj\n");
        }
        void StreamObject(int id, string dictionary, byte[] data)
        {
            offsets.Add(output.Position);
            Ascii($"{id} 0 obj\n<< {dictionary} /Length {data.Length} >>\nstream\n");
            output.Write(data);
            Ascii("\nendstream\nendobj\n");
        }

        Ascii("%PDF-1.4\n%\u00e2\u00e3\u00cf\u00d3\n");

        var pages = new List<(byte[] Jpeg, int Width, int Height, float SliceHeight, float SourceTop)>();
        var offset = 0f;
        do
        {
            var sliceHeight = Math.Min(contentHeight, totalHeight - offset);
            if (sliceHeight <= 0) break;
            var sourceTop = offset / scale;
            var sourceHeight = sliceHeight / scale;
            using var full = SKImage.FromBitmap(bitmap);
            using var subset = full.Subset(SKRectI.Create(0,
                (int)Math.Floor(sourceTop), bitmap.Width,
                Math.Max(1, (int)Math.Ceiling(sourceHeight))));
            using var data = subset?.Encode(SKEncodedImageFormat.Jpeg, 92);
            if (data is null) break;
            pages.Add((data.ToArray(), subset!.Width, subset.Height, sliceHeight, sourceTop));
            offset += sliceHeight;
        } while (offset < totalHeight);

        if (pages.Count == 0)
            throw new IOException("Could not paginate the PDF.");

        // Object ids: 1 catalog, 2 pages, 3 font, then page/content/image triples.
        var firstPageId = 4;
        Object(1, "<< /Type /Catalog /Pages 2 0 R >>");
        var kids = string.Join(" ", Enumerable.Range(0, pages.Count)
            .Select(index => $"{firstPageId + index * 3} 0 R"));
        Object(2, $"<< /Type /Pages /Kids [{kids}] /Count {pages.Count} >>");
        Object(3, "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>");

        for (var index = 0; index < pages.Count; index++)
        {
            var page = pages[index];
            var pageId = firstPageId + index * 3;
            var contentId = pageId + 1;
            var imageId = pageId + 2;
            var content = BuildContent(page, text, margin, paperWidth, paperHeight, scale);
            Object(pageId,
                $"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {Number(paperWidth)} {Number(paperHeight)}] "
                + $"/Resources << /XObject << /Im0 {imageId} 0 R >> /Font << /F1 3 0 R >> >> "
                + $"/Contents {contentId} 0 R >>");
            StreamObject(contentId, "", Encoding.Latin1.GetBytes(content));
            StreamObject(imageId,
                $"/Type /XObject /Subtype /Image /Width {page.Width} /Height {page.Height} "
                + "/ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode",
                page.Jpeg);
        }

        var xref = output.Position;
        Ascii($"xref\n0 {offsets.Count}\n");
        Ascii("0000000000 65535 f \n");
        for (var index = 1; index < offsets.Count; index++)
            Ascii($"{offsets[index]:0000000000} 00000 n \n");
        Ascii($"trailer\n<< /Size {offsets.Count} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n");
        File.WriteAllBytes(destination, output.ToArray());
    }

    private static string BuildContent((byte[] Jpeg, int Width, int Height, float SliceHeight,
        float SourceTop) page, IReadOnlyList<PdfTextRun> text, float margin,
        float paperWidth, float paperHeight, float scale)
    {
        var builder = new StringBuilder();
        builder.Append("q\n");
        builder.Append($"{Number(page.SliceHeight)} 0 0 {Number(page.SliceHeight)} {Number(margin)} ")
            .Append($"{Number(paperHeight - margin - page.SliceHeight)} cm\n");
        builder.Append("/Im0 Do\nQ\n");
        builder.Append("BT\n/F1 10 Tf\n3 Tr\n");
        foreach (var run in text)
        {
            if (string.IsNullOrWhiteSpace(run.Text)) continue;
            var relativeY = run.BaselineY - page.SourceTop;
            if (relativeY < 0 || relativeY > page.SliceHeight / scale) continue;
            var x = margin + run.X * scale;
            var y = margin + page.SliceHeight - relativeY * scale;
            var size = Math.Max(4, run.FontSize * scale * 0.8);
            builder.Append($"/F1 {Number((float)size)} Tf\n");
            builder.Append($"1 0 0 1 {Number((float)x)} {Number((float)y)} Tm\n");
            builder.Append('(').Append(Escape(run.Text)).Append(") Tj\n");
        }
        builder.Append("ET\n");
        return builder.ToString();
    }

    private static string Escape(string value)
    {
        var builder = new StringBuilder(value.Length);
        foreach (var character in value)
        {
            switch (character)
            {
                case '(':
                case ')':
                case '\\':
                    builder.Append('\\').Append(character);
                    break;
                case '\n':
                case '\r':
                    builder.Append(' ');
                    break;
                default:
                    builder.Append(character is >= ' ' and <= '\u00ff' ? character : '?');
                    break;
            }
        }
        return builder.ToString();
    }

    private static string Number(float value) =>
        value.ToString("0.###", CultureInfo.InvariantCulture);
}

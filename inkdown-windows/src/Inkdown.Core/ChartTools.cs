using System.Globalization;
using System.Text;

namespace Inkdown.Core;

public sealed class MarkdownTable
{
    public List<string> Header { get; }
    public List<List<string>> Rows { get; }
    public MarkdownTable(IEnumerable<string> header, IEnumerable<IEnumerable<string>> rows)
    {
        Header = header.ToList();
        Rows = rows.Select(row => row.ToList()).ToList();
    }

    public int ColumnCount => Header.Count;
    public string? Cell(int row, int column) =>
        row >= 0 && row < Rows.Count && column >= 0 && column < Rows[row].Count
            ? Rows[row][column] : null;
}

public static class ChartCsv
{
    public static string? DecodeText(byte[] data)
    {
        var bytes = data;
        if (bytes.Length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF)
            bytes = bytes[3..];
        try
        {
            var utf8 = new UTF8Encoding(false, true).GetString(bytes);
            return utf8;
        }
        catch
        {
            // Fall through to Latin-1 for spreadsheet exports.
        }
        return Encoding.Latin1.GetString(bytes);
    }

    public static MarkdownTable? Parse(string source)
    {
        var rows = ParseRows(source);
        if (rows.Count < 2 || rows[0].Count < 2) return null;
        var header = rows[0];
        var body = rows.Skip(1).Select(row =>
        {
            if (row.Count >= header.Count) return row.Take(header.Count).ToList();
            var copy = row.ToList();
            while (copy.Count < header.Count) copy.Add("");
            return copy;
        }).ToList();
        return new MarkdownTable(header, body);
    }

    public static ChartData? ParseChart(string source, string title = "Imported data")
    {
        var table = Parse(source);
        return table is null ? null : ChartTableBinding.Chart(table, title);
    }

    private static List<List<string>> ParseRows(string source)
    {
        var normalized = source.Replace("\r\n", "\n").Replace('\r', '\n');
        var rows = new List<List<string>>();
        var row = new List<string>();
        var field = new StringBuilder();
        var quoted = false;

        void FinishField()
        {
            row.Add(field.ToString().Trim());
            field.Clear();
        }

        void FinishRow()
        {
            FinishField();
            if (!(row.Count == 1 && row[0].Length == 0)) rows.Add(row.ToList());
            row.Clear();
        }

        for (var index = 0; index < normalized.Length; index++)
        {
            var c = normalized[index];
            if (quoted)
            {
                if (c == '"')
                {
                    if (index + 1 < normalized.Length && normalized[index + 1] == '"')
                    {
                        field.Append('"');
                        index++;
                    }
                    else
                    {
                        quoted = false;
                    }
                }
                else
                {
                    field.Append(c);
                }
            }
            else if (c == '"') quoted = true;
            else if (c == ',') FinishField();
            else if (c == '\n') FinishRow();
            else field.Append(c);
        }
        if (field.Length > 0 || row.Count > 0) FinishRow();
        return rows;
    }
}

public static class ChartTableBinding
{
    public static ChartData Chart(MarkdownTable table, string title = "Table chart", Guid? sourceTableID = null)
    {
        var labels = table.Rows.Select(row => row.FirstOrDefault()?.Trim() ?? "").ToList();
        var series = new List<ChartSeries>();
        for (var column = 1; column < table.ColumnCount; column++)
        {
            var name = column < table.Header.Count ? table.Header[column] : $"Series {column}";
            var values = table.Rows.Select(row => column < row.Count ? NumericValue(row[column]) : 0).ToList();
            series.Add(new ChartSeries
            {
                Name = string.IsNullOrWhiteSpace(name) ? $"Series {column}" : name,
                Values = values,
                ColorHex = ChartData.Palette[(column - 1) % ChartData.Palette.Length],
            });
        }
        return new ChartData
        {
            Title = title,
            Kind = ChartKind.Line,
            Labels = labels,
            Series = series,
            SourceTableID = sourceTableID,
            LiveSource = sourceTableID is not null,
        };
    }

    public static ChartData Updating(ChartData chart, MarkdownTable table)
    {
        var updated = InkdownJson.Deserialize<ChartData>(InkdownJson.Serialize(chart))!;
        updated.Labels = table.Rows.Select(row => row.FirstOrDefault()?.Trim() ?? "").ToList();
        var series = new List<ChartSeries>();
        for (var column = 1; column < table.ColumnCount; column++)
        {
            var existing = column - 1 < chart.Series.Count ? chart.Series[column - 1] : null;
            var name = column < table.Header.Count ? table.Header[column].Trim() : "";
            series.Add(new ChartSeries
            {
                Id = existing?.Id ?? Guid.NewGuid(),
                Name = string.IsNullOrWhiteSpace(name) ? $"Series {column}" : name,
                Values = table.Rows.Select(row => column < row.Count ? NumericValue(row[column]) : 0).ToList(),
                ColorHex = existing?.ColorHex ?? ChartData.Palette[(column - 1) % ChartData.Palette.Length],
                Expressions = existing?.Expressions,
            });
        }
        updated.Series = series;
        updated.Normalize();
        return updated;
    }

    public static double NumericValue(string text)
    {
        var clean = text.Trim().Replace(",", "").Replace("$", "").Replace("€", "").Replace("£", "");
        if (double.TryParse(clean, NumberStyles.Float, CultureInfo.InvariantCulture, out var value))
            return value;
        if (clean.EndsWith('%')
            && double.TryParse(clean[..^1], NumberStyles.Float, CultureInfo.InvariantCulture, out var percent))
            return percent / 100;
        return 0;
    }
}

public static class ChartGeometry
{
    /// <summary>Normalised log domain: a non-positive bound is repaired from the data.</summary>
    public static (double Min, double Max) LogDomain(double min, double max, double dataMin, double dataMax)
    {
        var low = min;
        var high = max;
        var positiveData = dataMin > 0 ? dataMin : dataMax > 0 ? dataMax / 1000 : 0.1;
        if (low <= 0) low = Math.Max(positiveData, high > 0 ? high / 1000 : 0.1);
        if (high <= 0) high = low * 10;
        if (high <= low) high = low * 10;
        return (low, high);
    }

    public static (double Min, double Max) ValueRange(ChartData chart)
    {
        var values = chart.Series.SelectMany(series => series.Values).Where(double.IsFinite).ToList();
        if (chart.ErrorBars is not null)
        {
            values.AddRange(chart.ErrorBars.SelectMany(bar => bar.Lower.Concat(bar.Upper)).Where(double.IsFinite));
        }
        var min = values.Count == 0 ? 0 : values.Min();
        var max = values.Count == 0 ? 1 : values.Max();
        if (chart.YAxisRange is not null)
        {
            var range = chart.YAxisRange.Normalized();
            min = range.Min;
            max = range.Max;
        }
        if (min == max) { min -= 1; max += 1; }
        if (chart.UsesLogarithmicY)
        {
            var dataMin = values.Where(v => v > 0).DefaultIfEmpty(0.1).Min();
            var dataMax = values.Where(v => v > 0).DefaultIfEmpty(1).Max();
            if (chart.YAxisRange is not null)
                (min, max) = LogDomain(chart.YAxisRange.Normalized().Min, chart.YAxisRange.Normalized().Max, dataMin, dataMax);
            else
            {
                var low = values.Where(v => v > 0).DefaultIfEmpty(0.1).Min();
                var high = values.Where(v => v > 0).DefaultIfEmpty(1).Max();
                (min, max) = LogDomain(low, high == low ? low * 10 : high, low, high);
            }
        }
        var padding = (max - min) * 0.08;
        return (min - (chart.UsesLogarithmicY ? 0 : padding), max + padding);
    }

    public static (double X, double Y) Project(double x, double y, double minX, double maxX,
        double minY, double maxY, double left, double top, double width, double height, bool logY)
    {
        var px = maxX == minX ? 0 : (x - minX) / (maxX - minX);
        double py;
        if (logY && y > 0 && minY > 0)
        {
            py = (Math.Log(y) - Math.Log(minY)) / (Math.Log(maxY) - Math.Log(minY));
        }
        else
        {
            py = maxY == minY ? 0 : (y - minY) / (maxY - minY);
        }
        return (left + px * width, top + height - py * height);
    }
}

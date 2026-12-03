using System.Globalization;
using System.Runtime.CompilerServices;
using System.Text.RegularExpressions;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Media;
using Avalonia.Media.Imaging;
using Inkdown.Core;
using Inkdown.Windows.Rendering;

namespace Inkdown.Windows.Controls;

/// <summary>
/// Lays out and paints Markdown on the page with native text rendering. It
/// deliberately mirrors the block grammar in <see cref="MarkdownParser"/> so
/// preview, export, search, and editing never disagree.
/// </summary>
public sealed record MarkdownTextRun(string Text, double X, double Baseline, double Height);

public sealed class MarkdownPresenter : Control
{
    private static readonly FontFamily SansFamily = new("Segoe UI");
    private static readonly FontFamily MonoFamily = new("Cascadia Mono, Consolas");
    private static readonly FontFamily MathFamily = new("Cambria Math, Times New Roman");

    private readonly List<LineElement> _lines = new();
    private readonly List<Decoration> _decorations = new();
    private readonly List<TableElement> _tables = new();
    private readonly List<ImageElement> _images = new();
    private readonly List<RuleElement> _rules = new();
    private readonly List<EmbedHit> _embeds = new();
    private readonly List<MathElement> _math = new();
    private readonly List<DiagramElement> _diagrams = new();
    private static readonly ConditionalWeakTable<FormattedText, string> TextSources = new();

    /// <summary>Shaped words, reused across layouts and across paragraph views.
    /// Every edit rebuilds the page's presenters, so a per-instance cache starts
    /// empty each time; sharing it is what keeps large notes responsive. Only
    /// tokens that are never measured with a <see cref="FormattedText.MaxTextWidth"/>
    /// go in here.</summary>
    private static readonly Dictionary<(string Text, double Size, InlineStyle Style, bool Heading, string Family, string Brush), FormattedText> WordCache = new();
    private const int WordCacheLimit = 30_000;
    private double _height;
    private double _layoutWidth = -1;
    private string _layoutKey = "";

    private string _markdown = "";
    private double _baseFontSize = 16;
    private ReadingAid _readingAid = ReadingAid.Standard;
    private ColorVisionMode _colorVision = ColorVisionMode.Standard;
    private bool _dark;
    private double _measure;

    public MarkdownPresenter()
    {
        ClipToBounds = false;
        Focusable = false;
    }

    public string Markdown
    {
        get => _markdown;
        set
        {
            if (_markdown == value) return;
            _markdown = value ?? "";
            InvalidateLayout();
        }
    }

    public double BaseFontSize
    {
        get => _baseFontSize;
        set
        {
            if (Math.Abs(_baseFontSize - value) < 0.01) return;
            _baseFontSize = value;
            InvalidateLayout();
        }
    }

    public ReadingAid ReadingAid
    {
        get => _readingAid;
        set
        {
            if (_readingAid == value) return;
            _readingAid = value;
            InvalidateLayout();
        }
    }

    public ColorVisionMode ColorVision
    {
        get => _colorVision;
        set
        {
            if (_colorVision == value) return;
            _colorVision = value;
            InvalidateLayout();
        }
    }

    public bool Dark
    {
        get => _dark;
        set
        {
            if (_dark == value) return;
            _dark = value;
            InvalidateLayout();
        }
    }

    public Func<string, Bitmap?>? ImageResolver { get; set; }

    /// <summary>Raised when an embedded PDF, audio, video, note, or file card
    /// is clicked. The page handles it by opening the local asset.</summary>
    public event EventHandler<MarkdownEmbed>? EmbedActivated;

    public double ContentHeight => _height;

    /// <summary>True when the laid-out width no longer matches, either because
    /// the presenter changed or because it has never been measured.</summary>
    public bool NeedsLayout(double width) =>
        _layoutWidth < 0 || Math.Abs(_layoutWidth - width) > 0.5;

    /// <summary>Text runs in presenter coordinates, used to build the
    /// selectable PDF text layer.</summary>
    public IReadOnlyList<MarkdownTextRun> TextRuns()
    {
        var runs = new List<MarkdownTextRun>();
        foreach (var line in _lines)
        {
            foreach (var run in line.Runs)
            {
                if (!TextSources.TryGetValue(run.Text, out var value)
                    || string.IsNullOrWhiteSpace(value)) continue;
                runs.Add(new MarkdownTextRun(value, run.X, line.Y + line.Baseline,
                    run.Text.Height));
            }
        }
        return runs;
    }

    public void InvalidateLayout()
    {
        _layoutWidth = -1;
        InvalidateMeasure();
        InvalidateVisual();
    }

    protected override Size MeasureOverride(Size availableSize)
    {
        var width = double.IsFinite(availableSize.Width) && availableSize.Width > 0
            ? availableSize.Width
            : Bounds.Width > 0 ? Bounds.Width : 560;
        if (Math.Abs(width - _layoutWidth) < 0.5)
            return new Size(width, _height);
        BuildLayout(width);
        _layoutWidth = width;
        return new Size(width, _height);
    }

    private double Scale => _readingAid.SizeScale();
    private double BodySize => _baseFontSize * Scale;
    private double LineSpacing => 1.42 + (_readingAid == ReadingAid.Standard ? 0 : _readingAid == ReadingAid.Comfortable ? 0.38 : 0.62);

    private string TextHex => _dark ? "#EEEAE2" : "#26241F";
    private string MutedHex => _dark ? "#A8A399" : "#6B675E";
    private string RuleHex => _dark ? "#3A3730" : "#DED9CF";
    private string CodeBackgroundHex => _dark ? "#1C1C1A" : "#F1EEE7";
    private string TableHeaderHex => _dark ? "#1F1F1D" : "#F4F1EA";
    private string HighlightHex => _dark ? "#5C4F1E" : "#FFE9A8";
    private string AccentHex => _colorVision == ColorVisionMode.Standard
        ? (_dark ? "#7DCE9F" : "#2F6B4F")
        : (_dark ? _colorVision.PageAccentDarkHex() : _colorVision.PageAccentHex());

    private IBrush Brush(string hex) => new SolidColorBrush(Color.Parse(hex));
    private IBrush TextBrush => Brush(TextHex);
    private IBrush MutedBrush => Brush(MutedHex);
    private IBrush AccentBrush => Brush(AccentHex);
    private IBrush CodeBrush => Brush(CodeBackgroundHex);
    private IBrush RuleBrush => Brush(RuleHex);

    private static Typeface Typeface(InlineStyle style, bool heading = false)
    {
        var weight = style is InlineStyle.Bold or InlineStyle.BoldItalic || heading
            ? FontWeight.SemiBold : FontWeight.Normal;
        var fontStyle = style is InlineStyle.Italic or InlineStyle.BoldItalic
            ? FontStyle.Italic : FontStyle.Normal;
        return new Typeface(SansFamily, fontStyle, weight);
    }

    private FormattedText Text(string value, double size, IBrush? brush = null,
        InlineStyle style = InlineStyle.Normal, bool heading = false, FontFamily? family = null)
    {
        var typeface = family is null
            ? Typeface(style, heading)
            : new Typeface(family,
                style is InlineStyle.Italic or InlineStyle.BoldItalic ? FontStyle.Italic : FontStyle.Normal,
                style is InlineStyle.Bold or InlineStyle.BoldItalic ? FontWeight.SemiBold : FontWeight.Normal);
        var formatted = new FormattedText(value, CultureInfo.CurrentCulture, FlowDirection.LeftToRight,
            typeface, size, brush ?? TextBrush);
        TextSources.AddOrUpdate(formatted, value);
        return formatted;
    }

    private FormattedText Word(string value, double size, IBrush brush, InlineStyle style,
        bool heading, FontFamily? family, string brushHex)
    {
        var key = (value, size, style, heading, family?.Name ?? "", brushHex);
        if (WordCache.TryGetValue(key, out var cached)) return cached;
        var formatted = Text(value, size, brush, style, heading, family);
        if (WordCache.Count >= WordCacheLimit) WordCache.Clear();
        WordCache[key] = formatted;
        return formatted;
    }

    private void BuildLayout(double width)
    {
        var key = string.Join("|", Markdown, width, BodySize, _readingAid, _dark, _colorVision);
        if (key == _layoutKey && Math.Abs(width - _measure) < 0.01) return;
        _layoutKey = key;
        _measure = width;
        _lines.Clear();
        _decorations.Clear();
        _tables.Clear();
        _images.Clear();
        _rules.Clear();
        _embeds.Clear();
        _math.Clear();
        _diagrams.Clear();
        _height = 0;

        var blocks = MarkdownParser.Parse(Markdown);
        var y = 0.0;
        foreach (var block in blocks)
        {
            switch (block)
            {
                case HeadingBlock heading:
                {
                    var size = BodySize * heading.Level switch
                    {
                        1 => 1.75,
                        2 => 1.36,
                        3 => 1.16,
                        4 => 1.06,
                        _ => 1.0,
                    };
                    y += heading.Level == 1 ? 2 : 10 * Scale;
                    AddWrapped(InlineParser.Parse(heading.Text), width, size,
                        style: InlineStyle.Bold, heading: true, spacing: 0);
                    y = _height;
                    y += (heading.Level == 1 ? 10 : 6) * Scale;
                    _height = y;
                    break;
                }
                case ParagraphBlock paragraph:
                {
                    AddWrapped(InlineParser.Parse(paragraph.Text), width, BodySize);
                    y = _height + 9 * Scale * _readingAid.ParagraphSpacingScale();
                    _height = y;
                    break;
                }
                case ListBlock list:
                {
                    var itemWidth = width - 26 * Scale;
                    var index = 1;
                    foreach (var item in list.Items)
                    {
                        var indent = Math.Clamp(item.Level, 0, 6) * 18 * Scale;
                        var prefix = item.Checked switch
                        {
                            true => "☑",
                            false => "☐",
                            _ => item.Ordered == true ? $"{index}." : "•",
                        };
                        var prefixText = Text(prefix, BodySize, item.Checked is null ? AccentBrush : MutedBrush,
                            InlineStyle.Bold);
                        _lines.Add(new LineElement
                        {
                            Y = _height,
                            Height = BodySize * LineSpacing,
                            Baseline = prefixText.Baseline,
                            Runs = new List<LineRun>
                            {
                                new() { Text = prefixText, X = indent, Style = InlineStyle.Bold },
                            },
                        });
                        AddWrapped(InlineParser.Parse(item.Text), itemWidth - 26 * Scale - indent,
                            BodySize, xOffset: 26 * Scale + indent);
                        index++;
                        _height += 5 * Scale;
                    }
                    _height += 5 * Scale;
                    y = _height;
                    break;
                }
                case QuoteBlock quote:
                {
                    var start = _height;
                    AddWrapped(InlineParser.Parse(quote.Text), width - 22 * Scale,
                        BodySize, muted: true, xOffset: 18 * Scale);
                    var end = _height;
                    _decorations.Add(new Decoration
                    {
                        Rect = new Rect(2, start + 2, 3, Math.Max(6, end - start - 6)),
                        Fill = Brush(_dark ? "#575147" : "#C9BDA9"),
                        Radius = 2,
                    });
                    _height = end + 8 * Scale;
                    y = _height;
                    break;
                }
                case CodeBlock code:
                {
                    AddCodeBlock(code.Content, code.Language, width, ref y);
                    _height = y;
                    break;
                }
                case RuleBlock:
                {
                    _height += 8 * Scale;
                    _rules.Add(new RuleElement { Y = _height, X1 = 0, X2 = width, Brush = RuleBrush });
                    _height += 10 * Scale;
                    y = _height;
                    break;
                }
                case MathBlock math:
                {
                    var layout = CreateMathLayout(math.Latex, width - 8);
                    if (layout is not null)
                    {
                        var x = Math.Max(0, (width - layout.Width) / 2);
                        var baseline = _height + layout.Ascent + 4 * Scale;
                        _math.Add(new MathElement(layout, x, baseline));
                        _height = baseline + layout.Descent + 12 * Scale;
                        y = _height;
                        break;
                    }
                    var display = MathText.ToDisplay(math.Latex);
                    var text = Text(display, BodySize * 1.12, AccentBrush, InlineStyle.Normal,
                        family: MathFamily);
                    var fallbackX = Math.Max(0, (width - text.Width) / 2);
                    _lines.Add(new LineElement
                    {
                        Y = _height + 4 * Scale,
                        Height = text.Height + 4,
                        Baseline = text.Baseline,
                        Runs = new List<LineRun> { new() { Text = text, X = fallbackX, Style = InlineStyle.Math } },
                    });
                    _height += text.Height + 14 * Scale;
                    y = _height;
                    break;
                }
                case TableBlock table:
                {
                    AddTable(table, width, ref y);
                    _height = y;
                    break;
                }
                case ImageBlock image:
                {
                    AddImageBlock(image, width, ref y);
                    _height = y;
                    break;
                }
                case HtmlBlock html:
                {
                    var plain = MarkdownSyntax.PlainInline(html.Html);
                    if (plain.Length > 0)
                    {
                        AddWrapped(new List<InlineSpan> { new(plain, InlineStyle.Normal) }, width,
                            BodySize * 0.95, muted: true);
                        _height += 8 * Scale;
                    }
                    y = _height;
                    break;
                }
                case MermaidBlock mermaid:
                {
                    var diagram = MermaidLayout.TryCreate(mermaid.Source, BodySize * 0.82, width);
                    if (diagram is not null)
                    {
                        _diagrams.Add(new DiagramElement(diagram,
                            Math.Max(0, (width - diagram.Width) / 2), _height + 4 * Scale));
                        _height += diagram.Height + 14 * Scale;
                        y = _height;
                        break;
                    }
                    AddCodeBlock(mermaid.Source, "mermaid", width, ref y);
                    _height = y;
                    break;
                }
                case EmbedBlock embed:
                {
                    var start = _height;
                    if (embed.Embed.Kind == MarkdownEmbedKind.Image
                        && ImageResolver?.Invoke(Path.GetFileName(MarkdownSyntax.Destination(embed.Embed.Target)))
                            is { } embeddedBitmap)
                    {
                        var maxWidth = Math.Min(width, 620);
                        var scale = Math.Min(1.0, maxWidth / embeddedBitmap.PixelSize.Width);
                        var displayWidth = embeddedBitmap.PixelSize.Width * scale;
                        var displayHeight = embeddedBitmap.PixelSize.Height * scale;
                        if (displayHeight > 520)
                        {
                            scale = 520.0 / embeddedBitmap.PixelSize.Height;
                            displayWidth = embeddedBitmap.PixelSize.Width * scale;
                            displayHeight = 520;
                        }
                        var rect = new Rect((width - displayWidth) / 2, _height + 2, displayWidth, displayHeight);
                        _images.Add(new ImageElement { Bitmap = embeddedBitmap, Rect = rect });
                        _embeds.Add(new EmbedHit(rect, embed.Embed));
                        _height += displayHeight + 12;
                        if (embed.Embed.Label is { Length: > 0 } captionText)
                        {
                            var caption = Text(captionText, BodySize * 0.76, MutedBrush);
                            caption.MaxTextWidth = width;
                            _lines.Add(new LineElement
                            {
                                Y = _height, Height = caption.Height, Baseline = caption.Baseline,
                                Runs = new List<LineRun>
                                {
                                    new()
                                    {
                                        Text = caption,
                                        X = Math.Max(0, (width - caption.Width) / 2),
                                    },
                                },
                            });
                            _height += caption.Height + 2;
                        }
                        _height += 6 * Scale;
                        y = _height;
                        break;
                    }
                    var title = Text(embed.Embed.DisplayTitle, BodySize * 0.92, AccentBrush);
                    var meta = Text($"{embed.Embed.Kind} · click to open", BodySize * 0.75, MutedBrush);
                    var card = new Rect(0, start, width, Math.Max(42, title.Height + meta.Height + 18));
                    _embeds.Add(new EmbedHit(card, embed.Embed));
                    _decorations.Add(new Decoration
                    {
                        Rect = card,
                        Fill = Brush(_dark ? "#1B221C" : "#F4F8F4"),
                        Radius = 6,
                    });
                    _lines.Add(new LineElement
                    {
                        Y = start + 7,
                        Height = title.Height,
                        Baseline = title.Baseline,
                        Runs = new List<LineRun> { new() { Text = title, X = 10, Style = InlineStyle.Link } },
                    });
                    _lines.Add(new LineElement
                    {
                        Y = start + title.Height + 9,
                        Height = meta.Height,
                        Baseline = meta.Baseline,
                        Runs = new List<LineRun> { new() { Text = meta, X = 10, Style = InlineStyle.Normal } },
                    });
                    _height = start + Math.Max(42, title.Height + meta.Height + 20);
                    y = _height + 4;
                    _height = y;
                    break;
                }
                case CalloutBlock callout:
                {
                    var start = _height;
                    var titleText = Text(callout.Title, BodySize * 0.98, AccentBrush,
                        InlineStyle.Bold, heading: true);
                    _lines.Add(new LineElement
                    {
                        Y = start + 10 * Scale,
                        Height = titleText.Height,
                        Baseline = titleText.Baseline,
                        Runs = new List<LineRun> { new() { Text = titleText, X = 16, Style = InlineStyle.Bold } },
                    });
                    var bodyStart = start + 10 * Scale + titleText.Height + 3;
                    var previousHeight = _height;
                    _height = bodyStart;
                    AddWrapped(InlineParser.Parse(callout.Text), width - 30 * Scale,
                        BodySize * 0.96, xOffset: 16 * Scale);
                    var end = _height;
                    _decorations.Add(new Decoration
                    {
                        Rect = new Rect(0, start, width, Math.Max(40, end - start + 10)),
                        Fill = Brush(_dark ? "#1B241E" : "#F2F8F4"),
                        Radius = 4,
                    });
                    _decorations.Add(new Decoration
                    {
                        Rect = new Rect(0, start, 3, Math.Max(40, end - start + 10)),
                        Fill = AccentBrush,
                        Radius = 1,
                    });
                    _height = end + 14 * Scale;
                    y = _height;
                    break;
                }
                case FootnoteBlock footnote:
                {
                    AddWrapped(new List<InlineSpan>
                    {
                        new($"{footnote.Id}. ", InlineStyle.Bold),
                        new(footnote.Text, InlineStyle.Normal),
                    }, width, BodySize * 0.82, muted: true);
                    _height += 4;
                    y = _height;
                    break;
                }
                case FrontmatterBlock frontmatter:
                {
                    var start = _height;
                    var rows = frontmatter.Values.OrderBy(pair => pair.Key, StringComparer.Ordinal).ToList();
                    var rowHeight = BodySize * 0.82 * 1.55;
                    _decorations.Add(new Decoration
                    {
                        Rect = new Rect(0, start, width, Math.Max(1, rows.Count * rowHeight + 8)),
                        Fill = Brush(_dark ? "#191917" : "#F7F4ED"),
                        Radius = 4,
                    });
                    var rowY = start + 4;
                    foreach (var pair in rows)
                    {
                        var keyText = Text(pair.Key, BodySize * 0.78, MutedBrush, InlineStyle.Bold);
                        var value = Text(MarkdownSyntax.PlainInline(pair.Value), BodySize * 0.78, TextBrush);
                        _lines.Add(new LineElement
                        {
                            Y = rowY, Height = keyText.Height, Baseline = keyText.Baseline,
                            Runs = new List<LineRun>
                            {
                                new() { Text = keyText, X = 8, Style = InlineStyle.Bold },
                                new() { Text = value, X = 150, Style = InlineStyle.Normal },
                            },
                        });
                        rowY += rowHeight;
                    }
                    _height = rowY + 8;
                    y = _height;
                    break;
                }
            }
        }
        _height += 4;
    }

    private void AddWrapped(List<InlineSpan> spans, double maxWidth, double size,
        InlineStyle style = InlineStyle.Normal, bool heading = false, bool muted = false,
        double xOffset = 0, bool advance = true, double spacing = 0)
    {
        if (maxWidth <= 4) return;
        var runs = new List<LineRun>();
        var lineTop = _height;
        var lineHeight = size * LineSpacing;
        var cursor = 0.0;

        void Flush()
        {
            if (runs.Count == 0) return;
            var runBaseline = runs.Max(run => run.Text.Baseline);
            _lines.Add(new LineElement
            {
                Y = lineTop,
                Height = lineHeight,
                Baseline = runBaseline,
                Runs = runs.ToList(),
            });
            runs.Clear();
            cursor = 0;
            lineTop += lineHeight;
        }

        foreach (var span in spans)
        {
            if (string.IsNullOrEmpty(span.Text)) continue;
            var spanStyle = span.Style == InlineStyle.Normal ? style : span.Style;
            var spanSize = span.Style == InlineStyle.Code ? size * 0.88 : size;
            var family = span.Style switch
            {
                InlineStyle.Code => MonoFamily,
                InlineStyle.Math => MathFamily,
                _ => null,
            };
            var (brush, brushHex) = span.Style switch
            {
                InlineStyle.Math or InlineStyle.Link => ((IBrush)AccentBrush, AccentHex),
                _ => muted ? ((IBrush)MutedBrush, MutedHex) : ((IBrush)TextBrush, TextHex),
            };
            var pieces = span.Text.Replace("\n", " ").Split(' ');
            for (var piece = 0; piece < pieces.Length; piece++)
            {
                var word = pieces[piece];
                var suffix = piece < pieces.Length - 1 ? " " : "";
                if (word.Length == 0 && suffix.Length == 0) continue;
                var token = word + suffix;
                var formatted = Word(token, spanSize, brush, spanStyle, heading, family, brushHex);
                // FormattedText.Width drops the trailing space, so advancing by it
                // would run every word into the next one. The token carries the
                // word gap, so advance by the full measured width.
                var tokenWidth = formatted.WidthIncludingTrailingWhitespace;
                if (cursor + tokenWidth > maxWidth && runs.Count > 0)
                    Flush();
                runs.Add(new LineRun
                {
                    Text = formatted,
                    X = xOffset + cursor,
                    Style = spanStyle,
                });
                cursor += tokenWidth;
            }
        }
        Flush();
        if (advance) _height = lineTop + spacing;
    }

    private void AddCodeBlock(string content, string? language, double width, ref double y)
    {
        var start = _height;
        var size = BodySize * 0.86;
        var lineHeight = size * 1.5;
        var lines = content.Replace("\r\n", "\n").Split('\n');
        var label = string.IsNullOrWhiteSpace(language) ? null : language;
        var topPadding = label is null ? 10.0 : 28.0;
        var height = topPadding + Math.Max(1, lines.Length) * lineHeight + 8;
        _decorations.Add(new Decoration
        {
            Rect = new Rect(0, start, width, height),
            Fill = CodeBrush,
            Radius = 6,
        });
        if (label is not null)
        {
            var labelText = Text(label.ToUpperInvariant(), BodySize * 0.68, MutedBrush, InlineStyle.Bold);
            _lines.Add(new LineElement
            {
                Y = start + 7, Height = labelText.Height, Baseline = labelText.Baseline,
                Runs = new List<LineRun> { new() { Text = labelText, X = 12, Style = InlineStyle.Normal } },
            });
        }
        var lineY = start + topPadding;
        foreach (var line in lines)
        {
            var formatted = Text(line.Length == 0 ? " " : line, size, TextBrush, InlineStyle.Normal,
                family: MonoFamily);
            _lines.Add(new LineElement
            {
                Y = lineY, Height = lineHeight, Baseline = formatted.Baseline,
                Runs = new List<LineRun> { new() { Text = formatted, X = 12, Style = InlineStyle.Code } },
            });
            lineY += lineHeight;
        }
        _height = start + height + 12 * Scale;
        y = _height;
    }

    private void AddTable(TableBlock table, double width, ref double y)
    {
        var start = _height;
        var columns = Math.Max(1, table.Headers.Length);
        var columnWidth = width / columns;
        var size = BodySize * 0.84;
        var cellPadding = 7.0;
        var headerTexts = new List<FormattedText>();
        var headerHeight = 0.0;
        for (var column = 0; column < columns; column++)
        {
            var text = Text(table.Headers[column].Length == 0 ? " " : MarkdownSyntax.PlainInline(table.Headers[column]),
                size, TextBrush, InlineStyle.Bold);
            text.MaxTextWidth = Math.Max(10, columnWidth - cellPadding * 2);
            headerTexts.Add(text);
            headerHeight = Math.Max(headerHeight, text.Height);
        }
        var rowTexts = new List<List<FormattedText>>();
        var rowHeights = new List<double>();
        foreach (var row in table.Rows)
        {
            var cells = new List<FormattedText>();
            var height = 0.0;
            for (var column = 0; column < columns; column++)
            {
                var value = column < row.Length ? row[column] : "";
                var text = Text(MarkdownSyntax.PlainInline(value), size, TextBrush);
                text.MaxTextWidth = Math.Max(10, columnWidth - cellPadding * 2);
                cells.Add(text);
                height = Math.Max(height, text.Height);
            }
            rowTexts.Add(cells);
            rowHeights.Add(height + cellPadding * 2);
        }
        var totalHeight = headerHeight + cellPadding * 2 + rowHeights.Sum();
        _tables.Add(new TableElement
        {
            X = 0,
            Y = start,
            Width = width,
            ColumnWidth = columnWidth,
            Header = headerTexts,
            Rows = rowTexts,
            RowHeights = rowHeights,
            HeaderHeight = headerHeight + cellPadding * 2,
            CellPadding = cellPadding,
            Border = RuleBrush,
            HeaderFill = Brush(TableHeaderHex),
            Alignments = table.Alignments,
        });
        _height = start + totalHeight + 14 * Scale;
        y = _height;
    }

    private void AddImageBlock(ImageBlock image, double width, ref double y)
    {
        var destination = MarkdownSyntax.Destination(image.Source);
        var name = Path.GetFileName(destination);
        var bitmap = ImageResolver?.Invoke(name);
        if (bitmap is null)
        {
            var start = _height;
            var label = Text($"Image · {image.Alt}".Trim(), BodySize * 0.82, MutedBrush, InlineStyle.Italic);
            label.MaxTextWidth = width - 20;
            _decorations.Add(new Decoration
            {
                Rect = new Rect(0, start, width, Math.Max(38, label.Height + 18)),
                Fill = Brush(_dark ? "#191917" : "#F5F2EB"),
                Radius = 5,
            });
            _lines.Add(new LineElement
            {
                Y = start + 9, Height = label.Height, Baseline = label.Baseline,
                Runs = new List<LineRun> { new() { Text = label, X = 10, Style = InlineStyle.Normal } },
            });
            _height = start + Math.Max(38, label.Height + 20) + 10;
            y = _height;
            return;
        }
        var maxWidth = Math.Min(width, 620);
        var scale = Math.Min(1.0, maxWidth / bitmap.PixelSize.Width);
        var displayWidth = bitmap.PixelSize.Width * scale;
        var displayHeight = bitmap.PixelSize.Height * scale;
        if (displayHeight > 520) { scale = 520.0 / bitmap.PixelSize.Height; displayWidth = bitmap.PixelSize.Width * scale; displayHeight = 520; }
        _images.Add(new ImageElement
        {
            Bitmap = bitmap,
            Rect = new Rect((width - displayWidth) / 2, _height + 2, displayWidth, displayHeight),
        });
        _height += displayHeight + 12;
        if (image.Alt.Length > 0)
        {
            var caption = Text(image.Alt, BodySize * 0.76, MutedBrush);
            caption.MaxTextWidth = width;
            _lines.Add(new LineElement
            {
                Y = _height, Height = caption.Height, Baseline = caption.Baseline,
                Runs = new List<LineRun> { new() { Text = caption, X = Math.Max(0, (width - caption.Width) / 2) } },
            });
            _height += caption.Height + 2;
        }
        _height += 8 * Scale;
        y = _height;
    }

    protected override void OnPointerReleased(PointerReleasedEventArgs e)
    {
        base.OnPointerReleased(e);
        if (e.InitialPressMouseButton != MouseButton.Left) return;
        var point = e.GetPosition(this);
        foreach (var hit in _embeds)
        {
            if (!hit.Rect.Contains(point)) continue;
            EmbedActivated?.Invoke(this, hit.Embed);
            e.Handled = true;
            return;
        }
    }

    private MathLayout? CreateMathLayout(string latex, double maxWidth)
    {
        var size = BodySize * 1.12;
        while (size >= 10)
        {
            var layout = MathLayout.TryCreate(latex, size, display: true);
            if (layout is null) return null;
            if (layout.Width <= maxWidth || size <= 10) return layout;
            size -= 1;
        }
        return null;
    }

    public override void Render(DrawingContext context)
    {
        var width = Bounds.Width;
        base.Render(context);
        foreach (var decoration in _decorations)
            context.DrawRectangle(decoration.Fill, null, decoration.Rect, decoration.Radius, decoration.Radius);
        foreach (var rule in _rules)
            context.DrawLine(new Pen(rule.Brush, 1), new Point(rule.X1, rule.Y), new Point(rule.X2, rule.Y));
        foreach (var math in _math)
            math.Layout.Draw(context, math.X, math.Baseline, TextBrush);
        foreach (var diagram in _diagrams)
            diagram.Diagram.Draw(context, diagram.X, diagram.Y,
                TextBrush, MutedBrush, AccentBrush,
                Brush(_dark ? "#1B221C" : "#F4F8F4"), _dark);
        foreach (var table in _tables) DrawTable(context, table);
        foreach (var image in _images)
            context.DrawImage(image.Bitmap, new Rect(0, 0, image.Bitmap.PixelSize.Width, image.Bitmap.PixelSize.Height), image.Rect);
        foreach (var line in _lines)
        {
            foreach (var run in line.Runs)
            {
                var origin = new Point(run.X, line.Y + line.Baseline - run.Text.Baseline);
                if (run.Style is InlineStyle.Code or InlineStyle.Highlight)
                {
                    var background = run.Style == InlineStyle.Code
                        ? CodeBrush
                        : Brush(HighlightHex);
                    context.DrawRectangle(background, null,
                        new Rect(origin.X - 1, line.Y + 2, run.Text.Width + 2, Math.Max(4, line.Height - 4)), 3, 3);
                }
                context.DrawText(run.Text, origin);
                if (run.Style is InlineStyle.Link or InlineStyle.Underline)
                {
                    context.DrawLine(new Pen(AccentBrush, 1),
                        new Point(origin.X, origin.Y + run.Text.Height - 1),
                        new Point(origin.X + run.Text.Width, origin.Y + run.Text.Height - 1));
                }
                if (run.Style == InlineStyle.Strikethrough)
                {
                    context.DrawLine(new Pen(TextBrush, 1),
                        new Point(origin.X, origin.Y + run.Text.Baseline - run.Text.Baseline * 0.3),
                        new Point(origin.X + run.Text.Width, origin.Y + run.Text.Baseline - run.Text.Baseline * 0.3));
                }
            }
        }
    }

    private void DrawTable(DrawingContext context, TableElement table)
    {
        var borderPen = new Pen(table.Border, 1);
        var y = table.Y;
        context.DrawRectangle(table.HeaderFill, borderPen,
            new Rect(table.X, y, table.Width, table.HeaderHeight));
        for (var column = 0; column < table.Header.Count; column++)
        {
            var cellX = table.X + column * table.ColumnWidth;
            if (column > 0)
                context.DrawLine(borderPen, new Point(cellX, y), new Point(cellX, y + table.HeaderHeight));
            var text = table.Header[column];
            var x = AlignedX(cellX, table.ColumnWidth, text.Width, table.CellPadding,
                column < table.Alignments.Length ? table.Alignments[column] : MarkdownTableAlignment.None);
            context.DrawText(text, new Point(x, y + table.CellPadding));
        }
        y += table.HeaderHeight;
        for (var row = 0; row < table.Rows.Count; row++)
        {
            var height = table.RowHeights[row];
            context.DrawRectangle(null, borderPen, new Rect(table.X, y, table.Width, height));
            for (var column = 0; column < table.Rows[row].Count; column++)
            {
                var cellX = table.X + column * table.ColumnWidth;
                if (column > 0)
                    context.DrawLine(borderPen, new Point(cellX, y), new Point(cellX, y + height));
                var text = table.Rows[row][column];
                var x = AlignedX(cellX, table.ColumnWidth, text.Width, table.CellPadding,
                    column < table.Alignments.Length ? table.Alignments[column] : MarkdownTableAlignment.None);
                using (context.PushClip(new Rect(cellX + 1, y + 1, table.ColumnWidth - 2, height - 2)))
                    context.DrawText(text, new Point(x, y + table.CellPadding));
            }
            y += height;
        }
    }

    private static double AlignedX(double cellX, double width, double textWidth, double padding,
        MarkdownTableAlignment alignment) => alignment switch
    {
        MarkdownTableAlignment.Center => cellX + Math.Max(padding, (width - textWidth) / 2),
        MarkdownTableAlignment.Right => cellX + Math.Max(padding, width - textWidth - padding),
        _ => cellX + padding,
    };

    private sealed class LineElement
    {
        public double Y { get; init; }
        public double Height { get; init; }
        public double Baseline { get; init; }
        public List<LineRun> Runs { get; init; } = new();
    }

    private sealed class LineRun
    {
        public FormattedText Text { get; init; } = null!;
        public double X { get; init; }
        public InlineStyle Style { get; init; }
    }

    private sealed class Decoration
    {
        public Rect Rect { get; init; }
        public IBrush Fill { get; init; } = Brushes.Transparent;
        public double Radius { get; init; }
    }

    private sealed class RuleElement
    {
        public double Y { get; init; }
        public double X1 { get; init; }
        public double X2 { get; init; }
        public IBrush Brush { get; init; } = Brushes.Gray;
    }

    private sealed class ImageElement
    {
        public Bitmap Bitmap { get; init; } = null!;
        public Rect Rect { get; init; }
    }

    private sealed record EmbedHit(Rect Rect, MarkdownEmbed Embed);

    private sealed record MathElement(MathLayout Layout, double X, double Baseline);

    private sealed record DiagramElement(MermaidLayout Diagram, double X, double Y);

    private sealed class TableElement
    {
        public double X { get; init; }
        public double Y { get; init; }
        public double Width { get; init; }
        public double ColumnWidth { get; init; }
        public List<FormattedText> Header { get; init; } = new();
        public List<List<FormattedText>> Rows { get; init; } = new();
        public List<double> RowHeights { get; init; } = new();
        public double HeaderHeight { get; init; }
        public double CellPadding { get; init; }
        public IBrush Border { get; init; } = Brushes.Gray;
        public IBrush HeaderFill { get; init; } = Brushes.Transparent;
        public MarkdownTableAlignment[] Alignments { get; init; } = Array.Empty<MarkdownTableAlignment>();
    }
}

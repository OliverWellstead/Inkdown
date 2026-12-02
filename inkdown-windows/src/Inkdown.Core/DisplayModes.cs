using System.Globalization;

namespace Inkdown.Core;

/// <summary>Reading profile for note prose. Display-only: documents are never rewritten.</summary>
public enum ReadingAid
{
    Standard,
    Comfortable,
    Spacious,
}

public static class ReadingAidExtensions
{
    public static string Label(this ReadingAid aid) => aid switch
    {
        ReadingAid.Standard => "Standard",
        ReadingAid.Comfortable => "Dyslexia comfort",
        _ => "Dyslexia spacious",
    };

    public static string Summary(this ReadingAid aid) => aid switch
    {
        ReadingAid.Standard =>
            "The normal page: system sans-serif, standard spacing, and white or black paper.",
        ReadingAid.Comfortable =>
            "Rounded letterforms, extra letter and line spacing, a shorter measure, and warm paper.",
        _ =>
            "The comfort settings with larger type, wider spacing, and an even shorter measure for slower reading.",
    };

    public static double SizeScale(this ReadingAid aid) => aid switch
    {
        ReadingAid.Standard => 1,
        ReadingAid.Comfortable => 1.08,
        _ => 1.16,
    };

    public static double LineHeightScale(this ReadingAid aid) => aid switch
    {
        ReadingAid.Standard => 1,
        ReadingAid.Comfortable => 1.85,
        _ => 2.35,
    };

    public static double ParagraphSpacingScale(this ReadingAid aid) => aid switch
    {
        ReadingAid.Standard => 1,
        ReadingAid.Comfortable => 1.35,
        _ => 1.6,
    };

    public static double Tracking(this ReadingAid aid) => aid switch
    {
        ReadingAid.Standard => 0,
        ReadingAid.Comfortable => 0.014,
        _ => 0.022,
    };

    public static double? MaxLineWidth(this ReadingAid aid) => aid switch
    {
        ReadingAid.Standard => null,
        ReadingAid.Comfortable => 760,
        _ => 680,
    };

    public static bool UsesRoundedFont(this ReadingAid aid) => aid != ReadingAid.Standard;

    public static string PageHex(this ReadingAid aid) => aid switch
    {
        ReadingAid.Standard => "#FFFFFF",
        ReadingAid.Comfortable => "#FBF7EC",
        _ => "#F9F3E2",
    };

    public static string PageDarkHex(this ReadingAid aid) => aid switch
    {
        ReadingAid.Standard => "#000000",
        ReadingAid.Comfortable => "#15130E",
        _ => "#12100B",
    };

    public static bool IsEnabled(this ReadingAid aid) => aid != ReadingAid.Standard;
}

public enum ColorVisionMode
{
    Standard,
    Protanopia,
    Deuteranopia,
    Tritanopia,
    Achromatopsia,
}

public static class ColorVisionModeExtensions
{
    public static string Label(this ColorVisionMode mode) => mode switch
    {
        ColorVisionMode.Standard => "Standard",
        ColorVisionMode.Protanopia => "Protanopia",
        ColorVisionMode.Deuteranopia => "Deuteranopia",
        ColorVisionMode.Tritanopia => "Tritanopia",
        _ => "Monochrome",
    };

    public static string Summary(this ColorVisionMode mode) => mode switch
    {
        ColorVisionMode.Standard => "The normal green accent and chart palette.",
        ColorVisionMode.Protanopia =>
            "Red-blind: blue, orange, and magenta series replace the greens and reds.",
        ColorVisionMode.Deuteranopia =>
            "Green-blind: the same blue–orange palette so adjacent series stay distinct.",
        ColorVisionMode.Tritanopia =>
            "Blue-blind: vermillion, magenta, and blue-green series replace blue–yellow pairs.",
        _ => "No colour: accent and series become a graded grey palette ordered by lightness.",
    };

    public static string AccentHex(this ColorVisionMode mode) => mode switch
    {
        ColorVisionMode.Standard => "#3B7F5B",
        ColorVisionMode.Protanopia or ColorVisionMode.Deuteranopia => "#0072B2",
        ColorVisionMode.Tritanopia => "#A83B7A",
        _ => "#4A4A4A",
    };

    public static string PageAccentHex(this ColorVisionMode mode) => mode switch
    {
        ColorVisionMode.Standard => "#2F6B4F",
        ColorVisionMode.Protanopia or ColorVisionMode.Deuteranopia => "#0072B2",
        ColorVisionMode.Tritanopia => "#A83B7A",
        _ => "#6E6E6E",
    };

    public static string PageAccentDarkHex(this ColorVisionMode mode) => mode switch
    {
        ColorVisionMode.Standard => "#7DCE9F",
        ColorVisionMode.Protanopia or ColorVisionMode.Deuteranopia => "#56B4E9",
        ColorVisionMode.Tritanopia => "#E08BB5",
        _ => "#C7C7C7",
    };

    public static string AccentDarkHex(this ColorVisionMode mode) => mode switch
    {
        ColorVisionMode.Standard => "#7DCE9F",
        ColorVisionMode.Protanopia or ColorVisionMode.Deuteranopia => "#56B4E9",
        ColorVisionMode.Tritanopia => "#E08BB5",
        _ => "#C7C7C7",
    };

    public static string[] Palette(this ColorVisionMode mode) => mode switch
    {
        ColorVisionMode.Standard => new[]
        {
            "#2F6B4F", "#6B9E78", "#2C7A7B", "#9AA85B",
            "#7D5A6B", "#B0894A", "#3F5F4A", "#86A96E",
        },
        ColorVisionMode.Protanopia or ColorVisionMode.Deuteranopia => new[]
        {
            "#0072B2", "#E69F00", "#009E73", "#D55E00",
            "#56B4E9", "#CC79A7", "#F0E442", "#4D4D4D",
        },
        ColorVisionMode.Tritanopia => new[]
        {
            "#D55E00", "#0072B2", "#009E73", "#CC79A7",
            "#E69F00", "#56B4E9", "#F0E442", "#4D4D4D",
        },
        _ => new[]
        {
            "#1F1F1F", "#8C8C8C", "#4D4D4D", "#C4C4C4",
            "#333333", "#A6A6A6", "#666666", "#DEDEDE",
        },
    };

    public static string[] DarkPalette(this ColorVisionMode mode) => mode switch
    {
        ColorVisionMode.Protanopia or ColorVisionMode.Deuteranopia => new[]
        {
            "#0072B2", "#E69F00", "#009E73", "#D55E00",
            "#56B4E9", "#CC79A7", "#F0E442", "#EDEDED",
        },
        ColorVisionMode.Tritanopia => new[]
        {
            "#D55E00", "#56B4E9", "#009E73", "#CC79A7",
            "#E69F00", "#0072B2", "#F0E442", "#EDEDED",
        },
        ColorVisionMode.Achromatopsia => new[]
        {
            "#F2F2F2", "#8A8A8A", "#C9C9C9", "#5A5A5A",
            "#B0B0B0", "#737373", "#DEDEDE", "#3D3D3D",
        },
        _ => mode.Palette(),
    };

    public static string[] Palette(this ColorVisionMode mode, bool dark) =>
        dark ? mode.DarkPalette() : mode.Palette();

    private static readonly string[][] AuthoredPalettes =
    {
        ChartData.Palette,
        ColorVisionMode.Standard.Palette(),
        new[] { "#B4553D", "#3F7D62", "#4B6FA8", "#8A5A9E", "#A5732C", "#2F7F85", "#A34A6B", "#68734B" },
        new[] { "#4E7357", "#8A5A86", "#C89B3C", "#A34A3F", "#6F7C86" },
    };

    /// <summary>Maps an authored colour onto this mode's palette, preserving series position.</summary>
    public static string Mapped(this ColorVisionMode mode, string hex, bool dark = false)
    {
        if (mode == ColorVisionMode.Standard) return hex;
        var color = RgbColor.TryParse(hex);
        if (color is null) return hex;
        var candidates = mode.Palette(dark);
        foreach (var authored in AuthoredPalettes)
        {
            var index = Array.FindIndex(authored,
                value => string.Equals(value, hex, StringComparison.OrdinalIgnoreCase));
            if (index >= 0) return candidates[index % candidates.Length];
        }
        if (color.IsNeutral) return color.Hex;
        var nearest = candidates[0];
        var best = double.MaxValue;
        foreach (var candidate in candidates)
        {
            var other = RgbColor.TryParse(candidate) ?? color;
            var distance = color.PerceptualDistance(other);
            if (distance < best)
            {
                best = distance;
                nearest = candidate;
            }
        }
        return nearest;
    }
}

internal sealed class RgbColor
{
    public double R { get; init; }
    public double G { get; init; }
    public double B { get; init; }

    public static RgbColor? TryParse(string hex)
    {
        var cleaned = (hex ?? "").Trim();
        if (cleaned.StartsWith('#')) cleaned = cleaned[1..];
        if (cleaned.Length == 8) cleaned = cleaned[..6];
        if (cleaned.Length == 3)
            cleaned = string.Concat(cleaned.Select(c => $"{c}{c}"));
        if (cleaned.Length != 6 || !int.TryParse(cleaned, NumberStyles.HexNumber,
                CultureInfo.InvariantCulture, out var value)) return null;
        return new RgbColor
        {
            R = ((value >> 16) & 0xFF) / 255.0,
            G = ((value >> 8) & 0xFF) / 255.0,
            B = (value & 0xFF) / 255.0,
        };
    }

    public bool IsNeutral
    {
        get
        {
            var high = Math.Max(R, Math.Max(G, B));
            var low = Math.Min(R, Math.Min(G, B));
            if (high <= 0.0001) return true;
            return (high - low) / high <= 0.12;
        }
    }

    public string Hex => $"#{ToByte(R):X2}{ToByte(G):X2}{ToByte(B):X2}";

    private static int ToByte(double channel) =>
        (int)Math.Round(Math.Clamp(channel, 0, 1) * 255);

    private (double L, double A, double B) Lab
    {
        get
        {
            static double Linear(double channel) => channel <= 0.04045
                ? channel / 12.92
                : Math.Pow((channel + 0.055) / 1.055, 2.4);
            var red = Linear(R);
            var green = Linear(G);
            var blue = Linear(B);
            var x = (0.4124564 * red + 0.3575761 * green + 0.1804375 * blue) / 0.95047;
            var y = 0.2126729 * red + 0.7151522 * green + 0.0721750 * blue;
            var z = (0.0193339 * red + 0.1191920 * green + 0.9503041 * blue) / 1.08883;
            static double Curve(double value) =>
                value > 0.008856 ? Math.Cbrt(value) : 7.787 * value + 16.0 / 116.0;
            var fx = Curve(x);
            var fy = Curve(y);
            var fz = Curve(z);
            return (116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz));
        }
    }

    public double PerceptualDistance(RgbColor other)
    {
        var left = Lab;
        var right = other.Lab;
        return Math.Sqrt(Math.Pow(left.L - right.L, 2)
            + Math.Pow(left.A - right.A, 2)
            + Math.Pow(left.B - right.B, 2));
    }
}

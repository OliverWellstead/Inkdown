using System.Globalization;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace Inkdown.Core;

/// <summary>
/// Reads and writes the same `.inkdown` JSON that the macOS app produces.
/// Swift's synthesized Codable encodes enums with associated values as
/// <c>{"paragraph":{"_0":{…}}}</c>, dates as ISO-8601, and UUIDs in upper case;
/// all three are handled explicitly so a vault can move between platforms.
/// </summary>
public static class InkdownJson
{
    public static readonly JsonSerializerOptions Options = CreateOptions();

    private static JsonSerializerOptions CreateOptions()
    {
        var options = new JsonSerializerOptions
        {
            PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
            PropertyNameCaseInsensitive = true,
            WriteIndented = true,
            DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
            NumberHandling = JsonNumberHandling.AllowNamedFloatingPointLiterals,
            Encoder = System.Text.Encodings.Web.JavaScriptEncoder.UnsafeRelaxedJsonEscaping,
        };
        options.Converters.Add(new ItemPayloadConverter());
        options.Converters.Add(new SwiftDateConverter());
        options.Converters.Add(new UpperCaseGuidConverter());
        options.Converters.Add(new JsonStringEnumConverter(JsonNamingPolicy.CamelCase, allowIntegerValues: true));
        return options;
    }

    public static string Serialize<T>(T value) => JsonSerializer.Serialize(value, Options);

    public static T? Deserialize<T>(string json) => JsonSerializer.Deserialize<T>(json, Options);

    public static byte[] SerializeBytes<T>(T value) => Encoding.UTF8.GetBytes(Serialize(value));

    public static string? ReadDocumentTitle(string path)
    {
        try
        {
            using var stream = File.OpenRead(path);
            using var document = JsonDocument.Parse(stream);
            return document.RootElement.TryGetProperty("title", out var title) ? title.GetString() : null;
        }
        catch
        {
            return null;
        }
    }
}

public sealed class ItemPayloadConverter : JsonConverter<ItemPayload>
{
    public override ItemPayload Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
    {
        using var document = JsonDocument.ParseValue(ref reader);
        var root = document.RootElement;
        if (root.ValueKind != JsonValueKind.Object)
            throw new JsonException("Item kind must be an object.");

        foreach (var property in root.EnumerateObject())
        {
            var tag = property.Name;
            var payload = property.Value;
            if (payload.ValueKind == JsonValueKind.Object
                && payload.TryGetProperty("_0", out var inner))
            {
                payload = inner;
            }
            return tag switch
            {
                "paragraph" => new ParagraphPayload
                {
                    Value = payload.Deserialize<ParagraphData>(options) ?? new ParagraphData(),
                },
                "drawing" => new DrawingPayload
                {
                    Value = payload.Deserialize<DrawingData>(options) ?? new DrawingData(),
                },
                "chart" => new ChartPayload
                {
                    Value = payload.Deserialize<ChartData>(options) ?? new ChartData(),
                },
                "graph" => new GraphPayload
                {
                    Value = payload.Deserialize<GraphData>(options) ?? new GraphData(),
                },
                "image" => new ImagePayload
                {
                    Value = payload.Deserialize<ImageData>(options) ?? new ImageData(),
                },
                "textBox" => new TextBoxPayload
                {
                    Value = payload.Deserialize<TextBoxData>(options) ?? new TextBoxData(),
                },
                _ => throw new JsonException($"Unknown canvas item kind “{tag}”."),
            };
        }
        throw new JsonException("Canvas item kind is empty.");
    }

    public override void Write(Utf8JsonWriter writer, ItemPayload value, JsonSerializerOptions options)
    {
        writer.WriteStartObject();
        writer.WritePropertyName(value.Tag);
        writer.WriteStartObject();
        writer.WritePropertyName("_0");
        var payload = value switch
        {
            ParagraphPayload paragraph => (object)paragraph.Value,
            DrawingPayload drawing => drawing.Value,
            ChartPayload chart => chart.Value,
            GraphPayload graph => graph.Value,
            ImagePayload image => image.Value,
            TextBoxPayload textBox => textBox.Value,
            _ => throw new JsonException("Unknown canvas item kind."),
        };
        JsonSerializer.Serialize(writer, payload, payload.GetType(), options);
        writer.WriteEndObject();
        writer.WriteEndObject();
    }
}

public sealed class SwiftDateConverter : JsonConverter<DateTime>
{
    private static readonly string[] Formats =
    {
        "yyyy-MM-dd'T'HH:mm:ss'Z'",
        "yyyy-MM-dd'T'HH:mm:ss.FFFFFFF'Z'",
        "yyyy-MM-dd'T'HH:mm:sszzz",
        "yyyy-MM-dd'T'HH:mm:ss.FFFFFFFzzz",
    };

    public override DateTime Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
    {
        var text = reader.GetString();
        if (string.IsNullOrWhiteSpace(text)) return DateTime.UtcNow;
        if (DateTimeOffset.TryParseExact(text, Formats, CultureInfo.InvariantCulture,
                DateTimeStyles.AssumeUniversal | DateTimeStyles.AdjustToUniversal, out var parsed))
            return parsed.UtcDateTime;
        if (DateTimeOffset.TryParse(text, CultureInfo.InvariantCulture,
                DateTimeStyles.AssumeUniversal | DateTimeStyles.AdjustToUniversal, out parsed))
            return parsed.UtcDateTime;
        return DateTime.UtcNow;
    }

    public override void Write(Utf8JsonWriter writer, DateTime value, JsonSerializerOptions options)
    {
        var utc = value.Kind == DateTimeKind.Utc ? value : value.ToUniversalTime();
        writer.WriteStringValue(utc.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", CultureInfo.InvariantCulture));
    }
}

public sealed class UpperCaseGuidConverter : JsonConverter<Guid>
{
    public override Guid Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
    {
        var text = reader.GetString();
        return Guid.TryParse(text, out var parsed) ? parsed : Guid.Empty;
    }

    public override void Write(Utf8JsonWriter writer, Guid value, JsonSerializerOptions options) =>
        writer.WriteStringValue(value.ToString("D").ToUpperInvariant());
}

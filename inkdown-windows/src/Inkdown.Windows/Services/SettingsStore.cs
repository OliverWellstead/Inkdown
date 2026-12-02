using System.Text.Json;
using System.Text.Json.Serialization;

namespace Inkdown.Windows.Services;

public sealed class AppSettings
{
    public string? NotesFolder { get; set; }
    public string Theme { get; set; } = "Light";
    public string InterfaceScale { get; set; } = "Standard";
    public string ReadingAid { get; set; } = "Standard";
    public string ColorVision { get; set; } = "Standard";
    public string DefaultPageSize { get; set; } = "A4";
    public double Zoom { get; set; } = 1.0;
    public double AutosaveSeconds { get; set; } = 0.8;
    public bool ConfirmDelete { get; set; } = true;
    public bool ShowWordCount { get; set; } = true;
    public bool ShowReadingWidth { get; set; } = true;
    public string LastVersionLabel { get; set; } = "";
    public DateTime? LastOpenedAt { get; set; }
}

public sealed class SessionState
{
    public List<string> OpenTabs { get; set; } = new();
    public string? ActiveTab { get; set; }
    public double WindowWidth { get; set; } = 1440;
    public double WindowHeight { get; set; } = 920;
    public bool SidebarVisible { get; set; } = true;
    public bool InspectorVisible { get; set; }
    public string InspectorTab { get; set; } = "Outline";
    public string Filter { get; set; } = "All";
    public string FilterValue { get; set; } = "";
    public bool Maximized { get; set; }
}

public static class SettingsStore
{
    private static readonly JsonSerializerOptions Options = new()
    {
        WriteIndented = true,
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
    };

    public static string Folder =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Inkdown");

    private static string SettingsPath => Path.Combine(Folder, "settings.json");
    private static string SessionPath => Path.Combine(Folder, "session.json");

    public static AppSettings Load()
    {
        try
        {
            Directory.CreateDirectory(Folder);
            if (File.Exists(SettingsPath))
            {
                return JsonSerializer.Deserialize<AppSettings>(File.ReadAllText(SettingsPath), Options)
                    ?? new AppSettings();
            }
        }
        catch
        {
            // A corrupt settings file should not block the app.
        }
        return new AppSettings();
    }

    public static void Save(AppSettings settings)
    {
        try
        {
            Directory.CreateDirectory(Folder);
            File.WriteAllText(SettingsPath, JsonSerializer.Serialize(settings, Options));
        }
        catch
        {
            // Saving preferences is best effort.
        }
    }

    public static SessionState LoadSession()
    {
        try
        {
            if (File.Exists(SessionPath))
                return JsonSerializer.Deserialize<SessionState>(File.ReadAllText(SessionPath), Options)
                    ?? new SessionState();
        }
        catch
        {
        }
        return new SessionState();
    }

    public static void SaveSession(SessionState session)
    {
        try
        {
            Directory.CreateDirectory(Folder);
            File.WriteAllText(SessionPath, JsonSerializer.Serialize(session, Options));
        }
        catch
        {
        }
    }
}

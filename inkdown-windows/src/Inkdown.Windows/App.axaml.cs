using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.ApplicationLifetimes;
using Avalonia.Markup.Xaml;
using Avalonia.Styling;
using Inkdown.Windows.Services;
using Inkdown.Windows.Views;

namespace Inkdown.Windows;

public partial class App : Application
{
    public static AppSettings Settings { get; private set; } = new();
    public static Workspace Workspace { get; set; } = null!;

    public override void Initialize() => AvaloniaXamlLoader.Load(this);

    public override void OnFrameworkInitializationCompleted()
    {
        if (ApplicationLifetime is IClassicDesktopStyleApplicationLifetime desktop)
        {
            try
            {
                Settings = SettingsStore.Load();
                ApplyTheme(Settings.Theme);
                Workspace = new Workspace(Settings);
                var window = new MainWindow(Workspace);
                desktop.MainWindow = window;
                // Explorer file association and command-line opens pass the
                // note path as the first non-switch argument.
                var startupFile = desktop.Args?.FirstOrDefault(argument =>
                    File.Exists(argument) && argument.EndsWith(".inkdown", StringComparison.OrdinalIgnoreCase)
                    || File.Exists(argument) && argument.EndsWith(".md", StringComparison.OrdinalIgnoreCase));
                if (startupFile is not null) window.OpenExternalFile(startupFile);
                desktop.ShutdownRequested += (_, _) =>
                {
                    Workspace.SaveAll();
                    Workspace.SaveSession();
                    SettingsStore.Save(Settings);
                };
            }
            catch (Exception error)
            {
                var window = new Window
                {
                    Title = "Inkdown could not start",
                    Width = 560,
                    Height = 320,
                    WindowStartupLocation = WindowStartupLocation.CenterScreen,
                    Content = new TextBlock
                    {
                        Margin = new Thickness(24),
                        Text = $"Inkdown could not open its vault.\n\n{error.Message}\n\n{error.StackTrace}",
                        TextWrapping = Avalonia.Media.TextWrapping.Wrap,
                    },
                };
                desktop.MainWindow = window;
            }
        }
        base.OnFrameworkInitializationCompleted();
    }

    /// <summary>Multiplier for sidebar, toolbar, tabs, inspector, and dialogs.
    /// The document page keeps its own page-zoom scale.</summary>
    public static double InterfaceScale => Settings.InterfaceScale switch
    {
        "Large" => 1.1,
        "Extra Large" => 1.2,
        "Largest" => 1.3,
        _ => 1.0,
    };

    public static void ApplyTheme(string theme)
    {
        if (Current is null) return;
        Current.RequestedThemeVariant = theme switch
        {
            "Light" => ThemeVariant.Light,
            "Dark" => ThemeVariant.Dark,
            _ => ThemeVariant.Default,
        };
    }

    public static bool IsDark =>
        Current?.ActualThemeVariant == ThemeVariant.Dark;
}

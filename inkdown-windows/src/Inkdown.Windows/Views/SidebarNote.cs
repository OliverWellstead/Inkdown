using Inkdown.Core;

namespace Inkdown.Windows.Views;

/// <summary>
/// A sidebar row. Keeps the settings-dependent word-count label out of the
/// shared core summary so the macOS-compatible model stays free of UI state.
/// </summary>
public sealed class SidebarNote
{
    public SidebarNote(NoteSummary summary, bool showWordCount)
    {
        Summary = summary;
        ShowWordCount = showWordCount;
    }

    public NoteSummary Summary { get; }
    public bool ShowWordCount { get; }
    public Guid Id => Summary.Id;
    public string Title => Summary.Title;
    public string Snippet => Summary.Snippet;
    public string Folder => Summary.Folder;
    public bool Favorite => Summary.Favorite;
    public bool Pinned => Summary.Pinned;
    public string WordLabel => Summary.WordCount == 1 ? "1 word" : $"{Summary.WordCount:N0} words";
}

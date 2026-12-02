using System.Collections.ObjectModel;
using System.ComponentModel;
using System.Runtime.CompilerServices;
using Avalonia.Threading;
using Inkdown.Core;
using Inkdown.Windows.Services;

namespace Inkdown.Windows;

public sealed class LibraryEntry
{
    public CanvasDocument Document { get; set; } = new();
    public string? Path { get; set; }
    public string Folder { get; set; } = "";
    public StoredDocument Stored => new() { Document = Document, Url = Path ?? "", Folder = Folder };
}

public sealed class NoteTab : INotifyPropertyChanged
{
    public LibraryEntry Entry { get; }
    public CanvasDocument Document => Entry.Document;
    public string? Path => Entry.Path;
    public string Folder => Entry.Folder;
    public Stack<string> UndoStack { get; } = new();
    public Stack<string> RedoStack { get; } = new();
    public bool AutoTitle { get; set; }
    public bool IsDirty { get; set; }
    public string Title => Document.Title;
    public double ScrollOffset { get; set; }

    public NoteTab(LibraryEntry entry) => Entry = entry;

    public event PropertyChangedEventHandler? PropertyChanged;
    public void Raise(string property) => PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(property));
}

public enum SaveState
{
    Saved,
    Editing,
    Saving,
    Error,
}

public sealed class Workspace : INotifyPropertyChanged
{
    private readonly DispatcherTimer _saveTimer;
    private readonly DispatcherTimer _versionTimer;
    private readonly Dictionary<Guid, DateTime> _lastVersionAt = new();
    private NoteTab? _activeTab;
    private SaveState _saveState = SaveState.Saved;
    private string _status = "";
    private string _filter = "All";
    private string _filterValue = "";
    private NoteSummary? _selectedSummary;
    private bool _isBusy;

    public AppSettings Settings { get; }
    public NotesRepository Repository { get; private set; }
    public VersionStore Versions { get; private set; }
    public List<LibraryEntry> Library { get; } = new();
    public ObservableCollection<NoteTab> Tabs { get; } = new();
    public ObservableCollection<NoteSummary> Summaries { get; } = new();
    public ObservableCollection<NoteSummary> VisibleSummaries { get; } = new();
    public ObservableCollection<string> Folders { get; } = new();
    public ObservableCollection<string> Tags { get; } = new();
    public ObservableCollection<StoredDocument> Trash { get; } = new();
    public ObservableCollection<(string Name, CanvasDocument Document)> Templates { get; } = new();
    public ObservableCollection<string> RecentErrors { get; } = new();

    public event PropertyChangedEventHandler? PropertyChanged;
    public event EventHandler? DocumentChanged;
    public event EventHandler? ActiveChanged;
    public event EventHandler? LibraryChanged;

    public Workspace(AppSettings settings)
    {
        Settings = settings;
        Repository = NotesRepository.MakeDefault(settings.NotesFolder);
        Versions = new VersionStore(Repository.FolderURL);
        Repository.Prepare();
        _saveTimer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(Math.Clamp(settings.AutosaveSeconds, 0.3, 10)) };
        _saveTimer.Tick += (_, _) =>
        {
            _saveTimer.Stop();
            SaveActive();
        };
        _versionTimer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(20) };
        _versionTimer.Tick += (_, _) => SnapshotIfDue();
        _versionTimer.Start();
        LoadLibrary(openSession: true);
    }

    public NoteTab? ActiveTab
    {
        get => _activeTab;
        private set
        {
            if (ReferenceEquals(_activeTab, value)) return;
            _activeTab = value;
            Raise();
            Raise(nameof(HasActiveDocument));
            Raise(nameof(ActiveTitle));
            ActiveChanged?.Invoke(this, EventArgs.Empty);
        }
    }

    public bool HasActiveDocument => ActiveTab is not null;
    public string ActiveTitle => ActiveTab?.Document.Title ?? "No note open";

    public SaveState SaveState
    {
        get => _saveState;
        private set
        {
            if (_saveState == value) return;
            _saveState = value;
            Raise();
            Raise(nameof(SaveStateText));
        }
    }

    public string SaveStateText => SaveState switch
    {
        SaveState.Editing => "Edited",
        SaveState.Saving => "Saving…",
        SaveState.Error => "Save failed",
        _ => "Saved",
    };

    public string Status
    {
        get => _status;
        private set
        {
            if (_status == value) return;
            _status = value;
            Raise();
        }
    }

    public bool IsBusy
    {
        get => _isBusy;
        private set
        {
            if (_isBusy == value) return;
            _isBusy = value;
            Raise();
        }
    }

    public string Filter
    {
        get => _filter;
        set
        {
            if (_filter == value) return;
            _filter = value;
            Raise();
            RefreshVisible();
        }
    }

    public string FilterValue
    {
        get => _filterValue;
        set
        {
            if (_filterValue == value) return;
            _filterValue = value;
            Raise();
            RefreshVisible();
        }
    }

    public NoteSummary? SelectedSummary
    {
        get => _selectedSummary;
        set
        {
            if (ReferenceEquals(_selectedSummary, value)) return;
            _selectedSummary = value;
            Raise();
        }
    }

    public string VaultPath => Repository.FolderURL;

    // MARK: - Library

    private void LoadLibrary(bool openSession)
    {
        IsBusy = true;
        try
        {
            Library.Clear();
            var report = Repository.LoadAll();
            foreach (var stored in report.Documents)
            {
                Library.Add(new LibraryEntry
                {
                    Document = stored.Document,
                    Path = stored.Url,
                    Folder = stored.Folder,
                });
            }
            foreach (var error in report.Errors) RecentErrors.Add(error);

            if (Library.Count == 0)
            {
                var welcome = WelcomeNote.Create();
                var path = Repository.Save(welcome, null);
                Library.Add(new LibraryEntry { Document = welcome, Path = path });
            }

            RebuildSummaries();
            RebuildFolders();
            RefreshTrash();
            RefreshTemplates();

            if (openSession)
            {
                var session = SettingsStore.LoadSession();
                var opened = 0;
                foreach (var path in session.OpenTabs)
                {
                    var entry = Library.FirstOrDefault(item =>
                        string.Equals(item.Path, path, StringComparison.OrdinalIgnoreCase));
                    if (entry is null) continue;
                    OpenEntry(entry, select: false);
                    opened++;
                }
                if (Tabs.Count > 0)
                {
                    var active = Tabs.FirstOrDefault(tab =>
                        string.Equals(tab.Path, session.ActiveTab, StringComparison.OrdinalIgnoreCase));
                    SelectTab(active ?? Tabs[0]);
                }
            }

            if (Tabs.Count == 0)
            {
                var first = Library.OrderByDescending(entry => entry.Document.UpdatedAt).First();
                OpenEntry(first, select: true);
            }

            Status = $"{Library.Count} note{(Library.Count == 1 ? "" : "s")} · {Repository.FolderURL}";
        }
        catch (Exception error)
        {
            Status = "Could not open the vault.";
            RecentErrors.Add(error.Message);
            SaveState = SaveState.Error;
        }
        finally
        {
            IsBusy = false;
            LibraryChanged?.Invoke(this, EventArgs.Empty);
        }
    }

    public void RebuildSummaries()
    {
        var previousId = SelectedSummary?.Id;
        Summaries.Clear();
        foreach (var entry in Library.OrderByDescending(item => item.Document.Pinned)
                     .ThenByDescending(item => item.Document.UpdatedAt))
        {
            Summaries.Add(NoteSearch.BuildSummary(entry.Stored));
        }
        if (previousId is { } id)
            SelectedSummary = Summaries.FirstOrDefault(summary => summary.Id == id);
        Tags.Clear();
        foreach (var tag in Summaries.SelectMany(summary => summary.Tags)
                     .GroupBy(tag => tag).OrderByDescending(group => group.Count())
                     .ThenBy(group => group.Key).Select(group => group.Key).Take(40))
            Tags.Add(tag);
        RefreshVisible();
    }

    public void RebuildFolders()
    {
        Folders.Clear();
        foreach (var folder in Repository.ListFolders()) Folders.Add(folder);
    }

    public void RefreshVisible()
    {
        IEnumerable<NoteSummary> source = Summaries;
        if (Filter == "Favorites") source = source.Where(summary => summary.Favorite);
        else if (Filter == "Pinned") source = source.Where(summary => summary.Pinned);
        else if (Filter == "Folder")
        {
            source = FilterValue.Length == 0
                ? source.Where(summary => summary.Folder.Length == 0)
                : source.Where(summary => summary.Folder == FilterValue
                    || summary.Folder.StartsWith(FilterValue + "/", StringComparison.OrdinalIgnoreCase));
        }
        else if (Filter == "Tag")
            source = source.Where(summary => summary.Tags.Contains(FilterValue, StringComparer.OrdinalIgnoreCase));
        VisibleSummaries.Clear();
        foreach (var summary in source) VisibleSummaries.Add(summary);
        Raise(nameof(VisibleSummaries));
    }

    public void RefreshTrash()
    {
        Trash.Clear();
        foreach (var document in Repository.TrashedDocuments()) Trash.Add(document);
    }

    public void RefreshTemplates()
    {
        Templates.Clear();
        foreach (var template in Repository.Templates()) Templates.Add(template);
    }

    public IEnumerable<StoredDocument> AllStored() => Library.Select(entry => entry.Stored);

    // MARK: - Tabs

    public NoteTab OpenEntry(LibraryEntry entry, bool select = true)
    {
        var existing = Tabs.FirstOrDefault(tab => ReferenceEquals(tab.Entry, entry));
        if (existing is null)
        {
            existing = new NoteTab(entry);
            Tabs.Add(existing);
        }
        if (select) SelectTab(existing);
        return existing;
    }

    public void SelectTab(NoteTab? tab)
    {
        if (tab is null || !Tabs.Contains(tab)) return;
        ActiveTab = tab;
        SelectedSummary = Summaries.FirstOrDefault(summary => summary.Id == tab.Document.Id);
        Raise(nameof(ActiveTitle));
        DocumentChanged?.Invoke(this, EventArgs.Empty);
    }

    public void SelectNote(NoteSummary summary)
    {
        var entry = Library.FirstOrDefault(item => item.Document.Id == summary.Id);
        if (entry is null) return;
        OpenEntry(entry);
    }

    public void OpenNote(Guid id, Guid? itemId = null, string? fragment = null)
    {
        var entry = Library.FirstOrDefault(item => item.Document.Id == id);
        if (entry is null) return;
        OpenEntry(entry);
        if (itemId is not null)
        {
            // PageView scrolls to the requested block after it lays out.
            PendingScrollItemId = itemId;
            DocumentChanged?.Invoke(this, EventArgs.Empty);
        }
        else if (fragment is not null)
        {
            var target = OutlineOf(entry.Document).FirstOrDefault(entryOutline =>
                string.Equals(entryOutline.Title, fragment, StringComparison.CurrentCultureIgnoreCase));
            if (target is not null)
            {
                PendingScrollItemId = target.ItemId;
                DocumentChanged?.Invoke(this, EventArgs.Empty);
            }
        }
    }

    public Guid? PendingScrollItemId { get; set; }

    public void CloseTab(NoteTab tab, bool save = true)
    {
        if (tab.IsDirty && save) SaveTab(tab);
        var index = Tabs.IndexOf(tab);
        if (index < 0) return;
        Tabs.Remove(tab);
        if (ReferenceEquals(tab, ActiveTab))
        {
            var replacement = Tabs.Count == 0 ? null : Tabs[Math.Clamp(index - 1, 0, Tabs.Count - 1)];
            ActiveTab = replacement;
            if (replacement is not null) SelectedSummary =
                Summaries.FirstOrDefault(summary => summary.Id == replacement.Document.Id);
            DocumentChanged?.Invoke(this, EventArgs.Empty);
        }
    }

    public void NextTab()
    {
        if (Tabs.Count < 2 || ActiveTab is null) return;
        var index = Tabs.IndexOf(ActiveTab);
        SelectTab(Tabs[(index + 1) % Tabs.Count]);
    }

    public void PreviousTab()
    {
        if (Tabs.Count < 2 || ActiveTab is null) return;
        var index = Tabs.IndexOf(ActiveTab);
        SelectTab(Tabs[(index - 1 + Tabs.Count) % Tabs.Count]);
    }

    // MARK: - Notes

    public NoteTab CreateNote(string? folder = null, CanvasDocument? source = null, bool open = true)
    {
        var document = source?.Clone() ?? CanvasDocument.Blank();
        if (source is not null)
        {
            document.Id = Guid.NewGuid();
            document.Title = UniqueTitle(source.Title);
            document.CreatedAt = DateTime.UtcNow;
            document.UpdatedAt = DateTime.UtcNow;
            document.IsPinned = null;
            document.IsFavorite = null;
            document.TemplateName = null;
        }
        if (source is null)
        {
            document.PageSize = Settings.DefaultPageSize switch
            {
                "US Letter" => CanvasPageSize.Letter,
                "A3" => CanvasPageSize.A3,
                "Infinite canvas" => CanvasPageSize.Infinite,
                _ => CanvasPageSize.A4,
            };
        }
        var targetFolder = folder ?? "";
        if (targetFolder.Length > 0)
        {
            var directory = Repository.FolderURLFor(targetFolder);
            Directory.CreateDirectory(directory);
            document.Items = document.Items.Select(item =>
            {
                var copy = item;
                return copy;
            }).ToList();
        }
        var entry = new LibraryEntry { Document = document, Folder = targetFolder };
        entry.Path = Repository.Save(document, null, targetFolder);
        Library.Add(entry);
        RebuildSummaries();
        RebuildFolders();
        LibraryChanged?.Invoke(this, EventArgs.Empty);
        var tab = OpenEntry(entry, open);
        tab.AutoTitle = source is null;
        return tab;
    }

    public string UniqueTitle(string baseTitle)
    {
        var titles = Library.Select(entry => entry.Document.Title).ToHashSet(StringComparer.OrdinalIgnoreCase);
        if (!titles.Contains(baseTitle)) return baseTitle;
        var counter = 2;
        while (titles.Contains($"{baseTitle} {counter}")) counter++;
        return $"{baseTitle} {counter}";
    }

    public void MarkDirty(bool pushUndo = false)
    {
        if (ActiveTab is not { } tab) return;
        if (pushUndo) PushUndo(tab);
        tab.IsDirty = true;
        tab.Document.UpdatedAt = DateTime.UtcNow;
        SaveState = SaveState.Editing;
        _saveTimer.Stop();
        _saveTimer.Start();
        Raise(nameof(ActiveTitle));
        tab.Raise(nameof(NoteTab.Title));
        DocumentChanged?.Invoke(this, EventArgs.Empty);
    }

    public void UpdateAutoTitle()
    {
        if (ActiveTab is not { AutoTitle: true } tab) return;
        var suggested = tab.Document.SuggestedTitle();
        if (string.IsNullOrWhiteSpace(suggested)) return;
        if (string.Equals(tab.Document.Title, suggested, StringComparison.Ordinal)) return;
        tab.Document.Title = suggested;
        Raise(nameof(ActiveTitle));
        tab.Raise(nameof(NoteTab.Title));
    }

    public void RenameActive(string title, bool auto = false)
    {
        if (ActiveTab is not { } tab) return;
        var clean = title.Trim();
        if (clean.Length == 0) clean = "Untitled";
        if (tab.Document.Title == clean && tab.AutoTitle == auto) return;
        PushUndo(tab);
        tab.Document.Title = clean;
        tab.AutoTitle = auto;
        MarkDirty();
    }

    public void PushUndo(NoteTab? tab = null)
    {
        tab ??= ActiveTab;
        if (tab is null) return;
        var json = InkdownJson.Serialize(tab.Document);
        if (tab.UndoStack.Count > 0 && tab.UndoStack.Peek() == json) return;
        tab.UndoStack.Push(json);
        if (tab.UndoStack.Count > 80)
        {
            var keep = tab.UndoStack.Take(80).Reverse().ToList();
            tab.UndoStack.Clear();
            foreach (var entry in keep) tab.UndoStack.Push(entry);
        }
        tab.RedoStack.Clear();
    }

    public void Undo()
    {
        if (ActiveTab is not { } tab || tab.UndoStack.Count == 0) return;
        tab.RedoStack.Push(InkdownJson.Serialize(tab.Document));
        RestoreDocument(tab, tab.UndoStack.Pop());
    }

    public void Redo()
    {
        if (ActiveTab is not { } tab || tab.RedoStack.Count == 0) return;
        tab.UndoStack.Push(InkdownJson.Serialize(tab.Document));
        RestoreDocument(tab, tab.RedoStack.Pop());
    }

    private void RestoreDocument(NoteTab tab, string json)
    {
        var document = InkdownJson.Deserialize<CanvasDocument>(json);
        if (document is null) return;
        tab.Entry.Document = document;
        tab.IsDirty = true;
        SaveState = SaveState.Editing;
        _saveTimer.Stop();
        _saveTimer.Start();
        Raise(nameof(ActiveTitle));
        tab.Raise(nameof(NoteTab.Title));
        DocumentChanged?.Invoke(this, EventArgs.Empty);
        RebuildSummaries();
    }

    public void SaveActive() => SaveTab(ActiveTab);

    public void SaveAll()
    {
        foreach (var tab in Tabs) if (tab.IsDirty) SaveTab(tab);
    }

    public bool SaveTab(NoteTab? tab)
    {
        if (tab is null) return true;
        try
        {
            SaveState = SaveState.Saving;
            tab.Document.UpdatedAt = DateTime.UtcNow;
            tab.Document.LastOpenedAt = DateTime.UtcNow;
            var path = Repository.Save(tab.Document, tab.Path, tab.Folder);
            tab.Entry.Path = path;
            tab.Entry.Folder = Repository.FolderPathFor(path);
            tab.IsDirty = false;
            SaveState = SaveState.Saved;
            Settings.LastOpenedAt = DateTime.UtcNow;
            var existing = Summaries.FirstOrDefault(summary => summary.Id == tab.Document.Id);
            var index = existing is null ? -1 : Summaries.IndexOf(existing);
            var summary = NoteSearch.BuildSummary(tab.Entry.Stored);
            if (index >= 0) Summaries[index] = summary;
            else Summaries.Add(summary);
            RefreshVisible();
            SnapshotIfDue();
            return true;
        }
        catch (Exception error)
        {
            SaveState = SaveState.Error;
            Status = "Save failed: " + error.Message;
            RecentErrors.Add(Status);
            return false;
        }
    }

    private void SnapshotIfDue()
    {
        if (ActiveTab is not { } tab) return;
        if (_lastVersionAt.TryGetValue(tab.Document.Id, out var last)
            && DateTime.UtcNow - last < TimeSpan.FromSeconds(45)) return;
        try
        {
            Versions.Snapshot(tab.Document);
            _lastVersionAt[tab.Document.Id] = DateTime.UtcNow;
        }
        catch
        {
            // Version history must never block writing.
        }
    }

    public void RenameNote(NoteSummary summary, string title)
    {
        var entry = Library.FirstOrDefault(item => item.Document.Id == summary.Id);
        if (entry is null) return;
        entry.Document.Title = string.IsNullOrWhiteSpace(title) ? "Untitled" : title.Trim();
        entry.Document.UpdatedAt = DateTime.UtcNow;
        entry.Path = Repository.Save(entry.Document, entry.Path, entry.Folder);
        var tab = Tabs.FirstOrDefault(t => t.Entry == entry);
        if (tab is not null) tab.AutoTitle = false;
        RebuildSummaries();
        DocumentChanged?.Invoke(this, EventArgs.Empty);
    }

    public void ToggleFavorite(NoteSummary summary)
    {
        var entry = Library.FirstOrDefault(item => item.Document.Id == summary.Id);
        if (entry is null) return;
        entry.Document.IsFavorite = !entry.Document.Favorite;
        entry.Path = Repository.Save(entry.Document, entry.Path, entry.Folder);
        RebuildSummaries();
        LibraryChanged?.Invoke(this, EventArgs.Empty);
    }

    public void TogglePin(NoteSummary summary)
    {
        var entry = Library.FirstOrDefault(item => item.Document.Id == summary.Id);
        if (entry is null) return;
        entry.Document.IsPinned = !entry.Document.Pinned;
        entry.Path = Repository.Save(entry.Document, entry.Path, entry.Folder);
        RebuildSummaries();
        LibraryChanged?.Invoke(this, EventArgs.Empty);
    }

    public void DuplicateNote(NoteSummary summary)
    {
        var entry = Library.FirstOrDefault(item => item.Document.Id == summary.Id);
        if (entry is null) return;
        CreateNote(entry.Folder, entry.Document);
    }

    public void DeleteNote(NoteSummary summary)
    {
        var entry = Library.FirstOrDefault(item => item.Document.Id == summary.Id);
        if (entry is null) return;
        try
        {
            if (entry.Path is not null) Repository.Delete(entry.Path);
            var tab = Tabs.FirstOrDefault(t => t.Entry == entry);
            if (tab is not null)
            {
                var index = Tabs.IndexOf(tab);
                Tabs.Remove(tab);
                if (ReferenceEquals(tab, ActiveTab))
                {
                    ActiveTab = Tabs.Count == 0 ? null : Tabs[Math.Clamp(index - 1, 0, Tabs.Count - 1)];
                    DocumentChanged?.Invoke(this, EventArgs.Empty);
                }
            }
            Versions.DeleteAll(entry.Document.Id);
            Library.Remove(entry);
            RebuildSummaries();
            RefreshTrash();
            Status = $"Moved “{summary.Title}” to the trash.";
            LibraryChanged?.Invoke(this, EventArgs.Empty);
        }
        catch (Exception error)
        {
            Status = "Could not delete: " + error.Message;
        }
    }

    public void RestoreTrashed(StoredDocument stored)
    {
        try
        {
            Repository.RestoreTrash(stored.Url);
            RefreshTrash();
            LoadLibrary(openSession: false);
            Status = $"Restored “{stored.Document.Title}”.";
        }
        catch (Exception error)
        {
            Status = "Could not restore: " + error.Message;
        }
    }

    public void DeleteTrashedPermanently(StoredDocument stored)
    {
        try
        {
            Repository.DeletePermanently(stored.Url);
            RefreshTrash();
            Status = $"Deleted “{stored.Document.Title}” permanently.";
        }
        catch (Exception error)
        {
            Status = "Could not delete: " + error.Message;
        }
    }

    public void EmptyTrash()
    {
        try
        {
            Repository.EmptyTrash();
            RefreshTrash();
            Status = "Trash emptied.";
        }
        catch (Exception error)
        {
            Status = "Could not empty the trash: " + error.Message;
        }
    }

    public void ToggleFavoriteActive()
    {
        if (ActiveTab is not { } tab) return;
        tab.Document.IsFavorite = !tab.Document.Favorite;
        MarkDirty();
        SaveTab(tab);
        RebuildSummaries();
        LibraryChanged?.Invoke(this, EventArgs.Empty);
    }

    public void TogglePinActive()
    {
        if (ActiveTab is not { } tab) return;
        tab.Document.IsPinned = !tab.Document.Pinned;
        MarkDirty();
        SaveTab(tab);
        RebuildSummaries();
        LibraryChanged?.Invoke(this, EventArgs.Empty);
    }

    public void MoveActiveToFolder(string folder)
    {
        if (ActiveTab is not { } tab) return;
        Directory.CreateDirectory(Repository.FolderURLFor(folder));
        tab.Entry.Folder = folder;
        tab.Entry.Path = Repository.Save(tab.Document, tab.Path, folder);
        RebuildFolders();
        RebuildSummaries();
        LibraryChanged?.Invoke(this, EventArgs.Empty);
    }

    public void CreateDailyNote()
    {
        var folder = "Daily notes";
        if (!Folders.Contains(folder))
        {
            try { Repository.CreateFolder(folder); } catch { }
            RebuildFolders();
        }
        var title = DateTime.Today.ToString("yyyy-MM-dd");
        var existing = Library.FirstOrDefault(entry => entry.Document.Title == title);
        if (existing is not null)
        {
            OpenEntry(existing);
            return;
        }
        var tab = CreateNote(folder);
        tab.Document.Title = title;
        tab.AutoTitle = false;
        tab.Document.Items[0].Paragraph!.Markdown = $"# {title}\n\n";
        MarkDirty();
        SaveTab(tab);
    }

    public void SaveAsTemplate(string name)
    {
        if (ActiveTab is not { } tab) return;
        try
        {
            Repository.SaveTemplate(tab.Document, name);
            RefreshTemplates();
            Status = $"Saved template “{name}”.";
        }
        catch (Exception error)
        {
            Status = "Could not save the template: " + error.Message;
        }
    }

    public void CreateFromTemplate((string Name, CanvasDocument Document) template)
    {
        var folder = ActiveTab?.Folder ?? "";
        CreateNote(folder, template.Document);
    }

    public void DeleteTemplate(string name)
    {
        try
        {
            var file = Path.Combine(Repository.TemplatesURL,
                NotesRepository.SanitizedFilename(name) + ".inkdown");
            if (File.Exists(file)) File.Delete(file);
            else
            {
                var match = Directory.EnumerateFiles(Repository.TemplatesURL, "*.inkdown")
                    .FirstOrDefault(candidate =>
                        InkdownJson.ReadDocumentTitle(candidate) == name);
                if (match is not null) File.Delete(match);
            }
            RefreshTemplates();
        }
        catch (Exception error)
        {
            Status = "Could not delete the template: " + error.Message;
        }
    }

    // MARK: - Folders

    public void CreateFolder(string name, string parent = "")
    {
        try
        {
            Repository.CreateFolder(name, parent);
            RebuildFolders();
            LibraryChanged?.Invoke(this, EventArgs.Empty);
        }
        catch (Exception error)
        {
            Status = "Could not create the folder: " + error.Message;
        }
    }

    public void RenameFolder(string path, string name)
    {
        try
        {
            Repository.RenameFolder(path, name);
            LoadLibrary(openSession: false);
            RebuildFolders();
        }
        catch (Exception error)
        {
            Status = "Could not rename the folder: " + error.Message;
        }
    }

    public void RemoveFolder(string path)
    {
        try
        {
            Repository.RemoveEmptyFolder(path);
            RebuildFolders();
            LibraryChanged?.Invoke(this, EventArgs.Empty);
        }
        catch (Exception error)
        {
            Status = "Could not remove the folder: " + error.Message;
        }
    }

    // MARK: - Versions

    public List<VersionSnapshot> SnapshotsForActive() =>
        ActiveTab is null ? new List<VersionSnapshot>() : Versions.Snapshots(ActiveTab.Document.Id);

    public VersionSnapshot CreateMilestone(string label)
    {
        if (ActiveTab is not { } tab) throw new InvalidOperationException("Open a note first.");
        var snapshot = Versions.Snapshot(tab.Document, label, minimumInterval: TimeSpan.Zero)
            ?? throw new InvalidOperationException("Could not write the snapshot.");
        return snapshot;
    }

    public void RestoreSnapshot(VersionSnapshot snapshot)
    {
        if (ActiveTab is not { } tab) return;
        var preRestore = InkdownJson.Serialize(tab.Document);
        var restored = Versions.Load(snapshot);
        try
        {
            Versions.Snapshot(tab.Document, "Before restore", minimumInterval: TimeSpan.Zero);
        }
        catch { }
        restored.Id = tab.Document.Id;
        restored.UpdatedAt = DateTime.UtcNow;
        tab.UndoStack.Push(preRestore);
        tab.RedoStack.Clear();
        tab.Entry.Document = restored;
        tab.AutoTitle = false;
        MarkDirty();
        SaveTab(tab);
        DocumentChanged?.Invoke(this, EventArgs.Empty);
        RebuildSummaries();
    }

    public void SetVersionLabel(VersionSnapshot snapshot, string label)
    {
        Versions.SetLabel(snapshot, label);
    }

    // MARK: - Search and links

    public List<SearchHit> SearchVault(string query) => NoteSearch.Search(AllStored(), query);

    public int ReplaceEverywhere(string find, string replace)
    {
        var count = 0;
        foreach (var entry in Library)
        {
            var changed = NoteSearch.ReplaceAll(entry.Document, find, replace);
            if (changed == 0) continue;
            count += changed;
            try { entry.Path = Repository.Save(entry.Document, entry.Path, entry.Folder); } catch { }
            var tab = Tabs.FirstOrDefault(t => t.Entry == entry);
            if (tab is not null) tab.IsDirty = false;
        }
        RebuildSummaries();
        DocumentChanged?.Invoke(this, EventArgs.Empty);
        return count;
    }

    public BacklinksReport BacklinksForActive() =>
        ActiveTab is null ? new BacklinksReport() : NoteSearch.Backlinks(ActiveTab.Document, AllStored());

    public List<OutlineEntry> OutlineOfActive() =>
        ActiveTab is null ? new List<OutlineEntry>() : OutlineOf(ActiveTab.Document);

    public static List<OutlineEntry> OutlineOf(CanvasDocument document) => NoteSearch.Outline(document);

    // MARK: - Images and attachments

    /// <summary>Opens an embedded note or local attachment. PDF, audio, and
    /// video files open in the user's default local viewer or player.</summary>
    public void OpenAttachment(MarkdownEmbed embed)
    {
        try
        {
            if (embed.Kind == MarkdownEmbedKind.Note)
            {
                var title = embed.Target.Trim();
                var entry = Library.FirstOrDefault(candidate =>
                    string.Equals(candidate.Document.Title, title, StringComparison.CurrentCultureIgnoreCase));
                if (entry is not null)
                {
                    OpenEntry(entry);
                    if (embed.Heading is { Length: > 0 } heading)
                    {
                        var outline = OutlineOf(entry.Document).FirstOrDefault(item =>
                            string.Equals(item.Title, heading, StringComparison.CurrentCultureIgnoreCase));
                        if (outline is not null)
                        {
                            PendingScrollItemId = outline.ItemId;
                            DocumentChanged?.Invoke(this, EventArgs.Empty);
                        }
                    }
                    return;
                }
                Status = $"The note “{title}” is not in this vault.";
                return;
            }

            var target = MarkdownSyntax.Destination(embed.Target);
            if (target.Length == 0) return;
            var candidates = new List<string>();
            if (Path.IsPathRooted(target)) candidates.Add(target);
            candidates.Add(Path.Combine(Repository.FolderURL, target.Replace('/', Path.DirectorySeparatorChar)));
            candidates.Add(Path.Combine(Repository.ImagesURL, Path.GetFileName(target)));
            var file = candidates.FirstOrDefault(File.Exists);
            if (file is null)
            {
                Status = $"Could not find the attached file “{target}”.";
                return;
            }
            System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo
            {
                FileName = file,
                UseShellExecute = true,
            });
            Status = $"Opened {Path.GetFileName(file)}.";
        }
        catch (Exception error)
        {
            Status = "Could not open the attachment: " + error.Message;
        }
    }

    public string? ImportImage(string sourcePath)
    {
        try
        {
            var bytes = File.ReadAllBytes(sourcePath);
            var extension = Path.GetExtension(sourcePath).TrimStart('.').ToLowerInvariant();
            if (extension.Length == 0) extension = "png";
            var name = Repository.StoreImage(bytes, extension);
            return $"{name}.{extension}";
        }
        catch (Exception error)
        {
            Status = "Could not import the image: " + error.Message;
            return null;
        }
    }

    public string? StoreImage(byte[] bytes, string extension = "png")
    {
        try
        {
            var name = Repository.StoreImage(bytes, extension);
            return $"{name}.{extension}";
        }
        catch (Exception error)
        {
            Status = "Could not store the image: " + error.Message;
            return null;
        }
    }

    public string? ImagePath(string name)
    {
        var url = Repository.ImageURL(name);
        return url?.LocalPath;
    }

    public int CleanupImages()
    {
        var referenced = NoteSearch.ReferencedImages(Library.Select(entry => entry.Document));
        try
        {
            var removed = Repository.RemoveUnreferencedImages(referenced);
            Status = removed.Count == 0
                ? "No unreferenced images to remove."
                : $"Removed {removed.Count} unreferenced image{(removed.Count == 1 ? "" : "s")}.";
            return removed.Count;
        }
        catch (Exception error)
        {
            Status = "Could not clean up images: " + error.Message;
            return 0;
        }
    }

    // MARK: - Import and vault switching

    /// <summary>
    /// Opens a note or Markdown file the user picked in Explorer or passed on
    /// the command line. Files outside the vault are copied in as new notes;
    /// files already inside it are opened without rewriting them.
    /// </summary>
    public bool ImportFile(string sourcePath, string? folder = null)
    {
        try
        {
            if (!File.Exists(sourcePath))
            {
                Status = $"Could not open {Path.GetFileName(sourcePath)}: the file no longer exists.";
                return false;
            }
            var extension = Path.GetExtension(sourcePath).TrimStart('.').ToLowerInvariant();
            CanvasDocument? document = null;
            if (extension == NotesRepository.FileExtension)
            {
                var json = File.ReadAllText(sourcePath, System.Text.Encoding.UTF8);
                document = InkdownJson.Deserialize<CanvasDocument>(json);
                if (document is null)
                {
                    Status = $"Couldn’t import {Path.GetFileName(sourcePath)}: the document is damaged.";
                    return false;
                }
            }
            else if (extension is "md" or "markdown" or "txt" or "")
            {
                var text = File.ReadAllText(sourcePath, System.Text.Encoding.UTF8);
                var imported = MarkdownImport.Parse(text);
                document = CanvasDocument.Blank();
                document.Title = imported.Title ?? Path.GetFileNameWithoutExtension(sourcePath);
                document.Frontmatter = imported.Frontmatter;
                var paragraph = document.Items.FirstOrDefault(item => item.Paragraph is not null);
                if (paragraph?.Paragraph is not null) paragraph.Paragraph.Markdown = imported.Body;
                document.UpdatedAt = DateTime.UtcNow;
            }
            else
            {
                Status = $"The file type {extension.ToUpperInvariant()} can’t be imported as a note.";
                return false;
            }

            var fullPath = Path.GetFullPath(sourcePath);
            var root = Path.TrimEndingDirectorySeparator(Path.GetFullPath(Repository.FolderURL));
            var insideVault = fullPath.StartsWith(root + Path.DirectorySeparatorChar,
                StringComparison.OrdinalIgnoreCase);

            if (insideVault)
            {
                var existing = Library.FirstOrDefault(entry => entry.Path is not null
                    && string.Equals(Path.GetFullPath(entry.Path), fullPath,
                        StringComparison.OrdinalIgnoreCase));
                if (existing is not null)
                {
                    OpenEntry(existing);
                    Status = $"Opened “{existing.Document.Title}”.";
                    return true;
                }
                // A copy inside the folder can carry the original's ID. Give
                // it a fresh ID and write it as a new note so both survive.
                var idTaken = Library.Any(entry => entry.Document.Id == document.Id);
                var saveAsNew = idTaken || extension != NotesRepository.FileExtension;
                if (idTaken) document.Id = Guid.NewGuid();
                var path = saveAsNew
                    ? Repository.Save(document, null, folder ?? FolderOf(fullPath))
                    : fullPath;
                if (saveAsNew)
                    Status = $"Imported “{document.Title}” into the vault.";
                AddImportedDocument(document, path, autoTitle: saveAsNew);
                return true;
            }

            if (Library.Any(entry => entry.Document.Id == document.Id)) document.Id = Guid.NewGuid();
            document.UpdatedAt = DateTime.UtcNow;
            var saved = Repository.Save(document, null, folder ?? ActiveTab?.Folder ?? "");
            AddImportedDocument(document, saved, autoTitle: extension != NotesRepository.FileExtension);
            Status = $"Imported “{document.Title}”.";
            return true;
        }
        catch (Exception error)
        {
            Status = "Could not import the file: " + error.Message;
            RecentErrors.Add(Status);
            return false;
        }
    }

    private string FolderOf(string path)
    {
        var folder = Repository.FolderPathFor(path);
        return folder;
    }

    private void AddImportedDocument(CanvasDocument document, string path, bool autoTitle)
    {
        var folder = Repository.FolderPathFor(path);
        var entry = new LibraryEntry { Document = document, Path = path, Folder = folder };
        Library.Add(entry);
        RebuildSummaries();
        RebuildFolders();
        LibraryChanged?.Invoke(this, EventArgs.Empty);
        var tab = OpenEntry(entry);
        tab.AutoTitle = autoTitle;
        SaveSession();
        DocumentChanged?.Invoke(this, EventArgs.Empty);
    }

    /// <summary>
    /// Swaps the repository in this workspace instead of restarting the app.
    /// Open tabs and undo history belong to the old vault, so they are flushed
    /// and cleared before the new folder is loaded through the normal startup
    /// repair path.
    /// </summary>
    public bool SwitchVaultInPlace(string folder)
    {
        if (string.IsNullOrWhiteSpace(folder)) return false;
        var target = Path.GetFullPath(folder);
        if (string.Equals(Path.TrimEndingDirectorySeparator(Path.GetFullPath(Repository.FolderURL)),
                Path.TrimEndingDirectorySeparator(target), StringComparison.OrdinalIgnoreCase))
            return false;

        SaveAll();
        SaveSession();
        NotesRepository next;
        try
        {
            Directory.CreateDirectory(target);
            next = new NotesRepository(target);
            next.Prepare();
        }
        catch (Exception error)
        {
            Status = $"Couldn’t open {target}: {error.Message}";
            RecentErrors.Add(Status);
            return false;
        }

        Repository = next;
        Versions = new VersionStore(next.FolderURL);
        Settings.NotesFolder = next.FolderURL;
        SettingsStore.Save(Settings);
        _lastVersionAt.Clear();
        PendingScrollItemId = null;
        Tabs.Clear();
        ActiveTab = null;
        _selectedSummary = null;
        LoadLibrary(openSession: false);
        SaveSession();
        Status = $"Opened vault {next.FolderURL}";
        Raise(nameof(VaultPath));
        ActiveChanged?.Invoke(this, EventArgs.Empty);
        DocumentChanged?.Invoke(this, EventArgs.Empty);
        LibraryChanged?.Invoke(this, EventArgs.Empty);
        return true;
    }

    // MARK: - Session

    public void SaveSession()
    {
        var session = SettingsStore.LoadSession();
        session.OpenTabs = Tabs.Select(tab => tab.Path).Where(path => path is not null)
            .Select(path => path!).ToList();
        session.ActiveTab = ActiveTab?.Path;
        SettingsStore.SaveSession(session);
        SettingsStore.Save(Settings);
    }

    public Workspace SwitchVault(string folder)
    {
        SaveAll();
        Settings.NotesFolder = folder;
        SettingsStore.Save(Settings);
        var workspace = new Workspace(Settings);
        App.Workspace = workspace;
        return workspace;
    }

    public void SetSaveDelay(double seconds)
    {
        Settings.AutosaveSeconds = Math.Clamp(seconds, 0.3, 10);
        _saveTimer.Interval = TimeSpan.FromSeconds(Settings.AutosaveSeconds);
        SettingsStore.Save(Settings);
    }

    private void Raise([CallerMemberName] string? property = null) =>
        PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(property));
}

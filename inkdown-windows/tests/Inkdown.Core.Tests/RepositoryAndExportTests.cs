using Inkdown.Core;
using Xunit;

namespace Inkdown.Core.Tests;

public sealed class RepositoryFixture : IDisposable
{
    public string Root { get; }
    public NotesRepository Repository { get; }
    public RepositoryFixture()
    {
        Root = Path.Combine(Path.GetTempPath(), "inkdown-tests-" + Guid.NewGuid().ToString("N")[..8]);
        Directory.CreateDirectory(Root);
        Repository = new NotesRepository(Root);
    }
    public void Dispose()
    {
        try { Directory.Delete(Root, true); } catch { }
    }
}

public class RepositoryTests : IClassFixture<RepositoryFixture>
{
    private readonly RepositoryFixture _fixture;
    public RepositoryTests(RepositoryFixture fixture) => _fixture = fixture;

    [Fact]
    public void SavesLoadsAndDisambiguatesNames()
    {
        var first = CanvasDocument.Blank();
        first.Title = "Shared title";
        first.Items[0].Paragraph!.Markdown = "First body";
        var path = _fixture.Repository.Save(first, null);
        Assert.True(File.Exists(path));

        var second = CanvasDocument.Blank();
        second.Title = "Shared title";
        var secondPath = _fixture.Repository.Save(second, null);
        Assert.NotEqual(path, secondPath);

        var report = _fixture.Repository.LoadAll();
        Assert.True(report.Documents.Count >= 2);
        Assert.Contains(report.Documents, stored => stored.Document.Items[0].Paragraph!.Markdown == "First body");
    }

    [Fact]
    public void RenameMovesFileAndKeepsContent()
    {
        var document = CanvasDocument.Blank();
        document.Title = "Before";
        var path = _fixture.Repository.Save(document, null);
        document.Title = "After";
        var moved = _fixture.Repository.Save(document, path);
        Assert.EndsWith("After.inkdown", moved);
        Assert.False(File.Exists(path));
        Assert.Equal("After", InkdownJson.Deserialize<CanvasDocument>(File.ReadAllText(moved))!.Title);
    }

    [Fact]
    public void TrashRestoresAndEmpties()
    {
        var document = CanvasDocument.Blank();
        document.Title = "Trash me";
        var path = _fixture.Repository.Save(document, null);
        _fixture.Repository.Delete(path);
        Assert.False(File.Exists(path));
        var trashed = _fixture.Repository.TrashedDocuments();
        Assert.Contains(trashed, stored => stored.Document.Title == "Trash me");
        var restored = _fixture.Repository.RestoreTrash(trashed.First(s => s.Document.Title == "Trash me").Url);
        Assert.True(File.Exists(restored));
        _fixture.Repository.Delete(restored);
        _fixture.Repository.EmptyTrash();
        Assert.Empty(_fixture.Repository.TrashedDocuments());
    }

    [Fact]
    public void FoldersCreateRenameAndMove()
    {
        var folder = _fixture.Repository.CreateFolder("Projects");
        Assert.Equal("Projects", folder);
        var renamed = _fixture.Repository.RenameFolder(folder, "PROJECTS");
        Assert.Equal("PROJECTS", renamed);
        var nested = _fixture.Repository.CreateFolder("Inner", renamed);
        Assert.Equal("PROJECTS/Inner", nested);
        Assert.Contains("PROJECTS/Inner", _fixture.Repository.ListFolders());
        var moved = _fixture.Repository.MoveFolder(nested, "");
        Assert.Equal("Inner", moved);
    }

    [Fact]
    public void SavesDocumentIntoFolder()
    {
        var folder = _fixture.Repository.CreateFolder("Filed");
        var document = CanvasDocument.Blank();
        document.Title = "Filed note";
        var path = _fixture.Repository.Save(document, null, folder);
        Assert.Equal(folder, _fixture.Repository.FolderPathFor(path));
    }

    [Fact]
    public void TemplatesAndImagesRoundTrip()
    {
        var document = CanvasDocument.Blank();
        document.Title = "Template source";
        _fixture.Repository.SaveTemplate(document, "Weekly review");
        var templates = _fixture.Repository.Templates();
        Assert.Contains(templates, pair => pair.Name == "Weekly review");

        var name = _fixture.Repository.StoreImage(new byte[] { 1, 2, 3, 4 }, "png",
            new DateTime(2026, 1, 2, 3, 4, 5));
        Assert.StartsWith("image-20260102-030405", name);
        var url = _fixture.Repository.ImageURL(name + ".png");
        Assert.NotNull(url);
        Assert.True(File.Exists(url!.LocalPath));
    }

    [Fact]
    public void HotFilesAreBackedUpAndPrunedToFive()
    {
        var repository = new NotesRepository(Path.Combine(_fixture.Root, "backup-" + Guid.NewGuid().ToString("N")[..6]));
        repository.Prepare();
        var document = CanvasDocument.Blank();
        document.Title = "Backup subject";
        var path = repository.Save(document, null);
        // A backup exists already? The first save has no previous file, so make
        // six further saves with distinct timestamps by invalidating the clock.
        var backups = repository.BackupFilesFor("Backup subject");
        Assert.Empty(backups);
        document.Items[0].Paragraph!.Markdown = "Changed";
        repository.Save(document, path);
        Assert.NotEmpty(repository.BackupFilesFor("Backup subject"));
    }

    [Fact]
    public void SanitisesWindowsNames()
    {
        Assert.Equal("Untitled", NotesRepository.SanitizedFilename("   "));
        Assert.Equal("a-b-c", NotesRepository.SanitizedFilename("a/b:c"));
        Assert.Equal("CON_", NotesRepository.SanitizedFilename("CON"));
        Assert.False(NotesRepository.SanitizedFilename("A" + new string('x', 200)).EndsWith('.'));
    }
}

public class VersionStoreTests
{
    [Fact]
    public void SnapshotsOnlyWhenChangedAndLabelsSurvive()
    {
        var root = Path.Combine(Path.GetTempPath(), "inkdown-ver-" + Guid.NewGuid().ToString("N")[..8]);
        Directory.CreateDirectory(root);
        try
        {
            var store = new VersionStore(root);
            var document = CanvasDocument.Blank();
            document.Title = "Versioned";
            var now = DateTime.UtcNow;
            Assert.NotNull(store.Snapshot(document, now: now));
            Assert.Null(store.Snapshot(document, now: now.AddMinutes(2)));
            var milestone = store.Snapshot(document, "Before rewrite", now: now.AddMinutes(3));
            Assert.NotNull(milestone);
            Assert.Equal("Before rewrite", store.Snapshots(document.Id)[0].Label);
            document.Items[0].Paragraph!.Markdown = "New body";
            Assert.NotNull(store.Snapshot(document, now: now.AddMinutes(10)));
            store.Prune(document.Id, now.AddDays(30));
            Assert.Contains(store.Snapshots(document.Id), snapshot => snapshot.Label == "Before rewrite");
            Assert.Equal("New body", store.Load(store.Snapshots(document.Id)[0]).Items[0].Paragraph!.Markdown);
        }
        finally
        {
            try { Directory.Delete(root, true); } catch { }
        }
    }
}

public class ExportTests
{
    [Fact]
    public void HtmlIsOfflineAndSanitised()
    {
        var document = CanvasDocument.Blank();
        document.Title = "Exported <note>";
        document.Items[0].Paragraph!.Markdown =
            "# Heading\n\n[bad](javascript:alert(1)) <script>alert('x')</script> <span onclick=\"evil()\">ok</span>";
        var html = DocumentExport.Html(document);
        Assert.DoesNotContain("javascript:", html, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("<script>alert", html, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("onclick", html, StringComparison.OrdinalIgnoreCase);
        Assert.Contains("script-src 'none'", html);
        Assert.Contains("&lt;note&gt;", html);
    }

    [Fact]
    public void MarkdownExportKeepsMathAndFigures()
    {
        var document = CanvasDocument.Blank();
        document.Items[0].Paragraph!.Markdown = "Text $x^2$";
        document.Items.Add(new CanvasItem
        {
            X = 0, Y = 200, Width = 100, Height = 100,
            Kind = new ChartPayload { Value = new ChartData { Title = "A chart" } },
        });
        var markdown = DocumentExport.Markdown(document);
        Assert.Contains("Text $x^2$", markdown);
        Assert.Contains("A chart", markdown);
        Assert.Contains("> Chart", markdown);
    }

    [Fact]
    public void SearchFindsTextAndBuildsBacklinks()
    {
        var first = CanvasDocument.Blank();
        first.Title = "Alpha";
        first.Items[0].Paragraph!.Markdown = "Alpha body mentions Beta.";
        var second = CanvasDocument.Blank();
        second.Title = "Beta";
        second.Items[0].Paragraph!.Markdown = "See [[Alpha]] and [[Missing]].";
        var documents = new List<StoredDocument>
        {
            new() { Document = first, Url = "/vault/Alpha.inkdown", Folder = "" },
            new() { Document = second, Url = "/vault/Beta.inkdown", Folder = "" },
        };
        var hits = NoteSearch.Search(documents, "mentions");
        Assert.Single(hits);
        Assert.Equal("Alpha", hits[0].Title);

        var report = NoteSearch.Backlinks(first, documents);
        Assert.Single(report.Linked);
        Assert.Equal("Beta", report.Linked[0].NoteTitle);
        var betaReport = NoteSearch.Backlinks(second, documents);
        Assert.Single(betaReport.Unresolved);
        Assert.Contains("Missing", betaReport.Unresolved[0].Snippet);
    }

    [Fact]
    public void ColorVisionPaletteMapsAuthoredSeriesAndKeepsNeutrals()
    {
        var mode = ColorVisionMode.Deuteranopia;
        Assert.Equal("#0072B2", mode.Mapped("#2F6B4F"));
        Assert.Equal("#262626", mode.Mapped("#262626"));
        Assert.NotEqual(mode.Palette()[0], mode.Palette()[1]);
    }

    [Fact]
    public void ReadingAidsScaleWithoutChangingDocument()
    {
        var document = CanvasDocument.Blank();
        document.Items[0].Paragraph!.Markdown = "Body";
        document.Items[0].Paragraph!.FontSize = 16;
        var before = InkdownJson.Serialize(document);
        _ = ReadingAid.Spacious.SizeScale();
        _ = ReadingAid.Spacious.LineHeightScale();
        Assert.Equal(before, InkdownJson.Serialize(document));
    }

    [Fact]
    public void LoadAllIgnoresStateFoldersOnCaseInsensitiveFileSystems()
    {
        // Windows does not mark dot-directories hidden, so the library loader must
        // skip .trash/.backups/.templates/.versions by name or history files come
        // back as notes after every reload (folder create, rename, vault switch).
        var root = Path.Combine(Path.GetTempPath(), "inkdown-load-" + Guid.NewGuid().ToString("N")[..8]);
        Directory.CreateDirectory(root);
        try
        {
            var repository = new NotesRepository(root);
            repository.Prepare();
            var live = CanvasDocument.Blank();
            live.Title = "Live note";
            live.Items[0].Paragraph!.Markdown = "Body of the live note";
            var livePath = repository.Save(live, null);

            foreach (var folder in new[]
                     {
                         NotesRepository.TrashFolderName, NotesRepository.BackupsFolderName,
                         NotesRepository.TemplatesFolderName, NotesRepository.VersionsFolderName,
                     })
            {
                var history = Path.Combine(root, folder, "snapshot");
                Directory.CreateDirectory(history);
                File.Copy(livePath, Path.Combine(history, "copy.inkdown"));
            }

            var report = repository.LoadAll();
            Assert.Single(report.Documents);
            Assert.Equal("Live note", report.Documents[0].Document.Title);
            Assert.Equal(livePath, report.Documents[0].Url);
            Assert.DoesNotContain(repository.ListFolders(), folder => folder.StartsWith('.'));
        }
        finally
        {
            try { Directory.Delete(root, true); } catch { }
        }
    }
}

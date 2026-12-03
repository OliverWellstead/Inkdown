using System.Globalization;
using System.Security.Cryptography;
using System.Text;

namespace Inkdown.Core;

public sealed class StoredDocument
{
    public CanvasDocument Document { get; init; } = new();
    public string Url { get; init; } = "";
    public string Folder { get; init; } = "";
}

public sealed class LoadReport
{
    public List<StoredDocument> Documents { get; } = new();
    public List<string> Errors { get; } = new();
}

/// <summary>
/// A readable `.inkdown` vault. Files, hidden bookkeeping folders, backups,
/// templates, trash, and images use the same layout as the macOS app so a
/// vault can be copied between them.
/// </summary>
public sealed class NotesRepository
{
    public const string FileExtension = "inkdown";
    public const string ImagesFolderName = "images";
    public const string TrashFolderName = ".trash";
    public const string BackupsFolderName = ".backups";
    public const string TemplatesFolderName = ".templates";
    public const string VersionsFolderName = ".versions";

    /// <summary>The vault's own state folders, which hold history rather than
    /// notes. They must be skipped by name: on Windows a leading dot does not
    /// make a directory hidden, so <see cref="FileAttributes.Hidden"/> cannot
    /// keep them out of the library.</summary>
    private static readonly string[] StateFolderNames =
    {
        TrashFolderName, BackupsFolderName, TemplatesFolderName, VersionsFolderName,
    };

    private static bool IsInsideStateFolder(string path, string root)
    {
        var relative = Path.GetRelativePath(root, path);
        if (relative.StartsWith("..", StringComparison.Ordinal)) return true;
        var segments = relative.Split(
            new[] { Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar },
            StringSplitOptions.RemoveEmptyEntries);
        return segments.Length > 0
            && StateFolderNames.Contains(segments[0], StringComparer.OrdinalIgnoreCase);
    }

    public static readonly string[] ImageExtensions =
    {
        "png", "jpg", "jpeg", "gif", "heic", "tiff", "webp", "svg", "avif", "bmp",
    };

    private static readonly object BackupLock = new();
    private static readonly Dictionary<string, DateTime> LastBackup = new(StringComparer.OrdinalIgnoreCase);
    private static readonly TimeSpan BackupInterval = TimeSpan.FromMinutes(5);

    public string FolderURL { get; }

    public NotesRepository(string folderURL) => FolderURL = Path.GetFullPath(folderURL);

    public string ImagesURL => Path.Combine(FolderURL, ImagesFolderName);
    public string TrashURL => Path.Combine(FolderURL, TrashFolderName);
    public string BackupsURL => Path.Combine(FolderURL, BackupsFolderName);
    public string TemplatesURL => Path.Combine(FolderURL, TemplatesFolderName);
    public string VersionsURL => Path.Combine(FolderURL, VersionsFolderName);

    public static string DefaultFolder
    {
        get
        {
            var documents = Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments);
            if (string.IsNullOrEmpty(documents))
                documents = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
            return Path.Combine(documents, "Inkdown");
        }
    }

    public static string FallbackFolder =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "Inkdown", "Notes");

    public static NotesRepository MakeDefault(string? customFolder)
    {
        if (!string.IsNullOrWhiteSpace(customFolder))
        {
            try
            {
                Directory.CreateDirectory(customFolder);
                return new NotesRepository(customFolder);
            }
            catch
            {
                // Fall through to the standard location.
            }
        }
        try
        {
            Directory.CreateDirectory(DefaultFolder);
            return new NotesRepository(DefaultFolder);
        }
        catch
        {
            Directory.CreateDirectory(FallbackFolder);
            return new NotesRepository(FallbackFolder);
        }
    }

    public void Prepare()
    {
        Directory.CreateDirectory(FolderURL);
        Directory.CreateDirectory(ImagesURL);
        _ = VaultIdentifier;
    }

    public string VaultIdentifier
    {
        get
        {
            var marker = Path.Combine(FolderURL, ".inkdown-vault");
            try
            {
                if (File.Exists(marker))
                {
                    var existing = File.ReadAllText(marker).Trim();
                    if (existing.Length > 0) return existing;
                }
                var identifier = Guid.NewGuid().ToString("D").ToUpperInvariant();
                File.WriteAllText(marker, identifier);
                return identifier;
            }
            catch
            {
                return FolderURL;
            }
        }
    }

    public string FolderPathFor(string filePath)
    {
        var root = Path.TrimEndingDirectorySeparator(Path.GetFullPath(FolderURL));
        var directory = Path.TrimEndingDirectorySeparator(Path.GetDirectoryName(Path.GetFullPath(filePath)) ?? root);
        if (string.Equals(directory, root, StringComparison.OrdinalIgnoreCase)) return "";
        if (!directory.StartsWith(root + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
            return "";
        return directory[(root.Length + 1)..].Replace(Path.DirectorySeparatorChar, '/');
    }

    public string FolderURLFor(string? folderPath)
    {
        var clean = NormalizeFolderPath(folderPath);
        return clean.Length == 0
            ? FolderURL
            : Path.Combine(FolderURL, clean.Replace('/', Path.DirectorySeparatorChar));
    }

    public static string NormalizeFolderPath(string? path) =>
        string.Join("/", (path ?? "").Split('/', '\\', StringSplitOptions.RemoveEmptyEntries)
            .Where(part => part is not ("." or "..")));

    public LoadReport LoadAll()
    {
        var report = new LoadReport();
        try
        {
            Prepare();
            var options = new EnumerationOptions
            {
                RecurseSubdirectories = true,
                IgnoreInaccessible = true,
                AttributesToSkip = FileAttributes.Hidden | FileAttributes.System,
            };
            foreach (var file in Directory.EnumerateFiles(FolderURL, "*", options))
            {
                if (!file.EndsWith("." + FileExtension, StringComparison.OrdinalIgnoreCase)) continue;
                if (IsInsideStateFolder(file, FolderURL)) continue;
                try
                {
                    var json = File.ReadAllText(file, Encoding.UTF8);
                    var document = InkdownJson.Deserialize<CanvasDocument>(json);
                    if (document is null)
                    {
                        report.Errors.Add($"Couldn’t read {Path.GetFileName(file)}: the document is not valid JSON.");
                        continue;
                    }
                    report.Documents.Add(new StoredDocument
                    {
                        Document = document,
                        Url = file,
                        Folder = FolderPathFor(file),
                    });
                }
                catch (Exception error)
                {
                    report.Errors.Add($"Couldn’t read {Path.GetFileName(file)}: {error.Message}");
                }
            }
            report.Documents.Sort((a, b) => b.Document.UpdatedAt.CompareTo(a.Document.UpdatedAt));
        }
        catch (Exception error)
        {
            report.Errors.Add($"Couldn’t open {FolderURL}: {error.Message}");
        }
        return report;
    }

    public string Save(CanvasDocument document, string? existingUrl, string? folder = null, bool renameFile = true)
    {
        Prepare();
        var targetFolder = folder ?? (existingUrl is null ? "" : FolderPathFor(existingUrl));
        var directory = FolderURLFor(targetFolder);
        Directory.CreateDirectory(directory);
        var desiredBase = SanitizedFilename(document.Title);

        string target;
        if (!string.IsNullOrEmpty(existingUrl))
        {
            var existingBase = Path.GetFileNameWithoutExtension(existingUrl);
            var sameFolder = string.Equals(
                Path.TrimEndingDirectorySeparator(Path.GetDirectoryName(existingUrl) ?? ""),
                Path.TrimEndingDirectorySeparator(directory), StringComparison.OrdinalIgnoreCase);
            if (sameFolder && (existingBase == desiredBase || existingBase.StartsWith(desiredBase + " (", StringComparison.OrdinalIgnoreCase)))
                target = existingUrl;
            else if (sameFolder && !renameFile)
                target = existingUrl;
            else
                target = UniqueURL(desiredBase, document.Id, directory);
        }
        else
        {
            target = UniqueURL(desiredBase, document.Id, directory);
        }

        var json = InkdownJson.Serialize(document);
        if (File.Exists(target)) BackupFile(target);
        WriteAtomic(target, json);

        if (!string.IsNullOrEmpty(existingUrl) && !string.Equals(existingUrl, target, StringComparison.OrdinalIgnoreCase))
        {
            try { File.Delete(existingUrl); } catch { /* Best effort, the new file is safe. */ }
        }
        return target;
    }

    private static void WriteAtomic(string target, string content)
    {
        var temporary = target + ".tmp-" + Guid.NewGuid().ToString("N")[..8];
        File.WriteAllText(temporary, content, new UTF8Encoding(false));
        File.Move(temporary, target, overwrite: true);
    }

    public void Delete(string url)
    {
        Directory.CreateDirectory(TrashURL);
        var baseName = Path.GetFileNameWithoutExtension(url);
        var destination = Path.Combine(TrashURL, baseName + "." + FileExtension);
        var counter = 2;
        while (File.Exists(destination))
        {
            destination = Path.Combine(TrashURL, $"{baseName}-{counter}.{FileExtension}");
            counter++;
        }
        File.Move(url, destination);
    }

    public List<StoredDocument> TrashedDocuments() => DocumentsIn(TrashURL);
    public List<StoredDocument> BackedUpDocuments() => DocumentsIn(BackupsURL);

    private List<StoredDocument> DocumentsIn(string directory)
    {
        if (!Directory.Exists(directory)) return new List<StoredDocument>();
        var result = new List<StoredDocument>();
        foreach (var file in Directory.EnumerateFiles(directory))
        {
            if (!file.EndsWith("." + FileExtension, StringComparison.OrdinalIgnoreCase)) continue;
            try
            {
                var document = InkdownJson.Deserialize<CanvasDocument>(File.ReadAllText(file));
                if (document is not null)
                    result.Add(new StoredDocument { Document = document, Url = file });
            }
            catch
            {
                // One unreadable history file should not hide the others.
            }
        }
        result.Sort((a, b) => b.Document.UpdatedAt.CompareTo(a.Document.UpdatedAt));
        return result;
    }

    public void DeletePermanently(string url)
    {
        var id = TrashedDocuments().FirstOrDefault(s =>
            string.Equals(s.Url, url, StringComparison.OrdinalIgnoreCase))?.Document.Id;
        File.Delete(url);
        if (id is not null) DeleteBackups(id.Value);
    }

    public void DeleteBackups(Guid documentId)
    {
        foreach (var file in BackupFiles().Where(file =>
        {
            try
            {
                var document = InkdownJson.Deserialize<CanvasDocument>(File.ReadAllText(file));
                return document?.Id == documentId;
            }
            catch
            {
                return false;
            }
        }).ToList())
        {
            try { File.Delete(file); } catch { }
        }
    }

    private IEnumerable<string> BackupFiles()
    {
        if (!Directory.Exists(BackupsURL)) yield break;
        foreach (var file in Directory.EnumerateFiles(BackupsURL))
        {
            if (file.EndsWith("." + FileExtension, StringComparison.OrdinalIgnoreCase)) yield return file;
        }
    }

    public string RestoreTrash(string url)
    {
        if (!string.Equals(Path.GetDirectoryName(Path.GetFullPath(url)),
                Path.TrimEndingDirectorySeparator(Path.GetFullPath(TrashURL)),
                StringComparison.OrdinalIgnoreCase))
            throw new FileNotFoundException("That note is not in the trash.");
        var baseName = Path.GetFileNameWithoutExtension(url);
        var destination = Path.Combine(FolderURL, baseName + "." + FileExtension);
        var counter = 2;
        while (File.Exists(destination))
        {
            destination = Path.Combine(FolderURL, $"{baseName}-{counter}.{FileExtension}");
            counter++;
        }
        File.Move(url, destination);
        return destination;
    }

    public List<string> RestoreTrash()
    {
        var restored = new List<string>();
        if (!Directory.Exists(TrashURL)) return restored;
        foreach (var file in Directory.EnumerateFiles(TrashURL)
            .Where(f => f.EndsWith("." + FileExtension, StringComparison.OrdinalIgnoreCase)).ToList())
            restored.Add(RestoreTrash(file));
        return restored;
    }

    public void EmptyTrash()
    {
        if (!Directory.Exists(TrashURL)) return;
        var ids = TrashedDocuments().Select(document => document.Document.Id).ToList();
        foreach (var file in Directory.EnumerateFiles(TrashURL)
            .Where(f => f.EndsWith("." + FileExtension, StringComparison.OrdinalIgnoreCase)).ToList())
            File.Delete(file);
        foreach (var id in ids) DeleteBackups(id);
    }

    public List<string> ListFolders()
    {
        try
        {
            Prepare();
            var result = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            var options = new EnumerationOptions
            {
                RecurseSubdirectories = true,
                IgnoreInaccessible = true,
                AttributesToSkip = FileAttributes.Hidden | FileAttributes.System,
            };
            foreach (var directory in Directory.EnumerateDirectories(FolderURL, "*", options))
            {
                if (string.Equals(directory, ImagesURL, StringComparison.OrdinalIgnoreCase)) continue;
                if (IsInsideStateFolder(directory, FolderURL)) continue;
                var relative = DirectoryFolderPath(directory);
                if (relative.Length > 0) result.Add(relative);
            }
            return result.OrderBy(path => path, StringComparer.OrdinalIgnoreCase).ToList();
        }
        catch
        {
            return new List<string>();
        }
    }

    private string DirectoryFolderPath(string directory)
    {
        var root = Path.TrimEndingDirectorySeparator(FolderURL);
        var path = Path.TrimEndingDirectorySeparator(Path.GetFullPath(directory));
        if (string.Equals(root, path, StringComparison.OrdinalIgnoreCase)) return "";
        if (!path.StartsWith(root + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase)) return "";
        return path[(root.Length + 1)..].Replace(Path.DirectorySeparatorChar, '/');
    }

    public string CreateFolder(string name, string parent = "")
    {
        Prepare();
        var component = SanitizedFilename(name);
        var parentPath = NormalizeFolderPath(parent);
        var parentDirectory = FolderURLFor(parentPath);
        var url = Path.Combine(parentDirectory, component);
        var counter = 2;
        while (Directory.Exists(url))
        {
            url = Path.Combine(parentDirectory, $"{component} {counter}");
            counter++;
        }
        Directory.CreateDirectory(url);
        return DirectoryFolderPath(url);
    }

    public string MoveFolder(string path, string parent)
    {
        Prepare();
        var sourcePath = NormalizeFolderPath(path);
        var parentPath = NormalizeFolderPath(parent);
        if (sourcePath.Length == 0) throw new InvalidOperationException("The notes root can’t be moved.");
        if (parentPath == sourcePath || parentPath.StartsWith(sourcePath + "/", StringComparison.OrdinalIgnoreCase))
            throw new InvalidOperationException("A folder can’t be moved inside itself.");

        var source = FolderURLFor(sourcePath);
        if (!Directory.Exists(source)) throw new DirectoryNotFoundException("The folder no longer exists.");
        var destinationParent = FolderURLFor(parentPath);
        if (string.Equals(Path.GetFullPath(Path.GetDirectoryName(source) ?? ""),
                Path.GetFullPath(destinationParent), StringComparison.OrdinalIgnoreCase)) return sourcePath;
        Directory.CreateDirectory(destinationParent);
        var name = Path.GetFileName(source);
        if (parentPath.Length == 0 && name.Equals(ImagesFolderName, StringComparison.OrdinalIgnoreCase))
            name += " 2";
        var destination = Path.Combine(destinationParent, name);
        var counter = 2;
        while (Directory.Exists(destination))
        {
            destination = Path.Combine(destinationParent, $"{name} {counter}");
            counter++;
        }
        Directory.Move(source, destination);
        return DirectoryFolderPath(destination);
    }

    public string RenameFolder(string path, string name)
    {
        Prepare();
        var sourcePath = NormalizeFolderPath(path);
        if (sourcePath.Length == 0) throw new InvalidOperationException("The notes root can’t be renamed.");
        var trimmed = name.Trim();
        if (trimmed.Length == 0) throw new InvalidOperationException("A folder needs a name.");
        var source = FolderURLFor(sourcePath);
        if (!Directory.Exists(source)) throw new DirectoryNotFoundException("The folder no longer exists.");
        var component = SanitizedFilename(trimmed);
        if (component == Path.GetFileName(source)) return sourcePath;

        var parentPath = NormalizeFolderPath(sourcePath.Contains('/')
            ? sourcePath[..sourcePath.LastIndexOf('/')] : "");
        var destinationParent = FolderURLFor(parentPath);
        var destination = Path.Combine(destinationParent, component);

        // Case-only rename on a case-insensitive volume: move through a
        // temporary name so "Archive" can become "archive".
        if (string.Equals(Path.GetFileName(source), component, StringComparison.OrdinalIgnoreCase))
        {
            var temporary = Path.Combine(destinationParent, $".rename-{Guid.NewGuid():N}");
            Directory.Move(source, temporary);
            try
            {
                Directory.Move(temporary, destination);
                return DirectoryFolderPath(destination);
            }
            catch
            {
                try { Directory.Move(temporary, source); } catch { }
            }
        }

        var counter = 2;
        while (Directory.Exists(destination))
        {
            destination = Path.Combine(destinationParent, $"{component} {counter}");
            counter++;
        }
        Directory.Move(source, destination);
        return DirectoryFolderPath(destination);
    }

    public void RemoveEmptyFolder(string path)
    {
        var clean = NormalizeFolderPath(path);
        if (clean.Length == 0) throw new InvalidOperationException("The notes root can’t be deleted.");
        var url = FolderURLFor(clean);
        if (Directory.EnumerateFileSystemEntries(url).Any())
            throw new InvalidOperationException("The folder still contains notes or folders. Move them out first.");
        Directory.Delete(url);
    }

    public List<(string Name, CanvasDocument Document)> Templates()
    {
        if (!Directory.Exists(TemplatesURL)) return new List<(string, CanvasDocument)>();
        var result = new List<(string Name, CanvasDocument Document)>();
        foreach (var file in Directory.EnumerateFiles(TemplatesURL)
            .Where(f => f.EndsWith("." + FileExtension, StringComparison.OrdinalIgnoreCase)))
        {
            try
            {
                var document = InkdownJson.Deserialize<CanvasDocument>(File.ReadAllText(file));
                if (document is null) continue;
                result.Add((document.TemplateName ?? Path.GetFileNameWithoutExtension(file), document));
            }
            catch { }
        }
        return result.OrderBy(pair => pair.Name, StringComparer.OrdinalIgnoreCase).ToList();
    }

    public void SaveTemplate(CanvasDocument document, string name)
    {
        Directory.CreateDirectory(TemplatesURL);
        var copy = document.Clone();
        copy.TemplateName = name;
        copy.IsFavorite = null;
        copy.IsPinned = null;
        var json = InkdownJson.Serialize(copy);
        var baseName = SanitizedFilename(name);
        var url = Path.Combine(TemplatesURL, baseName + "." + FileExtension);
        if (File.Exists(url))
        {
            var existingName = TryReadTemplateName(url);
            if (!string.Equals(existingName, name, StringComparison.Ordinal))
            {
                var counter = 2;
                do
                {
                    url = Path.Combine(TemplatesURL, $"{baseName} {counter}.{FileExtension}");
                    counter++;
                } while (File.Exists(url));
            }
        }
        WriteAtomic(url, json);
    }

    private static string? TryReadTemplateName(string url)
    {
        try
        {
            return InkdownJson.Deserialize<CanvasDocument>(File.ReadAllText(url))?.TemplateName;
        }
        catch
        {
            return null;
        }
    }

    public Uri? ImageURL(string name)
    {
        var clean = Path.GetFileName(name);
        if (clean.Length == 0) return null;
        var direct = Path.Combine(ImagesURL, clean);
        if (File.Exists(direct)) return new Uri(direct);
        if (clean.Contains('.')) return null;
        foreach (var extension in ImageExtensions)
        {
            var candidate = direct + "." + extension;
            if (File.Exists(candidate)) return new Uri(candidate);
        }
        return null;
    }

    public List<string> ImageFiles() =>
        Directory.Exists(ImagesURL)
            ? Directory.EnumerateFiles(ImagesURL).ToList()
            : new List<string>();

    public string StoreImage(byte[] data, string extension = "png", DateTime? date = null)
    {
        Prepare();
        var stamp = (date ?? DateTime.Now).ToString("yyyyMMdd-HHmmss", CultureInfo.InvariantCulture);
        var cleaned = new string(extension.ToLowerInvariant().Where(char.IsLetterOrDigit).ToArray());
        var ext = cleaned.Length == 0 ? "png" : cleaned;
        var baseName = $"image-{stamp}";
        var name = baseName;
        var counter = 2;
        var url = Path.Combine(ImagesURL, name + "." + ext);
        while (File.Exists(url))
        {
            name = $"{baseName}-{counter}";
            counter++;
            url = Path.Combine(ImagesURL, name + "." + ext);
        }
        File.WriteAllBytes(url, data);
        return name;
    }

    public List<string> RemoveUnreferencedImages(HashSet<string> referenced)
    {
        var removed = new List<string>();
        foreach (var file in ImageFiles())
        {
            var extension = Path.GetExtension(file).TrimStart('.').ToLowerInvariant();
            if (!ImageExtensions.Contains(extension)) continue;
            var baseName = Path.GetFileNameWithoutExtension(file);
            var fullName = Path.GetFileName(file);
            if (referenced.Contains(baseName) || referenced.Contains(fullName)) continue;
            File.Delete(file);
            removed.Add(fullName);
        }
        return removed;
    }

    public List<string> BackupFilesFor(string documentTitle, string? currentUrl = null)
    {
        if (string.IsNullOrEmpty(currentUrl) && documentTitle.EndsWith("." + FileExtension, StringComparison.OrdinalIgnoreCase))
            currentUrl = documentTitle;
        if (string.IsNullOrEmpty(currentUrl) && documentTitle.Contains(Path.DirectorySeparatorChar))
            currentUrl = documentTitle;

        var bases = new[] { SanitizedFilename(documentTitle) }.ToList();
        if (!string.IsNullOrEmpty(currentUrl))
        {
            var currentBase = Path.GetFileNameWithoutExtension(currentUrl);
            if (!bases.Contains(currentBase)) bases.Add(currentBase);
        }
        if (!Directory.Exists(BackupsURL)) return new List<string>();
        return Directory.EnumerateFiles(BackupsURL)
            .Where(file =>
            {
                if (!file.EndsWith("." + FileExtension, StringComparison.OrdinalIgnoreCase)) return false;
                var stem = Path.GetFileNameWithoutExtension(file);
                return bases.Any(baseName =>
                {
                    var prefix = baseName + "-";
                    if (!stem.StartsWith(prefix, StringComparison.OrdinalIgnoreCase)) return false;
                    var stamp = stem[prefix.Length..];
                    return stamp.Length == 19 && stamp[8] == '-' && stamp[15] == '-'
                        && stamp.Where((c, i) => i != 8 && i != 15).All(char.IsDigit);
                });
            })
            .OrderByDescending(File.GetLastWriteTimeUtc)
            .ToList();
    }

    private void BackupFile(string url)
    {
        var baseName = Path.GetFileNameWithoutExtension(url);
        var now = DateTime.UtcNow;
        lock (BackupLock)
        {
            if (LastBackup.TryGetValue(baseName, out var last))
            {
                if (now - last < BackupInterval) return;
            }
            else
            {
                var newest = BackupFilesFor(baseName).FirstOrDefault();
                if (newest is not null && now - File.GetLastWriteTimeUtc(newest) < BackupInterval)
                {
                    LastBackup[baseName] = File.GetLastWriteTimeUtc(newest);
                    return;
                }
            }
        }

        Directory.CreateDirectory(BackupsURL);
        var stamp = now.ToString("yyyyMMdd-HHmmss-fff", CultureInfo.InvariantCulture);
        var destination = Path.Combine(BackupsURL, $"{baseName}-{stamp}.{FileExtension}");
        File.Copy(url, destination, overwrite: true);
        lock (BackupLock) LastBackup[baseName] = now;

        foreach (var old in BackupFilesFor(baseName).Skip(5)) File.Delete(old);
    }

    private static string UniqueURL(string baseName, Guid id, string directory)
    {
        var plain = Path.Combine(directory, baseName + "." + FileExtension);
        if (!File.Exists(plain)) return plain;
        var suffix = id.ToString("D")[..4].ToUpperInvariant();
        var candidate = Path.Combine(directory, $"{baseName} ({suffix}).{FileExtension}");
        var counter = 2;
        while (File.Exists(candidate))
        {
            candidate = Path.Combine(directory, $"{baseName} ({suffix}) {counter}.{FileExtension}");
            counter++;
        }
        return candidate;
    }

    public static string SanitizedFilename(string title)
    {
        var invalid = new HashSet<char>(new[] { '/', '\\', ':', '?', '%', '*', '|', '"', '<', '>', '\n', '\r', '\t' });
        var cleaned = new string((title ?? "").Select(c => invalid.Contains(c) || char.IsControl(c) ? '-' : c).ToArray());
        cleaned = string.Join(" ", cleaned.Split(new[] { ' ', '\t' }, StringSplitOptions.RemoveEmptyEntries));
        cleaned = cleaned.Trim().TrimStart('.');
        if (cleaned.Length > 64) cleaned = cleaned[..64].Trim();
        cleaned = cleaned.TrimEnd('.', ' ');
        if (cleaned.Length == 0) return "Untitled";

        var reserved = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
        {
            "CON", "PRN", "AUX", "NUL",
            "COM1", "COM2", "COM3", "COM4", "COM5", "COM6", "COM7", "COM8", "COM9",
            "LPT1", "LPT2", "LPT3", "LPT4", "LPT5", "LPT6", "LPT7", "LPT8", "LPT9",
        };
        if (reserved.Contains(cleaned)) cleaned += "_";
        return cleaned;
    }

    public static bool IsFolderEmpty(string url) =>
        !Directory.Exists(url) || Directory.EnumerateFileSystemEntries(url)
            .All(path => Path.GetFileName(path) is ".DS_Store" or "desktop.ini");

    public static int CopyLibrary(string source, string destination)
    {
        var sourceFull = Path.TrimEndingDirectorySeparator(Path.GetFullPath(source));
        var destinationFull = Path.TrimEndingDirectorySeparator(Path.GetFullPath(destination));
        if (string.Equals(sourceFull, destinationFull, StringComparison.OrdinalIgnoreCase)) return 0;
        if (destinationFull.StartsWith(sourceFull + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
            throw new InvalidOperationException("The destination can’t be inside the current notes folder.");
        if (!IsFolderEmpty(destination))
            throw new InvalidOperationException("Choose an empty folder for the copy.");
        Directory.CreateDirectory(destination);
        var copied = 0;
        foreach (var path in Directory.EnumerateFileSystemEntries(source))
        {
            if (Path.GetFileName(path) is ".DS_Store" or "desktop.ini") continue;
            var target = Path.Combine(destination, Path.GetFileName(path));
            if (Directory.Exists(path)) CopyDirectory(path, target);
            else File.Copy(path, target, overwrite: true);
            copied++;
        }
        return copied;
    }

    private static void CopyDirectory(string source, string destination)
    {
        Directory.CreateDirectory(destination);
        foreach (var directory in Directory.EnumerateDirectories(source))
            CopyDirectory(directory, Path.Combine(destination, Path.GetFileName(directory)));
        foreach (var file in Directory.EnumerateFiles(source))
            File.Copy(file, Path.Combine(destination, Path.GetFileName(file)), overwrite: true);
    }

    public static string HashFile(string path)
    {
        using var stream = File.OpenRead(path);
        return Convert.ToHexString(SHA256.HashData(stream)).ToLowerInvariant();
    }
}

/// <summary>Timestamped snapshots under `.versions/&lt;document-id&gt;/`.</summary>
public sealed class VersionSnapshot
{
    public string Id => Path.GetFileName(FileURL);
    public string FileURL { get; init; } = "";
    public Guid DocumentID { get; init; }
    public DateTime CapturedAt { get; init; }
    public string? Label { get; init; }
    public long ByteCount { get; init; }
    public string ContentHash { get; init; } = "";
    public string DisplayName => string.IsNullOrWhiteSpace(Label)
        ? CapturedAt.ToLocalTime().ToString("d MMM yyyy, HH:mm")
        : Label!;
}

public sealed class VersionStore
{
    private const string StampFormat = "yyyyMMdd-HHmmss-fff";

    public string RootURL { get; }

    public VersionStore(string folderURL) =>
        RootURL = Path.Combine(folderURL, NotesRepository.VersionsFolderName);

    private string DirectoryFor(Guid documentId) =>
        Path.Combine(RootURL, documentId.ToString("D").ToUpperInvariant());

    public VersionSnapshot? Snapshot(CanvasDocument document, string? label = null,
        TimeSpan? minimumInterval = null, DateTime? now = null)
    {
        var data = InkdownJson.SerializeBytes(document);
        var hash = Convert.ToHexString(SHA256.HashData(data)).ToLowerInvariant();
        var existing = Snapshots(document.Id);
        if (label is null)
        {
            if (existing.Count > 0)
            {
                var latest = existing[0];
                try
                {
                    if (File.ReadAllBytes(latest.FileURL).SequenceEqual(data)) return null;
                }
                catch { }
                if ((now ?? DateTime.UtcNow) - latest.CapturedAt
                    < (minimumInterval ?? TimeSpan.FromSeconds(60))) return null;
            }
        }

        var directory = DirectoryFor(document.Id);
        System.IO.Directory.CreateDirectory(directory);
        var stamp = (now ?? DateTime.UtcNow).ToString(StampFormat, CultureInfo.InvariantCulture);
        var baseName = $"{stamp}-{hash[..8]}";
        var file = Path.Combine(directory, baseName + "." + NotesRepository.FileExtension);
        if (!File.Exists(file)) File.WriteAllBytes(file, data);
        if (!string.IsNullOrWhiteSpace(label)) SetLabel(file, label);
        Prune(document.Id, now ?? DateTime.UtcNow);
        return Snapshots(document.Id).FirstOrDefault(snapshot =>
            string.Equals(snapshot.FileURL, file, StringComparison.OrdinalIgnoreCase));
    }

    public List<VersionSnapshot> Snapshots(Guid documentId)
    {
        var directory = DirectoryFor(documentId);
        if (!Directory.Exists(directory)) return new List<VersionSnapshot>();
        var result = new List<VersionSnapshot>();
        foreach (var file in Directory.EnumerateFiles(directory)
            .Where(path => path.EndsWith("." + NotesRepository.FileExtension, StringComparison.OrdinalIgnoreCase)))
        {
            var stem = Path.GetFileNameWithoutExtension(file);
            var parts = stem.Split('-');
            if (parts.Length < 4) continue;
            var stamp = string.Join("-", parts.Take(3));
            if (!DateTime.TryParseExact(stamp, StampFormat, CultureInfo.InvariantCulture,
                    DateTimeStyles.AssumeUniversal | DateTimeStyles.AdjustToUniversal, out var captured))
                captured = File.GetCreationTimeUtc(file);
            result.Add(new VersionSnapshot
            {
                FileURL = file,
                DocumentID = documentId,
                CapturedAt = captured,
                Label = ReadLabel(file),
                ByteCount = new FileInfo(file).Length,
                ContentHash = parts[^1],
            });
        }
        return result.OrderByDescending(snapshot => snapshot.CapturedAt).ToList();
    }

    public CanvasDocument Load(VersionSnapshot snapshot) =>
        InkdownJson.Deserialize<CanvasDocument>(File.ReadAllText(snapshot.FileURL))
        ?? throw new InvalidDataException("That snapshot is unreadable.");

    public void SetLabel(VersionSnapshot snapshot, string? label) => SetLabel(snapshot.FileURL, label);

    private static string Sidecar(string file) => Path.ChangeExtension(file, ".label");

    private static string? ReadLabel(string file)
    {
        try
        {
            var sidecar = Sidecar(file);
            if (!File.Exists(sidecar)) return null;
            var text = File.ReadAllText(sidecar).Trim();
            return text.Length == 0 ? null : text;
        }
        catch
        {
            return null;
        }
    }

    private static void SetLabel(string file, string? label)
    {
        var sidecar = Sidecar(file);
        var clean = label?.Trim() ?? "";
        if (clean.Length == 0)
        {
            if (File.Exists(sidecar)) File.Delete(sidecar);
        }
        else
        {
            File.WriteAllText(sidecar, clean);
        }
    }

    public void DeleteAll(Guid documentId)
    {
        var directory = DirectoryFor(documentId);
        if (Directory.Exists(directory)) Directory.Delete(directory, recursive: true);
    }

    /// <summary>Keeps every labelled snapshot plus a thinned timeline: all of today,
    /// hourly for a week, then daily. Neither clock skew nor corrupt dates can erase everything.</summary>
    public void Prune(Guid documentId, DateTime now)
    {
        var all = Snapshots(documentId);
        if (all.Count <= 1) return;
        var kept = new HashSet<string>(StringComparer.Ordinal);
        var hourly = new HashSet<long>();
        var daily = new HashSet<long>();
        foreach (var snapshot in all)
        {
            if (snapshot.Label is not null) { kept.Add(snapshot.FileURL); continue; }
            var age = now - snapshot.CapturedAt;
            if (age < TimeSpan.FromDays(1)) kept.Add(snapshot.FileURL);
            else if (age < TimeSpan.FromDays(7))
            {
                if (hourly.Add(new DateTimeOffset(snapshot.CapturedAt).ToUnixTimeSeconds() / 3600))
                    kept.Add(snapshot.FileURL);
            }
            else
            {
                if (daily.Add(new DateTimeOffset(snapshot.CapturedAt).ToUnixTimeSeconds() / 86400))
                    kept.Add(snapshot.FileURL);
            }
        }
        if (kept.Count == 0 && all.Count > 0) kept.Add(all[0].FileURL);
        foreach (var snapshot in all.Where(snapshot => !kept.Contains(snapshot.FileURL)))
        {
            try { File.Delete(snapshot.FileURL); } catch { }
            try { var sidecar = Sidecar(snapshot.FileURL); if (File.Exists(sidecar)) File.Delete(sidecar); } catch { }
        }
    }
}

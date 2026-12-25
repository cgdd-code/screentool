// Findet Originaldateien, die auf diesem Gerät unter einem anderen Pfad liegen. Nur lesend.
// Gegenstück: Sources/STCore/Originals.swift – Regeln synchron halten (ADR 0005).
using System.Text;
using System.Text.Json;

namespace ScreenTool.Viewer;

/// <summary>Bekannte Orte eines Bildes laut Datenbank: Quellordner auf dem Mac mit sti und Pfad relativ dazu, beide mit „/“.</summary>
internal sealed record OriginalFile(string Sha256, long Size, (string Root, string Rel)[] Places)
{
    public static OriginalFile? Parse(JsonElement e)
    {
        if (e.ValueKind != JsonValueKind.Object || !e.TryGetProperty("sha256", out var sha) || sha.ValueKind != JsonValueKind.String
            || !e.TryGetProperty("size", out var size) || size.ValueKind != JsonValueKind.Number || !size.TryGetInt64(out var bytes)
            || !e.TryGetProperty("places", out var places) || places.ValueKind != JsonValueKind.Array) return null;
        return new OriginalFile(sha.GetString()!, bytes, places.EnumerateArray()
            .Where(p => p.ValueKind == JsonValueKind.Array && p.GetArrayLength() == 2 && p[0].ValueKind == JsonValueKind.String && p[1].ValueKind == JsonValueKind.String)
            .Select(p => Place(p[0].GetString()!, p[1].GetString()!)).ToArray());
    }

    /// <summary>Ältere Datenbanken enthalten hinter Symlinks absolute statt relativer Pfade.</summary>
    public static (string, string) Place(string root, string rel)
    {
        foreach (var b in new[] { root + "/", "/private" + root + "/" }) if (rel.StartsWith(b, StringComparison.Ordinal)) return (root, rel[b.Length..]);
        return (root, rel);
    }
}

internal sealed class Originals
{
    public enum State { Found, Changed, Missing, Unassigned }
    public sealed record Report(int Total, int InPlace, int Moved, int Missing, int OnlineOnly);

    /// <summary>Quellordner laut Datenbank → Ordner auf diesem Gerät</summary>
    public Dictionary<string, string> Folders { get; init; } = [];
    /// <summary>SHA-256 → Pfad, für Dateien, die hier an anderer Stelle liegen</summary>
    public Dictionary<string, string> Moved { get; init; } = [];

    public static Originals Load(string path)
    {
        try { return JsonSerializer.Deserialize<Originals>(File.ReadAllText(path)) ?? new(); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or JsonException) { return new(); }
    }
    public void Save(string path) => Files.WriteAtomic(path, JsonSerializer.Serialize(this));

    /// <summary>Sucht das Original und prüft den Inhalt per SHA-256. Merkt sich dabei erratene Ordner.</summary>
    /// <param name="database">Pfad der geöffneten Datenbank als Anhaltspunkt</param>
    public (State State, string Path) Locate(OriginalFile f, string? database, CancellationToken ct = default)
    {
        string? changed = null;
        var assigned = false;
        foreach (var (root, rel) in f.Places)
        {
            if (!IsSafe(rel)) continue;
            var known = Folders.GetValueOrDefault(root);
            assigned |= known is not null;
            foreach (var folder in known is not null ? [known] : Guesses(root, database, Home))
            {
                if (Resolve(folder, rel) is not { } hit) continue;
                if (hit.Size == f.Size && Matches(hit.Path, f.Sha256, ct)) { Folders[root] = folder; return (State.Found, hit.Path); }
                if (known is not null) changed = hit.Path;
            }
        }
        if (Moved.TryGetValue(f.Sha256, out var moved) && IsImage(moved) && Info(moved) is { } m && m.Size == f.Size && Matches(moved, f.Sha256, ct)) return (State.Found, moved);
        return changed is not null ? (State.Changed, changed) : (assigned ? State.Missing : State.Unassigned, "");
    }

    private static string Home => Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);

    /// <summary>
    /// Naheliegende Orte: derselbe Pfad im eigenen Benutzerordner oder neben der Datenbank. Der Quellordner stammt aus der Datenbank;
    /// nur schlichte Mac-Pfade zählen, damit nie eine Netzwerkadresse wie \\server\freigabe angesprochen wird.
    /// </summary>
    public static IEnumerable<string> Guesses(string root, string? database, string home)
    {
        var parts = root.Split('/', StringSplitOptions.RemoveEmptyEntries);
        if (parts.Length == 0 || !root.StartsWith('/') || root.StartsWith("//", StringComparison.Ordinal) || parts.Any(p => !IsSafePart(p))) return [];
        var found = new List<string>();
        if (parts.Length > 2 && parts[0] is ("Users" or "home")) found.Add(Path.Combine([home, .. parts[2..]]));
        var dir = database is null ? null : Path.GetDirectoryName(Path.GetFullPath(database));
        for (var i = 0; i < 4 && dir is not null; i++, dir = Path.GetDirectoryName(dir))
            for (var n = 1; n <= Math.Min(3, parts.Length); n++) found.Add(Path.Combine([dir, .. parts[^n..]]));
        return found.Distinct();
    }

    /// <summary>
    /// Vergleicht <paramref name="folder"/> mit den Pfaden aus der Datenbank. Der passende Ordner wird auch gefunden, wenn eine Ebene zu hoch
    /// oder zu tief gewählt ist. Verschobene Dateien bestätigt SHA-256; reine Cloud-Dateien werden dafür nicht geladen.
    /// </summary>
    public Report Scan(IReadOnlyList<OriginalFile> files, string folder, Action<int, int> progress, CancellationToken ct)
    {
        if (!Directory.Exists(folder)) throw new ViewerException(Lang.T($"Ordner nicht lesbar: {folder}", $"Folder not readable: {folder}"));
        var extensions = files.SelectMany(f => f.Places).Select(p => Path.GetExtension(p.Rel).ToLowerInvariant()).ToHashSet();
        var bySize = new Dictionary<long, List<(string Path, string Name, bool Online)>>();
        var count = 0;
        var options = new EnumerationOptions { RecurseSubdirectories = true, IgnoreInaccessible = true, AttributesToSkip = FileAttributes.Hidden | FileAttributes.System };
        foreach (var path in Directory.EnumerateFiles(folder, "*", options))
        {
            if (!extensions.Contains(Path.GetExtension(path).ToLowerInvariant())) continue;
            if (++count % 200 == 0) { ct.ThrowIfCancellationRequested(); progress(count, 0); }
            if (Info(path) is not { } i) continue;
            if (!bySize.TryGetValue(i.Size, out var list)) bySize[i.Size] = list = [];
            list.Add((path, Key(Path.GetFileName(path)), i.Online));
        }

        // Jeder Treffer mit passendem Namen, Größe und Pfadende stimmt für den Ordner, der sich daraus ergibt.
        var votes = new Dictionary<string, Dictionary<string, int>>();
        foreach (var f in files)
        {
            if (!bySize.TryGetValue(f.Size, out var entries)) continue;
            foreach (var (root, rel) in f.Places.Distinct().Where(p => IsSafe(p.Rel)))
            {
                var parts = Key(rel).Split('/');
                foreach (var e in entries.Where(e => e.Name == parts[^1]))
                {
                    var dir = e.Path;
                    var i = parts.Length;
                    while (i > 0 && dir is not null && Key(Path.GetFileName(dir)) == parts[i - 1]) { dir = Path.GetDirectoryName(dir); i--; }
                    if (i > 0 || dir is null) continue;
                    if (!votes.TryGetValue(root, out var v)) votes[root] = v = [];
                    v[dir] = v.GetValueOrDefault(dir) + 1;
                }
            }
        }
        foreach (var (root, v) in votes) Folders[root] = v.OrderByDescending(x => x.Value).ThenBy(x => x.Key.Length).ThenBy(x => x.Key, StringComparer.Ordinal).First().Key;

        int inPlace = 0, moved = 0, missing = 0, online = 0;
        for (var n = 0; n < files.Count; n++)
        {
            ct.ThrowIfCancellationRequested();
            if (n % 50 == 0) progress(n, files.Count);
            var f = files[n];
            var here = f.Places.Where(p => IsSafe(p.Rel) && Folders.ContainsKey(p.Root)).Select(p => Resolve(Folders[p.Root], p.Rel)).FirstOrDefault(x => x?.Size == f.Size);
            if (here is not null) { inPlace++; if (here.Value.Online) online++; Moved.Remove(f.Sha256); continue; }
            var names = f.Places.Select(p => Key(p.Rel[(p.Rel.LastIndexOf('/') + 1)..])).ToHashSet();
            var hit = bySize.GetValueOrDefault(f.Size, []).OrderByDescending(e => names.Contains(e.Name))
                .Where(e => e.Online ? names.Contains(e.Name) : Matches(e.Path, f.Sha256, ct)).Select(e => ((string Path, string Name, bool Online)?)e).FirstOrDefault();
            if (hit is { } h) { moved++; if (h.Online) online++; Moved[f.Sha256] = h.Path; }
            else { missing++; Moved.Remove(f.Sha256); }
        }
        progress(files.Count, files.Count);
        return new Report(files.Count, inPlace, moved, missing, online);
    }

    // ---------- Hilfen ----------

    private static string Key(string s) => s.Normalize(NormalizationForm.FormC).ToLowerInvariant();

    /// <summary>Nicht lesbare Dateien gelten als kein Treffer.</summary>
    private static bool Matches(string path, string sha, CancellationToken ct)
    {
        try { return Files.Sha256(path, ct) == sha; } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return false; }
    }

    /// <summary>Umlaute speichern macOS und Windows verschieden (zerlegt oder zusammengesetzt); beide Schreibweisen versuchen.</summary>
    private static (string Path, long Size, bool Online)? Resolve(string folder, string rel)
    {
        foreach (var r in new[] { rel, rel.Normalize(NormalizationForm.FormC), rel.Normalize(NormalizationForm.FormD) }.Distinct())
        {
            var path = Path.Combine(folder, r.Replace('/', Path.DirectorySeparatorChar));
            if (Info(path) is { } i) return (path, i.Size, i.Online);
        }
        return null;
    }

    private static readonly HashSet<string> Devices = new(
        ["CON", "PRN", "AUX", "NUL", "CONIN$", "CONOUT$", .. Enumerable.Range(0, 10).SelectMany(i => new[] { $"COM{i}", $"LPT{i}" })], StringComparer.OrdinalIgnoreCase);

    /// <summary>Ein Pfadteil ohne Sonderbedeutung unter Windows (Laufwerk, Datenstrom, Gerät, Netzwerkpfad).</summary>
    private static bool IsSafePart(string p) =>
        p.Length > 0 && p is not ("." or "..") && p.IndexOfAny(['\\', ':', '*', '?', '"', '<', '>', '|']) < 0 && !p.Any(char.IsControl)
        && p[^1] is not ('.' or ' ') && !Devices.Contains(p.Split('.')[0].TrimEnd());

    /// <summary>Pfade stammen aus der Datenbank: nur Bilder unterhalb des zugeordneten Ordners zulassen.</summary>
    public static bool IsSafe(string rel) => rel.Split('/').All(IsSafePart) && IsImage(rel);

    public static bool IsImage(string path) => Path.GetExtension(path).ToLowerInvariant()
        is ".png" or ".jpg" or ".jpeg" or ".heic" or ".heif" or ".tif" or ".tiff" or ".gif" or ".webp" or ".bmp" or ".avif" or ".jp2";

    private static (long Size, bool Online)? Info(string path)
    {
        try
        {
            var i = new FileInfo(path);
            const FileAttributes onDemand = (FileAttributes)0x440000;   // RECALL_ON_DATA_ACCESS, RECALL_ON_OPEN: Inhalt liegt nur in der Cloud
            return i.Exists && (i.Attributes & FileAttributes.Directory) == 0 ? (i.Length, (i.Attributes & (FileAttributes.Offline | onDemand)) != 0) : null;
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or ArgumentException or NotSupportedException) { return null; }
    }
}

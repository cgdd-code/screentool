// Datenbanken weiterer Macs für die gemeinsame Suche (ADR 0012). Gegenstück: Sources/STCore/ViewerMacs.swift und MacRegistry.swift – synchron halten.
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace ScreenTool.Viewer;

/// <summary>Liste der Macs an einem Ziel (macs.json). Der Inhalt ist nicht vertrauenswürdig: alles Unerwartete ist ein Fehler.</summary>
internal sealed partial record MacRegistry(string Root, IReadOnlyList<string> Macs)
{
    public const string FileName = "macs.json";
    public const int MaxBytes = 16384, Limit = 32;
    public static readonly MacRegistry Empty = new("", []);

    [GeneratedRegex(@"\A[0-9a-f]{16}\z")] private static partial Regex Pattern();
    public static bool IsId(string? s) => s is not null && Pattern().IsMatch(s);

    public static MacRegistry Parse(ReadOnlyMemory<byte> data)
    {
        try
        {
            if (data.Length > MaxBytes) throw Bad();
            using var d = JsonDocument.Parse(data);
            var r = d.RootElement;
            if (r.ValueKind != JsonValueKind.Object || r.GetProperty("v").GetInt32() != 1) throw Bad();
            var root = r.TryGetProperty("root", out var x) && x.ValueKind != JsonValueKind.Null ? x.GetString() : "";
            var macs = r.GetProperty("macs").EnumerateArray().Select(m => m.GetString()!).ToList();
            if (root != "" && !IsId(root) || macs.Count > Limit || !macs.All(IsId)) throw Bad();
            return new(root!, macs.Distinct().Where(m => m != root).ToList());
        }
        catch (Exception e) when (e is JsonException or KeyNotFoundException or InvalidOperationException or FormatException) { throw Bad(); }
    }
    private static ViewerException Bad() => new(Lang.T("Die Liste der Macs ist nicht lesbar", "The list of Macs is not readable"));
}

/// <summary>Weitere Datenbanken neben der offenen. Die Web-UI holt die Liste über /db/macs und jede Datei über /db/&lt;Kennung&gt;.</summary>
internal sealed record ViewerMacs(string Root, IReadOnlyList<(string Id, string Path)> Files, IReadOnlyList<string> Notes)
{
    public static readonly ViewerMacs None = new("", [], []);
    /// <summary>Alle Datenbanken liegen im Arbeitsspeicher. Darüber hinaus kommt von weiteren Macs die kompakte Fassung.</summary>
    public const long Limit = 1_000_000_000;
    private const string Full = "screentool.sqlite", Lite = "screentool-lite.sqlite", Sealed = ".enc";

    public string? Path(string id) => Files.Where(f => f.Id == id).Select(f => f.Path).FirstOrDefault();
    public byte[] Json() => JsonSerializer.SerializeToUtf8Bytes(new { root = Root, macs = Files.Select(f => f.Id), notes = Notes });
    public static string Unchecked(string why) => Lang.T($"Weitere Macs konnten nicht geprüft werden: {why}", $"Other Macs could not be checked: {why}");

    /// <summary>Nachbarn einer Datenbank im Publish-Ordner. Ohne macs.json daneben gibt es keine.</summary>
    public static ViewerMacs Beside(string database, long limit = Limit)
    {
        string dir = System.IO.Path.GetDirectoryName(database) ?? "", name = System.IO.Path.GetFileName(database), list = System.IO.Path.Combine(dir, MacRegistry.FileName);
        if (name is not (Full or Full + Sealed or Lite or Lite + Sealed) || !File.Exists(list)) return None;
        MacRegistry r;
        try { r = new FileInfo(list).Length > MacRegistry.MaxBytes ? MacRegistry.Parse(new byte[MacRegistry.MaxBytes + 1]) : MacRegistry.Parse(File.ReadAllBytes(list)); }
        catch (Exception e) when (e is ViewerException or IOException or UnauthorizedAccessException) { return None with { Notes = [Unchecked(e.Message)] }; }
        var files = new List<(string, string)>(); var notes = new List<string>();
        static long Length(string p) => File.Exists(p) ? new FileInfo(p).Length : 0;
        var sum = Length(database);
        foreach (var id in r.Macs)
        {
            string? Found(string n) => new[] { n + Sealed, n }.Select(f => System.IO.Path.Combine(dir, "macs", id, f)).FirstOrDefault(File.Exists);
            string? full = Found(Full), lite = Found(Lite);
            var small = name.StartsWith(Lite, StringComparison.Ordinal) || full is null || sum + Length(full) > limit;
            if ((small ? lite ?? full : full) is not { } hit)
            {
                notes.Add(Lang.T("Ein weiterer Mac hat hier keine Datenbank. Vielleicht ist sie noch nicht aus der Cloud geladen.", "Another Mac has no database here. It may not have been downloaded from the cloud yet."));
                continue;
            }
            sum += Length(hit);
            files.Add((id, hit));
        }
        return new(r.Root, files, notes);
    }
}

/// <summary>
/// Alle Datenbanken in einem WebDAV-Ordner: die im Hauptbereich und je eine Kopie der weiteren Macs.
/// Probleme mit weiteren Macs werden Hinweise; nur ein Fehler im Hauptbereich bricht ab.
/// </summary>
internal sealed class RemoteMacs : IDisposable
{
    /// <param name="Fingerprint">ändert sich genau dann, wenn eine der Datenbanken neuen Inhalt hat</param>
    public sealed record Snapshot(string Path, string Name, ViewerMacs Macs, string Fingerprint);
    public sealed record Entry(string Id, bool Compact);
    public sealed record Saved(string Root, List<Entry> Macs, List<string> Notes);

    private readonly RemoteSource source;
    private readonly string password, cache;
    private readonly long limit;
    private readonly RemoteDatabase main;
    private readonly WebDavClient client;
    private readonly Dictionary<string, RemoteDatabase> others = [];
    private double delay = 2;
    public double RetryDelay { set { delay = value; main.RetryDelay = value; } }

    public RemoteMacs(RemoteSource source, string password, string cache, long limit = ViewerMacs.Limit)
    {
        (this.source, this.password, this.cache, this.limit) = (source, password, cache, limit);
        main = new RemoteDatabase(source, password, cache);
        client = new WebDavClient(source.Url, source.User, password);
    }
    public void Dispose() { main.Dispose(); client.Dispose(); foreach (var d in others.Values) d.Dispose(); }

    private static string ListPath(RemoteSource s, string cache) => System.IO.Path.Combine(cache, "macs-" + Convert.ToHexStringLower(SHA256.HashData(Encoding.UTF8.GetBytes($"{s.Url}\n{s.User}")))[..16] + ".json");
    private static Saved Read(RemoteSource s, string cache)
    {
        try
        {
            if (JsonSerializer.Deserialize<Saved>(File.ReadAllText(ListPath(s, cache))) is { Root: not null, Macs: not null, Notes: not null } v)
                return v with { Macs = v.Macs.Where(m => MacRegistry.IsId(m?.Id)).ToList() };
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or JsonException) { /* noch nichts gemerkt */ }
        return new("", [], []);
    }
    private static RemoteSource Area(RemoteSource s, string id, bool compact) => RemoteSource.Create($"{s.Url.TrimEnd('/')}/macs/{id}", s.User, compact);
    private static (string Path, RemoteDatabase.Copy Info)? Copy(RemoteSource s, Entry m, string cache) => RemoteDatabase.Cached(Area(s, m.Id, m.Compact), cache);

    /// <summary>Zuletzt geladener Stand, auch ohne Netz nutzbar.</summary>
    public static Snapshot? Cached(RemoteSource s, string cache)
    {
        if (RemoteDatabase.Cached(s, cache) is not { } c) return null;
        var v = Read(s, cache);
        var files = new List<(string, string)>(); var print = c.Info.Sha256;
        foreach (var m in v.Macs)
        {
            if (Copy(s, m, cache) is not { } hit) continue;
            files.Add((m.Id, hit.Path)); print += "," + m.Id + hit.Info.Sha256;
        }
        return new(c.Path, c.Info.Remote.Name, new ViewerMacs(v.Root, files, v.Notes), print);
    }

    /// <summary>Entfernt alle Kopien dieses Servers, auch die der weiteren Macs.</summary>
    public static void RemoveCache(RemoteSource s, string cache)
    {
        foreach (var m in Read(s, cache).Macs) RemoteDatabase.RemoveCache(Area(s, m.Id, m.Compact), cache);
        RemoteDatabase.RemoveCache(s, cache);
        File.Delete(ListPath(s, cache));
    }

    /// <summary>Fragt den Server und lädt, was neu ist.</summary>
    public async Task SyncAsync(Action<long, long> progress, CancellationToken ct)
    {
        await main.SyncAsync(progress, ct);
        var before = Read(source, cache);
        MacRegistry r;
        try { r = await client.SmallAsync(MacRegistry.FileName, MacRegistry.MaxBytes, ct) is { } data ? MacRegistry.Parse(data) : MacRegistry.Empty; }
        catch (ViewerException e) { Save(before with { Notes = [ViewerMacs.Unchecked(e.Message)] }, ct); return; }
        var now = new List<Entry>(); var notes = new List<string>();
        long Length(RemoteSource s) => RemoteDatabase.Cached(s, cache) is { } c ? new FileInfo(c.Path).Length : 0;
        var sum = Length(source);
        foreach (var id in r.Macs)
        {
            var old = before.Macs.Find(m => m.Id == id);
            try
            {
                var compact = source.Compact || await FullSizeAsync(id, ct) is { } size && sum + size > limit;
                var entry = new Entry(id, compact);
                // Eintragen, bevor geladen wird: So findet „Trennen“ auch eine angefangene Kopie.
                if (old?.Compact != compact) Save(before with { Macs = [.. now, .. before.Macs.Where(b => b.Id != id && now.All(n => n.Id != b.Id)), entry] }, ct);
                var key = id + compact;
                if (!others.TryGetValue(key, out var db)) others[key] = db = new RemoteDatabase(Area(source, id, compact), password, cache) { RetryDelay = delay };
                now.Add(entry);
                await db.SyncAsync(progress, ct);
                sum += Length(Area(source, id, compact));
            }
            catch (Exception e) when (e is ViewerException or IOException or UnauthorizedAccessException)
            {
                if (old is not null && now.All(n => n.Id != id)) now.Add(old);
                notes.Add(Lang.T($"Ein weiterer Mac fehlt in der Suche oder ist nicht aktuell: {e.Message}", $"Another Mac is missing from the search or not up to date: {e.Message}"));
            }
        }
        // Nicht still verschwinden lassen: Der Server könnte einen Mac unterschlagen.
        foreach (var m in before.Macs.Where(m => !r.Macs.Contains(m.Id) && m.Id != r.Root && Copy(source, m, cache) is not null))
        {
            now.Add(m);
            notes.Add(Lang.T("Ein Mac steht nicht mehr in der Liste der Macs. Angezeigt wird seine letzte geladene Fassung.", "A Mac is no longer in the list of Macs. Showing the last version of it that was loaded."));
        }
        Save(new(r.Root, now, notes), ct);
    }

    /// <summary>Größe der vollen Fassung; null = es gibt keine.</summary>
    private async Task<long?> FullSizeAsync(string id, CancellationToken ct)
    {
        using var c = new WebDavClient(Area(source, id, false).Url, source.User, password);
        return (await c.StatAsync("screentool.sqlite.enc", ct) ?? await c.StatAsync("screentool.sqlite", ct))?.Size;
    }

    private void Save(Saved v, CancellationToken ct) { ct.ThrowIfCancellationRequested(); Files.WriteAtomic(ListPath(source, cache), JsonSerializer.Serialize(v)); }
}

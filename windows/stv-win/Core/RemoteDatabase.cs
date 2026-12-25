// Lokale Kopie einer Datenbank vom WebDAV-Server. Gegenstück: Sources/STCore/RemoteDatabase.swift – Regeln synchron halten (ADR 0005).
using System.Buffers.Binary;
using System.Globalization;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace ScreenTool.Viewer;

/// <summary>
/// Die bisherige Kopie bleibt nutzbar, bis eine neue vollständig geladen und geprüft ist; Änderungen auf dem Server während des Ladens werden erkannt.
/// </summary>
internal sealed class RemoteDatabase : IDisposable
{
    public sealed record Copy(RemoteFile Remote, string Sha256, string File);
    private const string Full = "screentool.sqlite", Lite = "screentool-lite.sqlite", Sealed = ".enc";

    private readonly RemoteSource source;
    private readonly string cache, directory;
    private readonly WebDavClient client;
    private readonly SemaphoreSlim gate = new(1);
    private Copy? copy;
    public double RetryDelay { get; set; } = 2;

    public RemoteDatabase(RemoteSource source, string password, string cache)
    {
        this.source = source;
        this.cache = cache;
        directory = Folder(source, cache);
        client = new WebDavClient(source.Url, source.User, password);
        copy = Read(directory);
    }

    public void Dispose() => client.Dispose();

    /// <summary>Zuletzt geladene Fassung, auch ohne Netz und ohne Passwort nutzbar.</summary>
    public static (string Path, Copy Info)? Cached(RemoteSource source, string cache) =>
        Read(Folder(source, cache)) is { } c ? (Path.Combine(Folder(source, cache), c.File), c) : null;

    /// <summary>Entfernt beide Fassungen samt Merker „hier wurde verschlüsselt veröffentlicht“.</summary>
    public static void RemoveCache(RemoteSource source, string cache)
    {
        foreach (var compact in new[] { true, false })
            if (Folder(source with { Compact = compact }, cache) is var d && Directory.Exists(d)) Directory.Delete(d, true);
        File.Delete(Pin(source, cache));
    }

    private static string Id(string text) => Convert.ToHexStringLower(SHA256.HashData(Encoding.UTF8.GetBytes(text)))[..16];
    private static string Folder(RemoteSource s, string cache) => Path.Combine(cache, Id($"{s.Url}\n{s.User}\n{s.Compact}"));
    private static string Pin(RemoteSource s, string cache) => Path.Combine(cache, "verschluesselt-" + Id($"{s.Url}\n{s.User}"));
    private static long Length(string path) => File.Exists(path) ? new FileInfo(path).Length : 0;

    private static Copy? Read(string directory)
    {
        try
        {
            var c = JsonSerializer.Deserialize<Copy>(File.ReadAllText(Path.Combine(directory, "state.json")));
            return c is not null && Length(Path.Combine(directory, c.File)) == c.Remote.Size ? c : null;
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or JsonException) { return null; }
    }

    /// <summary>
    /// Gewünschte Fassung, sonst die andere. Liegen verschlüsselt und unverschlüsselt nebeneinander, gilt die neuere.
    /// Wurde hier schon einmal verschlüsselt veröffentlicht, gilt Klartext als untergeschoben.
    /// </summary>
    private async Task<RemoteFile> FindAsync(CancellationToken ct)
    {
        var expectsSealed = copy?.Remote.Name.EndsWith(Sealed, StringComparison.Ordinal) == true || File.Exists(Pin(source, cache));
        foreach (var name in source.Compact ? new[] { Lite, Full } : [Full, Lite])
        {
            RemoteFile? enc = await client.StatAsync(name + Sealed, ct), plain = await client.StatAsync(name, ct);
            if (expectsSealed && plain is not null && (enc is null || Date(plain) > Date(enc)))
                throw new ViewerException(Lang.T(
                    $"Auf dem Server liegt „{name}“ jetzt unverschlüsselt, bisher war die Datenbank dort verschlüsselt. Sie wird nicht geöffnet. Wenn du die Verschlüsselung in sti selbst ausgeschaltet hast: Verbindung trennen und neu verbinden",
                    $"“{name}” on the server is now unencrypted, but the database there used to be encrypted. It will not be opened. If you turned off encryption in sti yourself: disconnect and connect again"));
            if (enc is not null && plain is not null) return Date(plain) > Date(enc) ? plain : enc;
            if ((enc ?? plain) is { } hit) return hit;
        }
        throw new ViewerException(Lang.T($"In diesem WebDAV-Ordner liegt keine screentool-Datenbank: {source.Url}", $"There is no screentool database in this WebDAV folder: {source.Url}"));
    }

    private static DateTimeOffset Date(RemoteFile f) =>
        DateTimeOffset.TryParse(f.Modified, CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out var d) ? d : DateTimeOffset.MinValue;

    /// <summary>Prüft Anmeldung und ob im Ordner eine Datenbank liegt; ändert nichts.</summary>
    public Task CheckAsync(CancellationToken ct) => FindAsync(ct);

    /// <summary>Fragt den Server und lädt bei Bedarf die neue Fassung. Bei jedem Fehler bleibt die bisherige Kopie unverändert.</summary>
    /// <returns>true = neuer Inhalt</returns>
    public async Task<bool> SyncAsync(Action<long, long> progress, CancellationToken ct)
    {
        await gate.WaitAsync(ct);
        try
        {
            Directory.CreateDirectory(directory);
            for (var failures = 0; ;)
            {
                var remote = await FindAsync(ct);
                if (copy is { } c && c.Remote.Version == remote.Version && c.Remote.Name == remote.Name && Length(Path.Combine(directory, c.File)) == c.Remote.Size) return false;
                var part = Path.Combine(directory, $"laden-{Id(remote.Name + remote.Version)}.part");
                foreach (var old in Directory.GetFiles(directory, "*.part")) if (old != part) File.Delete(old);
                if (Length(part) > remote.Size) File.Delete(part);
                var free = new DriveInfo(Path.GetFullPath(directory)).AvailableFreeSpace;
                if (free < remote.Size - Length(part) + 50_000_000)
                    throw new ViewerException(Lang.T($"Zu wenig Speicherplatz für die Datenbank ({remote.Size / 1_000_000} MB)", $"Not enough disk space for the database ({remote.Size / 1_000_000} MB)"));
                var before = Length(part);
                try
                {
                    await client.DownloadAsync(remote, part, n => progress(n, remote.Size), ct);
                    // Wurde die Datei währenddessen ersetzt, gilt das Geladene nicht: Es könnte aus zwei Fassungen bestehen.
                    if ((await client.StatAsync(remote.Name, ct))?.Version != remote.Version)
                        throw new RetryableException(Lang.T("WebDAV: Die Datenbank wurde während des Ladens ausgetauscht", "WebDAV: the database was replaced while loading"));
                }
                catch (RetryableException e)
                {
                    failures = Length(part) > before ? 1 : failures + 1;
                    if (failures > 4) throw new ViewerException(e.Message);
                    await Task.Delay(TimeSpan.FromSeconds(RetryDelay * Math.Pow(2, failures - 1)), ct);
                    continue;
                }
                var encrypted = remote.Name.EndsWith(Sealed, StringComparison.Ordinal);
                try { Check(part, encrypted); } catch (ViewerException) { File.Delete(part); throw; }
                if (encrypted) await File.WriteAllBytesAsync(Pin(source, cache), [], ct);
                return await AdoptAsync(part, remote, ct);
            }
        }
        finally { gate.Release(); }
    }

    private async Task<bool> AdoptAsync(string part, RemoteFile remote, CancellationToken ct)
    {
        var sha = await Task.Run(() => Files.Sha256(part, ct), ct);
        var old = copy;
        if (old is not null && old.Sha256 == sha && old.Remote.Name == remote.Name && Length(Path.Combine(directory, old.File)) == remote.Size)
        {
            Save(old with { Remote = remote });   // nur neue Kennung auf dem Server, gleicher Inhalt
            File.Delete(part);
            return false;
        }
        var file = $"{sha[..12]}-{remote.Name}";
        File.Move(part, Path.Combine(directory, file), true);
        Save(new Copy(remote, sha, file));
        if (old is not null && old.File != file)
            try { File.Delete(Path.Combine(directory, old.File)); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { /* Reste stören nicht, maßgeblich ist state.json */ }
        return true;
    }

    private void Save(Copy c)
    {
        Files.WriteAtomic(Path.Combine(directory, "state.json"), JsonSerializer.Serialize(c));
        copy = c;
    }

    /// <summary>Nur, dass es keine Fehlerseite oder halbe Datei ist. Den Inhalt prüft der Viewer beim Öffnen.</summary>
    private static void Check(string path, bool encrypted)
    {
        var head = new byte[100];
        using var f = File.OpenRead(path);
        var n = f.ReadAtLeast(head, head.Length, false);
        if (encrypted)
        {
            if (n < 12 || !head.AsSpan(0, 8).SequenceEqual("STVENC01"u8)) throw new ViewerException(Lang.T("Die Datei auf dem Server ist keine verschlüsselte screentool-Datenbank", "The file on the server is not an encrypted screentool database"));
            return;
        }
        if (n < 100 || !head.AsSpan(0, 15).SequenceEqual("SQLite format 3"u8)) throw new ViewerException(Lang.T("Die Datei auf dem Server ist keine screentool-Datenbank", "The file on the server is not a screentool database"));
        long page = BinaryPrimitives.ReadUInt16BigEndian(head.AsSpan(16)), count = BinaryPrimitives.ReadUInt32BigEndian(head.AsSpan(28));
        if (page == 1) page = 65536;
        // Die Seitenzahl gilt nur, wenn beide Änderungszähler übereinstimmen (SQLite-Dateiformat).
        if (head.AsSpan(24, 4).SequenceEqual(head.AsSpan(92, 4)) && page * count != f.Length)
            throw new ViewerException(Lang.T("Die Datenbank auf dem Server ist beschädigt oder unvollständig", "The database on the server is damaged or incomplete"));
    }
}

internal static class Files
{
    public static string Sha256(string path, CancellationToken ct)
    {
        using var f = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete, 1 << 20, FileOptions.SequentialScan);
        using var sha = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
        var buffer = new byte[1 << 20];
        for (int n; (n = f.Read(buffer)) > 0;) { ct.ThrowIfCancellationRequested(); sha.AppendData(buffer, 0, n); }
        return Convert.ToHexStringLower(sha.GetHashAndReset());
    }

    /// <summary>Ersetzt die Datei erst, wenn die neue vollständig geschrieben ist.</summary>
    public static void WriteAtomic(string path, string text)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        var temp = path + ".neu";
        using (var f = new FileStream(temp, FileMode.Create, FileAccess.Write)) { f.Write(Encoding.UTF8.GetBytes(text)); f.Flush(true); }
        File.Move(temp, path, true);
    }
}

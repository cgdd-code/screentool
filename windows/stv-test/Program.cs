// Selbsttest für WebDAV, lokale Kopie und Originaldateien der Windows-Hülle. Braucht python3 (Testserver scripts/test/webdav_server.py).
using System.Diagnostics;
using System.Security.Cryptography;
using System.Text;
using ScreenTool.Viewer;

int passed = 0, failed = 0;
void Check(bool ok, string what) { if (ok) { passed++; Console.WriteLine("  ✓ " + what); } else { failed++; Console.WriteLine("  ✗ " + what); } }
async Task<string> Fails(Func<Task> f) { try { await f(); return ""; } catch (ViewerException e) { return e.Message; } }
Console.OutputEncoding = Encoding.UTF8;
Lang.Chosen = "de";

var repo = AppContext.BaseDirectory;
while (!File.Exists(Path.Combine(repo, "AGENTS.md"))) repo = Path.GetDirectoryName(repo) ?? throw new Exception("Projektordner nicht gefunden");
var tmp = Directory.CreateTempSubdirectory("stv-test-").FullName;
var server = Path.Combine(tmp, "server");
string cache = Path.Combine(tmp, "cache"), log = server + ".log";

byte[] Plain(int seed, int pages = 200)   // Kopf einer SQLite-Datei, danach Zufall
{
    var b = new byte[pages * 4096];
    new Random(seed).NextBytes(b);
    Array.Clear(b, 0, 100);
    "SQLite format 3"u8.CopyTo(b); b[16] = 0x10; b[17] = 0; b[30] = (byte)(pages >> 8); b[31] = (byte)pages;
    return b;
}
byte[] Encrypted(int seed) { var b = new byte[700_000]; new Random(seed).NextBytes(b); "STVENC01"u8.CopyTo(b); return b; }
void Put(string rel, byte[] data, int age = 0)
{
    var p = Path.Combine(server, rel); Directory.CreateDirectory(Path.GetDirectoryName(p)!); File.WriteAllBytes(p, data); File.SetLastWriteTimeUtc(p, DateTime.UtcNow.AddHours(-age));
}

const string full = "screentool.sqlite", lite = "screentool-lite.sqlite";
foreach (var d in new[] { "ok", "flaky", "swap", "noetag" }) Put($"{d}/{full}", Plain(1));
Put($"ok/{lite}", Plain(2, 20)); Put($"swap/{full}.neu", Plain(3)); Put($"html/{full}", Encoding.UTF8.GetBytes("<html>Anmeldung</html>" + new string(' ', 200)));
Put($"kaputt/{full}", Plain(1)[..^4096]); Put("leer/x.txt", [1]);
Put($"sealed/{full}.enc", Encrypted(1), 5); Put($"sealed/{full}", Plain(1), 9);

var python = Process.Start(new ProcessStartInfo(OperatingSystem.IsWindows() ? "python" : "python3", ["-I", Path.Combine(repo, "scripts/test/webdav_server.py"), server]) { RedirectStandardOutput = true })!;
try
{
    var port = python.StandardOutput.ReadLine();
    string Url(string d) => $"http://127.0.0.1:{port}/{d}";
    const string pw = "geheim-für-test";
    RemoteSource Source(string d, bool compact = false) => RemoteSource.Create(Url(d), "tester", compact);
    RemoteDatabase Open(string d, bool compact = false, string password = pw) => new(Source(d, compact), password, cache) { RetryDelay = 0.01 };
    async Task<bool> Sync(RemoteDatabase db) => await db.SyncAsync((_, _) => { }, default);
    byte[] Local(string d, bool compact = false) => File.ReadAllBytes(RemoteDatabase.Cached(Source(d, compact), cache)!.Value.Path);

    Console.WriteLine("1) Adresse");
    foreach (var bad in new[] { "http://nas.local/x", "ftp://server/x", "https://u:p@server/x", "https://server/x?y", "server/x", "https://server/#a" })
        Check((await Fails(() => { WebDavClient.Validate(bad); return Task.CompletedTask; })).Length > 0, "abgelehnt: " + bad);
    Check(WebDavClient.Validate("https://server/ordner").AbsoluteUri == "https://server/ordner/", "Adresse endet auf /");

    Console.WriteLine("2) Laden");
    using (var db = Open("ok"))
    {
        long seen = 0;
        Check(await db.SyncAsync((n, _) => seen = n, default) && Local("ok").SequenceEqual(Plain(1)) && seen == Plain(1).Length, "erste Fassung geladen, Fortschritt gemeldet");
        Check(!await Sync(db), "unverändert: nichts geladen");
        Put($"ok/{full}", Plain(1));
        Check(!await Sync(db), "gleicher Inhalt mit neuer Kennung zählt nicht als neue Fassung");
        Put($"ok/{full}", Plain(4));
        Check(await Sync(db) && Local("ok").SequenceEqual(Plain(4)), "neue Fassung geladen");
        Check(Directory.GetFiles(Path.GetDirectoryName(RemoteDatabase.Cached(Source("ok"), cache)!.Value.Path)!).Length == 2, "alte Fassung aufgeräumt");
        Put($"ok/{full}", Encoding.UTF8.GetBytes("<html>" + new string(' ', 500)));
        Check((await Fails(() => Sync(db))).Contains("keine screentool-Datenbank") && Local("ok").SequenceEqual(Plain(4)), "Fehlerseite statt Datenbank: bisherige Kopie bleibt");
    }
    using (var db = Open("ok", true)) Check(await Sync(db) && Local("ok", true).SequenceEqual(Plain(2, 20)), "kompakte Fassung");
    using (var db = Open("flaky")) Check(await Sync(db) && Local("flaky").SequenceEqual(Plain(1)) && File.ReadAllLines(log).Count(l => l.StartsWith("GET /flaky")) > 3, "abreißende Verbindung wird fortgesetzt");
    using (var db = Open("swap")) Check(await Sync(db) && Local("swap").SequenceEqual(Plain(3)), "Austausch während des Ladens: nie eine Mischung");
    using (var db = Open("noetag")) Check(await Sync(db) && !await Sync(db), "Server ohne ETag");
    using (var db = Open("html")) Check((await Fails(() => Sync(db))).Length > 0 && RemoteDatabase.Cached(Source("html"), cache) is null, "Fehlerseite wird nicht übernommen");
    using (var db = Open("kaputt")) Check((await Fails(() => Sync(db))).Contains("unvollständig"), "abgeschnittene Datenbank erkannt");

    Console.WriteLine("3) Anmeldung und Fehler");
    using (var db = Open("ok", password: "falsch"))
    {
        var before = File.ReadAllLines(log).Length;
        WebDavException? error = null;
        try { await Sync(db); } catch (WebDavException e) { error = e; }
        Check(error?.NeedsLogin == true && !error.Message.Contains("falsch"), "falsches Passwort: " + error?.Message);
        Check(File.ReadAllLines(log).Length - before <= 2, "  ohne weitere Versuche (Kontosperre)");
    }
    using (var db = Open("leer")) Check((await Fails(() => db.CheckAsync(default))).Contains("keine screentool-Datenbank"), "Ordner ohne Datenbank");
    using (var db = Open("redirect")) Check((await Fails(() => db.CheckAsync(default))).Contains("leitet um"), "Umleitung wird nicht verfolgt");

    Console.WriteLine("4) Verschlüsselt veröffentlicht");
    using (var db = Open("sealed"))
    {
        Check(await Sync(db) && Local("sealed").SequenceEqual(Encrypted(1)), "die neuere, verschlüsselte Fassung gewinnt");
        Put($"sealed/{full}", Plain(9));
        Check((await Fails(() => Sync(db))).Contains("unverschlüsselt") && Local("sealed").SequenceEqual(Encrypted(1)), "neuerer Klartext wird abgelehnt");
    }
    File.Delete(Path.Combine(server, "sealed", full + ".enc"));
    using (var db = Open("sealed", true)) Check((await Fails(() => Sync(db))).Contains("unverschlüsselt"), "  auch für die andere Fassung und nach einem Neustart");
    RemoteDatabase.RemoveCache(Source("sealed"), cache);
    using (var db = Open("sealed")) Check(await Sync(db), "  nach dem Trennen wieder möglich");
}
finally { python.Kill(); }

Console.WriteLine("5) Originaldateien");
var here = Path.Combine(tmp, "Bilder"); const string mac = "/Users/anna/Pictures/Shots";
string Write(string rel, string content) { var p = Path.GetFullPath(Path.Combine(here, rel)); Directory.CreateDirectory(Path.GetDirectoryName(p)!); File.WriteAllText(p, content); return p; }
OriginalFile Original(string rel, string content) => new(Convert.ToHexStringLower(SHA256.HashData(Encoding.UTF8.GetBytes(content))), Encoding.UTF8.GetByteCount(content), [OriginalFile.Place(mac, rel)]);
var a = Original("2025/Ausflug.png", "bild a"); var pathA = Write("Shots/2025/Ausflug.png", "bild a");
var b = Original("U\u0308bersicht.png", "bild bb"); Write("Shots/\u00dcbersicht.png", "bild bb");   // zerlegt in der Datenbank, zusammengesetzt auf der Platte
var c = Original("alt/c.png", "bild ccc"); var pathC = Write("anderswo/umbenannt.png", "bild ccc");
var gone = Original("weg.png", "gibt es nicht");
var o = new Originals();
Check(o.Locate(a, null).State == Originals.State.Unassigned, "ohne Zuordnung unbekannt");
var report = o.Scan([a, b, c, gone], here, (_, _) => { }, default);
Check(report == new Originals.Report(4, 2, 1, 1, 0) && o.Folders[mac] == Path.Combine(here, "Shots"), $"Abgleich: {report}");
Check(o.Locate(a, null) == (Originals.State.Found, pathA) && o.Locate(c, null) == (Originals.State.Found, pathC) && o.Locate(b, null).State == Originals.State.Found, "Dateien gefunden, auch verschoben und mit Umlaut");
Check(o.Locate(gone, null).State == Originals.State.Missing, "fehlende Datei gemeldet");
o.Save(Path.Combine(tmp, "originals.json")); var again = Originals.Load(Path.Combine(tmp, "originals.json"));
Check(again.Folders.SequenceEqual(o.Folders) && again.Moved.SequenceEqual(o.Moved), "Zuordnung gespeichert und gelesen");
Check(new Originals().Locate(a, Path.Combine(here, "db", "x.sqlite")) == (Originals.State.Found, pathA), "Ordner neben der Datenbank erraten");
File.WriteAllText(pathA, "bild x");
Check(o.Locate(a, null) == (Originals.State.Changed, pathA), "veränderte Datei wird erkannt");
foreach (var bad in new[] { "../x.png", "a/../x.png", "/etc/x.png", @"\\server\x.png", @"a\..\x.png", "C:/x.png", "x.png:strom.png", "a//x.png", "CON.png", "nul/x.png", "x.exe", "x.png.lnk", "x.svg", "x.png ", "a\0.png", "" })
    Check(!Originals.IsSafe(bad), $"Pfad abgelehnt: {bad.Replace("\0", "\\0")}");
foreach (var bad in new[] { "//server/freigabe", @"\\server\freigabe", "/Users/../x", "C:/x", "/a/b:c", "", "/", "relativ/x" })
    Check(!Originals.Guesses(bad, Path.Combine(here, "x.sqlite"), here).Any(), $"Quellordner nicht verfolgt: {bad}");
using (var stop = new CancellationTokenSource()) { stop.Cancel(); try { new Originals().Scan([a], here, (_, _) => { }, stop.Token); Check(false, "Anhalten"); } catch (OperationCanceledException) { Check(true, "Abgleich lässt sich anhalten"); } }

Directory.Delete(tmp, true);
Console.WriteLine($"\n{passed} bestanden, {failed} fehlgeschlagen");
return failed == 0 ? 0 : 1;

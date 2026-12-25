namespace ScreenTool.Viewer;

/// <summary>Verbindung zum WebDAV-Server: hält die lokale Kopie aktuell und meldet neue Fassungen. Gegenstück: Sources/stv-mac/RemoteState.swift.</summary>
internal sealed class RemoteState : IDisposable
{
    private static readonly string Cache = Path.Combine(Settings.Folder, "webdav");
    private readonly Settings settings;
    private readonly System.Windows.Forms.Timer timer = new() { Interval = 300_000 };
    private RemoteDatabase? database;
    private CancellationTokenSource stop = new();
    private Task? checking;
    private DateTime checkedAt;
    private string? shown;
    private bool rejected;

    /// <summary>Zustand für die Leiste unten.</summary>
    public string Status { get; private set; } = "";
    /// <summary>Eine neuere Fassung ist geladen, wird aber noch nicht angezeigt.</summary>
    public bool HasNew { get; private set; }
    public event Action? Changed;
    /// <summary>Noch nichts wird angezeigt, und die erste Fassung ist da.</summary>
    public event Action? FirstCopy;

    public RemoteState(Settings settings)
    {
        this.settings = settings;
        timer.Tick += async (_, _) => await CheckAsync();
    }

    public RemoteSource? Source => settings.WebDav;
    public (string Path, RemoteDatabase.Copy Info)? Copy => Source is { } s ? RemoteDatabase.Cached(s, Cache) : null;

    /// <summary>Prüft Anmeldung und Inhalt, speichert erst danach. Leeres Passwort = das gespeicherte verwenden.</summary>
    public async Task ConnectAsync(string url, string user, string password, bool compact)
    {
        var s = RemoteSource.Create(url, user, compact);
        var pw = password.Length > 0 ? password : Credentials.Read(s.Account) ?? throw new ViewerException(Lang.T("Bitte das WebDAV-Passwort eingeben", "Please enter the WebDAV password"));
        using (var probe = new RemoteDatabase(s, pw, Cache)) await probe.CheckAsync(default);
        if (password.Length > 0) Credentials.Save(s.Account, password);
        Stop();
        settings.WebDav = s;
        settings.Save();
        shown = null;
    }

    /// <summary>Entfernt Zugang, Passwörter und die lokale Kopie. Auf dem Server ändert sich nichts.</summary>
    public void Disconnect()
    {
        if (Source is not { } s) return;
        Stop();
        Credentials.Delete(s.Account);
        Credentials.Delete(s.DatabaseAccount);
        RemoteDatabase.RemoveCache(s, Cache);
        settings.WebDav = null;
        settings.UsesWebDav = false;
        settings.Save();
        shown = null;
    }

    public void Start() { timer.Start(); _ = CheckAsync(); }

    public void Stop()
    {
        timer.Stop();
        stop.Cancel(); stop = new CancellationTokenSource();
        database?.Dispose(); database = null; checking = null; rejected = false; checkedAt = default;
        Set("", false);
    }

    /// <summary>Beim Aktivieren des Fensters, höchstens einmal je Minute.</summary>
    public void CheckIfStale() { if (timer.Enabled && DateTime.UtcNow - checkedAt > TimeSpan.FromMinutes(1)) _ = CheckAsync(); }

    /// <param name="manual">auch nach abgelehnter Anmeldung erneut versuchen</param>
    public Task CheckAsync(bool manual = false)
    {
        if (Source is not { } s) return Task.CompletedTask;
        if (checking is { IsCompleted: false }) return checking;
        // Abgelehnte Anmeldung nicht automatisch wiederholen: Manche Server sperren sonst das Konto.
        if (rejected && !manual) return Task.CompletedTask;
        return checking = SyncAsync(s, stop.Token);
    }

    private async Task SyncAsync(RemoteSource source, CancellationToken ct)
    {
        Set(Lang.T("WebDAV wird geprüft …", "Checking WebDAV …"), HasNew);
        rejected = false;
        try
        {
            if (database is null)
            {
                if (Credentials.Read(source.Account) is not { } pw)
                {
                    rejected = true;
                    Set(Lang.T("Kein WebDAV-Passwort gespeichert – bitte neu verbinden", "No WebDAV password stored – please connect again"), false);
                    return;
                }
                database = new RemoteDatabase(source, pw, Cache);
            }
            // Progress<T> meldet im Fenster-Thread; bei jedem Block wäre das zu oft.
            var last = 0L;
            var report = new Progress<(long Done, long Total)>(p =>
            {
                if (!ct.IsCancellationRequested && checking is { IsCompleted: false }) Set(Lang.T($"Lade Datenbank: {Size(p.Done)} von {Size(p.Total)}", $"Loading database: {Size(p.Done)} of {Size(p.Total)}"), false);
            });
            var db = database;
            await Task.Run(() => db.SyncAsync((done, total) =>
            {
                if (Environment.TickCount64 - last < 200) return;
                last = Environment.TickCount64;
                ((IProgress<(long, long)>)report).Report((done, total));
            }, ct), ct);
            if (ct.IsCancellationRequested) return;
            checkedAt = DateTime.UtcNow;
            var fresh = shown is not null && Copy is { } c && c.Info.Sha256 != shown;
            Set(fresh ? Lang.T("Auf dem Server liegt eine neue Fassung der Datenbank. Suche und Filter bleiben erhalten.", "There is a new version of the database on the server. Search and filters are kept.")
                      : Lang.T($"WebDAV: aktuell, geprüft um {DateTime.Now:t}", $"WebDAV: up to date, checked at {DateTime.Now:t}"), fresh);
            if (shown is null) FirstCopy?.Invoke();
        }
        catch (Exception) when (ct.IsCancellationRequested) { /* angehalten oder getrennt */ }
        catch (Exception e)
        {
            checkedAt = DateTime.UtcNow;
            if (e is WebDavException { NeedsLogin: true }) { rejected = true; database?.Dispose(); database = null; }   // Passwort beim nächsten Versuch neu lesen
            Set(e.Message + (Copy is null ? "" : Lang.T(" – angezeigt wird die zuletzt geladene Fassung", " – showing the version loaded last")), HasNew);
        }
    }

    private static string Size(long n) => n >= 1_000_000_000 ? $"{n / 1e9:0.0} GB" : $"{n / 1e6:0.0} MB";
    private void Set(string status, bool fresh) { Status = status; HasNew = fresh; Changed?.Invoke(); }
    public void MarkShown() { shown = Copy?.Info.Sha256; if (HasNew) Set(Lang.T($"WebDAV: aktuell, geprüft um {DateTime.Now:t}", $"WebDAV: up to date, checked at {DateTime.Now:t}"), false); }
    public void MarkHidden() => shown = null;
    public void Dispose() { Stop(); timer.Dispose(); }
}

// Lesender WebDAV-Zugriff. Gegenstück: Sources/STCore/WebDAV.swift – Regeln synchron halten (ADR 0005).
using System.Net;
using System.Net.Http.Headers;

namespace ScreenTool.Viewer;

/// <summary>Verbindung zu einem WebDAV-Ordner, in den sti veröffentlicht.</summary>
internal sealed record RemoteSource(string Url, string User, bool Compact)
{
    public static RemoteSource Create(string url, string user, bool compact) => new(WebDavClient.Validate(url).AbsoluteUri, user.Trim(), compact);
    public string Account => $"webdav:{User}@{new Uri(Url).Authority}";
    public string DatabaseAccount => "database:" + Url;
}

/// <summary>Zustand einer Datei auf dem Server.</summary>
internal sealed record RemoteFile(string Name, long Size, string? ETag, string? Modified)
{
    /// <summary>Ändert sich, sobald auf dem Server eine andere Fassung liegt.</summary>
    public string Version => ETag ?? $"{Modified ?? "?"}/{Size}";
}

internal sealed class WebDavException(string message, int status) : ViewerException(message)
{
    /// <summary>Erneutes Versuchen hilft nicht und könnte das Konto sperren.</summary>
    public bool NeedsLogin => status is 401 or 403;
}

/// <summary>Vorübergehender Fehler: später erneut versuchen.</summary>
internal sealed class RetryableException(string message) : ViewerException(message);

internal sealed class WebDavClient : IDisposable
{
    private static readonly TimeSpan Patience = TimeSpan.FromSeconds(60);
    private readonly Uri root;
    private readonly HttpClient http;

    public WebDavClient(string url, string user, string password)
    {
        root = Validate(url);
        var credentials = new CredentialCache();
        // Zugangsdaten gelten nur für die eingetragene Adresse; Umleitungen werden nicht verfolgt.
        foreach (var kind in new[] { "Digest", "Basic" }) credentials.Add(root, kind, new NetworkCredential(user, password));
        http = new HttpClient(new SocketsHttpHandler
        {
            AllowAutoRedirect = false, UseCookies = false, PreAuthenticate = true, Credentials = credentials, ConnectTimeout = Patience,
        }) { Timeout = Timeout.InfiniteTimeSpan };
        http.DefaultRequestHeaders.UserAgent.ParseAdd("screentool");
    }

    public void Dispose() => http.Dispose();

    /// <summary>Nur https (Zertifikat prüft das System); http ausschließlich auf diesem Rechner. Ergebnis endet auf „/“.</summary>
    public static Uri Validate(string text)
    {
        if (!Uri.TryCreate(text.Trim(), UriKind.Absolute, out var u) || u.Host.Length == 0)
            throw new ViewerException(Lang.T("WebDAV-Adresse ungültig: https://server/ordner erwartet", "Invalid WebDAV address: expected https://server/folder"));
        if (u.Scheme != "https" && !(u.Scheme == "http" && u.Host is ("localhost" or "127.0.0.1" or "[::1]")))
            throw new ViewerException(Lang.T("WebDAV nur über https:// – sonst ginge das Passwort unverschlüsselt durchs Netz", "WebDAV only via https:// – otherwise the password would cross the network unencrypted"));
        if (u.UserInfo.Length > 0)
            throw new ViewerException(Lang.T("Bitte Benutzer und Passwort getrennt eintragen, nicht in der Adresse", "Please enter user and password separately, not in the address"));
        if (text.Contains('?') || text.Contains('#'))
            throw new ViewerException(Lang.T("WebDAV-Adresse darf kein ? oder # enthalten", "The WebDAV address must not contain ? or #"));
        return u.AbsoluteUri.EndsWith('/') ? u : new Uri(u.AbsoluteUri + "/");
    }

    /// <summary>null = nicht vorhanden; andere Fehler werden geworfen.</summary>
    public async Task<RemoteFile?> StatAsync(string name, CancellationToken ct)
    {
        using var request = new HttpRequestMessage(HttpMethod.Head, new Uri(root, name));
        request.Headers.TryAddWithoutValidation("Accept-Encoding", "identity");
        using var r = await SendAsync(request, ct);
        if (r.StatusCode == HttpStatusCode.NotFound) return null;
        if (r.StatusCode != HttpStatusCode.OK) throw Problem(Lang.T("Abfragen", "Query"), (int)r.StatusCode);
        if (r.Content.Headers.ContentLength is not { } size) throw new ViewerException(Lang.T("WebDAV: Der Server nennt keine Dateigröße", "WebDAV: the server does not report a file size"));
        return new RemoteFile(name, size, Raw(r.Headers, "ETag"), Raw(r.Content.Headers, "Last-Modified"));
    }

    /// <summary>Kleine Datei in den Speicher laden; null = nicht vorhanden.</summary>
    public async Task<byte[]?> SmallAsync(string name, int limit, CancellationToken ct)
    {
        using var request = new HttpRequestMessage(HttpMethod.Get, new Uri(root, name));
        using var r = await SendAsync(request, ct);
        if (r.StatusCode == HttpStatusCode.NotFound) return null;
        if (r.StatusCode != HttpStatusCode.OK) throw Problem(Lang.T("Abfragen", "Query"), (int)r.StatusCode);
        using var patience = CancellationTokenSource.CreateLinkedTokenSource(ct);
        patience.CancelAfter(Patience);
        try
        {
            await using var body = await r.Content.ReadAsStreamAsync(patience.Token);
            var buffer = new byte[limit + 1];
            var n = await body.ReadAtLeastAsync(buffer, buffer.Length, false, patience.Token);
            if (n > limit) throw new ViewerException(Lang.T($"WebDAV: „{name}“ ist unerwartet groß", $"WebDAV: “{name}” is unexpectedly large"));
            return buffer[..n];
        }
        catch (Exception x) when (x is HttpRequestException or IOException || x is OperationCanceledException && !ct.IsCancellationRequested)
        {
            throw new ViewerException(Lang.T("WebDAV: Verbindung abgebrochen", "WebDAV: connection lost"));
        }
    }

    /// <summary>Lädt genau diese Fassung nach <paramref name="path"/> und setzt eine angefangene Datei fort.</summary>
    public async Task DownloadAsync(RemoteFile file, string path, Action<long> progress, CancellationToken ct)
    {
        await using var target = new FileStream(path, FileMode.OpenOrCreate, FileAccess.Write, FileShare.Read);
        var have = target.Length;
        if (have == file.Size) return;
        using var request = new HttpRequestMessage(HttpMethod.Get, new Uri(root, file.Name));
        request.Headers.TryAddWithoutValidation("Accept-Encoding", "identity");
        if (have > 0)
        {
            request.Headers.Range = new RangeHeaderValue(have, null);
            if ((file.ETag is { } e && !e.StartsWith("W/", StringComparison.Ordinal) ? e : file.Modified) is { } condition) request.Headers.TryAddWithoutValidation("If-Range", condition);
        }
        using var r = await SendAsync(request, ct);
        var status = (int)r.StatusCode;
        var swapped = new RetryableException(Lang.T("WebDAV: Die Datenbank wurde während des Ladens ausgetauscht", "WebDAV: the database was replaced while loading"));
        if (status is 404 or 412) throw swapped;
        if (status == 416) { target.SetLength(0); throw swapped; }
        if (status == 429 || status >= 500) throw new RetryableException(Problem(Lang.T("Herunterladen", "Download"), status).Message);
        if (status is not (200 or 206)) throw Problem(Lang.T("Herunterladen", "Download"), status);
        string? etag = Raw(r.Headers, "ETag"), modified = Raw(r.Content.Headers, "Last-Modified");
        if (file.ETag is not null && etag is not null ? etag != file.ETag : file.Modified is not null && modified is not null && modified != file.Modified) throw swapped;
        if (status == 200) { have = 0; target.SetLength(0); }
        else if (r.Content.Headers.ContentRange?.From != have) throw new RetryableException(Lang.T("WebDAV: Der Server liefert einen falschen Ausschnitt", "WebDAV: the server returned the wrong part"));
        target.Position = have;
        try
        {
            await using var body = await r.Content.ReadAsStreamAsync(ct);
            var buffer = new byte[1 << 17];
            while (true)
            {
                using var limit = CancellationTokenSource.CreateLinkedTokenSource(ct);
                limit.CancelAfter(Patience);
                var n = await body.ReadAsync(buffer, limit.Token);
                if (n == 0) break;
                if (have + n > file.Size) { target.SetLength(0); throw swapped; }
                await target.WriteAsync(buffer.AsMemory(0, n), ct);
                have += n;
                progress(have);
            }
        }
        catch (Exception x) when (x is HttpRequestException or HttpIOException || x is OperationCanceledException && !ct.IsCancellationRequested)
        {
            throw new RetryableException(Lang.T("WebDAV: Verbindung abgebrochen", "WebDAV: connection lost"));
        }
        if (have != file.Size) throw new RetryableException(Lang.T("WebDAV: unvollständig geladen", "WebDAV: incomplete download"));
        target.Flush(true);
    }

    private async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken ct)
    {
        using var limit = CancellationTokenSource.CreateLinkedTokenSource(ct);
        limit.CancelAfter(Patience);
        try { return await http.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, limit.Token); }
        catch (OperationCanceledException) when (!ct.IsCancellationRequested)
        { throw new ViewerException(Lang.T($"WebDAV: {root.Host} antwortet nicht", $"WebDAV: {root.Host} does not respond")); }
        catch (HttpRequestException e)
        { throw new ViewerException($"WebDAV: {e.InnerException?.Message ?? e.Message} ({root.Host})"); }
    }

    private static string? Raw(HttpHeaders h, string name) => h.NonValidated.TryGetValues(name, out var v) ? v.ToString() : null;

    private static WebDavException Problem(string what, int status)
    {
        var why = status switch
        {
            401 => Lang.T("Anmeldung abgelehnt – Benutzer oder Passwort prüfen", "Login rejected – check user or password"),
            403 => Lang.T("keine Berechtigung für diesen Ordner", "no permission for this folder"),
            405 or 501 => Lang.T("der Server unterstützt hier kein WebDAV", "the server does not support WebDAV here"),
            >= 300 and < 400 => Lang.T("der Server leitet um – bitte die endgültige Adresse eintragen", "the server redirects – please enter the final address"),
            _ => ((HttpStatusCode)status).ToString(),
        };
        return new WebDavException(Lang.T($"WebDAV: {what} fehlgeschlagen ({status}): {why}", $"WebDAV: {what} failed ({status}): {why}"), status);
    }
}

using System.Diagnostics;
using System.Text.Json;
using Microsoft.Web.WebView2.WinForms;

namespace ScreenTool.Viewer;

/// <summary>
/// Befehle der Web-UI an die Hülle: Originaldateien öffnen und zuordnen, Passwort merken, Anleitung. Antwort ist immer ein Objekt, Fehler stehen in
/// <c>error</c>. Gegenstück: Sources/STViewerKit/STVBridge.swift.
/// </summary>
internal sealed class Bridge(Form owner, WebView2 web, Func<string, Task> help)
{
    private static readonly string OriginalsPath = Path.Combine(Settings.Folder, "originals.json");
    private CancellationTokenSource? scan;

    /// <summary>Eintrag in den Anmeldeinformationen für das Passwort der offenen Datenbank; null = Merken nicht anbieten.</summary>
    public string? PasswordAccount { get; set; }
    /// <summary>Wo die Datenbank liegt (Anhaltspunkt für die Originale); null bei WebDAV.</summary>
    public string? DatabaseHome { get; set; }

    /// <summary>Bildet die Schnittstelle nach, die die Web-UI von WKWebView kennt. `postMessage` liefert ein Promise mit der Antwort.</summary>
    public const string Script = """
        window.webkit = { messageHandlers: { stv: (() => {
          let last = 0; const open = new Map();
          chrome.webview.addEventListener("message", (e) => { open.get(e.data.id)?.(e.data.result); open.delete(e.data.id); });
          return { postMessage: (message) => new Promise((done) => { open.set(++last, done); chrome.webview.postMessage({ id: last, message }); }) };
        })() } };
        """;

    public async Task HandleAsync(string json)
    {
        using var request = JsonDocument.Parse(json);
        if (request.RootElement.ValueKind != JsonValueKind.Object || !request.RootElement.TryGetProperty("id", out var id) || !id.TryGetInt32(out var number)) return;
        object result;
        try { result = await RunAsync(request.RootElement.GetProperty("message")); }
        catch (OperationCanceledException) { result = new { cancelled = true }; }
        catch (Exception e) { result = new { error = e.Message }; }
        if (!owner.IsDisposed) web.CoreWebView2?.PostWebMessageAsJson(JsonSerializer.Serialize(new { id = number, result }));
    }

    private static string Text(JsonElement m, string name) => m.TryGetProperty(name, out var v) && v.ValueKind == JsonValueKind.String ? v.GetString()! : "";

    private async Task<object> RunAsync(JsonElement m)
    {
        switch (Text(m, "cmd"))
        {
            case "open" or "reveal":
                var file = (m.TryGetProperty("file", out var f) ? OriginalFile.Parse(f) : null) ?? throw new ViewerException(Lang.T("Kein Dateiort in der Datenbank", "No file location in the database"));
                var home = DatabaseHome;
                var (state, path) = await Task.Run(() =>
                {
                    var o = Originals.Load(OriginalsPath);
                    var before = JsonSerializer.Serialize(o);
                    var r = o.Locate(file, home);
                    if (JsonSerializer.Serialize(o) != before) o.Save(OriginalsPath);
                    return r;
                });
                var reveal = Text(m, "cmd") == "reveal";
                if (reveal && state is (Originals.State.Found or Originals.State.Changed)) Process.Start("explorer.exe", $"/select,\"{path}\"")?.Dispose();
                else if (!reveal && state is Originals.State.Found) Process.Start(new ProcessStartInfo(path) { UseShellExecute = true })?.Dispose();
                return state switch
                {
                    Originals.State.Found => new { status = "ok", path },
                    Originals.State.Changed => new { status = "changed", path },
                    Originals.State.Missing => new { status = "missing" },
                    _ => new { status = "unassigned" },
                };
            case "folders": return new { folders = Originals.Load(OriginalsPath).Folders };
            case "pickFolder":
                using (var dialog = new FolderBrowserDialog { Description = Lang.T("Ordner mit den Original-Screenshots auf diesem Gerät wählen", "Choose the folder with the original screenshots on this device"), UseDescriptionForTitle = true, ShowNewFolderButton = false })
                    return dialog.ShowDialog(owner) == DialogResult.OK ? new { folder = dialog.SelectedPath } : new { cancelled = true };
            case "scan":
                if (scan is not null) throw new ViewerException(Lang.T("Es läuft schon ein Abgleich", "A comparison is already running"));
                var folder = Text(m, "folder");
                var files = m.GetProperty("files").EnumerateArray().Select(OriginalFile.Parse).OfType<OriginalFile>().ToList();
                using (scan = new CancellationTokenSource())
                {
                    var ct = scan.Token;
                    IProgress<(int, int)> report = new Progress<(int Done, int All)>(p => { if (scan is not null && !owner.IsDisposed) _ = web.CoreWebView2.ExecuteScriptAsync($"window.stv.scanProgress({p.Done}, {p.All})"); });
                    try
                    {
                        var r = await Task.Run(() =>
                        {
                            var o = Originals.Load(OriginalsPath);
                            var result = o.Scan(files, folder, (done, all) => report.Report((done, all)), ct);
                            o.Save(OriginalsPath);
                            return result;
                        }, ct);
                        return new { total = r.Total, inPlace = r.InPlace, moved = r.Moved, missing = r.Missing, onlineOnly = r.OnlineOnly };
                    }
                    finally { scan = null; }
                }
            case "cancelScan": scan?.Cancel(); return new { };
            case "help": await help(Text(m, "section")); return new { };
            case "project": ViewerForm.OpenExternal(ViewerForm.Project); return new { };
            case "password": return PasswordAccount is { } a && Credentials.Read(a) is { } p ? new { password = p } : new { };
            case "rememberPassword":
                Credentials.Save(PasswordAccount ?? throw new ViewerException(Lang.T("Merken ist hier nicht möglich", "Remembering is not possible here")), Text(m, "password"));
                return new { };
            default: throw new ViewerException(Lang.T("Unbekannter Befehl", "Unknown command"));
        }
    }
}

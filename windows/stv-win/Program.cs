// stv-win – Windows-Hülle des screentool-Viewers (ADR 0002, 0005). Lizenz: Apache-2.0
// Zeigt dieselbe Web-UI wie stv-mac (stv.html) und öffnet die Datenbank ausschließlich lesend. Netz nur für den WebDAV-Server oder
// S3-Speicher, den der Nutzer einträgt.
using System.Diagnostics;
using System.Text.Json;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

namespace ScreenTool.Viewer;

internal static class Program
{
    [STAThread]
    private static void Main(string[] args)
    {
        ApplicationConfiguration.Initialize();
        Application.Run(new ViewerForm(args.FirstOrDefault(File.Exists)));
    }
}

internal sealed class ViewerForm : Form
{
    public const string Origin = "stv://app", Project = "https://github.com/cgdd-code/screentool";
    private const string Scheme = "stv", AppName = "screentool viewer";
    private static readonly string HtmlPath = Path.Combine(AppContext.BaseDirectory, "stv.html");

    private readonly WebView2 web = new() { Dock = DockStyle.Fill };
    private readonly MenuStrip menu = new();
    private readonly StatusStrip bar = new() { Visible = false, ShowItemToolTips = true };
    private readonly ToolStripStatusLabel barText = new() { Spring = true, TextAlign = ContentAlignment.MiddleLeft };
    private readonly ToolStripButton barShow = new() { DisplayStyle = ToolStripItemDisplayStyle.Text }, barCheck = new() { DisplayStyle = ToolStripItemDisplayStyle.Text };
    private readonly Settings settings = Settings.Load();
    private readonly RemoteState remote;
    private readonly Bridge bridge;
    private HelpForm? help;
    private bool usesRemote;
    private string? databasePath, databaseName, startScriptId;
    private ViewerMacs macs = ViewerMacs.None;

    public ViewerForm(string? initialDatabase)
    {
        Lang.Chosen = settings.Language is "de" or "en" ? settings.Language : null;
        remote = new RemoteState(settings);
        bridge = new Bridge(this, web, ShowHelpAsync);
        Text = AppName;
        using (var icon = typeof(ViewerForm).Assembly.GetManifestResourceStream("stv.ico")) if (icon is not null) Icon = new Icon(icon);
        ClientSize = new Size(1280, 800);
        MinimumSize = new Size(640, 420);
        StartPosition = FormStartPosition.CenterScreen;
        FitToScreen(this);

        bar.Items.AddRange([barText, barShow, barCheck]);
        barShow.Click += async (_, _) => await ShowRemoteAsync();
        barCheck.Click += async (_, _) => await remote.CheckAsync(true);
        MainMenuStrip = menu;
        Controls.Add(web);
        Controls.Add(menu);
        Controls.Add(bar);
        BuildMenu();

        if (initialDatabase is not null) databasePath = Path.GetFullPath(initialDatabase);
        else if (settings.UsesWebDav && remote.Source is not null) usesRemote = true;
        else if (File.Exists(settings.LastDatabase)) databasePath = settings.LastDatabase;
        // Liegt der Fokus in der Web-UI, erreichen Tastenkürzel das Menü nicht von selbst.
        web.KeyDown += (_, e) =>
        {
            var item = menu.Items.OfType<ToolStripMenuItem>().SelectMany(m => m.DropDownItems.OfType<ToolStripMenuItem>()).FirstOrDefault(i => i.Enabled && i.ShortcutKeys != Keys.None && i.ShortcutKeys == e.KeyData);
            if (item is null) return;
            e.Handled = true;
            BeginInvoke(item.PerformClick);
        };
        remote.Changed += UpdateBar;
        remote.FirstCopy += async () => await ShowRemoteAsync();
        Activated += (_, _) => remote.CheckIfStale();
        FormClosed += (_, _) => remote.Dispose();
        Load += async (_, _) => await StartAsync();
    }

    /// <summary>Auf kleinen Bildschirmen nie größer als der freie Platz, sonst verschwindet die untere Leiste hinter der Taskleiste.</summary>
    public static void FitToScreen(Form form) => form.Load += (_, _) =>
    {
        var free = Screen.FromControl(form).WorkingArea;
        var size = new Size(Math.Min(form.Width, free.Width), Math.Min(form.Height, free.Height));
        if (size != form.Size) form.Bounds = new Rectangle(free.X + (free.Width - size.Width) / 2, free.Y + (free.Height - size.Height) / 2, size.Width, size.Height);
    };

    private void BuildMenu()
    {
        ToolStripMenuItem Item(string text, Keys keys, Func<Task> run, bool enabled = true)
        {
            var i = new ToolStripMenuItem(text) { ShortcutKeys = keys, Enabled = enabled };
            i.Click += async (_, _) => { try { await run(); } catch (Exception e) { ShowError(e.Message); } };
            return i;
        }
        Task Do(Action a) { a(); return Task.CompletedTask; }

        var file = new ToolStripMenuItem(Lang.T("&Datei", "&File"));
        file.DropDownItems.AddRange([
            Item(Lang.T("Datenbank ö&ffnen …", "&Open Database …"), Keys.Control | Keys.O, ChooseFileAsync),
            Item(Lang.T("Datenbank vom WebDAV-&Server", "Database from the WebDAV &Server"), Keys.None, UseRemoteAsync),
            Item(Lang.T("&WebDAV-Verbindung …", "&WebDAV Connection …"), Keys.Control | Keys.Shift | Keys.K, ConnectAsync),
            new ToolStripSeparator(),
            Item(Lang.T("&Neu laden", "&Reload"), Keys.F5, ReloadAsync),
            new ToolStripSeparator(),
            Item(Lang.T("&Beenden", "E&xit"), Keys.None, () => Do(Close)),
        ]);
        var language = new ToolStripMenuItem("&Sprache / Language");
        foreach (var (code, name) in new[] { (null, Lang.T("wie das System", "same as the system")), ("de", "Deutsch"), ((string?)"en", "English") })
        {
            var i = Item(name, Keys.None, () => ChooseLanguageAsync(code));
            i.Checked = Lang.Chosen == code;
            language.DropDownItems.Add(i);
        }
        var helpMenu = new ToolStripMenuItem(Lang.T("&Hilfe", "&Help"));
        helpMenu.DropDownItems.AddRange([
            Item(Lang.T("&Anleitung", "&User Guide"), Keys.F1, () => ShowHelpAsync("")),
            Item(Lang.T("screentool auf &GitHub", "screentool on &GitHub"), Keys.None, () => Do(() => OpenExternal(Project))),
            new ToolStripSeparator(),
            new ToolStripMenuItem($"{AppName} {typeof(ViewerForm).Assembly.GetName().Version?.ToString(3)}") { Enabled = false },
        ]);
        menu.Items.Clear();
        menu.Items.AddRange([file, language, helpMenu]);
        barShow.Text = Lang.T("Jetzt anzeigen", "Show Now");
        barCheck.Text = Lang.T("Jetzt nachsehen", "Check Now");
    }

    private async Task StartAsync()
    {
        if (!File.Exists(HtmlPath))
        {
            ShowError(Lang.T($"Die Oberfläche fehlt: {HtmlPath}\nBitte alle Dateien aus dem zip gemeinsam entpacken.", $"The interface is missing: {HtmlPath}\nPlease unpack all files of the zip together."));
            Close();
            return;
        }
        try
        {
            var options = new CoreWebView2EnvironmentOptions(
#if E2E   // nur in der Testfassung (windows/stv-test/e2e.py), nie im ausgelieferten Programm
                additionalBrowserArguments: "--remote-debugging-port=9333",
#endif
                customSchemeRegistrations: [new CoreWebView2CustomSchemeRegistration(Scheme)
                    { TreatAsSecure = true, HasAuthorityComponent = true }]);
            var environment = await CoreWebView2Environment.CreateAsync(null, Path.Combine(Settings.Folder, "WebView2"), options);
            await web.EnsureCoreWebView2Async(environment);
        }
        catch (WebView2RuntimeNotFoundException)
        {
            ShowError(Lang.T("Die Microsoft Edge WebView2-Runtime fehlt. Unter Windows 11 ist sie vorinstalliert; für ältere Systeme gibt es sie bei Microsoft („WebView2 Evergreen Runtime“).",
                "The Microsoft Edge WebView2 Runtime is missing. It comes with Windows 11; for older systems it is available from Microsoft (“WebView2 Evergreen Runtime”)."));
            Close();
            return;
        }
        catch (Exception ex)
        {
            ShowError(Lang.T($"Die Anzeige konnte nicht gestartet werden: {ex.Message}", $"The display could not be started: {ex.Message}"));
            Close();
            return;
        }

        var core = web.CoreWebView2;
        Harden(core);
        core.WebMessageReceived += (_, e) =>
        {
            // Nur die eigene Seite. Dialoge nie direkt im Ereignis öffnen, WebView2 wäre sonst blockiert.
            if (!e.Source.StartsWith(Origin + "/", StringComparison.Ordinal)) return;
            var json = e.WebMessageAsJson;
            BeginInvoke(async () => await bridge.HandleAsync(json));
        };
        core.AddWebResourceRequestedFilter("*", CoreWebView2WebResourceContext.All);
        core.WebResourceRequested += (_, e) => Serve(core.Environment, e, path => path switch
        {
            "/" or "/index.html" => (HtmlPath, "text/html; charset=utf-8"),
            "/db" when databasePath is not null => (databasePath, "application/vnd.sqlite3"),
            _ when path.StartsWith("/db/", StringComparison.Ordinal) && macs.Path(path[4..]) is { } other => (other, "application/vnd.sqlite3"),
            _ => null,
        }, x => BeginInvoke(() => ShowError(x)), storage: true, data: path =>
        {
            // Bei jedem Laden neu bestimmen, welche weiteren Macs daneben liegen (ADR 0012).
            if (path != "/db/macs" || databasePath is null) return null;
            macs = usesRemote ? remote.Copy?.Macs ?? ViewerMacs.None : ViewerMacs.Beside(databasePath);
            return macs.Json();
        });
        // Links aus der Datenbank nie öffnen: nur die eigene Oberfläche ist erlaubt.
        core.NavigationStarting += (_, e) => e.Cancel = !(Uri.TryCreate(e.Uri, UriKind.Absolute, out var u) && u.Scheme is Scheme or "blob" or "about" or "data");
        core.NewWindowRequested += (_, e) => e.Handled = true;
        if (usesRemote) await UseRemoteAsync(); else await LoadPageAsync();
    }

    /// <summary>Nichts an Microsoft melden, nichts Eingetipptes merken, keine Entwicklerwerkzeuge.</summary>
    public static void Harden(CoreWebView2 core)
    {
        core.Settings.AreDevToolsEnabled = false;
        core.Settings.IsStatusBarEnabled = false;
        core.Settings.AreHostObjectsAllowed = false;
        core.Settings.IsGeneralAutofillEnabled = false;
        core.Settings.IsPasswordAutosaveEnabled = false;
        core.Settings.IsReputationCheckingRequired = false;
        core.PermissionRequested += (_, e) => e.State = CoreWebView2PermissionState.Deny;
    }

    /// <summary>
    /// Liefert Dateien über stv://app/…; andere Anfragen werden abgewiesen. <paramref name="storage"/>: Datenabrufe (fetch) der Seite über https
    /// zulassen. Die Seite selbst spricht nur mit dem S3-Speicher, den der Nutzer einträgt (ADR 0006); http gibt es nur auf diesem Rechner.
    /// </summary>
    public static void Serve(CoreWebView2Environment environment, CoreWebView2WebResourceRequestedEventArgs e, Func<string, (string Path, string Mime)?> find, Action<string>? report, bool storage = false, Func<string, byte[]?>? data = null)
    {
        if (!Uri.TryCreate(e.Request.Uri, UriKind.Absolute, out var uri)) { e.Response = environment.CreateWebResourceResponse(null, 403, "Forbidden", ""); return; }
        if (uri.Scheme is "blob" or "data" or "about") return;
        if (storage && e.ResourceContext is (CoreWebView2WebResourceContext.Fetch or CoreWebView2WebResourceContext.XmlHttpRequest)
            && (uri.Scheme == "https" || uri.Scheme == "http" && uri.Host is ("127.0.0.1" or "localhost"))) return;
        if (uri.Scheme == Scheme && uri.Host == "app" && data?.Invoke(uri.AbsolutePath) is { } bytes)
        {
            e.Response = environment.CreateWebResourceResponse(new MemoryStream(bytes), 200, "OK", $"Content-Type: application/json\r\nContent-Length: {bytes.Length}\r\nCache-Control: no-store");
            return;
        }
        if (uri.Scheme != Scheme || uri.Host != "app" || find(uri.AbsolutePath) is not { } file)
        {
            e.Response = environment.CreateWebResourceResponse(null, 403, "Forbidden", "");
            return;
        }
        try
        {
            // Nur lesen und Sync-Diensten das Ersetzen der Datei erlauben. WebView2 schließt den Stream.
            var stream = new FileStream(file.Path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
            e.Response = environment.CreateWebResourceResponse(stream, 200, "OK", $"Content-Type: {file.Mime}\r\nContent-Length: {stream.Length}\r\nCache-Control: no-store");
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            e.Response = environment.CreateWebResourceResponse(null, 404, "Not Found", "");
            report?.Invoke(Lang.T($"Datei nicht lesbar: {file.Path}\n{ex.Message}", $"File not readable: {file.Path}\n{ex.Message}"));
        }
    }

    // ---------- Datenbank ----------

    private async Task ChooseFileAsync()
    {
        using var dialog = new OpenFileDialog
        {
            Title = Lang.T("screentool-Datenbank öffnen", "Open screentool Database"),
            Filter = Lang.T("screentool-Datenbank (*.sqlite;*.enc)|*.sqlite;*.enc|Alle Dateien (*.*)|*.*", "screentool database (*.sqlite;*.enc)|*.sqlite;*.enc|All files (*.*)|*.*"),
        };
        if (dialog.ShowDialog(this) != DialogResult.OK) return;
        LeaveRemote();
        databasePath = settings.LastDatabase = dialog.FileName;
        databaseName = null;
        await LoadPageAsync();
        settings.Save();
    }

    private void LeaveRemote()
    {
        usesRemote = settings.UsesWebDav = false;
        remote.Stop();
        remote.MarkHidden();
        UpdateBar();
    }

    private async Task ConnectAsync()
    {
        using var dialog = new ConnectForm(remote);
        if (dialog.ShowDialog(this) != DialogResult.OK) return;
        if (!dialog.Disconnected) { await UseRemoteAsync(); return; }
        if (!usesRemote) return;
        LeaveRemote();
        databasePath = databaseName = null;
        await LoadPageAsync();
    }

    /// <summary>Zeigt sofort die letzte Kopie und prüft danach den Server.</summary>
    private async Task UseRemoteAsync()
    {
        if (remote.Source is null) { await ConnectAsync(); return; }
        usesRemote = true;
        if (!settings.UsesWebDav) { settings.UsesWebDav = true; settings.Save(); }
        databasePath = databaseName = null;
        remote.MarkHidden();
        if (remote.Copy is null) await LoadPageAsync(); else await ShowRemoteAsync();
        remote.Start();
        UpdateBar();
    }

    /// <summary>Neueste Kopie anzeigen; ist schon eine offen, bleiben Suche und Filter stehen.</summary>
    private async Task ShowRemoteAsync()
    {
        if (!usesRemote || remote.Copy is not { } copy) return;
        var first = databasePath is null;
        databasePath = copy.Path;
        databaseName = copy.Name;
        remote.MarkShown();
        if (first) await LoadPageAsync();
        else await web.CoreWebView2.ExecuteScriptAsync($"void window.stv.openURL('{Origin}/db', {JsonSerializer.Serialize(databaseName)}, {{ keep: true }})");
    }

    private async Task ReloadAsync()
    {
        if (!usesRemote) { await LoadPageAsync(); return; }
        await remote.CheckAsync(true);
        await ShowRemoteAsync();
    }

    private void UpdateBar()
    {
        if (IsDisposed) return;
        bar.Visible = usesRemote;
        barText.Text = barText.ToolTipText = remote.Status;
        barShow.Visible = remote.HasNew;
    }

    private async Task LoadPageAsync()
    {
        if (web.CoreWebView2 is not { } core) return;
        if (startScriptId is not null) core.RemoveScriptToExecuteOnDocumentCreated(startScriptId);
        var name = databaseName ?? Path.GetFileName(databasePath);
        bridge.PasswordAccount = usesRemote ? remote.Source?.DatabaseAccount : databasePath is null ? null : "database:" + databasePath;
        bridge.DatabaseHome = usesRemote ? null : databasePath;
        var native = JsonSerializer.Serialize(new { platform = "windows", password = bridge.PasswordAccount is not null, webdav = true, remote = usesRemote, lang = Lang.Current });
        startScriptId = await core.AddScriptToExecuteOnDocumentCreatedAsync($"if (location.protocol === 'stv:' && location.host === 'app' && window === top) {{ {Bridge.Script}\nwindow.STV_NATIVE = {native};"
            + (databasePath is null ? "" : $" window.STV_DB_URL = '{Origin}/db'; window.STV_DB_NAME = {JsonSerializer.Serialize(name)};") + " }");
        Text = name is null ? AppName : $"{name} – {AppName}";
        core.Navigate(Origin + "/index.html");
    }

    // ---------- Sprache, Hilfe, Projektseite ----------

    private async Task ChooseLanguageAsync(string? code)
    {
        Lang.Chosen = settings.Language = code;
        settings.Save();
        BuildMenu();
        help?.Close();
        await LoadPageAsync();
        if (usesRemote) await remote.CheckAsync();
    }

    private async Task ShowHelpAsync(string section)
    {
        if (web.CoreWebView2 is null) return;
        if (help is null || help.IsDisposed) help = new HelpForm(web.CoreWebView2.Environment, Icon);
        await help.ShowAsync(section);
    }

    /// <summary>Öffnet eine Webseite im Standardbrowser, nur nach einem Klick des Nutzers.</summary>
    public static void OpenExternal(string url) => Process.Start(new ProcessStartInfo(url) { UseShellExecute = true })?.Dispose();

    private void ShowError(string message) =>
        MessageBox.Show(this, message, AppName, MessageBoxButtons.OK, MessageBoxIcon.Error);
}

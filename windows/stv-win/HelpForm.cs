using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

namespace ScreenTool.Viewer;

/// <summary>Anleitung (guide.de.html, guide.en.html aus web/build.sh) in einem eigenen Fenster. Lädt nichts nach.</summary>
internal sealed class HelpForm : Form
{
    private readonly WebView2 web = new() { Dock = DockStyle.Fill };
    private readonly CoreWebView2Environment environment;
    private string page = "";

    public HelpForm(CoreWebView2Environment environment, Icon? icon)
    {
        this.environment = environment;
        Icon = icon;
        ClientSize = new Size(860, 780);
        MinimumSize = new Size(440, 340);
        StartPosition = FormStartPosition.CenterScreen;
        ViewerForm.FitToScreen(this);
        Controls.Add(web);
    }

    /// <param name="section">Sprungmarke, in beiden Sprachen gleich</param>
    public async Task ShowAsync(string section)
    {
        Text = Lang.T("Anleitung", "User Guide");
        page = $"{ViewerForm.Origin}/guide.{Lang.Current}.html" + (section.Length > 0 ? "#g-" + Uri.EscapeDataString(section) : "");
        if (WindowState == FormWindowState.Minimized) WindowState = FormWindowState.Normal;
        Show();
        Activate();
        if (web.CoreWebView2 is null)
        {
            await web.EnsureCoreWebView2Async(environment);
            var core = web.CoreWebView2!;
            ViewerForm.Harden(core);
            core.Settings.IsScriptEnabled = false;
            core.Settings.IsWebMessageEnabled = false;
            core.AddWebResourceRequestedFilter("*", CoreWebView2WebResourceContext.All);
            core.WebResourceRequested += (_, e) => ViewerForm.Serve(environment, e, path => path is "/guide.de.html" or "/guide.en.html" ? (Path.Combine(AppContext.BaseDirectory, path[1..]), "text/html; charset=utf-8") : null, null);
            core.NavigationStarting += (_, e) => e.Cancel = !e.Uri.StartsWith(ViewerForm.Origin + "/guide.", StringComparison.Ordinal);
            // Weblinks öffnen erst auf Klick den Standardbrowser.
            core.NewWindowRequested += (_, e) => { e.Handled = true; if (e.IsUserInitiated && e.Uri.StartsWith("https://", StringComparison.Ordinal)) ViewerForm.OpenExternal(e.Uri); };
        }
        web.CoreWebView2!.Navigate(page);
    }
}

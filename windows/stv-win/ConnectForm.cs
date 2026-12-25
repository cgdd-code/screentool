namespace ScreenTool.Viewer;

/// <summary>Dialog „WebDAV-Verbindung“.</summary>
internal sealed class ConnectForm : Form
{
    public bool Disconnected { get; private set; }

    public ConnectForm(RemoteState remote)
    {
        Text = Lang.T("Datenbank vom WebDAV-Server", "Database from the WebDAV Server");
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MinimizeBox = MaximizeBox = ShowInTaskbar = false;
        StartPosition = FormStartPosition.CenterParent;
        AutoScaleMode = AutoScaleMode.Dpi;
        AutoScaleDimensions = new SizeF(96, 96);
        AutoSize = true;
        AutoSizeMode = AutoSizeMode.GrowAndShrink;
        Padding = new Padding(14);

        const int width = 360;
        var url = new TextBox { Width = width, Text = remote.Source?.Url ?? "", PlaceholderText = "https://server/ordner", Name = "url" };
        var user = new TextBox { Width = width, Text = remote.Source?.User ?? "", Name = "user" };
        var password = new TextBox { Width = width, UseSystemPasswordChar = true, Name = "password",
            PlaceholderText = remote.Source is null ? "" : Lang.T("gespeichert – zum Ändern neu eingeben", "stored – enter again to change") };
        var version = new ComboBox { Width = width, DropDownStyle = ComboBoxStyle.DropDownList };
        version.Items.AddRange([Lang.T("Voll (große Vorschauen)", "Full (large previews)"), Lang.T("Kompakt (weniger Daten)", "Compact (less data)")]);
        version.SelectedIndex = remote.Source?.Compact == true ? 1 : 0;
        Label Note(string text) => new() { Text = text, AutoSize = true, MaximumSize = new Size(width + 110, 0), Margin = new Padding(3, 8, 3, 8) };
        var note = Note(Lang.T("Dieselbe Adresse wie in sti. Das Passwort kommt in die Windows-Anmeldeinformationen. stv liest nur und behält eine lokale Kopie, damit die Suche auch ohne Netz geht. Ist die Datenbank verschlüsselt, fragt stv danach nach deren Passwort.",
            "The same address as in sti. The password is stored in the Windows Credential Manager. stv only reads and keeps a local copy so that searching also works offline. If the database is encrypted, stv then asks for its password."));
        var error = Note(""); error.ForeColor = Color.Firebrick; error.Visible = false;

        var ok = new Button { Text = Lang.T("Verbinden", "Connect"), AutoSize = true };
        var cancel = new Button { Text = Lang.T("Abbrechen", "Cancel"), AutoSize = true, DialogResult = DialogResult.Cancel };
        var off = new Button { Text = Lang.T("Trennen", "Disconnect"), AutoSize = true, Visible = remote.Source is not null };
        void Show(Exception e) { error.Text = e.Message; error.Visible = true; }
        ok.Click += async (_, _) =>
        {
            ok.Enabled = off.Enabled = false; error.Visible = false; UseWaitCursor = true;
            try { await remote.ConnectAsync(url.Text, user.Text, password.Text, version.SelectedIndex == 1); if (!IsDisposed) DialogResult = DialogResult.OK; }
            catch (Exception e) when (!IsDisposed) { Show(e); }
            finally { if (!IsDisposed) { ok.Enabled = off.Enabled = true; UseWaitCursor = false; } }
        };
        off.Click += (_, _) =>
        {
            try { remote.Disconnect(); Disconnected = true; DialogResult = DialogResult.OK; } catch (Exception e) { Show(e); }
        };

        var grid = new TableLayoutPanel { AutoSize = true, ColumnCount = 2, Dock = DockStyle.Fill };
        foreach (var (label, control) in new (string, Control)[] { (Lang.T("Adresse", "Address"), url), (Lang.T("Benutzer", "User"), user), (Lang.T("Passwort", "Password"), password), (Lang.T("Fassung", "Version"), version) })
        {
            grid.Controls.Add(new Label { Text = label, AutoSize = true, Anchor = AnchorStyles.Left });
            control.AccessibleName = label;
            grid.Controls.Add(control);
        }
        var buttons = new FlowLayoutPanel { AutoSize = true, FlowDirection = FlowDirection.RightToLeft, Dock = DockStyle.Fill };
        buttons.Controls.AddRange([ok, cancel, off]);
        foreach (var wide in new Control[] { note, error, buttons }) { grid.Controls.Add(wide); grid.SetColumnSpan(wide, 2); }
        Controls.Add(grid);
        AcceptButton = ok;
        CancelButton = cancel;
    }
}

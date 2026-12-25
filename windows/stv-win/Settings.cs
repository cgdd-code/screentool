using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;

namespace ScreenTool.Viewer;

/// <summary>Merkt sich Ansicht und Orte, nie Passwörter. Ordner: %LOCALAPPDATA%\screentool-viewer (für Tests: STV_SUPPORT).</summary>
internal sealed class Settings
{
    public static readonly string Folder = Environment.GetEnvironmentVariable("STV_SUPPORT") is { Length: > 0 } test ? test
        : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "screentool-viewer");
    private static readonly string FilePath = Path.Combine(Folder, "settings.json");

    public string? LastDatabase { get; set; }
    public string? Language { get; set; }
    public RemoteSource? WebDav { get; set; }
    public bool UsesWebDav { get; set; }

    public static Settings Load()
    {
        try { return JsonSerializer.Deserialize<Settings>(File.ReadAllText(FilePath)) ?? new(); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or JsonException) { return new(); }   // ohne Gemerktes startet die Auswahlseite
    }
    public void Save() => Files.WriteAtomic(FilePath, JsonSerializer.Serialize(this));
}

/// <summary>Passwörter in den Windows-Anmeldeinformationen (Anmeldeinformationsverwaltung), geschützt durch das Benutzerkonto.</summary>
internal static class Credentials
{
    private const uint Generic = 1, LocalMachine = 2;
    private const int NotFound = 1168;
    private static string Target(string account) => "screentool-viewer/" + account;

    public static string? Read(string account)
    {
        if (!CredRead(Target(account), Generic, 0, out var p))
            return Marshal.GetLastPInvokeError() is NotFound ? null : throw Problem();
        try
        {
            var c = Marshal.PtrToStructure<Credential>(p);
            return c.Blob == 0 ? "" : Marshal.PtrToStringUni(c.Blob, (int)c.BlobSize / 2);
        }
        finally { CredFree(p); }
    }

    public static void Save(string account, string password)
    {
        var bytes = Encoding.Unicode.GetBytes(password);
        var blob = Marshal.AllocHGlobal(Math.Max(1, bytes.Length));
        try
        {
            Marshal.Copy(bytes, 0, blob, bytes.Length);
            var c = new Credential { Type = Generic, TargetName = Target(account), Blob = blob, BlobSize = (uint)bytes.Length, Persist = LocalMachine, UserName = "screentool" };
            if (!CredWrite(ref c, 0)) throw Problem();
        }
        finally { Marshal.Copy(new byte[bytes.Length], 0, blob, bytes.Length); Marshal.FreeHGlobal(blob); }
    }

    public static void Delete(string account)
    {
        if (!CredDelete(Target(account), Generic, 0) && Marshal.GetLastPInvokeError() != NotFound) throw Problem();
    }

    private static ViewerException Problem()
    {
        var why = Marshal.GetLastPInvokeErrorMessage();
        return new ViewerException(Lang.T($"Windows-Anmeldeinformationen: {why}", $"Windows Credential Manager: {why}"));
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct Credential
    {
        public uint Flags, Type;
        public string TargetName;
        public string? Comment;
        public long LastWritten;
        public uint BlobSize;
        public nint Blob;
        public uint Persist, AttributeCount;
        public nint Attributes;
        public string? TargetAlias, UserName;
    }

    [DllImport("advapi32.dll", EntryPoint = "CredReadW", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool CredRead(string target, uint type, uint flags, out nint credential);
    [DllImport("advapi32.dll", EntryPoint = "CredWriteW", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool CredWrite(ref Credential credential, uint flags);
    [DllImport("advapi32.dll", EntryPoint = "CredDeleteW", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool CredDelete(string target, uint type, uint flags);
    [DllImport("advapi32.dll")]
    private static extern void CredFree(nint buffer);
}

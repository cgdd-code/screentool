using System.Globalization;

namespace ScreenTool.Viewer;

/// <summary>Sprache der Hülle (ADR 0008). Beide Fassungen stehen nebeneinander: <c>Lang.T("Deutsch", "English")</c>.</summary>
internal static class Lang
{
    /// <summary>„de“, „en“ oder null = wie das System.</summary>
    public static string? Chosen { get; set; }
    public static string Current => Chosen ?? (CultureInfo.InstalledUICulture.TwoLetterISOLanguageName == "de"
        || CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "de" ? "de" : "en");
    public static string T(string de, string en) => Current == "de" ? de : en;
}

/// <summary>Fehler mit einem Text für den Nutzer.</summary>
internal class ViewerException(string message) : Exception(message);

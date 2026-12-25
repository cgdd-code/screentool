import Foundation

/// Hält den Mac wach und verhindert App Nap, solange das Objekt lebt (Bildschirm darf ausgehen).
/// Gegen Zuklappen, „Ruhezustand“ im Apple-Menü oder leeren Akku hilft das nicht.
public final class KeepAwake {
    private let token: NSObjectProtocol
    public init(_ reason: String) {
        token = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: reason)
    }
    deinit { ProcessInfo.processInfo.endActivity(token) }
}

/// Wann der Zeitplan den nächsten Lauf startet.
public enum AutoSchedule {
    /// Kurze Frist nach dem Öffnen: Wer den Zeitplan ausschalten will, kommt noch dazu.
    public static let resumeDelay: TimeInterval = 60
    /// Danach gilt wieder der normale Takt, damit ein wiederkehrender Absturz sti nicht dauerhaft beschäftigt.
    public static let maxResumes = 3

    /// `interrupted`: Der letzte Auftrag endete unerwartet; `resumes`: so oft wurde er schon ohne Erfolg fortgesetzt.
    public static func next(last: Date?, interval: TimeInterval, interrupted: Bool, resumes: Int, opened: Date) -> Date {
        let regular = (last ?? .distantPast).addingTimeInterval(interval)
        return interrupted && resumes < maxResumes ? min(regular, opened.addingTimeInterval(resumeDelay)) : regular
    }
}

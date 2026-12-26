/// Englische Fassung aller Texte der Oberfläche; Schlüssel ist der deutsche Wortlaut (siehe Localization.swift).
/// Vollständigkeit prüft `scripts/check-texts.py`.
let english: [String: String] = [
    "sti wurde {0}-mal während der Verarbeitung dieses Bildes beendet":
        "sti quit {0} times while processing this image",
    "Die Datenbank stammt aus einer älteren Version von screentool (Schema v{0}, aktuell ist v{1}) und muss vor der Nutzung aktualisiert werden: {2}":
        "This database comes from an older version of screentool (schema v{0}, current is v{1}) and must be upgraded before use: {2}",
    "Datei nicht gefunden: {0}":
        "File not found: {0}",
    "Die Datenbank ist bereits aktuell: {0}":
        "The database is already up to date: {0}",
    "Die Datenbank ist beschädigt und wird deshalb nicht aktualisiert. Bitte ein Backup verwenden: {0}":
        "The database is damaged and will therefore not be upgraded. Please use a backup: {0}",
    "Zu wenig Platz für Sicherungskopie und Aktualisierung: {0} nötig, {1} frei. Es wurde nichts geändert.":
        "Not enough space for the safety copy and the upgrade: {0} needed, {1} free. Nothing was changed.",
    "Aktualisierung fehlgeschlagen, die Datenbank ist unverändert: {0}":
        "Upgrade failed, the database is unchanged: {0}",
    "Aktualisierung fehlgeschlagen: {0}. Der alte Stand liegt hier: {1}":
        "Upgrade failed: {0}. The previous state is here: {1}",
    "Die Kopie ist unvollständig":
        "The copy is incomplete",
    "Sicherungskopie nicht möglich, es wurde nichts geändert: {0}":
        "Could not create a safety copy, nothing was changed: {0}",
    "Der Ordner für das KI-Modell ist nicht erreichbar: {0} – ist das Laufwerk verbunden?":
        "The folder for the AI model cannot be reached: {0} – is the drive connected?",
    "Ordner nicht beschreibbar: {0} ({1})":
        "Folder is not writable: {0} ({1})",
    "Das KI-Modell wird bereits von einem anderen Programm geladen, oder der Ordner ist nicht beschreibbar: {0}":
        "Another program is already downloading the AI model, or the folder is not writable: {0}",
    "KI-Modell laden":
        "Download AI model",
    "Zu wenig Platz für das KI-Modell: noch {0} nötig, {1} frei":
        "Not enough space for the AI model: {0} still needed, {1} free",
    "Datei nicht anlegbar: {0}":
        "Cannot create file: {0}",
    "Modell-Download":
        "Model download",
    "{0} – bereits Geladenes bleibt erhalten, später einfach fortsetzen":
        "{0} – what has been downloaded is kept, simply continue later",
    "Prüfsumme falsch: {0}. Die Datei wurde verworfen, bitte erneut laden.":
        "Checksum mismatch: {0}. The file was discarded, please download it again.",
    "Umbenennen fehlgeschlagen: {0} ({1})":
        "Renaming failed: {0} ({1})",
    "Ordner nicht lesbar: {0}":
        "Cannot read folder: {0}",
    "Vorschaupaket hat eine unerwartete Größe":
        "Preview pack has an unexpected size",
    "Vorschaupaket unbekannt":
        "Unknown preview pack",
    "Lock-Datei nicht anlegbar: {0}":
        "Cannot create lock file: {0}",
    "Die Datenbank wird bereits von einem anderen sti-Prozess verwendet ({0})":
        "The database is already in use by another sti process ({0})",
    "Publish-Ordner":
        "Publish folder",
    "Veröffentlicht{0}: {1}":
        "Published{0}: {1}",
    " (verschlüsselt)":
        " (encrypted)",
    "abgebrochen":
        "cancelled",
    "Auf WebDAV veröffentlicht{0}: {1}":
        "Published to WebDAV{0}: {1}",
    ", UNVERSCHLÜSSELT":
        ", NOT ENCRYPTED",
    "Auf S3 veröffentlicht (verschlüsselt): Bucket {0}, {1} neue Vorschaupakete":
        "Published to S3 (encrypted): bucket {0}, {1} new preview packs",
    "Kein Verschlüsselungs-Passwort gesetzt – nichts veröffentlicht":
        "No encryption password set – nothing was published",
    "Kein WebDAV-Passwort gesetzt":
        "No WebDAV password set",
    "WebDAV: Auf dem Server liegt noch eine unverschlüsselte Fassung ({0}). Bitte dort löschen.":
        "WebDAV: an unencrypted version is still on the server ({0}). Please delete it there.",
    "Kein geheimer S3-Schlüssel gespeichert":
        "No S3 secret key saved",
    "Eine Vorschau hat sich während des Hochladens geändert – beim nächsten Mal wird neu gepackt":
        "A preview changed during the upload – it will be packed again next time",
    "Umbenennen fehlgeschlagen: {0} → {1}: {2}":
        "Renaming failed: {0} → {1}: {2}",
    "gzip: Datei nicht öffenbar":
        "gzip: cannot open file",
    "gzip: deflateInit fehlgeschlagen":
        "gzip: deflateInit failed",
    "gzip: Lesefehler":
        "gzip: read error",
    "gzip: deflate-Fehler":
        "gzip: deflate error",
    "gzip: Schreibfehler":
        "gzip: write error",
    "Auf dem Server liegt „{0}“ jetzt unverschlüsselt, bisher war die Datenbank dort verschlüsselt. Sie wird nicht geöffnet. Wenn du die Verschlüsselung in sti selbst ausgeschaltet hast: Verbindung trennen und neu verbinden":
        "“{0}” on the server is now unencrypted, although the database there used to be encrypted. It will not be opened. If you turned off encryption in sti yourself: disconnect and connect again",
    "In diesem WebDAV-Ordner liegt keine screentool-Datenbank: {0}":
        "There is no screentool database in this WebDAV folder: {0}",
    "Zu wenig Speicherplatz für die Datenbank ({0})":
        "Not enough disk space for the database ({0})",
    "WebDAV: Die Datenbank wurde während des Ladens ausgetauscht":
        "WebDAV: the database was replaced while it was being downloaded",
    "Umbenennen fehlgeschlagen: {0}":
        "Renaming failed: {0}",
    "Die Datei auf dem Server ist keine verschlüsselte screentool-Datenbank":
        "The file on the server is not an encrypted screentool database",
    "Die Datei auf dem Server ist keine screentool-Datenbank":
        "The file on the server is not a screentool database",
    "Die Datenbank auf dem Server ist beschädigt oder unvollständig":
        "The database on the server is damaged or incomplete",
    "S3-Adresse ungültig, erwartet wird z. B. https://t3.storage.dev":
        "Invalid S3 address, expected for example https://t3.storage.dev",
    "S3 nur über https://":
        "S3 only works over https://",
    "S3-Adresse darf keine Zugangsdaten, kein ? und kein # enthalten":
        "The S3 address must not contain credentials, ? or #",
    "S3: Bucket-Name ungültig":
        "S3: invalid bucket name",
    "S3-Adresse darf hinter dem Server nur den Bucket-Namen enthalten":
        "After the server name, the S3 address may only contain the bucket name",
    "S3-Ordner ungültig":
        "Invalid S3 folder",
    "S3: Schlüssel-ID fehlt oder ist ungültig":
        "S3: key ID is missing or invalid",
    "Hochladen":
        "Upload",
    "Löschen":
        "Delete",
    "Auflisten":
        "List",
    "S3: Antwort auf „Auflisten“ nicht lesbar":
        "S3: cannot read the response to “List”",
    "S3: „Auflisten“ liefert immer dieselbe Seite":
        "S3: “List” keeps returning the same page",
    "S3: Testobjekt wurde geschrieben, erscheint aber nicht in der Liste":
        "S3: the test object was written but does not appear in the list",
    "S3: keine HTTP-Antwort":
        "S3: no HTTP response",
    "der geheime Schlüssel passt nicht":
        "the secret key does not match",
    "diese Schlüssel-ID kennt der Server nicht":
        "the server does not know this key ID",
    "die Uhr dieses Macs geht falsch":
        "the clock of this Mac is wrong",
    "diesen Bucket gibt es nicht":
        "this bucket does not exist",
    "die Region passt nicht":
        "the region does not match",
    "keine Berechtigung für diesen Bucket":
        "no permission for this bucket",
    "der Server leitet um – bitte Adresse und Region prüfen":
        "the server redirects – please check address and region",
    "S3: {0} fehlgeschlagen ({1}): {2}":
        "S3: {0} failed ({1}): {2}",
    "Passwort falsch oder Datei beschädigt":
        "Wrong password or damaged file",
    "Das Passwort braucht mindestens {0} Zeichen":
        "The password needs at least {0} characters",
    "Keine verschlüsselte screentool-Datei":
        "Not an encrypted screentool file",
    "Kopfdaten ungültig":
        "Invalid file header",
    "Neueres Verschlüsselungsformat – bitte screentool aktualisieren":
        "Newer encryption format – please update screentool",
    "Datei zu groß":
        "File too large",
    "Schlüsselbund: {0} fehlgeschlagen ({1})":
        "Keychain: {0} failed ({1})",
    "Lesen":
        "Read",
    "Speichern":
        "Save",
    "{0}: Der Server ist gerade nicht verfügbar ({1})":
        "{0}: the server is currently unavailable ({1})",
    "{0} abgelehnt ({1}): {2}":
        "{0} rejected ({1}): {2}",
    "{0}: Datei ist größer als erwartet":
        "{0}: file is larger than expected",
    "Schreiben fehlgeschlagen: {0}":
        "Writing failed: {0}",
    "{0} unterbrochen: {1}":
        "{0} interrupted: {1}",
    "{0} unterbrochen: Verbindung vorzeitig beendet":
        "{0} interrupted: connection closed early",
    "integrity_check: {0}":
        "integrity_check: {0}",
    "{0} Fremdschlüssel-Verletzungen":
        "{0} foreign key violations",
    "Bilder ohne Thumbnail":
        "images without thumbnail",
    "Bilder ohne lesbare Vorschau":
        "images without readable preview",
    "Bilder ohne Dateiort":
        "images without file location",
    "Bilder ohne Suchindex":
        "images without search index",
    "verwaiste Suchindex-Einträge":
        "orphaned search index entries",
    "Bilder mit mehreren primären OCR-Ergebnissen":
        "images with several primary OCR results",
    "Bilder als OCR-fertig markiert, aber ohne Ergebnis (sti-cli resume)":
        "images marked as OCR-complete but without a result (sti-cli resume)",
    "Bilder als KI-fertig markiert, aber ohne Beschreibung (sti-cli resume)":
        "images marked as AI-complete but without a description (sti-cli resume)",
    "ungültige SHA-256-Werte":
        "invalid SHA-256 values",
    "WebDAV-Adresse ungültig: https://server/ordner erwartet":
        "Invalid WebDAV address: https://server/folder expected",
    "WebDAV nur über https:// – sonst ginge das Passwort unverschlüsselt durchs Netz":
        "WebDAV only works over https:// – otherwise the password would cross the network unencrypted",
    "Bitte Benutzer und Passwort getrennt eintragen, nicht in der Adresse":
        "Please enter user and password separately, not in the address",
    "WebDAV-Adresse darf kein ? oder # enthalten":
        "The WebDAV address must not contain ? or #",
    "WebDAV-Adresse ungültig":
        "Invalid WebDAV address",
    "Ordner anlegen":
        "Create folder",
    "Verbinden":
        "Connect",
    "WebDAV: unvollständig hochgeladen ({0} von {1} Bytes)":
        "WebDAV: upload incomplete ({0} of {1} bytes)",
    "Umbenennen":
        "Rename",
    "Abfragen":
        "Query",
    "WebDAV: Der Server nennt keine Dateigröße":
        "WebDAV: the server does not report a file size",
    "Herunterladen":
        "Download",
    "WebDAV: keine HTTP-Antwort":
        "WebDAV: no HTTP response",
    "WebDAV: {0} ({1})":
        "WebDAV: {0} ({1})",
    "Anmeldung abgelehnt – Benutzer oder Passwort prüfen":
        "Login rejected – check user and password",
    "keine Berechtigung für diesen Ordner":
        "no permission for this folder",
    "übergeordneter Ordner fehlt":
        "the parent folder is missing",
    "der Server unterstützt hier kein WebDAV":
        "the server does not support WebDAV here",
    "Datei für den Server zu groß":
        "file too large for the server",
    "kein Speicherplatz auf dem Server":
        "no space left on the server",
    "der Server leitet um – bitte die endgültige Adresse eintragen":
        "the server redirects – please enter the final address",
    "WebDAV: {0} fehlgeschlagen ({1}): {2}":
        "WebDAV: {0} failed ({1}): {2}",
    "Der Ordner der Arbeits-Datenbank ist nicht erreichbar: {0} – ist das Laufwerk verbunden?":
        "The folder of the working database cannot be reached: {0} – is the drive connected?",
    "Publish-Ordner darf nicht im Quellordner liegen (Quellen bleiben unverändert): {0}":
        "The publish folder must not be inside the source folder (sources stay unchanged): {0}",
    "Backup-Ordner darf nicht im Quellordner liegen (Quellen bleiben unverändert): {0}":
        "The backup folder must not be inside the source folder (sources stay unchanged): {0}",
    "Das KI-Modell darf nicht im Quellordner liegen (Quellen bleiben unverändert): {0}":
        "The AI model must not be inside the source folder (sources stay unchanged): {0}",
    "Die Arbeits-Datenbank darf nicht im Quellordner liegen (Quellen bleiben unverändert): {0}":
        "The working database must not be inside the source folder (sources stay unchanged): {0}",
    "Die Arbeits-Datenbank darf nicht im Publish-Ordner liegen (dort liegen nur fertige Snapshots): {0}":
        "The working database must not be inside the publish folder (it only holds finished snapshots): {0}",
    "Die Arbeits-Datenbank darf nicht in einem Sync-Ordner liegen (Gefahr von Beschädigung). Dafür ist der Publish-Ordner da.":
        "The working database must not be in a sync folder (risk of damage). That is what the publish folder is for.",
    "Das Laufwerk ist nicht verbunden: {0}":
        "The drive is not connected: {0}",
    "Die Arbeits-Datenbank darf nicht auf einem Netzlaufwerk liegen: {0}":
        "The working database must not be on a network drive: {0}",
    "Das Ziellaufwerk ist schreibgeschützt: {0}":
        "The target drive is write-protected: {0}",
    "Die Arbeits-Datenbank liegt bereits dort: {0}":
        "The working database is already there: {0}",
    "Zu wenig Platz am Ziel: {0} nötig, {1} frei":
        "Not enough space at the destination: {0} needed, {1} free",
    "Umbenennen am Ziel fehlgeschlagen: {0}":
        "Renaming at the destination failed: {0}",
    "Konfiguration nicht speicherbar, Datenbank bleibt am alten Ort: {0}":
        "Cannot save the settings, the database stays where it was: {0}",
    "Am Ziel gibt es bereits eine Datei, sie wird nicht überschrieben: {0}":
        "There is already a file at the destination, it will not be overwritten: {0}",
    "Die Kopie ist fehlerhaft ({0}); Datenbank bleibt am alten Ort":
        "The copy is faulty ({0}); the database stays where it was",
    "keine Antwort":
        "no response",
    "Die Kopie ist unvollständig (Tabellen fehlen)":
        "The copy is incomplete (tables are missing)",
    "Die Kopie ist unvollständig (Tabelle {0}); Datenbank bleibt am alten Ort":
        "The copy is incomplete (table {0}); the database stays where it was",
    "Kopie nicht lesbar: {0}":
        "Cannot read the copy: {0}",
    "Kopie nicht sicher schreibbar: {0}":
        "Cannot write the copy safely: {0}",
    "Keine screentool-Datenbank: {0} ({1})":
        "Not a screentool database: {0} ({1})",
    "Keine screentool-Datenbank: {0}":
        "Not a screentool database: {0}",
    "Die Datenbank stammt aus einer neueren screentool-Version (Schema {0}): {1}":
        "The database comes from a newer screentool version (schema {0}): {1}",
    "Das ist eine Lite-Fassung ohne lesbare Vorschauen; bitte screentool.sqlite oder ein Backup verwenden: {0}":
        "This is a lite version without readable previews; please use screentool.sqlite or a backup: {0}",
    "Quellordner nicht vorhanden: {0}":
        "Source folder does not exist: {0}",
    "Warnung: {0} Pfade nicht lesbar, z. B. {1}\n":
        "Warning: {0} paths could not be read, e.g. {1}\n",
    "stat fehlgeschlagen: {0}: {1}":
        "stat failed: {0}: {1}",
    "Kein lesbares Bildformat":
        "Not a readable image format",
    "Vorschau konnte nicht erzeugt werden":
        "Could not create preview",
    "screentool veröffentlicht":
        "screentool is publishing",
    "screentool erstellt ein Backup":
        "screentool is creating a backup",
    "Unterbrochener Lauf wird fortgesetzt":
        "Resuming the interrupted run",
    "Ordner nicht sicher schreibbar: {0}":
        "Folder cannot be written safely: {0}",
    "Das neue Backup ist unvollständig und wurde verworfen; ältere Backups bleiben erhalten":
        "The new backup is incomplete and was discarded; older backups are kept",
    "schwach":
        "weak",
    "mittel":
        "medium",
    "stark":
        "strong",
    "Stärke: {0}, {1} Bit":
        "Strength: {0}, {1} bits",
    "Stärke: {0}, geschätzt etwa {1} Bit":
        "Strength: {0}, estimated at about {1} bits",
    "Leicht zu erraten. Besser sind fünf oder mehr zufällig gewählte Wörter oder ein erzeugtes Passwort.":
        "Easy to guess. Five or more randomly chosen words or a generated password are better.",
    "Sehr lang (256 Bit)":
        "Very long (256 bits)",
    "Kürzer zum Abtippen (130 Bit)":
        "Shorter for typing (130 bits)",
    "Das gespeicherte Passwort ist schwach.":
        "The saved password is weak.",
    "--short gilt nur zusammen mit --generate":
        "--short only works together with --generate",
    "Kopieren":
        "Copy",
    "Passwort in die Zwischenablage kopieren, zum Beispiel für dein Passwort-Programm":
        "Copy the password to the clipboard, for example for your password manager",
    "screentool indiziert Screenshots":
        "screentool is indexing screenshots",
    "Durchsuche {0} …":
        "Searching {0} …",
    "{0} Bilddateien gefunden":
        "{0} image files found",
    "neu {0} · verschoben {1} · unverändert {2} · Fehler {3}":
        "new {0} · moved {1} · unchanged {2} · errors {3}",
    "OCR {0}, Labels {1}, Betriebssystem {2}, KI-Beschreibungen {3}":
        "OCR {0}, labels {1}, operating system {2}, AI descriptions {3}",
    "OCR/Labels · Fehler {0}":
        "OCR/labels · errors {0}",
    "Weder Originaldatei noch Vorschau lesbar":
        "Neither the original file nor the preview can be read",
    "Kein Beschreibungsmodell konfiguriert – Stufe übersprungen":
        "No description model configured – step skipped",
    "Lade KI-Modell ({0}) …":
        "Loading AI model ({0}) …",
    "KI-Beschreibung ({0}) · Fehler {1}":
        "AI description ({0}) · errors {1}",
    "KI-Modell fehlt oder ist unvollständig: {0} – laden in sti unter „Quellen & Einstellungen“ oder mit „sti-cli model download“":
        "AI model is missing or incomplete: {0} – download it in sti under “Sources & Settings” or with “sti-cli model download”",
    "KI-Modell nicht gefunden: {0}":
        "AI model not found: {0}",
    "KI-Ausgabe unbrauchbar (2 Versuche): {0}":
        "AI output unusable (2 attempts): {0}",
    "leere Beschreibung":
        "empty description",
    "Beschreibung läuft über die Obergrenze":
        "description exceeds the limit",
    "Ungültige Anfrage":
        "Invalid request",
    "Kein Dateiort in der Datenbank":
        "No file location in the database",
    "Kein Programm für diese Datei gefunden: {0}":
        "No program found for this file: {0}",
    "Ordner mit den Original-Screenshots auf diesem Mac wählen":
        "Choose the folder with the original screenshots on this Mac",
    "Abgleichen":
        "Match",
    "Es läuft schon ein Abgleich":
        "Matching is already running",
    "Merken ist hier nicht möglich":
        "Remembering is not possible here",
    "Unbekannter Befehl":
        "Unknown command",
    "Konfiguration nicht lesbar: {0}":
        "Cannot read settings: {0}",
    "Upload ({0}) wird erneut versucht ({1} von 3)":
        "Retrying upload ({0}) ({1} of 3)",
    "Automatischer Lauf nicht möglich: {0}":
        "Automatic run not possible: {0}",
    "Die Arbeits-Datenbank wird gerade umgezogen":
        "The working database is being moved right now",
    "Der Auftrag vom {0} wurde unerwartet beendet; bisherige Ergebnisse sind gespeichert":
        "The job of {0} ended unexpectedly; the results so far are saved",
    "Datenbank aktualisiert von Schema v{0} auf v{1}. Sicherungskopie: {2}":
        "Database upgraded from schema v{0} to v{1}. Safety copy: {2}",
    "Speichern fehlgeschlagen: {0}":
        "Saving failed: {0}",
    "Arbeits-Datenbank verschoben: {0} → {1}":
        "Working database moved: {0} → {1}",
    "Verschoben, aber alte Dateien ließen sich nicht löschen:\n":
        "Moved, but old files could not be deleted:\n",
    "Arbeits-Datenbank gewechselt: {0} (bisherige bleibt liegen: {1})":
        "Working database switched: {0} (the previous one stays where it is: {1})",
    "Arbeits-Datenbank unverändert: {0}":
        "Working database unchanged: {0}",
    "KI-Modell wird geladen: {0}":
        "Downloading AI model: {0}",
    "KI-Modell ist vollständig und geprüft":
        "The AI model is complete and verified",
    "Laden des KI-Modells angehalten; Geladenes bleibt erhalten":
        "AI model download paused; what has been downloaded is kept",
    "KI-Modell: {0}":
        "AI model: {0}",
    "gesehen {0} · neu {1} · verschoben {2} · weg {3} · Fehler {4}":
        "seen {0} · new {1} · moved {2} · gone {3} · errors {4}",
    "Duplikatsuche fehlgeschlagen: {0}":
        "Duplicate search failed: {0}",
    "Bitte zuerst einen Quellordner hinzufügen.":
        "Please add a source folder first.",
    "Automatischer Lauf gestartet":
        "Automatic run started",
    "Nachholen gestartet":
        "Completing missing results started",
    "Indizierung gestartet":
        "Indexing started",
    "KI-Beschreibungen übersprungen: {0}":
        "AI descriptions skipped: {0}",
    "Es fehlen: {0}":
        "Missing: {0}",
    "Scan: neu {0}, verschoben {1}, unverändert {2}, verschwunden {3}, Platzhalter {4}, Fehler {5}":
        "Scan: new {0}, moved {1}, unchanged {2}, gone {3}, placeholders {4}, errors {5}",
    "OCR/Labels: {0} verarbeitet, {1} Fehler":
        "OCR/labels: {0} processed, {1} errors",
    "KI-Beschreibungen: {0} verarbeitet, {1} Fehler":
        "AI descriptions: {0} processed, {1} errors",
    "KI-Beschreibungen: {0}":
        "AI descriptions: {0}",
    "KI-Beschreibungen abgebrochen: {0}":
        "AI descriptions cancelled: {0}",
    "Nichts Neues zu veröffentlichen":
        "Nothing new to publish",
    "Backup: {0}":
        "Backup: {0}",
    "Fertig":
        "Done",
    "Abgebrochen – bisherige Ergebnisse sind gespeichert, der Rest lässt sich nachholen":
        "Cancelled – the results so far are saved, the rest can be completed later",
    "Fehler: {0}":
        "Error: {0}",
    "Lade auf den WebDAV-Server hoch …":
        "Uploading to the WebDAV server …",
    "Lade auf den S3-Speicher hoch …":
        "Uploading to the S3 storage …",
    "Nicht vollständig veröffentlicht – {0}":
        "Not fully published – {0}",
    "Nicht vollständig veröffentlicht:\n":
        "Not fully published:\n",
    "Veröffentlichen fehlgeschlagen: {0}":
        "Publishing failed: {0}",
    "Kein Backup-Ordner konfiguriert":
        "No backup folder configured",
    "Viewer-Snapshot fehlgeschlagen: {0}":
        "Viewer snapshot failed: {0}",
    "Übersicht":
        "Overview",
    "Quellen & Einstellungen":
        "Sources & Settings",
    "Duplikate":
        "Duplicates",
    "Fehler":
        "Errors",
    "Viewer":
        "Viewer",
    "Hinweis":
        "Notice",
    "Datenbank aktualisieren?":
        "Upgrade database?",
    "Diese Datenbank stammt aus einer älteren Version (Schema v{0}, aktuell ist v{1}). sti kann sie erst nach der Aktualisierung verwenden. Alle Bilder, Texte und Beschreibungen bleiben erhalten.":
        "This database comes from an older version (schema v{0}, current is v{1}). sti can only use it after an upgrade. All images, texts and descriptions are kept.",
    "Neu:":
        "New:",
    "Vorher legt sti eine Sicherungskopie des alten Stands neben die Datenbank. Schlägt etwas fehl, bleibt die Datenbank unverändert. Ältere sti-Versionen können sie danach nicht mehr öffnen.":
        "sti first places a safety copy of the old state next to the database. If anything fails, the database stays unchanged. Older versions of sti will not be able to open it afterwards.",
    "Wird gesichert und aktualisiert …":
        "Backing up and upgrading …",
    "Später":
        "Later",
    "Sichern und aktualisieren":
        "Back Up and Upgrade",
    "Indizierung":
        "Indexing",
    "Wird abgebrochen …":
        "Cancelling …",
    "Abbrechen":
        "Cancel",
    "Bereits Verarbeitetes bleibt gespeichert":
        "Everything processed so far is kept",
    "Indizieren":
        "Index",
    "Rest ca. {0}":
        "about {0} left",
    "Die Datenbank stammt aus einer älteren Version und wartet auf die Aktualisierung.":
        "The database comes from an older version and is waiting to be upgraded.",
    "Aktualisieren …":
        "Upgrade …",
    "Screenshots":
        "Screenshots",
    "Dateiorte aktuell":
        "Current file locations",
    "Vorschauen":
        "Previews",
    "Jetzt veröffentlichen":
        "Publish Now",
    "Backup erstellen":
        "Create Backup",
    "Aktualisieren":
        "Refresh",
    "Letzte Läufe":
        "Recent runs",
    "Noch keine Läufe.":
        "No runs yet.",
    "Protokoll":
        "Log",
    "Dateien suchen":
        "Finding files",
    "Einlesen (Hash, Metadaten, Vorschau)":
        "Reading in (hash, metadata, preview)",
    "Texterkennung & Labels":
        "Text recognition & labels",
    "Veröffentlichen":
        "Publish",
    "Backup":
        "Backup",
    "Veröffentlichen & Zeitplan":
        "Publishing & schedule",
    "Lauf ist gerade aktiv":
        "A run is in progress",
    "Zeitplan wartet: noch kein Quellordner":
        "Schedule is waiting: no source folder yet",
    "Nächster automatischer Lauf: {0}":
        "Next automatic run: {0}",
    "gleich":
        "any moment",
    "wird berechnet":
        "being calculated",
    "Letzter automatischer Lauf: {0}":
        "Last automatic run: {0}",
    "{0}: Upload läuft …":
        "{0}: uploading …",
    "{0}: letzter Upload {1} gescheitert – {2}":
        "{0}: last upload {1} failed – {2}",
    "Zuletzt erfolgreich: {0}":
        "Last successful: {0}",
    "noch nie":
        "never",
    "{0}: zuletzt erfolgreich hochgeladen {1}":
        "{0}: last uploaded successfully {1}",
    "{0}: noch nichts hochgeladen":
        "{0}: nothing uploaded yet",
    "aus":
        "off",
    "jede Stunde":
        "every hour",
    "einmal täglich":
        "once a day",
    "alle {0} Stunden":
        "every {0} hours",
    "alle {0} Minuten":
        "every {0} minutes",
    "Automatisch indizieren und veröffentlichen":
        "Index and publish automatically",
    "„Nach jedem Lauf veröffentlichen“ ist aus, es wird nur indiziert":
        "“Publish after every run” is off, so sti only indexes",
    "Im Hintergrund weiterlaufen (Symbol in der Menüleiste)":
        "Keep running in the background (icon in the menu bar)",
    "Bei der Anmeldung im Hintergrund starten":
        "Start in the background at login",
    "Zeitplan & Hintergrund":
        "Schedule & background",
    "Der Zeitplan gilt, solange sti läuft; mit Hintergrundbetrieb also auch bei geschlossenem Fenster. Hochgeladen wird nur, wenn es seit dem letzten Mal etwas Neues gibt. Im Ruhezustand pausiert der Zeitplan und läuft danach weiter.":
        "The schedule applies while sti is running; with background operation also when the window is closed. sti only uploads if there is something new since the last time. While the Mac sleeps, the schedule pauses and continues afterwards.",
    "macOS verlangt noch eine Freigabe: Systemeinstellungen > Allgemein > Anmeldeobjekte":
        "macOS still needs your approval: System Settings > General > Login Items",
    "Nicht möglich: {0}":
        "Not possible: {0}",
    "Letzter Lauf mit Fehler – siehe Übersicht":
        "Last run had errors – see Overview",
    "{0}-Upload gescheitert: {1}":
        "{0} upload failed: {1}",
    "sti öffnen":
        "Open sti",
    "Lauf abbrechen":
        "Cancel Run",
    "Jetzt indizieren":
        "Index Now",
    "sti beenden":
        "Quit sti",
    "Läuft: {0} von {1}":
        "Running: {0} of {1}",
    "Läuft …":
        "Running …",
    "Nächster Lauf: {0}":
        "Next run: {0}",
    "Bereit":
        "Ready",
    "Texterkennung (OCR)":
        "Text recognition (OCR)",
    "Bild-Labels":
        "Image labels",
    "Betriebssystem":
        "Operating system",
    "Vollständigkeit":
        "Completeness",
    "Der Auftrag vom {0} wurde unerwartet beendet. Bisherige Ergebnisse sind gespeichert.":
        "The job of {0} ended unexpectedly. The results so far are saved.",
    "{0} von {1}":
        "{0} of {1}",
    "Noch keine Bilder eingelesen.":
        "No images read in yet.",
    "Das KI-Modell fehlt noch. Es lässt sich unter „Quellen & Einstellungen“ laden; bis dahin entfallen KI-Beschreibung und Betriebssystem.":
        "The AI model is still missing. You can download it under “Sources & Settings”; until then there are no AI descriptions and no operating system detection.",
    "Das KI-Modell wird gerade geladen.":
        "The AI model is being downloaded.",
    "Fehlendes nachholen":
        "Complete Missing Results",
    "Holt fehlende und fehlgeschlagene Ergebnisse nach, ohne die Quellordner neu zu durchsuchen":
        "Completes missing and failed results without searching the source folders again",
    "Nur OCR und Labels":
        "OCR and Labels Only",
    "Ohne die langsameren KI-Beschreibungen":
        "Without the slower AI descriptions",
    "{0} fehlen":
        "{0} missing",
    "davon {0} nur in einer Sprache":
        "{0} of them in one language only",
    "{0} fehlgeschlagen":
        "{0} failed",
    "Quellordner (werden nur gelesen, nie verändert)":
        "Source folders (read only, never changed)",
    "Aus der Liste entfernen (Dateien bleiben unberührt)":
        "Remove from the list (the files are not touched)",
    "Ordner hinzufügen …":
        "Add Folder …",
    "Online-Platzhalter von Sync-Diensten herunterladen und lesen":
        "Download and read online placeholders of sync services",
    "Veröffentlichen & Backup":
        "Publishing & backup",
    "Publish-Ordner (darf im Sync-Ordner liegen)":
        "Publish folder (may be inside a sync folder)",
    "Nach jedem Lauf veröffentlichen":
        "Publish after every run",
    "Backup-Ordner":
        "Backup folder",
    "Backups behalten: {0}":
        "Backups to keep: {0}",
    "Smart: über Tage und Wochen verteilen":
        "Smart: spread over days and weeks",
    "Nach jedem Lauf Backup erstellen":
        "Create a backup after every run",
    "Ab {0} Backups verfügbar.":
        "Available from {0} backups.",
    "Letzte {0} Tage je ein Backup, davor eines pro Woche, zusammen höchstens {1}.":
        "One backup per day for the last {0} days, before that one per week, {1} at most in total.",
    "Höchstens ein Backup pro Tag, für die letzten {0} Tage mit Backup.":
        "At most one backup per day, for the last {0} days with a backup.",
    " Überzählige löscht sti nach dem nächsten Backup.":
        " sti deletes surplus backups after the next backup.",
    "Analyse":
        "Analysis",
    "Sprache der Beschreibungen":
        "Language of the descriptions",
    "Deutsch":
        "German",
    "Englisch":
        "English",
    "Deutsch + Englisch":
        "German + English",
    "KI-Beschreibungen pro Lauf":
        "AI descriptions per run",
    "alle":
        "all",
    "höchstens {0}":
        "at most {0}",
    "Teilt lange Läufe auf; nach jedem Lauf wird der Zwischenstand veröffentlicht":
        "Splits up long runs; the current state is published after every run",
    "Parallele Worker: {0}":
        "Parallel workers: {0}",
    "automatisch ({0})":
        "automatic ({0})",
    "Speicherort":
        "Location",
    "Verschieben …":
        "Move …",
    "Arbeits-Datenbank verschieben":
        "Move working database",
    "Verschieben":
        "Move",
    "Kopiert die Datenbank an den neuen Ort, prüft die Kopie und löscht danach das Original":
        "Copies the database to the new location, checks the copy and then deletes the original",
    "Andere öffnen …":
        "Open Another …",
    "Vorhandene screentool-Datenbank verwenden; die bisherige bleibt liegen":
        "Use an existing screentool database; the current one stays where it is",
    "Neue anlegen …":
        "Create New …",
    "Neue, leere Arbeits-Datenbank":
        "New, empty working database",
    "Anlegen":
        "Create",
    "Beginnt mit einer leeren Datenbank; die bisherige bleibt liegen":
        "Starts with an empty database; the current one stays where it is",
    "Mehr":
        "More",
    "Im Finder zeigen":
        "Show in Finder",
    "Zurück an den Standardort verschieben":
        "Move Back to the Default Location",
    "Bitte warten …":
        "Please wait …",
    "Arbeits-Datenbank":
        "Working database",
    "Muss auf einem lokalen Laufwerk liegen, nicht in einem Sync-, Quell- oder Publish-Ordner.":
        "Must be on a local drive, not in a sync, source or publish folder.",
    "Vorhandene Arbeits-Datenbank öffnen":
        "Open existing working database",
    "nicht gesetzt":
        "not set",
    "Wählen …":
        "Choose …",
    "Modell":
        "Model",
    "Ordner wählen, in dem der Modellordner liegt oder angelegt werden soll":
        "Choose the folder that contains the model folder or in which it should be created",
    "Standard":
        "Default",
    "Zurück zum Standardordner; Dateien bleiben liegen":
        "Back to the default folder; files stay where they are",
    "{0} … {1} von {2}":
        "{0} … {1} of {2}",
    "Prüfe":
        "Checking",
    "Lade":
        "Downloading",
    "Anhalten":
        "Pause",
    "Bereits Geladenes bleibt erhalten und wird später fortgesetzt":
        "What has been downloaded is kept and will be continued later",
    "Modell ist vorhanden":
        "The model is installed",
    "Unvollständig: {0} von {1}":
        "Incomplete: {0} of {1}",
    "An diesem Ort noch nicht geladen":
        "Not downloaded to this location yet",
    "Fortsetzen":
        "Continue",
    "Herunterladen ({0})":
        "Download ({0})",
    "Eigenes Modell nicht gefunden":
        "Custom model not found",
    "Für KI-Beschreibungen und Betriebssystem nötig. Wird einmalig von huggingface.co geladen und per Prüfsumme geprüft; danach arbeitet die KI ohne Netzwerk. Nach einem Wechsel des Ortes bleibt das Modell am alten Ort liegen.":
        "Needed for AI descriptions and operating system detection. It is downloaded once from huggingface.co and verified by checksum; after that the AI works without a network. If you change the location, the model stays in the old place.",
    "Datenbanken im Publish-Ordner verschlüsseln":
        "Encrypt databases in the publish folder",
    "Passwort":
        "Password",
    "Passwort für veröffentlichte Datenbanken":
        "Password for published databases",
    "Passwort verbergen":
        "Hide password",
    "Passwort zeigen":
        "Show password",
    "Erzeugen":
        "Generate",
    "Zufälliges, sehr starkes Passwort vorschlagen":
        "Suggest a random, very strong password",
    "Bereits Veröffentlichtes öffnet sich noch mit dem alten Passwort, bis neu veröffentlicht wird.":
        "Anything already published still opens with the old password until you publish again.",
    "Passwort ist im Schlüsselbund gespeichert":
        "The password is saved in the keychain",
    "Noch kein Passwort gespeichert – so lange wird nichts verschlüsselt veröffentlicht":
        "No password saved yet – until then nothing is published in encrypted form",
    "Verschlüsselung":
        "Encryption",
    "AES-256 mit Schlüssel aus dem Passwort; gilt mit starkem Passwort auch gegenüber Quantencomputern als sicher. Der Viewer fragt beim Öffnen danach. Bitte getrennt notieren: Ohne Passwort sind die Dateien nicht lesbar. Die Arbeits-Datenbank und Backups bleiben unverschlüsselt auf diesem Mac.":
        "AES-256 with a key derived from the password; with a strong password this is also considered safe against quantum computers. The viewer asks for it when opening. Please write it down separately: without the password the files cannot be read. The working database and backups stay unencrypted on this Mac.",
    "Adresse":
        "Address",
    "Benutzer":
        "User",
    "gespeichert – zum Ändern neu eingeben":
        "saved – type again to change",
    "Auf dem Server verschlüsseln (empfohlen)":
        "Encrypt on the server (recommended)",
    "Ohne Verschlüsselung kann jeder mit Zugriff auf den Server Texte und Vorschaubilder lesen":
        "Without encryption, anyone with access to the server can read texts and preview images",
    "Speichern und testen":
        "Save and Test",
    "Entfernen":
        "Remove",
    "WebDAV-Ziel und Passwort hier löschen; Dateien auf dem Server bleiben liegen":
        "Delete the WebDAV destination and password here; files on the server stay there",
    "WebDAV-Server":
        "WebDAV server",
    "Lädt die veröffentlichten Datenbanken zusätzlich hoch, nur über https. Ohne eingetragene Adresse lädt sti nichts hoch.":
        "Additionally uploads the published databases, only over https. Without an address, sti uploads nothing.",
    "Bitte das WebDAV-Passwort eingeben":
        "Please enter the WebDAV password",
    "Verbindung in Ordnung":
        "Connection OK",
    "Entfernt":
        "Removed",
    "Ordner":
        "Folder",
    "Schlüssel-ID":
        "Key ID",
    "Geheimer Schlüssel":
        "Secret key",
    "S3-Ziel und Schlüssel hier löschen; Dateien im Speicher bleiben liegen":
        "Delete the S3 destination and key here; files in the storage stay there",
    "Für die Webseite stv.html, die du lokal im Browser öffnest. Wird immer mit dem Passwort oben verschlüsselt; Vorschaubilder liegen in kleinen Paketen, daher werden nur neue hochgeladen. sti braucht einen Schlüssel mit Schreibrecht. Für die Webseite bitte einen zweiten anlegen, der nur lesen darf.":
        "For the web page stv.html that you open locally in your browser. Always encrypted with the password above; preview images are stored in small packs, so only new ones are uploaded. sti needs a key with write access. Please create a second, read-only key for the web page.",
    "Bitte den geheimen Schlüssel eingeben":
        "Please enter the secret key",
    "Schreiben, Auflisten und Löschen in Ordnung":
        "Writing, listing and deleting OK",
    "Verbindung in Ordnung. Es fehlt noch das Passwort unter „Verschlüsselung“":
        "Connection OK. The password under “Encryption” is still missing",
    "Byte-identische Dateien in den Quellordnern (Stand: letzter Lauf). Es wird nichts verändert.":
        "Byte-identical files in the source folders (as of the last run). Nothing is changed.",
    "{0} Dateien seither geändert oder verschwunden und nicht gewertet – bitte neu indizieren.":
        "{0} files have changed or disappeared since then and are not counted – please index again.",
    "{0} Dateien nicht prüfbar, z. B. {1}":
        "{0} files could not be checked, e.g. {1}",
    "Keine doppelten Dateien":
        "No duplicate files",
    "Suche doppelte Dateien …":
        "Searching for duplicate files …",
    "Gruppen: {0} · Überzählige Dateien: {1} · {2}":
        "Groups: {0} · Surplus files: {1} · {2}",
    "{0} identische Dateien · je {1}":
        "{0} identical files · {1} each",
    "Keine Fehler":
        "No errors",
    "Alle verarbeiteten Bilder sind fehlerfrei.":
        "All processed images are free of errors.",
    "Erneut versuchen":
        "Try Again",
    "Holt fehlgeschlagene und fehlende Ergebnisse nach":
        "Completes failed and missing results",
    "Datei":
        "File",
    "Stufe":
        "Step",
    "Arbeits-Datenbank (Snapshot)":
        "Working database (snapshot)",
    "Snapshot aktualisieren":
        "Refresh Snapshot",
    " · Rest ca. {0}":
        " · about {0} left",
    "{0}\nNeu: ":
        "{0}\nNew: ",
    "\nAktualisieren mit „sti-cli db upgrade“; vorher entsteht eine Sicherungskopie. Bis dahin bleibt die Datenbank unverändert.":
        "\nUpgrade with “sti-cli db upgrade”; a safety copy is created first. Until then the database stays unchanged.",
    "Hinweis: Der Auftrag vom {0} wurde unerwartet beendet. Bisherige Ergebnisse sind gespeichert, „sti-cli resume“ holt den Rest nach.\n":
        "Note: the job of {0} ended unexpectedly. The results so far are saved, “sti-cli resume” completes the rest.\n",
    "\nWird abgebrochen …\n":
        "\nCancelling …\n",
    "Eingabe abgebrochen":
        "Input cancelled",
    "Nicht vollständig veröffentlicht – {0}\n":
        "Not fully published – {0}\n",
    "--keep erwartet Zahl > 0":
        "--keep expects a number > 0",
    "--backup-smart erwartet on oder off":
        "--backup-smart expects on or off",
    "Hinweis: --backup-smart wirkt erst ab --keep {0} (eingestellt: {1})":
        "Note: --backup-smart only takes effect from --keep {0} (current setting: {1})",
    "--lang 1|2|3":
        "--lang 1|2|3",
    "{0} on|off":
        "{0} on|off",
    "Konfiguration gespeichert: {0}":
        "Settings saved: {0}",
    "Keine Quellordner konfiguriert (sti-cli init --source DIR)":
        "No source folders configured (sti-cli init --source DIR)",
    "--vlm-limit erwartet Zahl > 0":
        "--vlm-limit expects a number > 0",
    "Scan: gesehen {0}, neu {1}, neue Orte (umbenannt/verschoben/Kopie) {2}, unverändert {3}, verschwunden {4}, Platzhalter übersprungen {5}, Fehler {6}":
        "Scan: seen {0}, new {1}, new locations (renamed/moved/copied) {2}, unchanged {3}, gone {4}, placeholders skipped {5}, errors {6}",
    "Abgebrochen – bisherige Ergebnisse sind gespeichert, „sti-cli resume“ holt den Rest nach.":
        "Cancelled – the results so far are saved, “sti-cli resume” completes the rest.",
    "KI-Beschreibungen übersprungen: {0}\n":
        "AI descriptions skipped: {0}\n",
    "Fertig in {0}.":
        "Done in {0}.",
    "model [download [--dir ORDNER]]":
        "model [download [--dir FOLDER]]",
    "KI-Modell: {0}\nOrdner: {1}":
        "AI model: {0}\nFolder: {1}",
    "Eigenes Modell – sti lädt und prüft es nicht":
        "Custom model – sti does not download or verify it",
    "{0} {1} von {2} ({3} %)":
        "{0} {1} of {2} ({3} %)",
    "Abgebrochen – derselbe Befehl setzt fort":
        "Cancelled – run the same command again to continue",
    "Vollständig ({0})":
        "Complete ({0})",
    "Nicht vollständig: {0} von {1} vorhanden – „sti-cli model download“ lädt den Rest":
        "Incomplete: {0} of {1} present – “sti-cli model download” fetches the rest",
    "--lang de|en":
        "--lang de|en",
    "Bilddatei fehlt":
        "Image file missing",
    "Bild nicht lesbar: {0}":
        "Cannot read image: {0}",
    "nicht erkennbar":
        "not recognizable",
    "System: {0}":
        "System: {0}",
    "Domains: {0}\nE-Mail: {1}":
        "Domains: {0}\nEmail: {1}",
    "{0}@{1}, {2} ms\n":
        "{0}@{1}, {2} ms\n",
    "Arbeits-DB: {0}":
        "Working database: {0}",
    "Bilder: {0}  ·  aktuelle Dateiorte: {1}  ·  Orte gesamt (Historie): {2}":
        "Images: {0}  ·  current file locations: {1}  ·  locations in total (history): {2}",
    "Vorschauen: {0}":
        "Previews: {0}",
    "Letzter {0}-Upload: {1} – {2}":
        "Last {0} upload: {1} – {2}",
    "gescheitert: {0} (zuletzt erfolgreich: {1})":
        "failed: {0} (last successful: {1})",
    "nie":
        "never",
    ", Warnung: {0}":
        ", warning: {0}",
    "  {0} vollständig {1} von {2} · fehlt {3} · Fehler {4}":
        "  {0} complete {1} of {2} · missing {3} · errors {4}",
    " · davon nur in einer Sprache beschrieben: {0}":
        " · of these described in one language only: {0}",
    "Letzte Läufe:":
        "Recent runs:",
    "  {0} {1} gesehen {2} neu {3} verschoben {4} weg {5} Fehler {6}":
        "  {0} {1} seen {2} new {3} moved {4} gone {5} errors {6}",
    "--db gilt nur für einen Aufruf und ist mit „db move/use“ nicht kombinierbar":
        "--db applies to a single call only and cannot be combined with “db move/use”",
    "noch nicht angelegt":
        "not created yet",
    "Verschoben ({0}): {1} → {2}":
        "Moved ({0}): {1} → {2}",
    "Hinweis: alte Datei konnte nicht gelöscht werden: {0}":
        "Note: could not delete the old file: {0}",
    "Aktualisiert von Schema v{0} auf v{1}: {2}\nSicherungskopie des alten Stands: {3}":
        "Upgraded from schema v{0} to v{1}: {2}\nSafety copy of the old state: {3}",
    "Arbeits-Datenbank ist jetzt: {0}\nDie bisherige bleibt liegen: {1}":
        "The working database is now: {0}\nThe previous one stays where it is: {1}",
    "db | db move ZIEL | db use DATEI [--create] | db upgrade":
        "db | db move DESTINATION | db use FILE [--create] | db upgrade",
    "Kein Publish-Ordner und kein WebDAV- oder S3-Ziel angegeben/konfiguriert":
        "No publish folder and no WebDAV or S3 destination given/configured",
    "Zuerst sti-cli init --webdav https://… --webdav-user NAME":
        "First run sti-cli init --webdav https://… --webdav-user NAME",
    "Zuerst sti-cli init --s3 https://… --s3-bucket NAME --s3-key SCHLÜSSEL-ID":
        "First run sti-cli init --s3 https://… --s3-bucket NAME --s3-key KEY-ID",
    "password publish|webdav|s3 [--generate [--short]|--delete]":
        "password publish|webdav|s3 [--generate [--short]|--delete]",
    "Gelöscht: {0}":
        "Deleted: {0}",
    "--generate gilt nur für publish":
        "--generate only applies to publish",
    "Passwort ({0}): ":
        "Password ({0}): ",
    "Leeres Passwort":
        "Empty password",
    "Im Schlüsselbund gespeichert: {0}":
        "Saved in the keychain: {0}",
    "\nPasswort (für den Viewer notieren): {0}":
        "\nPassword (write it down for the viewer): {0}",
    "Kein WebDAV-Ziel konfiguriert":
        "No WebDAV destination configured",
    "Kein WebDAV-Passwort gesetzt (sti-cli password webdav)":
        "No WebDAV password set (sti-cli password webdav)",
    "Verbindung in Ordnung: {0}":
        "Connection OK: {0}",
    "Kein S3-Ziel konfiguriert":
        "No S3 destination configured",
    "Kein geheimer S3-Schlüssel gesetzt (sti-cli password s3)":
        "No S3 secret key set (sti-cli password s3)",
    "In Ordnung: Bucket {0}, Schreiben, Auflisten und Löschen":
        "OK: bucket {0}, writing, listing and deleting",
    "decrypt DATEI ZIEL":
        "decrypt FILE DESTINATION",
    "Ziel existiert bereits: {0}":
        "Destination already exists: {0}",
    "Passwort: ":
        "Password: ",
    "Entschlüsselt: {0}":
        "Decrypted: {0}",
    "Kein Backup-Ordner angegeben/konfiguriert":
        "No backup folder given/configured",
    "{0} × {1}  SHA-256 {2}…":
        "{0} × {1}  SHA-256 {2}…",
    "{0} Gruppen, {1} überzählige Dateien ({2})":
        "{0} groups, {1} surplus files ({2})",
    "{0} Dateien seit dem letzten Lauf geändert oder verschwunden und nicht gewertet – bitte neu indizieren":
        "{0} files have changed or disappeared since the last run and are not counted – please index again",
    "OK – keine Probleme gefunden.":
        "OK – no problems found.",
    "PROBLEM: {0}":
        "PROBLEM: {0}",
    "Suchtext fehlt":
        "Search text missing",
    "{0} Treffer":
        "{0} results",
    "reset-stage ocr|labels|os|vlm":
        "reset-stage ocr|labels|os|vlm",
    "{0} Bilder neu eingeplant für {1}":
        "{0} images scheduled again for {1}",
    "Unbekannter Befehl: {0}\n\n{1}":
        "Unknown command: {0}\n\n{1}",
    "Fehler: {0}\n":
        "Error: {0}\n",
    "Kein WebDAV-Passwort gespeichert – bitte neu verbinden":
        "No WebDAV password saved – please connect again",
    "Auf dem Server liegt eine neue Fassung der Datenbank.":
        "There is a new version of the database on the server.",
    "Jetzt anzeigen":
        "Show Now",
    "Suche und Filter bleiben erhalten":
        "Search and filters are kept",
    "WebDAV wird geprüft …":
        "Checking WebDAV …",
    "Lade Datenbank: {0} von {1}":
        "Downloading database: {0} of {1}",
    "WebDAV: aktuell, geprüft um {0}":
        "WebDAV: up to date, checked at {0}",
    " – angezeigt wird die zuletzt geladene Fassung":
        " – showing the last downloaded version",
    "Anmeldung prüfen …":
        "Check Login …",
    "Jetzt auf dem Server nachsehen":
        "Check the server now",
    "Fassung":
        "Version",
    "Voll (große Vorschauen)":
        "Full (large previews)",
    "Kompakt (weniger Daten)":
        "Compact (less data)",
    "Datenbank vom WebDAV-Server":
        "Database from the WebDAV server",
    "Dieselbe Adresse wie in sti. Das Passwort kommt in den Schlüsselbund. stv liest nur und behält eine lokale Kopie, damit die Suche auch ohne Netz geht. Ist die Datenbank verschlüsselt, fragt stv danach nach deren Passwort.":
        "The same address as in sti. The password goes into the keychain. stv only reads and keeps a local copy, so searching also works offline. If the database is encrypted, stv then asks for its password.",
    "Trennen":
        "Disconnect",
    "Zugang, gespeicherte Passwörter und lokale Kopie auf diesem Mac entfernen; der Server bleibt unverändert":
        "Remove access, saved passwords and the local copy from this Mac; the server stays unchanged",
    "screentool-Datenbank öffnen":
        "Open screentool database",
    "Öffnen":
        "Open",
    "Datenbank öffnen (⌘O)":
        "Open database (⌘O)",
    "Mit WebDAV-Server verbinden (⇧⌘K)":
        "Connect to WebDAV server (⇧⌘K)",
    "Neu laden":
        "Reload",
    "Datenbank neu einlesen (⌘R)":
        "Read the database again (⌘R)",
    "Datenbank öffnen …":
        "Open Database …",
    "WebDAV-Verbindung …":
        "WebDAV Connection …",
    "KI-Beschreibung":
        "AI description",
    "KI-Modell":
        "AI model",
    "S3-Speicher":
        "S3 storage",
    "Erste Fassung":
        "First version",
    "Domains, E-Mail-Adressen und Betriebssystem je Bild. Das Betriebssystem ermittelt sti beim nächsten Lauf.":
        "Domains, email addresses and operating system for each image. sti detects the operating system in the next run.",
    "Vorschaupakete für die Veröffentlichung auf S3":
        "Preview packs for publishing to S3",
    "Keine screentool-Datenbank":
        "Not a screentool database",
    "Keine screentool-Datenbank (format={0})":
        "Not a screentool database (format={0})",
    "Die Datenbank nennt keine gültige Schema-Version":
        "The database has no valid schema version",
    "Datenbank-Schema v{0} ist neuer als diese App (v{1}). Bitte screentool aktualisieren":
        "Database schema v{0} is newer than this app (v{1}). Please update screentool",
    "Tabelle {0} hätte Einträge verloren ({1} → {2})":
        "Table {0} would have lost entries ({1} → {2})",
    "Verweise zwischen Tabellen passen nicht mehr":
        "References between tables no longer match",
    "screentool auf GitHub":
        "screentool on GitHub",
    "Anleitung":
        "User Guide",
    "Anleitung nicht gefunden":
        "User guide not found",
    "wie das System":
        "same as system",
    "Der Zugang für KI-Programme ist ausgeschaltet. Einschalten in sti unter „Quellen & Einstellungen“ oder mit „sti-cli init --mcp on“.":
        "Access for AI programs is turned off. Turn it on in sti under “Sources & Settings” or with “sti-cli init --mcp on”.",
    "Der Ordner liegt in keinem Quellordner: {0}":
        "The folder is not inside a source folder: {0}",
    "Der Suchtext ist zu lang (höchstens {0} Zeichen)":
        "The search text is too long (at most {0} characters)",
    "limit muss zwischen 1 und {0} liegen, offset darf nicht negativ sein":
        "limit must be between 1 and {0}, offset must not be negative",
    "Unbekannte Kategorie: {0}":
        "Unknown category: {0}",
    "Ungültiges Datum: {0} (erwartet JJJJ-MM-TT, JJJJ-MM oder JJJJ)":
        "Invalid date: {0} (expected YYYY-MM-DD, YYYY-MM or YYYY)",
    "Kein Screenshot mit der Nummer {0}":
        "No screenshot with number {0}",
    "text_offset darf nicht negativ sein":
        "text_offset must not be negative",
    "Bilder sind für KI-Programme nicht freigegeben":
        "Images are not shared with AI programs",
    "Zu diesem Screenshot gibt es kein Vorschaubild":
        "There is no preview image for this screenshot",
    "Claude Code (im Terminal eingeben):":
        "Claude Code (enter in the terminal):",
    "Claude Desktop und andere (in die Konfigurationsdatei des Programms einfügen):":
        "Claude Desktop and others (add to the program's configuration file):",
    "Hinweis: Der Zugang ist noch ausgeschaltet. Einschalten: sti-cli init --mcp on":
        "Note: Access is still turned off. To turn it on: sti-cli init --mcp on",
    "KI-Programme dürfen in den Screenshots suchen":
        "AI programs may search the screenshots",
    "Zugang für KI-Programme einschalten?":
        "Turn on access for AI programs?",
    "Einschalten":
        "Turn On",
    "Was ein KI-Programm hier liest, schickt es meist an seinen Anbieter, auch private Texte und Bilder. Nur mit einem lokalen KI-Modell bleibt alles auf dem Mac. Du kannst einzelne Inhalte sperren und den Zugang jederzeit ausschalten.":
        "Whatever an AI program reads here, it usually sends to its provider, including private text and images. Only with a local AI model does everything stay on the Mac. You can withhold individual items and turn off access at any time.",
    "Erkannten Text freigeben":
        "Share recognized text",
    "Bilder freigeben":
        "Share images",
    "Dateipfade freigeben":
        "Share file paths",
    "Ordner wieder freigeben":
        "Share this folder again",
    "Ordner sperren …":
        "Block Folder …",
    "Kategorien sperren":
        "Block Categories",
    "Gesperrte Kategorien: {0}":
        "Blocked categories: {0}",
    "Einrichtung kopieren":
        "Copy Setup",
    "Befehl für Claude Code":
        "Command for Claude Code",
    "Eintrag für Claude Desktop und andere":
        "Entry for Claude Desktop and others",
    "KI-Programme (MCP)":
        "AI programs (MCP)",
    "KI-Programme wie Claude können damit Fragen zu deinen Screenshots beantworten. Sie lesen nur und ändern nichts. Kategorien vergibt die KI und irrt sich manchmal; verlässlich gesperrt sind nur Ordner.":
        "This lets AI programs such as Claude answer questions about your screenshots. They only read and change nothing. Categories are assigned by the AI, which is sometimes wrong; only folders are blocked reliably.",
    "Bitte sti zuerst in den Ordner „Programme“ ziehen und von dort öffnen.":
        "Please drag sti to the Applications folder first and open it from there.",
    "Kopiert. Wie es weitergeht, steht in der Anleitung.":
        "Copied. The user guide explains the next steps.",
    "Bitte eine Frage eingeben.":
        "Please enter a question.",
    "Die Frage ist zu lang (höchstens {0} Zeichen).":
        "The question is too long (at most {0} characters).",
    "Dazu steht nichts Eindeutiges in deinen Screenshots.":
        "Your screenshots do not contain a clear answer.",
    "Achtung: Die Zahlen stehen so nicht im Bild. Bitte dort nachsehen.":
        "Caution: the image does not show the numbers in this form. Please check the image.",
    "Weitere Treffer":
        "More results",
    "KI-Abfragen":
        "AI Queries",
    "Frage zu deinen Screenshots":
        "Question about your screenshots",
    "Zum Beispiel: Wann ist mein Termin beim Zahnarzt?":
        "For example: When is my dentist appointment?",
    "Fragen":
        "Ask",
    "Frage und Bilder bleiben auf diesem Mac. Die KI kann sich irren, vergleiche die Antwort mit dem Bild.":
        "Your question and images stay on this Mac. The AI can make mistakes, so compare the answer with the image.",
    "Das KI-Modell fehlt noch":
        "The AI model is not installed yet",
    "KI-Abfragen brauchen dasselbe Modell wie die Bildbeschreibungen. Du lädst es einmal in den Einstellungen.":
        "AI queries need the same model as the image descriptions. You download it once in the settings.",
    "Zu den Einstellungen":
        "Go to Settings",
    "Das hat nicht geklappt":
        "That did not work",
    "Stelle eine Frage":
        "Ask a question",
    "Gut geht: etwas finden und kurze Auskünfte aus einem Bild. Nicht geeignet sind Summen, Vergleiche und Zusammenfassungen vieler Bilder.":
        "This works well for finding something and for short facts from one image. It is not suitable for totals, comparisons or summaries of many images.",
    "Beleg":
        "Source",
    "Dazu gibt es keinen passenden Screenshot.":
        "There is no matching screenshot.",
    "Vielleicht hilft eines dieser Bilder":
        "One of these images may help",
    "Die KI hat keine brauchbare Antwort geliefert. Bitte stelle die Frage anders.":
        "The AI did not return a usable answer. Please rephrase the question.",
    "„{0}“":
        "“{0}”",
    "Achtung: Das Bild zeigt vielleicht nur etwas Ähnliches. Bitte prüfe, ob es zu deiner Frage passt.":
        "Caution: the image may only show something similar. Please check that it matches your question.",
    "KI-Modell bereitstellen":
        "Get the AI model ready",
    "Frage lesen und Suchbegriffe bilden":
        "Read the question and choose search terms",
    "Suche nach: {0}":
        "Search for: {0}",
    "Suche nach: {0} (Zeitraum {1} bis {2})":
        "Search for: {0} (period {1} to {2})",
    "Im Bild steht kein Datum. Der Screenshot ist vom {0}.":
        "There is no date in the image. The screenshot was taken on {0}.",
    "Noch kein passendes Bild gefunden. sti sucht jetzt gründlicher.":
        "No matching image found yet. sti is now searching more thoroughly.",
    "In diesen Bildern steht keine belegte Antwort. sti sucht jetzt gründlicher.":
        "These images contain no proven answer. sti is now searching more thoroughly.",
    "Die Antwort ist noch unsicher. sti sucht jetzt gründlicher.":
        "The answer is still uncertain. sti is now searching more thoroughly.",
    "Beschreibungen von {0} weiteren Bildern überfliegen und die aussichtsreichen auswählen":
        "Skim the descriptions of {0} more images and pick the promising ones",
    "Dieses Bild noch einmal ganz lesen: {0}":
        "Read this image again in full: {0}",
    "Auch ähnliche Wörter und Oberbegriffe zählen. Ein Zeitraum gibt nur Vorrang, denn beim Jahr irrt man sich leicht.":
        "Similar words and broader terms count too. A period only gives priority, because it is easy to get the year wrong.",
    "Die Antwort muss wörtlich in einem dieser Bilder stehen.":
        "The answer must appear word for word in one of these images.",
    "Es passt zur Frage, aber im gelesenen Ausschnitt fehlte die Antwort.":
        "It fits the question, but the part read so far did not contain the answer.",
    "Dafür sucht sti mit weiteren Wörtern und prüft mehr Bilder. Das dauert etwas länger.":
        "For this, sti searches with more words and checks more images. This takes a little longer.",
    "Erst nur kurz ansehen, dann die besten genau lesen: So bleibt keine Zeit an unpassenden Bildern hängen.":
        "A quick look first, then a close read of the best ones: that way no time is lost on unsuitable images.",
    "Steht das wirklich so im Bild?":
        "Does the image really say this?",
    "Etwas nur Ähnliches soll nicht als Antwort gelten.":
        "Something merely similar should not count as an answer.",
    "Das genügt mir":
        "That Is Enough",
    "Beendet die gründliche Suche und behält, was unten steht.":
        "Ends the thorough search and keeps what is shown below.",
    "Die KI sucht noch nach weiteren passenden Funden …":
        "The AI is still looking for further matches …",
    "Bisher gefunden":
        "Found so far",
    "Noch kein passendes Bild.":
        "No matching image yet.",
    "Noch keine belegte Antwort. Vielleicht ist das Bild schon dabei:":
        "No proven answer yet. Perhaps the image is already here:",
    "Auch möglich":
        "Also possible",
    "Das ist der Tag der Aufnahme. Das Ereignis selbst kann an einem anderen Tag gewesen sein.":
        "This is the day the screenshot was taken. The event itself may have been on another day.",
    "Der Screenshot stammt nicht aus dem Zeitraum in deiner Frage.":
        "The screenshot is not from the period in your question.",
    "Text der besten Treffer lesen: {0}":
        "Read the text of the best results: {0}",
    "Mögliche Stelle prüfen: „{0}“":
        "Check a possible passage: “{0}”",
    "Vergleichen, ob Bild und Frage dieselbe Sache meinen":
        "Compare whether image and question are about the same thing",
    "Das dauert länger, weil gerade Bilder verarbeitet werden.":
        "This takes longer because images are being processed.",
    "Die erste Frage dauert etwas länger.":
        "The first question takes a little longer.",
    "Die KI begründet noch die Auswahl der Bilder …":
        "The AI is still explaining the choice of images …",
    "Die Sätze mit dem Funkeln hat die KI im Nachhinein geschrieben. Sie können falsch sein.":
        "The AI wrote the sentences marked with sparkles afterwards. They may be wrong.",
    "So hat sti gesucht":
        "How sti searched",
    "Die Originaldatei liegt nicht mehr am gespeicherten Ort.":
        "The original file is no longer in the stored location.",
    "Details zeigen":
        "Show Details",
    "Gefundene Suchwörter: {0}":
        "Search words found: {0}",
    "Warum dieses Bild":
        "Why this image",
    "Vorheriges Bild (←)":
        "Previous image (←)",
    "Nächstes Bild (→)":
        "Next image (→)",
    "Schließen (Esc)":
        "Close (Esc)",
    "Verkleinern":
        "Zoom out",
    "Vergrößern":
        "Zoom in",
    "Einpassen":
        "Fit",
    "Keine Vorschau gespeichert":
        "No preview stored",
    "Dieses Bild ist nicht mehr in der Datenbank.":
        "This image is no longer in the database.",
    "Beschreibung":
        "Description",
    "Noch keine KI-Beschreibung.":
        "No AI description yet.",
    "Kategorie: {0} · Modell {1}":
        "Category: {0} · Model {1}",
    "Tags":
        "Tags",
    "Aufnahme":
        "Captured",
    "Pfad":
        "Path",
    "– nicht mehr vorhanden":
        "– no longer present",
    "Original öffnen":
        "Open original",
    "Größe":
        "Size",
    "Indiziert":
        "Indexed",
    "unbekannt":
        "unknown",
    "Erkannt":
        "Detected",
    "System":
        "System",
    "(aus Dateiname/Metadaten)":
        "(from file name/metadata)",
    "Domains":
        "Domains",
    "E-Mail":
        "Email",
    "Text (OCR)":
        "Text (OCR)",
    "kein Text erkannt":
        "no text detected",
    " · Ø Konfidenz {0} %":
        " · average confidence {0} %",
    "Dateihistorie ({0})":
        "File history ({0})",
    "(weg seit {0})":
        "(gone since {0})",
    "Bild-Labels (Apple Vision)":
        "Image labels (Apple Vision)",
    "Metadaten ({0})":
        "Metadata ({0})",
    "Verarbeitungsstatus":
        "Processing status",
    "1 Problem durch Nutzer geprüft und akzeptiert":
        "1 problem reviewed and accepted by the user",
    "{0} Probleme durch Nutzer geprüft und akzeptiert":
        "{0} problems reviewed and accepted by the user",
    "Anzeigen":
        "Show",
    "Liste der akzeptierten Probleme öffnen":
        "Open the list of accepted problems",
    "Offen ({0})":
        "Open ({0})",
    "Akzeptiert ({0})":
        "Accepted ({0})",
    "Auswahl wieder öffnen":
        "Reopen Selected",
    "Führt die markierten Einträge wieder als offene Fehler":
        "Lists the selected entries as open errors again",
    "Alle wieder öffnen":
        "Reopen All",
    "Auswahl akzeptieren":
        "Accept Selected",
    "Mehrere Zeilen markierst du mit gedrückter ⌘- oder Umschalttaste":
        "Hold down ⌘ or Shift to select several rows",
    "Alle akzeptieren":
        "Accept All",
    "Diese Probleme hast du geprüft und akzeptiert. sti versucht sie nicht erneut und zählt sie nicht mehr als fehlend.":
        "You have reviewed and accepted these problems. sti does not try them again and no longer counts them as missing.",
    "Bleibt ein Fehler dauerhaft, etwa bei winzigen Bildern, kannst du ihn akzeptieren. Das lässt sich jederzeit rückgängig machen.":
        "If an error is permanent, for example with tiny images, you can accept it. You can undo this at any time.",
    "Nichts akzeptiert":
        "Nothing accepted",
    "Es gibt nur noch Probleme, die du akzeptiert hast.":
        "Only problems that you have accepted are left.",
    " · akzeptierte Probleme: {0}":
        " · accepted problems: {0}",
    "Duplikate & Gelöschtes":
        "Duplicates & Deleted",
    "Gelöscht":
        "Deleted",
    "Gelöscht ({0})":
        "Deleted ({0})",
    "Suche gelöschte Screenshots …":
        "Looking for deleted screenshots …",
    "Screenshots ohne Datei: {0}":
        "Screenshots without a file: {0}",
    "Diese Bilder liegen in keinem Quellordner mehr (Stand: letzter Lauf). In der Datenbank sind sie noch und bleiben durchsuchbar, bis du sie hier löschst.":
        "These images are no longer in any source folder (as of the last run). They are still in the database and stay searchable until you delete them here.",
    "{0} weitere nicht aufgeführt, weil dort wieder eine Datei liegt – bitte neu indizieren.":
        "{0} more not listed because there is a file in that place again – please index again.",
    "{0} weitere nicht prüfbar und deshalb nicht aufgeführt.":
        "{0} more could not be checked and are therefore not listed.",
    "Löschen geht erst, wenn der laufende Vorgang fertig ist.":
        "You can delete once the current task has finished.",
    "Auswahl löschen …":
        "Delete Selected …",
    "Alle löschen …":
        "Delete All …",
    "Nichts Gelöschtes":
        "Nothing deleted",
    "Zu jedem Screenshot in der Datenbank gibt es noch eine Datei.":
        "Every screenshot in the database still has a file.",
    "Vorschau":
        "Preview",
    "Verschwunden seit":
        "Missing since",
    "Diesen Eintrag endgültig löschen?":
        "Permanently delete this entry?",
    "{0} Einträge endgültig löschen?":
        "Permanently delete {0} entries?",
    "Endgültig löschen":
        "Delete Permanently",
    "Erkannter Text, Beschreibungen und Vorschaubilder werden aus der Datenbank entfernt. Die Originaldatei fehlt bereits, das lässt sich also nicht rückgängig machen.\n\nVorhandene Backups behalten die Daten. Veröffentlichte Kopien ändern sich erst beim nächsten Veröffentlichen.":
        "Recognized text, descriptions and preview images are removed from the database. The original file is already missing, so this cannot be undone.\n\nExisting backups keep the data. Published copies only change the next time you publish.",
    "Eintrag löschen …":
        "Delete Entry …",
    "Suche nach gelöschten Screenshots fehlgeschlagen: {0}":
        "Looking for deleted screenshots failed: {0}",
    "{0} Einträge wurden nicht gelöscht, weil ihre Datei wieder da ist oder sich nicht prüfen ließ.":
        "{0} entries were not deleted because their file is back or could not be checked.",
    "Löschen fehlgeschlagen: {0}":
        "Deleting failed: {0}",
    "Gelöschte Screenshots: {0} Einträge aus der Datenbank entfernt":
        "Deleted screenshots: {0} entries removed from the database",

    // Mehrere Macs (ADR 0012)
    "Entweder --join oder --replace":
        "Either --join or --replace",
    "Gemeinsam veröffentlichen: sti-cli publish --join (eigener Bereich, stv durchsucht alle Macs zusammen). Die andere Datenbank ersetzen: sti-cli publish --replace\n":
        "Publish together: sti-cli publish --join (separate area, stv searches all Macs together). Replace the other database: sti-cli publish --replace\n",
    "Hier liegt schon die Datenbank eines anderen Macs. Es wurde nichts überschrieben. Bitte in sti unter „Übersicht“ entscheiden, wie veröffentlicht werden soll.":
        "Another Mac's database is already here. Nothing was overwritten. Please decide in sti under “Overview” how to publish.",
    "Die Liste der Macs ist nicht lesbar": "The list of Macs is not readable",
    "Weitere Macs konnten nicht geprüft werden: {0}": "Other Macs could not be checked: {0}",
    "Ein weiterer Mac hat hier keine Datenbank. Vielleicht ist sie noch nicht aus der Cloud geladen.": "Another Mac has no database here. It may not have been downloaded from the cloud yet.",
    "Ein weiterer Mac fehlt in der Suche oder ist nicht aktuell: {0}": "Another Mac is missing from the search or not up to date: {0}",
    "Ein Mac steht nicht mehr in der Liste der Macs. Angezeigt wird seine letzte geladene Fassung.": "A Mac is no longer in the list of Macs. Showing the last version of it that was loaded.",
    "Hier sind schon {0} Macs eingetragen, mehr sind nicht vorgesehen.":
        "{0} Macs are already registered here, which is the maximum.",
    "Mehrere Macs veröffentlichen gerade gleichzeitig. Bitte später erneut versuchen.":
        "Several Macs are publishing at the same time. Please try again later.",
    "WebDAV: „{0}“ ist unerwartet groß":
        "WebDAV: “{0}” is unexpectedly large",
    "„{0}“ am Ziel ist nicht lesbar. Zur Sicherheit wurde nichts verändert.":
        "“{0}” at the destination cannot be read. Nothing was changed, to be safe.",
    "„{0}“ am Ziel stammt aus einer neueren sti-Version. Bitte sti aktualisieren.":
        "“{0}” at the destination comes from a newer version of sti. Please update sti.",
    "„{0}“ ist noch nicht aus der Cloud geladen. Bitte später erneut versuchen.":
        "“{0}” has not been downloaded from the cloud yet. Please try again later.",
    "„{0}“ ließ sich am Ziel nicht speichern":
        "“{0}” could not be saved at the destination",
    "Ein anderer Mac veröffentlicht schon hierhin: {0}":
        "Another Mac already publishes here: {0}",
    "Es wurde nichts überschrieben. Beim gemeinsamen Veröffentlichen bekommt dieser Mac am Ziel einen eigenen Bereich, und stv durchsucht alle Macs zusammen. Verwende dafür auf allen Macs dasselbe Verschlüsselungs-Passwort.":
        "Nothing was overwritten. When publishing together, this Mac gets its own area at the destination, and stv searches all Macs together. Use the same encryption password on all Macs.",
    "Gemeinsam veröffentlichen":
        "Publish Together",
    "Ersetzen …":
        "Replace …",
    "Ersetzen":
        "Replace",
    "Datenbank des anderen Macs ersetzen?":
        "Replace the other Mac's database?",
    "Betroffen: {0}. Die Datenbank des anderen Macs wird dort durch die dieses Macs ersetzt. Sinnvoll ist das, wenn der andere Mac nicht mehr benutzt wird. Seine Screenshots und seine eigene Datenbank bleiben unberührt.":
        "Affected: {0}. The other Mac's database is replaced there by this Mac's. This makes sense if the other Mac is no longer used. Its screenshots and its own database are not touched.",
    "Unbekannter Suchbereich „{0}“ (möglich: {1})":
        "Unknown search area “{0}” (possible: {1})",
    "Mindestens ein Suchbereich muss übrig bleiben.":
        "At least one search area must remain.",
    "Name dieses Macs":
        "Name of this Mac",
    "Steht in stv bei jedem Screenshot, wenn mehrere Macs gemeinsam veröffentlichen.":
        "Shown in stv next to every screenshot when several Macs publish together.",
]

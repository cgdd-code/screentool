# Technical reference

[Deutsche Fassung](referenz.md) · [Back to the README](../README.md) · For users: [User guide](guide.md)

sti stands for screentool-indexer (Mac), stv for screentool-viewer. The documents linked under `adr/` and the database description are in German.

## Quick start (sti-cli)

Requirements: Apple silicon, Xcode 27 and, once, `xcodebuild -downloadComponent MetalToolchain`.

```sh
swift build -c release
.build/release/sti-cli model download   # download the AI model once, about 3.1 GB (--dir FOLDER for another location; also possible in sti)
.build/release/sti-cli init --source ~/Screenshots --publish ~/Sync/screentool --backup ~/Backups/screentool --keep 10
.build/release/sti-cli index        # scan, OCR, AI description, publish, backup (with progress and time left)
.build/release/sti-cli resume       # complete missing or failed OCR and AI results without scanning again
.build/release/sti-cli duplicates   # list byte-identical files (changes nothing; in sti under “Duplicates & Deleted”)
.build/release/sti-cli status
.build/release/sti-cli search invoice 2024
.build/release/sti-cli search --without name macbook   # leave out file names and folders (also: text, description, tags, category)
.build/release/sti-cli describe image.png   # describe one image as a test (without a database)
```

From the recognized text, sti stores visible domains (`fqdns`) and email addresses (`emails`); from the image it stores the operating
system (`os`, using the AI model). If you add a second description language later, `resume` only adds that one; existing texts stay unchanged.

AI descriptions take about 10 s per image and language (M4 Pro, VM) and about 5 GB of RAM; `index --no-vlm` leaves them out.
For 10,000 screenshots that is a good 27 hours: `index --vlm-limit 2500` splits the work into several runs and publishes the current state
after each one. You can cancel at any time (Ctrl-C, “Cancel” in sti, or quitting the app): finished results are kept, and the next run or
`resume` continues. While sti is working, it prevents sleep. After a crash or power failure, sti resumes the run by itself if the schedule is on.

### Publishing encrypted copies and WebDAV
In sti under “Sources & Settings” or on the command line. The viewer asks for the password when you open a `*.sqlite.enc` file.

```sh
.build/release/sti-cli password publish --generate            # create a password and store it in the keychain (shorter: --short; or without --generate to type one)
.build/release/sti-cli init --publish-encrypt on              # encrypt the publish folder
.build/release/sti-cli init --webdav https://server/folder --webdav-user NAME   # encryption is on by default here
.build/release/sti-cli password webdav && .build/release/sti-cli webdav-test
.build/release/sti-cli decrypt screentool.sqlite.enc plain.sqlite
```

AES-256-GCM with scrypt; details and limits are in `adr/0004-verschluesselte-snapshots-und-webdav.md`. Only published files are encrypted,
not the working database or the backups. Older unencrypted copies may survive in the version history of a sync service.

### Searching in the browser via S3 storage
sti uploads encrypted data to S3-compatible storage, and `stv.html` reads from there, as a file opened locally and without an app.
Setup, using Tigris as an example (<https://www.tigrisdata.com>):

1. Create a private bucket, located in Europe.
2. Key 1 for sti: “ReadWrite” for this bucket only.
3. Key 2 for the web page: “ReadOnly” for this bucket only. Then turn off “Default allowed operations” in the key details, otherwise this
   key, too, may create buckets and keys.
4. CORS of the bucket: Origins `*`, Methods `GET` and `HEAD`, Headers `*`, Expose Headers `ETag`. `*` is necessary because a local file has no
   origin of its own; the key protects access. If you only use the project website, you can enter `https://cgdd-code.github.io` instead.
5. In sti under “Sources & Settings → S3 storage”, enter the address `https://t3.storage.dev`, the bucket and key 1, plus a password under “Encryption”.
6. Open `stv.html` on the other device, click “Connect to S3 storage …”, enter key 2, then the database password.

Other providers: use the region your provider names instead of `auto`. If the bucket is in the path instead of the host name, enter the address as `https://server/bucket`.

```sh
.build/release/sti-cli init --s3 https://t3.storage.dev --s3-bucket NAME --s3-key KEY-ID
.build/release/sti-cli password s3 && .build/release/sti-cli s3-test
```

### Several Macs at the same destination
The first Mac publishes as always. Every further one gets `macs/<ID>/` with the same layout; `macs.json` in the main folder lists all IDs. As long as a Mac is not
registered and the destination belongs to another one, sti writes nothing there, and `sti-cli publish` exits with code 4.

```sh
.build/release/sti-cli init --mac-name "Office"   # name shown in stv (default: computer name)
.build/release/sti-cli publish --join             # own area next to the other Mac
.build/release/sti-cli publish --replace          # take over the main area, the other Mac's database is replaced
```

To remove a retired Mac, delete its folder under `macs/` and take its ID out of `macs.json`, then disconnect in stv or use “Delete remembered data” and connect again.
On each Mac, `sti-cli config` shows its ID (`macID`). stv keeps all databases in memory. Above 1 GB in total, stv.app and stv.exe load the compact version from further Macs.
Details: `adr/0012-mehrere-macs.md` (in German).

### Location of the working database
The default is `~/Library/Application Support/screentool/work.sqlite`. In sti under “Sources & Settings → Working database” you can move it,
switch to another one or create a new one, or use the command line (quit sti first):

```sh
.build/release/sti-cli db                          # show the current location
.build/release/sti-cli db move /Volumes/SSD/sti    # move (folder or file)
.build/release/sti-cli db use other.sqlite         # use an existing database, e.g. an unpacked backup
```

When moving, the copy is checked and the settings are saved first; only then is the original deleted. Existing files are never overwritten.
Network drives and sync, source and publish folders are not allowed.

### Database after an update
If an update brings a new database format, sti asks at startup whether to upgrade the existing database. It first places a safety copy next to it
(`…-vor-upgrade-vN-….sqlite`); if something fails, the database stays unchanged. On the command line: `sti-cli db upgrade`.
The viewer opens older databases directly without changing them. Procedure for developers: `adr/0007-datenbank-upgrade.md`.

### Backups
After every run, sti creates a compressed backup of the working database and keeps at most as many as you set.
With “Smart” (`init --backup-smart on`) it spreads them over time:

| Number set | What “Smart” keeps |
|---|---|
| 1 or 2 | same as without: the latest |
| 3 to 10 | the latest per day |
| 11 or more | one for each of the last 7 days, before that the latest per week |

sti deletes surplus backups after the next one. To keep a state permanently, rename the file: sti does not touch other names.
If several Macs share the backup folder, each one only tidies up its own (ID in the file name).

### Schedule and background
In sti under “Sources & Settings → Schedule & background”: index and publish automatically, keep running in the menu bar, start at login.
Automatic runs only upload if something has changed.

### AI queries
`sti-cli ask When is my dentist appointment?` answers short questions with the local model ([ADR 0011](adr/0011-ki-abfragen.md), in German); `--json` takes several questions
in quotation marks and prints one result per line, `--reasons` adds a reason for each match, `--quick` skips the thorough search that otherwise follows when there is no certain answer.
The JSON also contains `alternatives` (further proven matches), `captured` (date the screenshot was taken, not shown in the image) and `outside` (image outside the period named). In sti this is the “AI Queries” area. Needs the AI model and about 4 GB of memory.

### Access for AI programs (MCP)
`sti-cli mcp` is a read-only [MCP](https://modelcontextprotocol.io) server via stdio ([ADR 0010](adr/0010-mcp-zugang.md), in German). The AI program starts it itself;
sti does not have to be running, and no port is opened.

```sh
sti-cli init --mcp on                          # turn on access (off by default)
sti-cli mcp --setup                            # print the details for Claude Code, Claude Desktop and others
sti-cli init --mcp-images off --mcp-paths off  # withhold individual items; likewise --mcp-text
sti-cli init --mcp-exclude ~/Screenshots/Private --mcp-exclude-category chat   # “none” removes the exclusion
```

The app contains the same server: `sti.app/Contents/MacOS/sti mcp`. Its switches and setup are under “Sources & Settings → AI programs (MCP)”.

| Tool | Returns |
|---|---|
| `search_screenshots` | results for keywords (any of them, best match first), period, category, tag |
| `get_screenshot` | recognized text, description and locations of one image |
| `get_screenshot_image` | the stored preview, never the original file |
| `list_categories_and_tags` | number, period, categories, most frequent tags |

Changes apply from the next call. Whatever the AI program reads, it usually sends to its provider; only with a local model does everything stay on the Mac.
Categories are assigned by the AI, so excluding them is not a safe protection. Excluding folders is reliable.

## Viewer for macOS (stv.app)
Opens a file or connects via “WebDAV” in the toolbar to the folder sti publishes to. Access details are stored in the keychain, the copy of the
database under `~/Library/Application Support/screentool-viewer`. “Open original” and “Show in Finder” look for the image file on this device; if it is
somewhere else, “Original files …” assigns the folder once. Details: `adr/0005-stv-webdav-und-originaldateien.md`. The browser version (`stv.html`)
has neither; it uses S3 instead, see above.

## Viewer for Windows
Does the same as stv.app: file, WebDAV, S3, original files. Passwords are stored in the Windows Credential Manager, everything else under
`%LOCALAPPDATA%\screentool-viewer`. Needed at runtime: .NET 10 Desktop Runtime (x64) and WebView2 Runtime (included in Windows 11).

```sh
scripts/make-win.sh                     # builds dist/windows/stv-X.Y.Z-windows-x64.zip, also on a Mac (.NET SDK 10)
dotnet run --project windows/stv-test   # self-test for WebDAV and original files, also on a Mac
```
The workflow “Windows” (`.github/workflows/windows.yml`, started by hand) operates the finished program on a Windows machine provided by GitHub.

## Web app for phones and tablets
Besides `dist/stv.html`, `web/build.sh` creates the folder `dist/webapp` (page, manifest, service worker, icons). It runs on any web space with `https://`,
also in a subfolder; upload all files together. `sw.js` verifies checksums when installing, so do not change single files and do not let the server rewrite
them. Whoever controls the web space can change the program: only use one you trust. Moving to another address means connecting again and setting up Face ID
again. CORS of the bucket: `*` or the address of the web space. Unlocking with a passkey (WebAuthn “prf”): ADR 0009.

## Versions and packages
The version is in `Sources/STIndexer/Indexer.swift` (`appVersion`) and `windows/stv-win/stv-win.csproj`, the changes are in `CHANGELOG.md`.
`scripts/release.sh` builds and checks the packages under `dist/release/`; `scripts/release.sh --publish` also creates the tag and the GitHub release.
Finished packages: `screentool-X.Y.Z-macos-arm64.dmg` (sti, stv), `sti-cli-X.Y.Z-macos-arm64.zip`, `stv-X.Y.Z-windows-x64.zip` (stv for Windows), `stv-X.Y.Z.html` (viewer for any browser), `stv-X.Y.Z-webapp.zip` (web app for your own web space).

## Project website (GitHub Pages)
`web/build.sh && python3 -I site/build.py` builds the site into `dist/site`: English under `/`, German under `/de/`, plus `stv.html` and the web app under `/app/`. Both languages are
in `site/template.html`, and the FAQ (`/faq/` and `/de/faq/`) is in `site/faq.html`. It is only published by hand, using the workflow “Projektseite” (`.github/workflows/pages.yml`) with “publish” ticked.

## Tests

```sh
swift run st-selftest      # end-to-end self-test with synthetic screenshots
swift run st-selftest --mcp   # only the access for AI programs
web/test/run.sh            # self-test plus the viewer in Chromium, Firefox and WebKit
```

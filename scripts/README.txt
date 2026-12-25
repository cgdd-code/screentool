screentool @VERSION@
====================

sti  Indexer: reads in screenshots, recognizes text and describes them locally.
stv  Viewer: searches the published database, read only.

Requirements: Mac with Apple chip, macOS 15 or newer.

INSTALLING
Drag sti and stv onto "Programme" (Applications). Quit and replace an older version first.
Settings and database are kept.

USER GUIDE
Double-click "User Guide.html". After installing, it is also in the Help menu of sti and stv.
Project page: https://github.com/cgdd-code/screentool

LANGUAGE
The programs follow the language of your Mac. To change it: "Sprache / Language" in the application menu.

FIRST START
The apps are not notarized by Apple. macOS therefore blocks them the first time you open them after downloading:

1. Open the app and close the message.
2. Choose System Settings > Privacy & Security > "Open Anyway" further down.

For the AI descriptions, sti needs a model once (about 3.1 GB). Download it in sti under
"Sources & Settings" > "AI model", where you can also choose the location. On the command line: sti-cli model download

Without the model, reading in, text recognition and search still work.

# screentool User Guide

As of version 0.13.0 · [Deutsche Fassung](anleitung.md)

This guide is for everyone who simply wants to use screentool. You do not need any technical knowledge. You can open it at any time from the “Help” menu of sti and stv, with the “?” button in the search, and there also with the F1 key. The [short glossary](#words) at the end explains special terms. Words in bold are always labels that you will find in the program exactly as written.

## Contents

- [What does screentool do?](#what)
- [Installing and opening for the first time](#install)
- [Ready in five steps](#start)
- [Searching and finding screenshots](#search)
- [AI queries: asking questions](#ask)
- [sti at a glance](#sti)
- [Letting it work automatically](#auto)
- [Searching on other devices](#publish)
- [Connecting Claude and other AI programs](#agents)
- [Backups](#backup)
- [Updates](#update)
- [Privacy and security](#privacy)
- [If something does not work](#trouble)
- [Short glossary](#words)

<a id="what"></a>
## What does screentool do?

Many people collect thousands of screenshots over the years and can never find the right one again. screentool makes them searchable: it reads the text in the images, describes what they show and remembers both. After that, a keyword such as “invoice” or “train station” is enough to find the right picture.

screentool consists of two programs:

| Program | Job |
|---|---|
| sti | The collector. It reads in your screenshots, recognizes text and writes descriptions. sti runs on a Mac. |
| stv | The finder. You use it to find images again. stv is available as a program for Mac and Windows and as the file `stv.html` for any browser. |

Two things are important to know:

- Your screenshots are never changed. sti only looks at them. It does not move, delete or rename anything.
- Everything happens on your Mac. The artificial intelligence (AI) runs there, too. Only what you set up yourself goes to the internet.

New versions and everything else can be found on the [project page on GitHub](https://github.com/cgdd-code/screentool). In all programs, the link **screentool on GitHub** takes you there.

<a id="install"></a>
## Installing and opening for the first time

You need a Mac with an Apple chip (M1 or newer) and macOS 15 or newer.

1. Open the file whose name starts with `screentool-` and ends with `.dmg`.
2. Drag sti and stv onto the folder “Programme” (Applications).
3. Open sti. The first time, macOS says that it could not check the program. Close the message.
4. Open System Settings, then “Privacy & Security”. Further down you will find “Open Anyway”. Click it and confirm.
5. Do the same for stv.

The message appears because screentool is not registered with Apple. Once you have opened the program, it will not appear again.

### stv on Windows

You need Windows 10 or 11 (64-bit, x64).

1. Download the file whose name starts with `stv-` and ends with `-windows-x64.zip`.
2. Unpack all of it, for example into a folder of its own. All files must stay together.
3. Open `stv.exe`. If the “.NET Desktop Runtime” is missing, Windows offers to download it from Microsoft.
4. If Windows warns you about the unknown program, click “More info” and then “Run anyway”.

You open a database in the “File” menu. “WebDAV Connection …” is there, too.

### Changing the language

sti and stv follow the language of your Mac. You can choose another one in sti at the very top of **Sources & Settings**, and in stv in the “stv” menu, in both cases under “Sprache / Language”. On Windows, stv has a separate menu for this. The menus at the very top of the screen only change after you restart the program. In the file `stv.html`, the choice is at the bottom left.

<a id="start"></a>
## Ready in five steps

![The sti window with the overview](bilder/sti-en.png)

1. Open sti and click **Sources & Settings** on the left.
2. Click **Add Folder …** and choose the folder with your screenshots. Subfolders are included automatically. You can add several folders.
3. Scroll down to **AI model** and click **Download**. The model is about 3.1 GB and is only downloaded once. You can skip this step, but then there are no descriptions. Searching for text in the images still works.
4. Under **Backup folder**, choose a folder for safety copies, ideally on another drive.
5. Click **Overview** on the left and then **Index** at the top right.

sti now starts working. A bar shows the progress and the estimated time left.

> How long does it take? Text recognition is fast. For a description, the AI needs about 10 seconds per image on a fast Mac, longer on older ones. That is around three hours for 1,000 images and a good day for 10,000. You can click **Cancel** or quit sti at any time: everything finished is kept, and it continues from there next time.

Next time, sti only processes new images. That is quick.

<a id="search"></a>
## Searching and finding screenshots

There are two ways to search: click **Viewer** on the left in sti, or open stv. Both look the same. In stv, the first time you use **Open** to choose the file `screentool.sqlite` from your [publish folder](#publish).

![Search with result list and filters](bilder/viewer-en.png)

### Searching

Type one or more words into the search field at the top. The results appear immediately.

- Several words: only images that match all the words appear.
- The beginning of a word is enough: “inv” also finds “invoice”.
- Upper and lower case make no difference.
- The search covers the text in the images, the descriptions, the tags and the file names.

### Narrowing down the results

The filters are on the left. If they are missing, the funnel at the top right shows them.

| Filter | What it is for |
|---|---|
| **Search in** | Which areas the search field at the top covers. At first, all of them |
| **File name** | Part of the file name, including an earlier one |
| **Period** | Only images from certain days, for example **30 days** |
| **Mac** | Only images from a certain Mac. Appears when you search [several Macs](#macs) together |
| **Category** | For example only invoices, chats or maps |
| **Tags** | Keywords assigned by sti. One click selects them, a second click deselects them |
| **only files that still exist** | Hides images whose file no longer exists |

Too many results, for example because your search word is in many file names? Then untick **File name and folder** under **Search in**. Next to the number of results it then says “not searched everywhere”. **Search everything** turns all areas on again, and so does every restart.

Above the results, choose the order under **Sort by**. **List** and **Cards** switch between a table and large preview images. In the table, **Columns ▾** determines what is shown.

### Looking at an image more closely

Click a result. You see the image in large, and next to it the description, the recognized text, the time it was taken and where it is stored.

- Click the image or use the slider below it: larger and smaller. When enlarged, you can move the visible part with the mouse.
- Left and right arrow keys: previous and next image.
- **Open original**: opens the real file in the usual program.
- **Show in Finder**: shows which folder it is in.

The last two buttons are only available in stv for the Mac and in sti. If the images are in a different place on this Mac, click **Original files …** at the bottom left and choose the folder once.

<a id="ask"></a>
## AI queries: asking questions

In the **AI Queries** area of sti you ask in a whole sentence, for example: “When is my dentist appointment?” sti finds the matching screenshots and gives a short answer. Everything runs on your Mac, nothing is sent anywhere.

1. Click **AI Queries** on the left.
2. Type your question and click **Ask**. This usually takes a few seconds, a little longer the first time. Meanwhile you see what sti is searching for and which images it reads.
3. Compare the answer with the image below it. Under **Source** you see the passage it comes from.

**Also possible** lists further answers with their source, for example if you bought black sneakers twice. **More results** lists other images that might match. If sti finds no clear answer, it says so and only shows the images.

If the first search is not enough: When sti finds no certain answer, it searches more thoroughly by itself, with more words and in more images. This can take half a minute. At the top you see what sti is doing and why. Below, under **Found so far**, you see what is already there and can open every image. If the right one is among them, click **That Is Enough**. sti then stops and keeps the result. **Cancel**, on the other hand, discards the question altogether.

If you are not sure about the year: Feel free to ask “I bought black sneakers, I think in 2019. When was that?” sti looks in that year first, but does not leave out the others. If the screenshot is from another time, the answer says so. If the image shows no date at all, sti gives the day the screenshot was taken and tells you so.

A few seconds after the answer, the AI writes a sentence for each image on why it matches or only might match. Below it are the search words that really appear in the image. Under **How sti searched** you can read the steps again.

Use the eye symbol (**Show Details**) to open an image in a large view, with its description, recognized text and all file details. The arrows at the top or on the keyboard take you through the results. Once you have zoomed in, hold down the mouse button to move the visible part. **Open original** opens the image file, **Show in Finder** shows where it is stored.

- Works well: finding something and short facts that are shown in one image, such as an appointment, a price or a number.
- Does not work reliably: totals, comparisons and summaries of many images.

> Good to know: The AI can make mistakes. If a number is not shown that way in the image, or the image may not match your question, sti warns you. sti always searches with German and English words. It still works best to ask in the language shown in the images. For anything important, still rely on the image, not on the answer.

The queries need the AI model from the settings. sti does not remember your questions.

<a id="sti"></a>
## sti at a glance

Choose the area on the left of the window:

| Area | What you find there |
|---|---|
| **Overview** | Starting, progress, recent runs and what is still missing |
| **Sources & Settings** | Everything you can set |
| **Duplicates & Deleted** | Files that exist more than once, and entries whose file no longer exists |
| **Errors** | Images that caused a problem. **Try Again** starts a new attempt. You can accept permanent errors |
| **Viewer** | The search |
| **AI Queries** | Ask questions in whole sentences |

### Completeness

In the overview, the **Completeness** box shows how many images are finished. **Complete Missing Results** adds what is missing, for example after cancelling or if you downloaded the AI model later. **OCR and Labels Only** leaves out the slow descriptions.

Some errors are permanent, for example with images that are only a few pixels in size. In the **Errors** area you can tick them off with **Accept Selected** or **Accept All**. sti then stops trying them, and the overview shows green ticks again. **Show** next to them takes you to the list. There, **Reopen Selected** brings them back.

### Duplicates and deleted screenshots

The **Duplicates & Deleted** area has two tabs.

- **Duplicates** shows files that exist more than once. sti does not delete any of them.
- **Deleted** shows screenshots that are no longer in any source folder, for example because you deleted the file. They are still in the database, with text, description and preview image. That is why you can still find them when searching.

Use the eye symbol (**Show Details**) or a double-click to look at an entry closely. If you want to remove it from the database as well, click **Delete Entry …** there. In the list you can do this for several at once with **Delete Selected …** or **Delete All …**. sti asks every time before it removes anything.

> Caution: Deleting cannot be undone. It only affects the database, never your files. Existing backups keep the data. Published copies only change the next time you publish, and on S3 the old preview images disappear about a week after that.

The list matches the last run. If you have only just deleted something, first click **Index** in the overview.

### Important settings

- **Language of the descriptions**: German, English or both. Both takes about twice as long. This setting is independent of the language of the program.
- **AI descriptions per run**: splits very many images into several runs.
- **Download and read online placeholders of sync services**: cloud services sometimes show files that are not actually on the Mac yet. If this is off, sti skips such files. If it is on, the Mac downloads them, which needs space and data volume.
- **Working database**: this is where sti remembers everything. Use **Move …** to put it on another drive. Do not move the file yourself in the Finder.

<a id="auto"></a>
## Letting it work automatically

Under **Sources & Settings** you will find the section **Schedule & background**:

1. Under **Index and publish automatically**, choose how often sti should check, for example every hour.
2. Turn on **Keep running in the background (icon in the menu bar)**. You can then close the window, and a small icon stays at the top right of the screen.
3. With **Start in the background at login**, sti starts by itself after you turn on the Mac.

### Sleep and power failure

- While sti is working, it keeps the Mac awake. The screen may turn off. If you close the lid of a laptop, sti carries on after you open it again.
- If the power fails, finished results stay saved. Only the last few images may be processed again.
- If the schedule is on, sti carries on by itself about a minute after its next start. Without a schedule, click **Complete Missing Results** in the overview. If new images were just being added, click **Index** instead.

The icon in the menu bar shows the current state and lets you open the window or quit sti.

<a id="publish"></a>
## Searching on other devices

So that you can find your screenshots on other devices, too, sti hands out a copy of the database. Here this is called “publishing”. It does not mean that it becomes visible to everyone on the internet. You decide where it goes.

| Way | A good choice if |
|---|---|
| Folder | you already use a cloud folder that is the same on all devices |
| WebDAV | you have your own server or a cloud with WebDAV and use stv on a Mac or on Windows |
| S3 | you want to search with a browser or with stv, also on phones and tablets |

### First: set a password

1. Go to **Sources & Settings**, section **Encryption**.
2. Click **Generate** to suggest a secure password, then click **Save**.
3. Write the password down or store it in your password manager. The generated password is shown in full below the input field; **Copy** puts it on the clipboard.

The generated password is very long. If you have to type it on other devices, click the small arrow on **Generate** and choose **Shorter for typing (130 bits)**. This one is practically impossible to guess, too.

You can also type in a password of your own with at least 12 characters. Below it, sti shows roughly how strong it is. This is an estimate: sti cannot know, for example, whether it contains the name of your dog. Five or more randomly chosen words are a good choice. sti does not rate a password that is already saved. To check it, simply type it in again; you do not have to save it.

> Warning: Without this password, the encrypted files can no longer be opened. Nobody can recover it.

### Way 1: folder

1. Under **Publish folder (may be inside a sync folder)**, choose a folder, for example in your cloud folder. It must not be inside the folder with the screenshots.
2. Turn on **Encrypt databases in the publish folder** if the folder is in a cloud.
3. In the overview, click **Publish Now**. After that it happens by itself after every run, as long as **Publish after every run** is turned on.

The folder then contains two files: `screentool.sqlite` with large previews and `screentool-lite.sqlite`, which is smaller and only contains tiny images. If encrypted, the name also ends with `.enc`. Open one of them with stv on the other device.

### Way 2: WebDAV

1. In sti, under **WebDAV server**, enter the address, the user and the password. Your provider gives you these details.
2. Leave **Encrypt on the server (recommended)** turned on.
3. Click **Save and Test**. If **Connection OK** appears, everything is correct.
4. On the other device, open stv and enter the same details. On a Mac, click “WebDAV” at the top; on Windows, click “WebDAV Connection …” in the “File” menu.

### Way 3: S3 storage for the browser

S3 is a kind of online storage offered by many companies. Setting it up takes a little more effort; after that, a browser is enough on any device. The easiest way is to have someone help you once.

1. Create a private storage space with the provider. It is called a “bucket” there.
2. Create two keys: one that may write, for sti, and one that may only read, for searching.
3. Allow access from the browser in the bucket. The setting is called “CORS”. Enter: Origins `*`, Methods `GET` and `HEAD`, Headers `*`, Expose Headers `ETag`.
4. In sti, under **S3 storage**, enter the address, the bucket and the write key, and click **Save and Test**.
5. On the other device, open stv or the file `stv.html`, click **Connect to S3 storage …** and enter the read key. The page then asks for the password of the database.

With **remember on this device**, the password is enough next time, and searching also works without internet. Do not turn this on on devices that belong to others or are shared.

<a id="macs"></a>
### Several Macs together

Do you collect screenshots on two or more Macs? Then sti can run on each of them and publish everything to the same place. stv searches them together.

1. Set up sti on the first Mac and publish as described above.
2. On the second Mac, enter the same destination and, under **Encryption**, the same password.
3. Under **Name of this Mac**, give each Mac a name that you will recognize, for example “Office”.
4. On the second Mac, click **Publish Now** in the overview. sti tells you that another Mac already publishes there, and does not overwrite anything.
5. Click **Publish Together**. The second Mac gets its own area at the destination. sti only asks this once.

In stv, every image shows which Mac it is on. Crossed out means: it was found there, but the file no longer exists. If several Macs have the same image, it appears only once, with all the names. On the left, under **Mac**, you can limit the search to certain Macs.

- **Replace …** is only right if the other Mac is no longer used. Its published database is then replaced by the new one.
- With a folder, stv for Mac and Windows finds the other Macs by itself. In the browser, select all databases at once under **Open…**. The others are in the subfolder `macs`.
- If a Mac has a different password, stv asks for it separately every time.
- The search and the **AI Queries** in sti still only show the images of this Mac.
- The backup folder may be the same one, too. Each Mac only tidies up its own copies.

> Important: Update sti to version 0.12 or newer on all Macs before you combine them. Older versions do not have this protection and overwrite each other.

### stv as an app on your phone or tablet

A few steps turn the stv web page into an app. It has its own icon and also starts without internet. You need way 3 for this, the S3 storage, and the address where stv is available as a web app.

1. Open the address in Safari on an iPhone or iPad, or in Chrome on Android.
2. On iPhone and iPad: tap “Share” and then “Add to Home Screen”. On Android: tap **Install** or, in the browser menu, “Install app”.
3. Open stv with the new icon. Only now tap **Connect to S3 storage …**, because on the iPhone the app remembers everything separately from Safari.
4. Turn on **remember on this device** and click **Connect**.

stv then asks whether you want to use Face ID or your fingerprint next time. Tap **Set up** and confirm. Your device creates a passkey for this, a key that only your device releases. Later you open the database with **Open with Face ID or fingerprint**.

- The password remains valid. Keep it safe, for example for a new phone.
- Anyone who knows the passcode of your phone can also open stv with it.
- You can set it up or **Turn off** at any time in the **S3 storage …** window. You can delete a leftover passkey in the device settings, under passwords.
- Not every device can do this. You need about iOS 18 or a recent Android with Google Password Manager. Otherwise you keep using the password.
- In the detail view, swipe to move between images and use two fingers to zoom.
- When there is a new version, stv says: **A new version of stv is available.** Tap **Restart**.

<a id="agents"></a>
## Connecting Claude and other AI programs

For short questions, the [AI queries](#ask) in sti are enough, and everything stays on the Mac. For harder questions, you can let an AI program on your Mac search your screenshots. Then you can ask, for example: “According to my screenshots, when is the dentist appointment?” The AI program may only read and cannot change anything. sti does not have to be open for this.

> Important: Whatever the AI program reads, it usually sends over the internet to its provider, including private text and images. Only with an AI model that runs on your Mac does everything stay with you. That is why access is off at first.

1. Open **Sources & Settings** and find the section **AI programs (MCP)**.
2. Turn on **AI programs may search the screenshots** and confirm with **Turn On**.
3. Block what the AI program should not see. With **Block Folder …** you exclude a whole folder.
4. Click **Copy Setup** and choose your AI program:
   - **Command for Claude Code**: paste it into the terminal and press Return.
   - **Entry for Claude Desktop and others**: paste it into the program's configuration file. Claude Desktop shows the file in its settings under “Developer”. If there is already something in it, only add the part about “screentool” or ask someone to help you.
5. Quit the AI program and open it again.

### What you can block

- **Share recognized text**: if this is off, the AI program only sees the description, file name, date and tags. The description can contain private things too.
- **Share images**: allows it to look at individual screenshots in a reduced size.
- **Share file paths**: shows which folder an image is in.
- **Block Categories**: hides all chats, for example. But the AI sometimes puts images in the wrong category. So keep confidential images in a folder of their own and block that folder.

Every change applies at once. What an AI program has already read cannot be taken back.

<a id="backup"></a>
## Backups

A backup protects the work of sti, meaning texts, descriptions and previews. Your screenshots themselves are not included. Please back them up separately, for example with Time Machine.

- **Backup folder**: this is where the copies go. Once a folder is chosen, sti creates one after every run.
- **Backups to keep**: sti keeps at most this many copies. It deletes older ones.
- **Smart: spread over days and weeks**: instead of the latest copies, sti keeps at most one per day. With more than 10 backups, one remains for each of the last 7 days and one per week before that. This lets you go back further.

To keep a copy forever, rename the file in the Finder. sti never deletes renamed files.

### Restoring a backup

1. Double-click the backup file in the Finder. It ends with `.sqlite.gz` and is unpacked in the process.
2. Put the unpacked file in a permanent place on your Mac, not in a cloud folder.
3. In sti, under **Sources & Settings**, go to **Working database**, click **Open Another …** and choose the file.

<a id="update"></a>
## Updates

1. Quit sti and stv. If sti is running in the background, quit it with the icon in the menu bar: **Quit sti**.
2. Drag the new versions onto “Programme” (Applications) and replace the old ones. Settings and database are kept.
3. Open both as you did the [first time](#install). macOS may ask about the keychain again.
4. On other devices, also replace the file `stv.html` and, on Windows, the whole folder with `stv.exe`.

Sometimes a new version needs a new database format. sti then asks: **Upgrade database?** Click **Back Up and Upgrade**. sti makes a safety copy first, and if something goes wrong, everything stays as it was. With **Later** nothing changes, but sti cannot continue working yet.

<a id="privacy"></a>
## Privacy and security

- Text recognition and AI run on your Mac. No image and no text is sent anywhere for this.
- screentool only uses the internet in these cases: once to download the AI model, and to connect to the server that you enter yourself.
- Other AI programs only get access if you [turn it on](#agents). They usually send what they read to their provider.
- Passwords are stored in the keychain of your Mac or, on Windows, in the Windows Credential Manager, not in a file. The web app only stores the password if you set up Face ID or fingerprint, and then encrypted.
- Only encrypted data goes to S3. With WebDAV, encryption is on by default; for the folder you turn it on yourself.

> Good to know: The working database and the backups on your Mac are not encrypted. Please turn on FileVault in System Settings under “Privacy & Security”. Then nobody can read the data if the Mac is lost.

<a id="trouble"></a>
## If something does not work

| Problem | What helps |
|---|---|
| macOS does not open the program | Choose “Open Anyway”, see [Installing](#install) |
| There are no descriptions | Check that **AI model** says **The model is installed**. Then click **Complete Missing Results** |
| An image is missing from the search | Is it in one of the source folders? Then click **Index**. With cloud folders, check that the file is really on the Mac |
| New images are missing on the other device | In sti, click **Publish Now** and wait until the cloud has finished. Then click **Reload** in stv |
| An upload failed | The overview shows the reason under **Publishing & schedule**. **Save and Test** often helps |
| The password is not accepted | Mind upper and lower case. After a change, the new one only applies once sti has published again |
| sti reports another Mac at the destination | This is a safeguard, nothing was overwritten. Usually **Publish Together** is right, see [Several Macs](#macs) |
| A Mac is missing in stv | The reason is shown above the results. Often this Mac has a different password, or the cloud has not finished yet |
| Face ID or fingerprint does not work | Enter the password. Then turn it off in the **S3 storage …** window and set it up again |
| The Mac is slow while the AI is working | Choose a smaller number under **AI descriptions per run** or let it run at night |
| The AI program finds nothing | Check that **AI programs may search the screenshots** is on. If you moved sti, use **Copy Setup** and enter it again |
| **AI Queries** find nothing | Name the thing more precisely or in other words, ideally ones that appear in the image. Check that the image has already been indexed |
| Some errors remain | The **Errors** area shows the reason for each image. If it cannot be fixed, accept it there |

<a id="words"></a>
## Short glossary

| Word | Meaning |
|---|---|
| Working database | The file in which sti stores everything it knows about your images |
| Backup | A safety copy |
| Indexing | Reading in images and making them searchable |
| AI model | The part of the program that describes images. It runs on your Mac |
| MCP | A common way of connecting AI programs with other programs |
| OCR | Text recognition: the picture of a text becomes real text |
| Publish folder | The folder where sti puts the copy for other devices |
| Source folder | A folder with your screenshots |
| Keychain | The password storage of your Mac |
| Tags | Keywords for an image |
| Encrypted | Not readable without the password |
| WebDAV, S3 | Two common ways of storing files on a server |

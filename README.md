# h2macmods

Created by Jowday.

h2macmods is a Terminal app for Mac. Use it to browse [Thunderstore](https://thunderstore.io/c/hades-ii/) Hades II mods, install and remove mods with h2macos, and start the game modded or unmodded.

The app is one Perl script. It uses only the tools that macOS includes. You do not have to install other software.

## Language

All text that a user can see is in `localization.en.json`. This includes screens, menus, dialogs, help, status lines, and errors. Text for logs, such as the troubleshooting line, stays in English in the code. A release has this English text inside the one app file. A checkout reads the file from the folder of the script.

To add a language, make `localization.<code>.json` in `~/Library/Application Support/h2macmods/languages`. Use the same groups and names as the English file. A group holds texts, and a group can hold other groups. Each name has only the characters a to z, 0 to 9, and an underscore. The app uses the first language in the macOS language setting. A missing key uses the English text. A key also uses English when its text drops a `{value}` of the English text or asks for another value. A bad language file does not stop the app. A missing or damaged English text stops the app before it changes any data.

A count text is a group that has only `one` and `other`. A value has the form `{name}`. Commands, file names, product names, and the status words of the compatibility list stay in English.

**User summary:** supported on Apple silicon, macOS 13.3 or later, Steam Hades II. Install from a checked `install-h2macmods` release when Jowday publishes one. The public install command is not in this README yet (SHIP-04 / SHIP-07). Update and remove from **Setup** or the installer. Privacy: the app does not send your installed mod list. License: [MIT](LICENSE). Links: [Discord](https://discord.gg/KuMbyrN), [wiki](https://sgg-modding.github.io/Hades2ModWiki/), [repository](https://github.com/The-Black-Lodge/h2macmods). Full draft steps: [docs/draft-guide.md](docs/draft-guide.md).

## Supported Macs

The app and its installer support the Steam version of Hades II on an Apple silicon Mac with macOS 13.3 or later. The installer labels other macOS versions as not tested when the version is still new enough.

## Start the app

To get the mod list, connect to the internet. Then open Terminal, go to the h2macmods folder, and run this command:

```sh
./h2macmods
```

The app opens immediately. Then it opens the saved mod list and checks for a new list in the background. A spinner shows that the app is working. You can close the app at any time. If the check fails, the app shows the cause and uses the last good list.

## Compatibility scanner

`scan-compatibility` checks a mod zip with the same content rules as the app. It needs no GitHub access. It never runs package files and never changes the public list. Results are Not tested, Does not work, or could_not_check. Use `--validate` to check a result file. `open-scan-review` validates a result and can open one GitHub review issue. The daily scan workflow is present but its schedule stays off until Jowday approves a start.

## Release tool

`make-release` builds checked release files for a final or test version. It runs the automatic tests and sets the version. It writes the app with the English text inside it, the installer, the checksum, LICENSE, and the signed release data. It scans for private paths. It can create a GitHub draft with `--draft`. It never publishes and never reads a private key unless you pass `--key`. Real release keys are not in this repository.

## Installer

`install-h2macmods` installs a checked app release at `~/.local/bin/h2macmods`. Read it before you run it. Run `./install-h2macmods --help` for offline help. It checks the Mac and macOS version before it changes any file. It checks the release SHA-256 that is built into the installer. It does not replace an unknown file or a link at that path. When it replaces a recognized app, it keeps one checked previous copy. Run `./install-h2macmods --restore` or use **Setup > Restore the previous h2macmods version** to put that copy back without the internet. After a restore, the app does not offer the skipped version again unless you select it. If `~/.local/bin` is not on PATH, it asks before it changes zsh or bash settings. It reads that answer from the Terminal, not from a `curl` pipe. If you refuse or it cannot ask, it still installs the app and shows the full path. Run `./install-h2macmods --remove` or use **Setup > Remove h2macmods** to remove the app file. Removal keeps mods, saves, backups, and h2macos by default. The public install command is not in this README yet.

| Key | Function |
|---|---|
| Up / Down | Select the previous or next mod or line |
| Page Up / Page Down (Fn+Up / Fn+Down) | Move one page |
| Home / End (Fn+Left / Fn+Right) | Select the first or last mod or line |
| Enter | Use the selected line, or open the details of the selected mod |
| Space | Enable or disable the selected mod, if it is installed |
| Tab | Change the sort order and go to the top of the list |
| / | Search the current list |
| f | Open search and filters |
| ? | Open or close the keyboard help |
| a | Open Activity |
| r | Check for new lists |
| Esc or q | Go back. On the first screen, Esc or q closes the app. |
| Ctrl-C | Ask to close the app |

Terminal can use the Page Up, Page Down, Home, and End keys to move its own window. If this occurs, hold Shift when you push the key.

You can also use the mouse.

- Click a mod row to open its details.
- Click a menu line to use that line.
- Click Cancel to cancel the question.
- Click Confirm to confirm the question.
- Use the wheel to scroll the list or the question text. The selected row or button stays selected.
- Move the pointer onto a Home button to highlight it. The button text turns white.

Wait a short time after the last click. Then click Confirm one time. Clicks on Confirm that arrive together do nothing. Moving the pointer does not restart the wait.

The app turns on mouse reporting while it is open. It turns mouse reporting off when it closes. In Terminal, hold Fn to select text. To select text for longer, turn off Allow Mouse Reporting in the View menu. Other terminal apps are not tested.

## Use the screens

The first screen is Landing. From there, you can go to these screens:

- **Start modded** and **Start unmodded** appear on Landing only when that start is allowed. Selecting one sends one Steam start request. There is no question first. When setup is complete, the app checks the two library files after it finds the game. An unsafe result hides that start. A version warning alone does not block a modded start. After the request, the app waits without claiming the game opened. It matches only this start's log and process. `rom: boot done` alone never proves that mods are on. While the game is open, changes to mods and h2macos wait.
- **Installed mods** shows all your installed mods, with or without Thunderstore data. It also shows mods that were removed outside the app.
- **Browse mods** shows all mods that the app does not hide.
- **Mod details** shows name, author, description, categories, labels, versions, status on this Mac, Mac compatibility, and the mods that this mod needs. You can enable or disable an installed mod, open its Thunderstore page or website, and open its folder. You can open an installed README or changelog, or load the latest text from Thunderstore after a first confirmation. The app shows that text as safe plain text. It does not load images or run content. **Install this mod** plans the newest version and needed mods (not Hell2Modding), shows sizes and warnings, and asks with Cancel first. After you confirm, the app downloads each package from Thunderstore, checks the zip, and then installs the mod and the mods it needs. If a later step fails, it undoes the earlier steps. **Update this mod** keeps enabled or disabled and settings. It offers the old Thunderstore version for comparison when that version still exists. It explains which downloads Thunderstore will see. After you confirm, the app downloads the new package from Thunderstore and checks it before it changes the mod. The old version, when you ask for it, is saved for comparison and is not installed. Automatic tests use local zip files and do not use the network. **Remove this mod** also removes every installed mod that needs it, including disabled ones, keeps settings, and only suggests unused mods. After removal, leftover settings with an exact mod ID link can be deleted one by one; none are selected automatically.
- **Setup** finds Hades II. Its other functions are not available at this time.
- **Updates** shows h2macmods, h2macos, and mod update sections from saved lists. You can select mod updates and use **Update all** for selected mods only. Each update asks first. The installed copy at `~/.local/bin/h2macmods` can update itself after a checked download and a check mode that cannot change mods or settings. Other copies only explain how to install. Mod install from this screen is not available in this build. h2macos can update through Setup when a newer signed release exists.
- **Troubleshooting** lets you see problems, copy or compare a line, share logs, and back up saves. Setup and Troubleshooting show game file problems after a check finds a change.
- **Activity** shows the tasks from this session, with their results and errors. If you can cancel a task, select it and push Enter.

Home shows Discord and GitHub at the bottom left. The app asks before it opens a page.

In a mod list, push Enter to see the details of a mod. Each list keeps its position and sort order until you close the app. If the selected mod leaves the list, the app tells you and selects the nearest mod.

When a task is complete, the app does not move you to a different screen. Until h2macos is installed, the title is Set up h2macos. Landing shows the next setup step, why that step is next, and Help. The steps are find the game, scan the files, then install h2macos. Esc or q still quits.

After setup, Home shows a light green mark at the top right. The 2 in that mark is light orange. The buttons are centered, and their borders and text are light green. Start modded is marked first, with a right arrow, when that start is allowed. Before you choose a line, the mark moves there if that start appears later. The buttons are Start modded, Start unmodded, and Browse and manage mods. Browse and manage mods opens Browse mods. Home does not show a status line.

Discord and GitHub sit between two light green lines, above the keys. A narrow window stacks a pair of buttons. The keys use arrows for move. A click uses the button under the pointer. Moving the pointer turns that button text white. Each start appears only when it is allowed. After a start, the buttons return when the game closes.

### Find Hades II

When the app starts, it looks for the Steam version of Hades II in all Steam libraries. It only reads the files. It makes sure that the Steam record, the Mac files, and the app agree. Other versions of the game are not supported.

If there is one copy and the app can check all the libraries, it uses that copy. In other conditions, open **Setup** and select a copy. The app remembers your selection. If that copy is not available, the app asks again. It does not use a different copy automatically.

If the app does not find the game, you can enter the location of `Hades II.app`, its folder, or its Steam library. You can paste the location, and then push Enter. If a drive is not connected, the app does not make a folder for it.

The app uses the Steam depot and manifest IDs to identify the version. It shows the Steam build and game version only for information. If Steam is busy or the app cannot read the Steam data, the game is not ready for changes. At this time, the app does not change the game.

### Scan the game files

Setup shows the Hades II location first. When the game is found, that line shows `[ok]`. During setup, a found game asks to scan that location immediately. Cancel is selected first. Later, select **Scan the game files**. On confirm, it shows progress.

One scan does both jobs. It identifies `libsdkencryptedappticket.dylib` and `libsdkencryptedappticket.orig.dylib`. It also compares the install with the cached Steam manifest for the installed depot and manifest IDs. It does not change any file. It does not need the internet or a Steam sign-in.

The library result unlocks install, update, repair, and remove. The file result is **intact**, **changed**, or **cannot tell**. Extra files, a `Mods/` folder, and `.orig.dylib` are not reasons to warn. A known h2macos library with the right renamed original is an expected replacement.

The right original comes from the Steam manifest, or from the signed list for the same IDs. If the sources disagree, the result is **cannot tell**, and the app does not offer a change. A h2macos library is recognized only by a checksum from the signed list. A developer can set `H2_LOCAL_DYLIB_SHA256` to one exact local build checksum. That setting does not skip the original check.

If Steam is busy, or if the game opens or a file changes during the scan, the app discards the result. The last full check date is saved for Setup. A later full scan reuses a saved SHA-1 when the file size and file identity are unchanged. The first full scan reads every file. A size-only check does not use those saved hashes and is not called intact.

### Change the game libraries

The app can change only the two approved library files. It records each step before it runs. It copies a new file into `Frameworks` under a temporary name, checks it, and uses Perl `rename` so the active library is never missing. It saves each right original under the app data folder for that exact game version and never replaces a saved original.

If a step fails or the app stops, it undoes safe changes. If Steam updated the game, the app does not change the new files and asks for a new plan. If macOS stops a change, the app undoes what it can and explains the step. An Operation not permitted error does not prove that App Management is the cause. After a complete change, the app checks both library files, their signatures, quarantine status, and the game version before it shows the new h2macos state.

### Install or repair h2macos

Open **Setup** and select **Install h2macos** or **Repair h2macos**. The app shows every file path, selects Cancel first, and asks you to close the game and Steam. Installation needs a checked release package with the dylib, `NOTICE.txt`, and `LGPL-SOURCE.txt` (with an https address). The package dylib must match the signed `dylib_sha256`. If this app is older than `min_h2macmods`, installation stops.

The public signed list is not connected yet. To try Install on this Mac, run `./make-local-fixture` in a Terminal window and enter the release key passphrase. Then start the app again, scan the game files, and select **Install h2macos**.

The app keeps a checked copy of the installed release, its notices, and the LGPL source location for offline repair. If a saved copy fails a check, the app does not use it. Repair can place a missing renamed original beside a known h2macos library. An unknown `.orig.dylib` is left alone. If the game file check is changed or cannot tell, the app shows a warning and still requires the original library check.

### Update or remove h2macos

**Update** replaces only the active h2macos library. The renamed original stays. The new version must be newer than the installed one.

**Remove** replaces a known h2macos library with the right original. Mods, settings, saves, and backups stay. If Steam already restored the original, the app keeps it and can remove only a recognized extra `.orig.dylib` that has a checked backup. Unknown files are not removed.

Setup shows a reason when an h2macos action is not available. Open **Read the steps for the Steam file check** for offline Steam menu steps. The app does not open a `steam://validate` link. After you select that Steam is done, the app checks the game files again and can offer repair if Steam removed h2macos.

If macOS shows **Possible malware, Paste blocked** for an install command from the official page, make sure that the command is from that page. Select **Paste Anyway** only if you trust the command. If macOS shows **Malware Detected, Paste Blocked**, stop and report the problem. Do not bypass **Malware Detected**.

### Save backups

The app can make a private backup of the Hades II save folder under `Library/Application Support/h2macmods/save-backups/`. It copies the full folder, including settings and the Steam Cloud file. It does not change the originals. Before a backup, close the game and confirm that Steam Cloud sync is finished. The app checks every file name, size, and SHA-256. If a copy fails, the backup is labeled incomplete. Matching files do not prove that a save will work with different mods. Do not post save backups in public places. Open **Back up saves** from Landing or Troubleshooting. Open **Open save backups** to see dates, sizes, and locations, open a backup folder, or delete a complete unchanged backup after two confirmations. The app never deletes a changed or damaged backup. Disabling a mod can suggest a backup in the same warning.

## Read the list

The list shows installed mods first. A green name and a ✓ show that a mod is enabled. A dim name and a ○ show that a mod is disabled. A `!` shows that the folders of a mod need attention. A `-` shows that a mod was removed outside the app.

Push Tab to change the sort order. The app sorts installed mods and other mods separately. These are the sort orders:

1. Name (the first sort order when the app starts)
2. Author (Thunderstore uses the word "owner")
3. Most recent update
4. Number of downloads of all versions
5. Thunderstore rating score

The app does not use capital letters, accents, spaces, or punctuation to sort names and authors. For example, `MoreDuosMod` is before `More Elemental Boons Mod`. If two mods have the same value, the app sorts them by name, then by author.

The top line shows the sort order. The app highlights the heading of the sorted column in light orange.

A wide window shows all columns. If the window is too small, the app hides columns in this order:

1. Rating, Downloads, and Updated
2. Description
3. Author

The app always shows the Name column and the sorted column. The latest Thunderstore version is after each name. If there is not sufficient space, the app makes the name shorter. In a very small window, the app does not show the version.

The Updated column shows the date in UTC. The Downloads column shows the total for all versions.

The app hides deprecated mods and NSFW mods that are not installed. The top line of Browse mods shows the number of hidden mods. Push `/` to search the current list. The app examines names, authors, and descriptions as you type. It does not use capital letters or accents. It treats spaces and underscores as the same. Push `f` to open search and filters. You can filter by status, category, Mac compatibility, Needs review, deprecated, and NSFW. Installed and Browse keep separate search, filters, sort, and position until the app closes. The top line shows the active filters and the number of results. Select **Restore the default search and filters** to clear them for that list. Deprecated and NSFW filters do not hide installed mods.

## The mods folder

The app uses this folder: `~/Library/Application Support/h2macos`. To use a different folder, set `H2_MOD_ROOT`.

An installed mod has a folder in `plugins/` or `disabled/plugins/`. The name of the folder is the Thunderstore `Namespace-Name`. The list also shows mods that are not on Thunderstore. It does not show `Hell2Modding-GLOBAL`, because h2macos makes this folder.

The app examines these folders when it starts, when you push r, and when you enable or disable a mod. This quick check does not show if files are unchanged. If the app cannot read the folders, it does not say that mods were removed.

If a mod has an enabled copy and a disabled copy, the app does not select one. If only some of its folders moved, the app also does not change the mod. Open the details of the mod to see the problem.

### Mod records

The app saves data about each mod, but it does not change the mod files. The first time that it finds a mod, it records the size and checksum of each file. This can take some time. These files are only a starting point. They do not show which files came with the mod. The app does not include the files in `config/`.

The app cannot confirm the version of a mod that it did not install. It uses only the saved mod list to look for updates to these mods. It does not send a request for each mod. If a newer version is available, the app shows that there may be an update.

To check all the files of a mod, open its details and select **Check the files of this mod**. The app compares the files with its record. It shows how many files changed and the date of the check. The app does not know what changed a file. Mods can change their own files, so a change does not show that there is a problem. Changed settings are normal, so the app does not report them.

If you remove a mod outside the app, the app keeps its record. If the mod comes back, its version is not confirmed until you check its files and they are the same. If the two copies of the records are damaged, the app keeps them with new names. Then it makes new records.

h2macos does not use `H2_MOD_ROOT`. If you set it to a different folder, the top line of the app shows this.

## App data

The app has a private folder for its data: `~/Library/Application Support/h2macmods`. This folder is separate from the mods, h2macos, and the game. Only your Mac user can open it. The app saves this data:

- The mod records
- The steps of a mod change, so it can complete or undo the change
- Saved copies of changed and added mod files
- The Steam library that you select
- The data that it needs to reject older lists
- The fact that you started it before

The app saves each record in one step. It keeps a backup of the last good copy. If the app cannot read a record, it does not guess or replace it. If a newer app version saved the record, an older version does not replace it.

### Saved mod copies

When the app updates or removes a mod, it can save a copy of changed and added files first. Settings in `config/` stay in place. The copies are in the h2macmods folder, so h2macos cannot load them. Each copy has a mod name, version, and date.

Before a change, the app lists the files, their locations, and the space that the copy needs. It warns that the new version may not use the changes and that a mod may need to create its data again. If there is not enough space, the app does not change the mod. It never skips a copy to save space.

Open **Troubleshooting** and select **Saved mod copies** to see each copy, its size, and its location. You can open a copy in Finder or delete it. Deletion asks two times, and Cancel is selected each time. The app never deletes saved copies automatically. Restoration of a copy from the app is not available at this time.

## Saved lists

The app saves the current mod list and one earlier good list. You can use them without the internet. The saved lists are in `~/Library/Caches/h2macmods`. macOS can remove files from this folder. When the signed lists are available, the app will keep them in its private data folder.

Landing shows the date and time of the last good check. The mod list is out of date after 24 hours. An old list can be missing newer changes or problems. If a check fails, there can be newer data. If the clock on the Mac is wrong, the app tells you that it cannot find the age of the list.

The app examines the full list before it saves it. If part of a list is damaged, the app does not use that list. You can enable and disable mods without a new list.

The app can read a compatibility list of Mac test results. The sample list is in `data/compatibility.json`. Before you change that file, run `./check-compatibility`. For a replacement list, pass `--previous-number` or `--previous` so the list number must rise. The public download address is not connected at this time, so the app does not check for a new list yet. You can use a saved list offline. The list of tested game versions is not available at this time.

### Mac compatibility

Each result applies to an exact mod version. The statuses are **Works**, **Partly works**, **Does not work**, and **Not tested**. **Needs review** is a separate label. **Not a game mod** marks a separate app, such as an installer. It is not a compatibility status.

Works and Partly works need the exact h2macos and game versions from the test. After a mod, h2macos, or game update, the status is Not tested unless a new result or check applies. The app can show an older result for reference. Automatic checks can add Does not work, but they cannot give Works or Partly works.

If a needed mod does not work, this mod does not work, unless the list has an exception for those exact versions. If a needed mod partly works, the app shows a warning and keeps the status. A missing needed mod is a setup problem. The app ignores Hell2Modding as a dependency, because h2macos replaces it.

To delete the saved lists, open **Troubleshooting** and select **Clear saved lists**. This does not delete the data that the app needs for safety. It also does not delete lists that a different app version saved in a different format.

## Enable or disable a mod

**Warning: make a backup of your saves before you disable a mod. If a save uses the mod, the change can cause problems with the save.**

1. Make a backup of your saves.
2. Close Hades II. The app does not move mods while the game is open.
3. Select an installed mod.
4. Push Space.
5. Read all the changes.
6. Select **Enable** or **Disable**.
7. Wait a short time, and then push Enter one time.

The change has an effect the next time that you start the game.

When you disable a mod, the app moves its folders to these locations:

- From `plugins/` to `disabled/plugins/`
- From `plugins_data/` to `disabled/plugins_data/`

h2macos uses files from the two original locations, so the app must move both folders. When you enable a mod, the app moves its folders back. It does not move the settings in `config/`.

### Other mods in the change

The app shows all the mods in the change and asks one time. It includes direct needs and needs through another mod. It also includes mods that are not in the main list.

- When you enable a mod, the app also enables the disabled mods that it needs. If a necessary mod is not installed, the app does not make the change.
- When you disable a mod, the app also disables the enabled mods that need it.
- If you enable the mod again, the app does not enable the mods that needed it. You must enable them separately.

If two mods need each other, the app changes them together. If a mod in the change has a `!`, the app does not make the change. If it knows that a needed mod is too old, it gives a warning.

The app reads the installed `manifest.json` to find the mods that a mod needs. The loader uses the same file. For mods that the app installed, it also uses its record, because some installed manifests are not complete. The app does not examine optional dependencies.

### Confirm the change

The app selects Cancel first. The selected button has a right arrow, and its text is white. Use these keys:

| Key | Function |
|---|---|
| Left / Right or Tab | Select a button |
| Enter | Use the selected option |
| Up / Down, Page Up / Page Down, Home / End | Move through the text |
| Esc or q | Cancel |
| ? | Open or close the keyboard help |

These rules prevent an accidental change:

- The app ignores pasted text when a question is open. It also ignores keys that you pushed before the question opened.
- To confirm a change, wait a short time after the last key. Then push Enter one time.
- Before the change, the app examines the plan again. If the plan changed, read the new plan and make your selection again.
- If the window size changes, the app selects Cancel.

The window must have a minimum of 40 columns and 9 lines to show the question. If the window is too small, the app hides the question, and you cannot confirm the change. Make the window larger to see the question again. The app then examines the plan again. To cancel, push Esc. If the window has fewer than 20 columns or 5 lines, the app hides the full screen. To close the app, push q.

### If there is an error

The app changes all the mods in the plan or puts all of them back. It does not replace a folder. If the plan changes before the app starts, the app does not move the mods. Then it shows the new plan. If a different question is open, the app does not replace it.

If the game opens during the change, the app stops. After the game closes, it puts the mods back. If it is not safe to put a mod back, the app keeps all the copies and shows their locations.

If a mod is disabled, enable it before you install it again. If you do not, there can be two copies of the mod. The app then shows a `!` and does not move the mod. To correct this problem, move one copy to a different location.

## Signed release data

Signed release data lets the app find and check releases. The app has the two approved public release keys (release and backup). It accepts signed data only from those keys. Automatic test keys are not in a user build. [docs/release-data.md](docs/release-data.md) gives the format, limits, and checks.

A signature cannot show that code is safe. Before you use an installer, make sure that you trust its source.

## Changes that are not complete

If the app or the Mac stops during a change, the app finds it at the next start. It completes the cleanup or puts the old files back. It does this before a new change.

If the game is open, the app waits until it closes. The mods might not have loaded correctly in that game session. If a different copy of the app is changing mods, this copy waits.

If you close the app during one of these changes, the app waits until the change is complete or undone. If the Terminal window closes, the change continues. If the game must close first, you can wait or close the app. The app then continues the recovery the next time it starts.

If it is not safe to continue, the app keeps all the copies and shows their locations on Landing. Do not delete a copy until you know which files to keep. After you correct the problem, select **Try to undo the earlier change again**.

## Colors

The app uses the colors of your Terminal theme. To stop the use of colors, run this command:

```sh
NO_COLOR=1 ./h2macmods
```

The app continues to show the ✓ and ○ symbols. It also continues to highlight the selected mod.

## Change the app

The script has separate sections for these functions:

- Download data safely
- Get the mod data
- Run slow work in the background
- Check signed release data
- Save private app data and public lists
- Find Hades II and its version
- Check and unpack mod packages
- Find installed mods and plan changes
- Keep records of the mods
- Change mods safely and undo changes
- Keep the current screens, lists, and tasks
- Ask before a change
- Show the list
- Control Terminal

The sections for functions must not control Terminal or draw on the screen. Thus, you can change the look without a change to the functions.

Use `fetch_text` or `fetch_file` in a background task for each download. Both use `fetch`, which permits only HTTPS. It needs a size limit and a time limit. Use `start_download` to save a file in a private temporary folder. If the download fails or the user cancels it, the app deletes that folder.

Use `prepare_package` in a background task to check and unpack a mod package. It reads and checks all data before it makes a file. Then it checks the data again while it unpacks the files. It uses the r2modman rules for file locations. It stops unsafe paths, links, special files, damaged data, and file conflicts. Do not add an option to ignore these checks.

The app can examine package and installed mod files for Windows PE programs and libraries by their contents, not only by extension. It can also mark Lua bytecode, program starts, and native module loads for review. A result with no problem does not mean Works. The use of `rom.memory` alone is not a problem.

When h2macos support data is available, an exact tested replacement can clear a Does not work result for that mod file. Missing or unclear support data stays Needs review. Support data never assigns Works.

Use `run_change` for each set of changes to installed mods. It completes all the changes or undoes all of them. It never replaces a file. Before each step, it saves the data that it needs to undo the change. It deletes an old file only after the change is complete, and only if the file did not change. If it is not safe to continue, it keeps all copies.

Use `start_change` to run `run_change` from the app. It runs one change at a time, and it recovers an earlier change first. Users cannot cancel a change after it starts, and the change continues if the Terminal window closes. Use `change_records` to change the mod records. It uses the newest records and the same lock.

Use `start_activity` for slow work that does not change files. It uses `start_task`, and it shows the task in Activity. A task is a separate process. The app can stop it at any time. Do not use these functions to change mods.

To change the app, edit these items near the top of the script:

| Item | Function |
|---|---|
| `$AUTHOR` and `%LINKS` | Set the author name and the links |
| `$APP_VERSION` | Sets the app version |
| `@RELEASE_KEYS` | Sets the public release keys. Do not add test keys or private keys. |
| `%ZIP_LIMITS` | Sets the limits for mod packages |
| `%LISTS` | Sets the public lists and their limits |
| `%ACTION_LISTS` | Sets the lists that an action must check |
| `%COMMANDS` | Sets the programs that the app uses |
| `@COLUMNS` | Sets the columns |
| `@HIDE_ORDER` | Sets the order in which the app hides columns |
| `@SORTS` | Sets the sort orders |
| `%COLORS` | Sets the colors |
| `%KEYS` | Sets the keys |
| `%SCREENS` | Sets the names of the screens |
| `%HELP` and `@HELP_ALL` | Set the keyboard help |
| `$CONFIRM_WAIT` | Sets the time before Enter can confirm a change |

Each row keeps all the Thunderstore data for its mod. Search and filters use this saved data. They do not send a request for each mod.

## Run the tests

Before you commit a change to the app, run this command:

```sh
./run-tests
```

The tests take about one minute. The command fails if a test fails. To run only one test file, add its name. For example: `./run-tests tests/mods.t`.

The tests also examine the project text. They find long dashes, contractions, and long sentences. They also find broken links, incorrect commands, and missing warnings. They do not change the text. To add a necessary warning, edit `%warnings` in `tests/text.t`.

The tests use only tools that macOS includes. Each test file uses a new temporary folder and invented mods. The tests do not use the internet, Steam, the game, or your mods and saves. See `tests/README.md` for the coverage map and known gaps.

If the app must run a new program, add the program to `%COMMANDS`. The tests replace these programs with test versions, except for the program that controls Terminal.

## Get help or report a problem

The form and the private report page are not available to the public at this time. They will be available after the repositories become public.

- If you need help, use [Discord](https://discord.gg/KuMbyrN).
- To report a problem or a mod test result, use the [report form](https://github.com/The-Black-Lodge/h2macmods/issues/new?template=report.yml). You can also use it to request an accessibility feature. Use this form for h2macmods and h2macos.
- For a security problem, read the [security instructions](SECURITY.md). Do not make the details public.

Reports on GitHub are public. Do not include logs, saves, or private data. The app does not send reports. It was not tested with screen readers.

## Plan

The plan for the first public release is approved. The [map](https://github.com/The-Black-Lodge/h2macmods/issues/1) has links to the decisions and the build order. Build tickets with the `ready-for-agent` label are ready for an agent when their blockers are closed. Jowday will select the final appearance when the app is almost complete.

- [docs/spec.md](docs/spec.md) tells what the first release must do.
- [CONTEXT.md](CONTEXT.md) gives the meaning of project terms.
- [docs/agents/issue-tracker.md](docs/agents/issue-tracker.md) tells you how to use the tickets.
- [docs/release-data.md](docs/release-data.md) gives the format of the signed release data.
- [docs/draft-guide.md](docs/draft-guide.md) is the draft text for the wiki.
- [docs/draft-release-notes.md](docs/draft-release-notes.md) is the draft release note text.
- [docs/volunteer-instructions.md](docs/volunteer-instructions.md) is the private volunteer draft (not for the public wiki yet).
- [docs/compatibility-list.md](docs/compatibility-list.md) explains the compatibility list and file-keep rules.
- [docs/writing-style.md](docs/writing-style.md) gives the rules for all project text.

## License

h2macmods uses the [MIT License](LICENSE).

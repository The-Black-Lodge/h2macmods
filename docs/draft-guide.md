# Draft Mac guide

This is the draft text for the Mac page on the wiki. Do not put it on the wiki before Jowday approves it. Add text for each new function in the same commit.

| Field | Value |
|---|---|
| Draft date | 2026-12-01 |
| App version (placeholder) | `0.1.0-dev` until the test build version is set |
| Hell2Pomegranate version (placeholder) | set when the matching release is chosen |
| Supported terminal apps | Terminal.app (tested in development). Other terminal apps: not tested |

This draft applies to the app in this repository. It does not apply to a release. The instructions are not tested with release files. Replace placeholder versions and addresses only after the final checks (DOC-07).

## CrossOver page notes

The public CrossOver wiki page can stay. The Mac native page is for Steam Hades II on Apple silicon with Hell2Pomegranate. CrossOver is a different path. Draft links for when Jowday publishes the Mac page:

- On the Mac page: "If you use CrossOver instead of the native Mac build, see the CrossOver page on this wiki."
- On the CrossOver page: "If you use the Steam Mac build with Hell2Pomegranate, see the Mac page on this wiki."

Do not edit the public wiki until Jowday approves it (SHIP-07).

## 1. Before installation

You need an Apple silicon Mac with macOS 13.3 or later. You need the Steam version of Hades II. The public install command is not published yet.

All text that a user can see is in `localization.en.json`. This includes errors. Text for logs, such as the troubleshooting line, stays in English in the code. A release has this English text inside the one app file. To add a language, make `localization.<code>.json` in `~/Library/Application Support/h2macmods/languages`. Use the same groups and names as the English file. A group holds texts, and a group can hold other groups. A missing key uses the English text. A key also uses English when its text drops a `{value}` of the English text. The app chooses the language from the macOS language setting.

## 2. Installation

**Before you use the installer, make sure that you trust its source.** A signature cannot find a changed installer before the first installation. It also cannot stop bad code that the maintainer signs by mistake, or a stolen key.

1. Read the installer before you run it. Run `./install-h2macmods --help` for offline help.
2. Run the release installer that Jowday supplies. It checks the Mac and macOS version first.
3. It downloads a set app release and checks the SHA-256 in the installer.
4. It installs the app at `~/.local/bin/h2macmods`. It does not replace an unknown file or a link.
5. If `~/.local/bin` is not on PATH, it asks before it changes shell settings. The question uses the Terminal. It does not read the answer from a `curl` pipe.
6. If you say no, or if it cannot ask, it still installs the app. It shows the full path and the manual PATH steps.
7. Open the app with the full path, or open a new Terminal window and type `h2macmods` after PATH is set.

### Install a mod

1. Open **Browse mods**, select a mod that is not installed, and push Enter.
2. In the mod card, select **Install**. Cancel is selected first on the next question.
3. Read the list of mods to install or enable, the total download size, and any warnings.
4. Hell2Modding is never installed as a mod. A disabled needed mod is listed so you can confirm enabling it.
5. After you confirm, the app downloads each package from Thunderstore and checks the zip. Then it installs the mod and the mods it needs. If a later step fails, it undoes the earlier steps. Automatic tests use local zip files and do not use the network.

### Update an installed mod

1. Close Hades II. Finish any change that is not complete.
2. Open **Installed mods**, select a mod, and push Enter.
3. In the mod card, select **Update**. This button shows only if a newer version can exist.
4. Read the current and new versions. The mod stays enabled or disabled. Settings in `config/` stay in place.
5. Read which downloads Thunderstore will see. Cancel is selected first on the confirmation.
6. After you confirm, the app downloads the new package from Thunderstore and checks it before it changes the mod. Changed files can be saved when records exist. Undo runs if a later step fails.

### Remove a mod

1. Close Hades II. Finish any change that is not complete.
2. Open **Installed mods**, select a mod, and push Enter. In the mod card, select **Uninstall**.
3. Read every mod that will be removed. This includes disabled mods that need the selected mod.
4. Settings in `config/` stay unless you delete them next.
5. If other mods may be unused after the removal, the app lists them as suggestions only. It does not remove them.
6. Cancel is selected first. Changed files can be saved when records exist. Undo runs if a later step fails.

### Delete leftover settings

1. After a removal, if exact settings remain, the app opens **Delete mod settings**.
2. Only `config/<mod ID>/`, `config/<mod ID>.cfg`, and recorded `config/` files for that mod are listed. Names that only start the same are not listed.
3. If another installed mod shares the same mod ID, the shared folder and `.cfg` are not offered.
4. Select each file to delete. Nothing is selected automatically. You can open the settings folder.
5. Cancel is selected first. The app saves a checked copy before each deletion. If a copy fails, that file stays.

### Scan a package (maintainer)

1. Download a package to a temporary folder. Treat it as untrusted.
2. Run `./scan-compatibility path/to/mod.zip --mod Author-Name --version 1.2.3`.
3. Read the JSON result. A problem is not a pass. The scanner never writes Works or Partly works.
4. Do not publish package copies. To open one review issue from a result, run `./open-scan-review --result result.json --dry-run` first.
5. The daily GitHub job schedule stays off until Jowday approves it. Manual runs require the `start-scan` confirm input.

### Make a release (maintainer)

1. Choose a final version such as `0.1.0`, or a test version such as `0.1.0-test.1`.
2. Run `./make-release --version VERSION --outdir DIR --key PATH` with the offline release key. The tool puts the English text inside the app file. The app checks that data with the two public keys in `@RELEASE_KEYS` (release and backup). Never put a private key in the repository.
3. Read the files in `DIR`. Confirm the checksum and installer match. The tool does not publish.
4. When ready for a GitHub draft only, add `--draft`. Never replace a published asset. For a bad release, use `--mark-bad` with a higher list number.

### Update h2macmods

1. Close Hades II. Finish any change that is not complete.
2. Open the installed app from `~/.local/bin/h2macmods` (not a copy from the repository).
3. Open **Updates**. If a newer checked release is in the saved list, select **Update h2macmods**.
4. Cancel is selected first. The app checks the download. It runs a check mode that cannot change mods or settings. It keeps one previous copy. Then it replaces only the installed file.
5. Open the app again and confirm the new version. A failed update keeps the old app and user data.

### Restore the previous h2macmods version

1. Close Hades II. Finish any change that is not complete.
2. Open **Setup** and select **Restore the previous h2macmods version**, or run `./install-h2macmods --restore`.
3. Read the version that will return and the version that will stop being offered. Cancel is selected first.
4. Mods, settings, saves, and Hell2Pomegranate stay as they are.
5. If the previous version cannot use the current app data, the app does not restore it and explains why.
6. After a restore, open the app again. The skipped version is not offered until you select it. Newer versions can still be offered. A bad release is never offered automatically.

### Remove h2macmods

1. Close Hades II. Finish any change that is not complete.
2. If you also want to remove Hell2Pomegranate, remove Hell2Pomegranate first.
3. Open **Setup** and select **Remove h2macmods**, or run `./install-h2macmods --remove`.
4. Read what will be removed and what will stay. Cancel is selected first.
5. You can also remove mod records or an unchanged PATH line. Edited PATH lines stay. If `~/.local/bin` has other files, the PATH line stays unless you force its removal.

The app never deletes saves or save backups during this removal.

If macOS shows **Possible malware, Paste blocked** for a command from the official page, make sure that the command is from that page. Select **Paste Anyway** only if you trust the command. If macOS shows **Malware Detected, Paste Blocked**, stop and report the problem. Do not bypass **Malware Detected**.

## 3. Start the game

### Start modded

Home shows **Start modded** only when that start is allowed. After setup, the app checks the two library files when it finds the game.

1. Close Hades II if it is already open. Finish or undo incomplete mod changes.
2. On Landing, select **Start modded**. The app sends the request at once. It does not ask first.
3. Hell2Pomegranate must be installed. If it is missing or needs repair, Start modded is not shown. Use Setup.
4. The app sends `open "steam://rungameid/1145350"`.

### Start unmodded

Home shows **Start unmodded** beside **Start modded** only when that start is allowed.

1. The library must be the right original, or a known Hell2Pomegranate with the right `.orig.dylib`. If not, use the Steam file check.
2. On Landing, select **Start unmodded**. The app sends the request at once. It does not ask first.
3. Incomplete mod changes do not block a safe unmodded start.
4. With Hell2Pomegranate installed, the app sends `open "steam://run/1145350//--rom_enabled%20false/"`. Mods are off for this session. Hell2Pomegranate still loads.
5. Without Hell2Pomegranate, the app uses the same command as a modded start.

### After the start request

1. The app says only that the request was sent. It shows a wait you can stop. Stopping does not cancel Steam.
2. After one minute, it suggests checking Steam for a message, update, or sign-in.
3. When the game opens, the app matches this start's process and log. An older log never proves the new start.
4. Mod support is on or off only when the log state record says so. `rom: boot done` alone is not enough.
5. If the wrong mod state appears, quit before you load a save. The app does not close the game.
6. While the game is open, you can browse mods and share logs. Mod and Hell2Pomegranate changes wait until it closes.

## 4. Hell2Pomegranate setup

### Find Hades II

The app looks for the Steam version of Hades II when it starts.

1. Open **Setup**.
2. If there is more than one copy, select the copy to use.
3. If the app did not find the game, select **Enter the location of Hades II or its Steam library**.
4. Type or paste the location, and then push Enter.

If the game is on a different drive, connect the drive. Then select **Find Hades II**. The app supports only the Steam version. It only reads the files when it looks for the game.

### Scan the game files

1. Close Hades II.
2. Open **Setup**.
3. Confirm the Hades II location. When it is found, the line shows `[ok]`.
4. Select **Scan the game files**. Cancel is selected first.
5. Select **Scan**. Wait for progress to finish. The app does not change any file.

The scan identifies the two library files and checks the install against the Steam manifest. Install is ready when the active library is the right original, or a known Hell2Pomegranate with the right renamed original. If a file is unknown, or the lists disagree, the result is **cannot tell**. The app does not install, repair, or remove Hell2Pomegranate from an unclear state.

### Install Hell2Pomegranate

Until Hell2Pomegranate is installed, the title is Set up Hell2Pomegranate. Landing shows the next step, why that step is next, and Help. q still quits. The steps are find the game, scan the files, then install Hell2Pomegranate.

After that, Home shows a light green mark at the top right and centered buttons. The 2 in the mark is light orange. Button text is light green, and it is white when highlighted. The buttons are Start modded, Start unmodded, and Browse and manage mods. Browse and manage mods opens Browse mods. Discord and GitHub sit between two light green lines at the bottom left. A narrow window stacks a pair.

1. Close Hades II. Wait until Steam is ready.
2. On Landing, find Hades II if the app has not found it.
3. When the scan question opens, read the location. Cancel is selected first. Select **Scan**.
4. Select **Install Hell2Pomegranate**.
5. Read every path and warning. Cancel is selected first.
6. Select **Install**.

The app keeps the notices and the LGPL source location with the saved release. If the game files are changed or unknown, the app warns you. That warning does not skip the original library check. After a successful install, the setup line leaves Landing.

### Repair Hell2Pomegranate

1. Close Hades II. Wait until Steam is ready.
2. Open **Setup**, and then select **Repair Hell2Pomegranate**.
3. Read the plan. Cancel is selected first.
4. Select **Repair**.

Repair can restore a missing renamed original when Hell2Pomegranate is recognized. If the renamed file is unknown, the app does not change either library.

### Updates

1. Open **Updates**.
2. Read each section: h2macmods, Hell2Pomegranate, and mods.
3. For mods, select the updates you want. **Update all** uses only selected mods.
4. Unconfirmed versions and mods that do not work on Mac stay out unless you include them.
5. Confirm each update. Cancel is selected first. A game start never installs an update.

Mod install from Updates is not available in this build. Use Setup for Hell2Pomegranate when a newer signed release is listed.

### Update Hell2Pomegranate

1. Close Hades II. Wait until Steam is ready.
2. Open **Setup**, and then select **Update Hell2Pomegranate**.
3. Read the plan. Cancel is selected first.
4. Select **Update**.

The renamed original stays. Only the active Hell2Pomegranate library changes.

### Remove Hell2Pomegranate

1. Close Hades II. Wait until Steam is ready.
2. Open **Setup**, and then select **Remove Hell2Pomegranate**.
3. Read the plan. Cancel is selected first.
4. Select **Remove**.

Mods, settings, and saves stay. If Steam already restored the original library, the app can remove only the extra renamed copy.

### Steam file check

1. Open **Setup** or **Troubleshooting**.
2. Select **Read the steps for the Steam file check**.
3. Follow the Steam menu steps in the app. Do not use a Steam link from this app.
4. When Steam finishes, select **Steam is done. Scan the game files again**.

Steam can remove Hell2Pomegranate during the check. After the new scan, the app can say that you need to install or repair Hell2Pomegranate.

If macOS shows **Possible malware, Paste blocked** for a command from the official page, make sure that the command is from that page. Select **Paste Anyway** only if you trust the command. If macOS shows **Malware Detected, Paste Blocked**, stop and report the problem. Do not bypass **Malware Detected**.

### Save backups

The app can copy the full Hades II save folder into a private backup folder. Close the game first. Confirm that Steam Cloud sync is finished. The app does not change your saves. Matching files do not prove that a save will work with different mods. Do not post backups in public places.

1. Open **Landing** or **Troubleshooting**.
2. Select **Back up saves**.
3. Read the warnings. Cancel is selected first.
4. Select **Back up**.

To see backups, select **Open save backups**. To delete one complete unchanged backup, confirm two times. Cancel is selected first each time. The app does not restore backups.

## 5. Operation

### Move between screens

1. Use Up and Down to select a line.
2. Push Enter to open it.
3. To go back, push Esc or q.
4. To see tasks and their results, push a.
5. To close the app, go to the first screen and push Esc or q.

To close the app from a different screen, push Ctrl-C. The app asks you to confirm.

You can also use the mouse.

1. Click a mod row to open its mod card.
2. Click a menu line to use that line.
3. Click Cancel to cancel a question.
4. Wait a short time after the last click.
5. Click Confirm one time.
6. Use the wheel to scroll. The selected row or button stays selected.
7. In Terminal, hold Fn to select text.

Other terminal apps are not tested.

### Use the mod card

1. Open **Installed mods** or **Browse mods**.
2. Select a mod, and then push Enter. A click on a mod row also opens the card.
3. Read the header: the name, the version, and the author. Then read the downloads and the description.
4. Select a button, and then push Enter. The buttons are **Install** or **Uninstall**, **Update**, **Enable** or **Disable**, **Thunderstore**, and **Cancel**.
5. **Install** shows for a mod that is not installed. The other buttons, except **Thunderstore** and **Cancel**, show for an installed mod.
6. **Update** shows only if a newer version can exist. **Thunderstore** shows only if the mod has a page.
7. Each button opens its own question. Cancel is selected first. The card does not change a mod.
8. Push Esc or q to close the card and return to the same place in the list.

If a mod has a problem, the card shows the problem. It then has only **Thunderstore** and **Cancel**. If a button cannot work, such as **Install** for a deprecated mod, the app closes the card and says why.

### Search and filter mods

1. Open **Installed mods** or **Browse mods**.
2. Push `/` to search. Type part of a name, author, or description.
3. Push Esc or Enter to close the search field. The results stay.
4. Push `f` to open search and filters.
5. Select status, category, Mac compatibility, Needs review, deprecated, or NSFW filters.
6. To clear them for this list, select **Restore the default search and filters**.

Installed and Browse keep separate search and filters until you close the app. Deprecated and NSFW filters do not hide installed mods.

### Enable or disable a mod

**Warning: make a backup of your saves before you disable a mod. If a save uses the mod, the change can cause problems with the save.**

1. Make a backup of your saves.
2. Close Hades II.
3. Open **Installed mods**, and then select a mod.
4. Push Space.
5. Read all the changes. They can include other mods.
6. Select **Enable** or **Disable** to change all these mods, or select **Cancel**.
7. Wait a short time, and then push Enter one time.

If the plan changes, the app shows the new plan and selects **Cancel**. Read the new plan before you continue.

To see the keyboard help, push `?`.

The app changes all the mods or puts all of them back. It does not change settings. The change has an effect the next time that you start the game.

## 6. Problems

### See problems and next steps

1. Open **Troubleshooting** and select **See problems and changes that are not complete**, or select **Problems** on Landing.
2. Read each problem, its effect, and the next step.
3. Open Discord from that screen if you need help.

Game file problems also appear on Landing and Setup. You can hide a warning only when it does not affect safety. The app checks again before a new attempt when a change was stuck.

Without the internet, the app uses saved lists and shows their date. Push **r** or **Check for new lists** to try again. Safe actions such as save backups stay available.

### Copy a troubleshooting line

1. Open **Troubleshooting**.
2. Select **Copy a troubleshooting line**.
3. Read the preview. You can hide names of mods that are not on Thunderstore.
4. Select **Copy the troubleshooting line**.
5. Read the warning. Cancel is selected first. Confirm only if you want to replace the clipboard.

The line is readable. Anyone with it can read the data. If it is too long for one Discord message, the app saves the full text in a private file and opens it. Never shorten the line. The check value does not prove the source. If Discord changes the text, paste it as code.

### Compare a troubleshooting line

1. Open **Troubleshooting**.
2. Select **Compare a troubleshooting line**.
3. Paste a line, or enter the path of a line file.
4. Read the comparison. Problems from the other Mac appear first. Local compatibility data is separate.
5. You can show matching data, or save the imported line in a private file if you ask.

The app rejects damaged or incomplete lines. It does not install mods, open links, or look up mods from a line. Unknown does not mean different. A difference does not prove a cause.

### Share logs

1. Open **Troubleshooting**.
2. Select **Share logs**.
3. Select the logs that match the time of the problem. The newest `LogOutput.log` is selected first when it is present.
4. Select **Share the selected logs**.
5. Read the warning. You can open the logs, continue, or cancel.
6. If you continue, the app opens Finder on the log or on a private zip of copies.

The app does not edit, censor, or upload a log. Logs can contain your Mac user name and text from mods.

### The mod list does not open

1. Check your internet connection.
2. In the app, push r.

If there is a saved list, the app uses it. Landing shows the date and time of the last good check. After 24 hours, the mod list is out of date. A failed check does not mean that there are no updates.

If the app cannot find the age of a list, check the clock on your Mac. Then push r.

### Scan again after Steam

1. Close Hades II.
2. Open **Setup** and select **Scan the game files**.
3. Confirm **Scan**. Wait until progress finishes.

**Intact** means the files match the Steam manifest for this version. **Changed** means some files do not match. **Cannot tell** means the app could not complete a reliable check.

If files changed, use Steam: right-click the game > **Properties…** > **Installed Files** > **Verify integrity of game files**. When Steam is done, select **Steam is done. Scan the game files again**.

### The app does not change a mod

If Hades II is open, close it. Then try again.

If a necessary mod is not installed, the app shows its name and does not change the mods.

If the app cannot move a folder, read the message. It puts the mods back if this is safe. Do not delete or replace mod files. The app does not replace a folder that is already there.

### An earlier change is not complete

Do not move or delete mod files.

1. If the game is open, close it.
2. Keep the app open until it completes or undoes the change.

If the app needs your help, it shows the problem and the locations of the files. It keeps all the copies. **Do not delete a copy until you know which files to keep.** After you correct the problem, select **Try to undo the earlier change again**.

If the game opened during the change, the mods might not have loaded correctly in that session.

### A mod has a `!` or `-`

A `!` shows that the folders of a mod need attention. Open the mod card to see the problem. The app does not correct it automatically. Do not delete a copy until you know which copy to keep.

A `-` shows that a mod was removed outside the app. If the app cannot read the mod folders, it does not show this symbol for all mods. It tells you that it cannot check them.

### The version of a mod is not confirmed

The app did not install this version of the mod, or the mod changed outside the app. This does not mean that the mod has a problem. If the saved list has a newer version, the mod card shows **Update**. An update confirms the version.

### Mac compatibility status

The app uses these statuses: **Works**, **Partly works**, **Does not work**, and **Not tested**. **Needs review** is separate. **Not a game mod** means the package is a separate app, not a mod for Hades II.

Automatic checks look for Windows PE files by their contents and for Lua that may start programs or load native modules. Those checks can add Does not work or Needs review. Finding nothing never means Works. If Hell2Pomegranate publishes support data for the version in use, an exact tested file replacement can clear one Does not work result. A known pattern name alone is not enough.

A result applies only to the tested mod, Hell2Pomegranate, and game versions. After an update, read Not tested as "there is no applicable result," not as a pass. If a needed mod does not work, this mod does not work unless the list has an exception. A missing needed mod is a setup problem. Hell2Modding is not counted as a dependency on a Mac.

### Saved mod copies

When you update or remove a mod, the app can save a copy of changed and added files. Settings stay in place. The copies are in the h2macmods folder. Hell2Pomegranate cannot load them.

1. Read the list of files and the space that the copy needs.
2. If the app warns that the update can affect mod data, read the warning. Cancel is selected first.
3. To see a saved copy later, open **Troubleshooting** and select **Saved mod copies**.
4. To delete a copy, select it, then select **Delete this saved copy**. Confirm two times. Cancel is selected each time.

The app never deletes saved copies automatically. Do not delete a copy until you know that you do not need it. The app cannot restore a copy for you at this time.

### The app tells you to make the window larger

Make the Terminal window larger. The app shows the question again and selects **Cancel**. To cancel without a larger window, push Esc or q. If the app tells you to push Esc or q, this closes the app.

### Get help or report a problem

- If you need help, use [Discord](https://discord.gg/KuMbyrN).
- To report a problem or a mod test result, use the [report form](https://github.com/The-Black-Lodge/h2macmods/issues/new?template=report.yml). You can also use it to request an accessibility feature.
- For a security problem, use the [security instructions](https://github.com/The-Black-Lodge/h2macmods/blob/main/SECURITY.md).

Reports on GitHub are public. Do not include logs, saves, or private data. If you include a troubleshooting line, examine it first. The app was not tested with screen readers.

## 7. Privacy and backups

The app downloads the full mod list from Thunderstore. It does not send your list of installed mods. The app saves the mod list on your Mac, so you can use it without the internet. When the app finds an existing mod, it records data about the mod and its files on your Mac. It does not send a request for that mod. To delete the saved lists, open **Troubleshooting** and select **Clear saved lists**.

If you open a link, your browser sends a request to that site. The app asks with Open browser? and shows the address. Cancel is selected first.

## 8. Removal

Use the steps in [Remove Hell2Pomegranate](#remove-hell2pomegranate) and [Remove h2macmods](#remove-h2macmods). Close the game first. Cancel is selected first on each confirm.

If you only want to stop mods for one session, use **Start unmodded** instead of removal.

After removal, Steam **Verify integrity of game files** can restore the original library if a development install left a renamed original.

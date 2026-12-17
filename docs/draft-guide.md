# Draft Mac guide

This is the draft text for the Mac page on the wiki. Do not put it on the wiki before Jowday approves it. Add text for each new function in the same commit.

| Field | Value |
|---|---|
| Draft date | 2026-12-03 |
| App version | The newest release. A copy from the repository shows it with `-dev`, for example `0.1.5-dev`. |
| Hell2Pomegranate version (placeholder) | set when the matching release is chosen |
| Supported terminal apps | Terminal.app (tested in development). Other terminal apps: not tested |

This draft applies to the app in this repository. It does not apply to a release. The instructions are not tested with release files. Replace placeholder versions and addresses only after the final checks (DOC-07).

## CrossOver page notes

The public CrossOver wiki page can stay. The Mac native page is for Steam Hades II on Apple silicon with Hell2Pomegranate. CrossOver is a different path. Draft links for when Jowday publishes the Mac page:

- On the Mac page: "If you use CrossOver instead of the native Mac build, see the CrossOver page on this wiki."
- On the CrossOver page: "If you use the Steam Mac build with Hell2Pomegranate, see the Mac page on this wiki."

Do not edit the public wiki until Jowday approves it (SHIP-07).

## 1. Before installation

You need an Apple silicon Mac with macOS 13.3 or later. You need the Steam version of Hades II.

You do not install Hell2Pomegranate yourself. When you install the first mod that needs Hell2Modding, the app installs Hell2Pomegranate first. The app trusts the game files. If they are not correct, you must correct them, for example with **Verify integrity of game files** in Steam. To install Hell2Pomegranate again, or to remove it, use **Advanced options** on Home.

All text that a user can see is in `localization.en.json`. This includes errors. A release has this English text inside the one app file. To add a language, make `localization.<code>.json` in `~/Library/Application Support/h2macmods/languages`. Use the same groups and names as the English file. A group holds texts, and a group can hold other groups. A missing key uses the English text. A key also uses English when its text drops a `{value}` of the English text. The app chooses the language from the macOS language setting.

## 2. Installation

**Before you use the installer, make sure that you trust its source.** A signature cannot find a changed installer before the first installation. It also cannot stop bad code that the maintainer signs by mistake, or a stolen key.

1. Read the installer before you run it. It is in the [latest release](https://github.com/The-Black-Lodge/h2macmods/releases/latest). The release notes give its SHA-256 and the steps to check it. See [Check the installer](reference.md#check-the-installer).
2. Open Terminal, and run `curl -fsSL https://github.com/The-Black-Lodge/h2macmods/releases/latest/download/install-h2macmods | /usr/bin/perl`. Add ` - --help` to the end of the command for offline help. The installer checks the Mac and macOS version first.
3. It downloads a set app release and checks the SHA-256 in the installer.
4. It installs the app at `~/.local/bin/h2macmods`. It does not replace an unknown file or a link.
5. It asks if you want a shortcut on your Desktop. Double-click **H2MacMods** to open the app in Terminal. When the app starts, the shortcut gets the h2macmods desktop icon. If a different file has that name, the installer does not change it.
6. If `~/.local/bin` is not on PATH, it asks before it changes shell settings. The question uses the Terminal. It does not read the answer from a `curl` pipe.
7. If you say no, or if it cannot ask, it still installs the app. It shows the full path and the manual PATH steps.
8. At the end, it asks if you want to start the app now. You can also open the app with the Desktop shortcut or the full path. After PATH is set, you can open a new Terminal window and type `h2macmods`.

If macOS shows **Possible malware, Paste blocked** for a command from the official page, make sure that the command is from that page. Select **Paste Anyway** only if you trust the command. If macOS shows **Malware Detected, Paste Blocked**, stop and report the problem. Do not bypass **Malware Detected**.

### Update h2macmods

When a newer version is available, Home shows the orange button **Update available** with the new version. The bottom right of the screen shows the version of Hell2Pomegranate in the game (h2pom) and the version of h2macmods that you use (h2mm).

1. Close Hades II. Finish any change that is not complete.
2. On Home, select **Update available**.
3. Read the question. **Cancel** is selected first. Select **Update**.

The app downloads the new version and checks its size, SHA-256, and version, and the signature of the release list. It starts the new version in a check mode that cannot change mods, settings, or game files. Then it keeps the current version as the previous version, puts the new version in its place, and starts it. If a check fails, the app does not change.

Only the copy in `~/.local/bin` can update itself. You can also run the install command again. When the installer replaces a recognized app, it keeps one checked previous copy. Mods, settings, and saves stay.

### Restore the previous h2macmods version

1. Close Hades II. Finish any change that is not complete.
2. Run `curl -fsSL https://github.com/The-Black-Lodge/h2macmods/releases/latest/download/install-h2macmods | /usr/bin/perl - --restore`.

The installer puts the previous copy back without the internet. Mods, settings, saves, and Hell2Pomegranate stay as they are.

### Remove h2macmods

1. Close Hades II. Finish any change that is not complete.
2. Open h2macmods. On Home, select **Advanced options**.
3. Select **Remove H2MacMods and Hell2Pomegranate**, and then select **Remove**.

The app puts the original game library back, and removes all mods, the app file, the Desktop shortcut, and an unchanged PATH line. It keeps a shortcut that you changed. It keeps saves, save backups, config files, and the app data folder. The app data folder also has your other profiles. The app opens this folder in Finder, and the last message shows its path. If you do not need it, delete it.

If the app does not open, use the installer: run `curl -fsSL https://github.com/The-Black-Lodge/h2macmods/releases/latest/download/install-h2macmods | /usr/bin/perl - --remove`. The installer removes the app file, the Desktop shortcut, and an unchanged PATH line. It keeps mods, saves, backups, and Hell2Pomegranate.

### Scan a package (maintainer)

1. Download a package to a temporary folder. Treat it as untrusted.
2. Run `./scan-compatibility path/to/mod.zip --mod Author-Name --version 1.2.3`.
3. Read the JSON result. A problem is not a pass. The scanner never writes Works or Partly works.
4. Do not publish package copies. To open one review issue from a result, run `./open-scan-review --result result.json --dry-run` first.
5. The daily GitHub job schedule stays off until Jowday approves it. Manual runs require the `start-scan` confirm input.

### Make a release (maintainer)

1. Commit and push all changes.
2. Run `./make-release`. The first time, put the line `key = PATH` in `~/.config/h2macmods/make-release.conf`, with the path of the offline release key. Never put a private key in the repository.
3. The tool shows the newest release and the next versions. Push Enter for the patch version, or type 2 for minor or 3 for major. Type y to confirm.
4. The tool runs the tests and builds the release. The app checks the release data with the two public keys in `@RELEASE_KEYS` (release and backup).
5. Read the release notes. Type `e` to change them, `y` to publish, or `n` to stop.
6. After it publishes, the tool checks the downloads, and commits and pushes the new `-dev` version.

For a test version, use `--version 0.1.0-test.1` and `--draft`. For a bad release, use `--mark-bad` with a higher list number. Never replace a published asset.

## 3. Find Hades II

The app looks for the Steam version of Hades II when it starts. It only reads the files. If there is one copy, the app uses it.

If the app does not have the Hades II location, Home shows the steps below the buttons.

1. If there is more than one copy, select the copy to use.
2. If the app did not find the game, select **Enter the location of Hades II or its Steam library**.
3. Type or paste the location, and then push Enter.

If the game is on a different drive, connect the drive. Then select **Find Hades II**. The app supports only the Steam version. At this time, you cannot change the selected copy in the app.

## 4. Start the game

Home shows a light green mark at the top right and centered buttons. The 2 in the mark is light orange. Button text is light green. A highlighted button has white text and a light orange border. The buttons are Start modded, Start unmodded, and Browse and manage mods. Discord and GitHub are between two light green lines at the bottom left.

Both starts are always on Home. A start that the app cannot do now is gray. Selecting it does nothing.

### Start modded

1. Close Hades II if it is already open. Finish or undo incomplete mod changes.
2. On Home, select **Start modded**. The app sends the request immediately. It does not ask first.
3. The app sends `open "steam://rungameid/1145350"`.

Start modded is gray until the app finds Hell2Pomegranate in the game.

### Start unmodded

1. On Home, select **Start unmodded**. The app sends the request immediately. It does not ask first.
2. With Hell2Pomegranate installed, the app sends `open "steam://run/1145350//--rom_enabled%20false/"`. Mods are off for this session. Hell2Pomegranate still loads.
3. Without Hell2Pomegranate, the app uses the same command as a modded start.

The library must be the game's own library, or Hell2Pomegranate with a `.orig.dylib`. Incomplete mod changes do not block a safe unmodded start.

### After the start request

1. The app sends the request to Steam. It does not show a wait.
2. If the game does not open, look in Steam for a message, an update, or a sign-in.
3. When the game opens, the app examines the process and log of this start. An older log never shows the new start.
4. Mod support is on or off only when the log state record says so. `rom: boot done` alone is not sufficient.
5. If the wrong mod state appears, quit before you load a save. The app does not close the game.
6. While the game is open, you can browse mods. Mod changes wait until the game closes.

## 5. Operation

### Move between screens

The app has three screens: Home, Browse mods, and Search and filters.

1. Use the arrow keys to select a line.
2. Push Enter or Space to use it. Space always does the same as Enter. In a question, Esc does the same as Cancel.
3. To go back, push Esc or q.

While the app installs, removes, or changes something, the bottom line is orange and has a spinner. For a mod change, it says what the app does, for example **Switching profile to** and the name. For other work, it says Working... The app ignores keys and clicks until the work is complete. If you push q, the app closes after the work is complete.
4. To close the app, go to Home and push Esc or q.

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

1. Open **Browse mods**.
2. Select a mod, and then push Enter. A click on a mod row also opens the card.
3. Read the header: the name, the version, and the author. Then read the downloads, the Mac compatibility, and the description. If the compatibility result has a reason, it is below the status.
4. Select a button, and then push Enter. The buttons are **Install** or **Remove**, **Update**, **Enable** or **Disable**, **Config**, **Link**, and **Cancel**.
5. **Install** shows for a mod that is not installed. The other buttons, except **Link** and **Cancel**, show for an installed mod.
6. **Update** shows only if a newer version can exist. **Config** shows only if the mod has a config file. **Link** opens the Thunderstore page of the mod. It shows only if the mod has a page.
7. Push Esc or q to close the card and return to the same place in the list.

If a mod has a problem, the card shows the problem. It then has only **Config**, **Link**, and **Cancel**. **Config** shows only if the mod has a config file. If the app cannot install a mod, such as a deprecated mod, the card has no **Install** button. The card text gives the reason.

### Install a mod

1. Close Hades II. While the game is open, the card has no **Install** button.
2. Open **Browse mods**, select a mod that is not installed, and push Enter.
3. In the mod card, **Install** is selected first. Push Enter. The app installs the mod and the mods it needs. It does not ask a second question.
4. If there are warnings, or if a needed mod is disabled, the app asks before it installs. Install is selected first. Read the list of mods to install or enable, the total download size, and the warnings.

Hell2Modding is never installed as a mod. The app downloads each package from Thunderstore and checks the zip. Then it installs the mod and the mods it needs. If a later step fails, it undoes the earlier steps.

If a mod in the plan needs Hell2Modding and Hell2Pomegranate is not in the game, the app installs Hell2Pomegranate first. It does not ask. It downloads the newest final release from the signed list, and checks its size, SHA-256, and signature. It saves the original game library in the h2macmods data folder. It keeps the release file in the `loader-releases` folder. If one of these steps fails, the app does not install the mods, and it shows why.

### Update an installed mod

1. Close Hades II. Finish any change that is not complete.
2. Open **Browse mods**, select an installed mod, and push Enter.
3. In the mod card, select **Update**. This button shows only if a newer version can exist.
4. Read the current and new versions. The mod stays enabled or disabled. Settings in `config/` stay in place.
5. Read which downloads Thunderstore will see. Cancel is selected first on the confirmation.
6. Confirm the update.

The app downloads the new package from Thunderstore and checks it before it changes the mod. Changed files can be saved when records exist. If a later step fails, the app undoes the change.

### Update Hell2Pomegranate and all mods

1. Close Hades II. Finish any change that is not complete.
2. On Home, select the orange button **Update Hell2Pomegranate and mods**. If only one of them has an update, the button says **Update Hell2Pomegranate** or **Update mods**.
3. Read the list of mods, with the current and new versions. Cancel is selected first.
4. Select **Update**.

The app installs Hell2Pomegranate first. Then it updates the mods one at a time. If a step fails, the app stops and shows why.

### Change the config of a mod

Some mods do not have settings in the game. You can change their config in the app.

1. Close Hades II. While the game is open, the app does not change the config.
2. Open **Browse mods**, and select an installed mod.
3. Push `c`. You can also open the mod card and select **Config**. If the mod has no config file, start the game with the mod one time. Then try again.
4. Select a setting, and then push Enter. The app shows what the setting does and its default value.
5. Select a new value, or select **Type a new value**. If you type a value, push Enter to save it, or Esc to go back.
6. The app saves the change immediately. The mod uses it the next time that you start the game.

### Remove a mod

1. Close Hades II. Finish any change that is not complete.
2. Open **Browse mods**, select an installed mod, and push Enter.
3. In the mod card, select **Remove**.
4. If other installed mods need this mod, the app lists them. Cancel is selected first.
5. Select **Remove this mod** to remove only this mod. The app disables the listed mods. Select **Remove all** to also remove the listed mods.

The config files in `config/` stay. Changed files can be saved when records exist. If a step fails, the app shows why.

### Advanced options

1. On Home, select **Advanced options**.
2. Select one of these buttons:
   - **Saves**: back up your saves, or open the folder of save backups.
   - **Misc**: open the mod and log folder, make a desktop shortcut, or add h2macmods to PATH.
   - **Reinstall Hell2Pomegranate**: the app downloads Hell2Pomegranate again and puts it in the game. Close the game first.
   - **Remove H2MacMods and Hell2Pomegranate**: the app asks first. Cancel is selected first. Select **Remove** to put the original game library back, remove all mods, and then remove the app, the Desktop shortcut, and the PATH line. The config files and the app data stay. Select **Remove with config** to also move the config files to the `removed-settings` folder in the h2macmods data folder. The last message tells you anything to do by hand. Then h2macmods closes.
   - **Cancel**: close the question.

**Saves** has these buttons:

- **Back up saves**: the app copies your Hades II saves into a new folder. The name of the folder is the date and time. Close the game first.
- **Open save backups folder**: the app opens the folder of save backups in Finder.

**Misc** has these buttons:

- **Open mod/log folder**: the app opens the Hell2Pomegranate folder in Finder, and selects `LogOutput.log`. To report a problem, send this file. `lovely.log` is in the same folder.
- **Create desktop shortcut**: the app makes the **H2MacMods** shortcut on the Desktop, the same as the installer. If you have this shortcut, the button is **Remove desktop shortcut**. The app removes only a shortcut that did not change.
- **Add h2macmods to PATH**: the app adds the installer's PATH line to the zsh or bash settings file. It saves a copy of the file first. If the file has this line, the button is **Remove h2macmods from PATH**. The app removes only that exact line, and it saves a copy of the file first.

### Use profiles

A profile is a set of mods, their enabled and disabled states, and their config files. The first profile is **default**. Home shows the profile in use at the top left.

1. On Home, select **Profile options**.
2. Select one of these buttons:
   - **Use a different profile**: select a profile. The switch starts immediately. Close the game first.
   - **Make a new profile**: type a name, and then push Enter. To turn on dev mode for the new profile, push Down to go to **[ ] Dev mode**, and push Enter to check it. Then select **Enter: save**. The app switches to the new profile immediately. A new profile has no mods. Close the game first.
   - **Rename this profile**: type the new name of the profile in use, and then push Enter.
   - **Remove a profile**: select a profile that is not in use, and then select **Remove**. The app does not delete its files.
   - **Toggle dev mode for this profile**: turn dev mode on or off for the profile in use. Each profile has its own setting. When it is on, Home shows (DEV) before the name of the profile. With dev mode on, Hell2Pomegranate loads mods in development from the folders in **Include folders**. Changes apply on game restart. Close the game first.

Each profile has its own copy of its mod files. If two profiles use the same mod version, the app downloads it only one time.

### Select the folders for dev mode

1. Turn on dev mode for the profile. See the steps above.
2. On Home, select **Developer options**.
3. Select **Include folders** or **Exclude folders**. Hell2Pomegranate searches the include folders and their subfolders for mod projects. It skips the exclude folders and their subfolders.
4. To add a folder, select **Add a folder**. Type the path, and then push Enter. The path must start with `/` or `~/`.
5. To change or remove a folder, select it. Then select **Change the folder** or **Remove the folder**.
6. After you add or change an include folder, the app looks for the mods that your local mods need. If mods are missing, select **Install** to install them, or **Not now**. The app also does this when you turn on dev mode.

Close the game first. Changes apply on game restart.

### Install a mod from a file or GitHub in dev mode

Use this to install a beta version of a mod that is not on Thunderstore yet. The mod must be a Thunderstore package: a zip file with a `manifest.json` file that gives its namespace, name, and version. The Thunderstore CLI (`tcli`) makes these files. The name of the file has no effect. It can be a file on your Mac, an asset of a GitHub release, or a GitHub Actions artifact.

1. Turn on dev mode for the profile. See the steps above.
2. On Home, select **Developer options**.
3. Select **Install a mod from a file or address**.
4. Drag the zip file from Finder into the box. You can also type or paste its path. A typed path must start with `/` or `~/`.

   For a GitHub release, paste the address of the release page, such as `https://github.com/OWNER/REPO/releases/tag/TAG`.

   For a GitHub Actions artifact, paste the address of the workflow run, such as `https://github.com/OWNER/REPO/actions/runs/RUN_ID`.
5. Push Enter. If the release or the run has more than one file, select the file.
6. Read the question. It shows the mods that the app will install or change, and the warnings.
7. To install the mod, select **Install**.

The app checks the file in the same way as a Thunderstore download. For a release, the size and SHA-256 must agree with GitHub.

**Note: GitHub sends artifacts only to a user who is logged in. Before you use an artifact, install the GitHub command `gh` with Homebrew. Then run `gh auth login` in Terminal.**

An artifact expires after some days. If all the artifacts of a run are expired, start the workflow again. The mods that the mod needs come from Thunderstore. If the mod is installed, the new version replaces it. The app saves a copy of the files that the mod changed or added. The Mac compatibility of the mod is Not tested. The app offers an update only when Thunderstore has a newer version.

### Search and filter mods

1. Open **Browse mods**.
2. Push `/` to search. Type part of a name, author, or description. The best match comes first: a match in the name, then in the author, then in the description. The matching text has a yellow highlight.
3. Push Enter to close the search field. The results stay. You can also push Up or Down to close the field, keep the results, and move in the list. A click on the screen also closes the field and keeps the results.
4. Push Esc to clear the search. If the search field is closed, Esc clears the search before it goes back.
5. Push `f` to open search and filters.
6. Use the arrow keys or the mouse to select a filter button. Each select changes it: blank, then include (green ✓), then exclude (orange ✗), then blank again.
7. To put the defaults back, select **Restore defaults**.

Each filter is a button with one of three states. A green check (✓) includes only mods that have the filter. An orange X (✗) hides mods that have the filter. A blank button has no effect. Select a button to change it from blank, to include, to exclude, and then to blank again. The filters are in groups: Status, Categories, and Content (Deprecated, then NSFW). If a group has included filters, a mod must have one of them. An installed mod with an update has two statuses: Enabled or Disabled, and Update available. Update available uses the same test as the **Update** button on the mod card. The NSFW button is pink red. All filters start blank, but Deprecated and NSFW start as exclude. Browse mods keeps the search and filters until you close the app. Exclude on Deprecated and NSFW does not hide installed mods.

### Enable or disable a mod

**Warning: make a backup of your saves before you disable a mod. If a save uses the mod, the change can cause problems with the save.**

1. Make a backup of your saves.
2. Close Hades II.
3. Open **Browse mods**, select an installed mod, and push Enter or Space.
4. In the mod card, select **Enable** or **Disable**.
5. Read all the changes. They can include other mods.
6. Select **Enable** or **Disable** to change all these mods, or select **Cancel**. Esc does the same as Cancel.
7. Wait a short time, and then push Enter or Space one time.

If the plan changes, the app shows the new plan and selects **Cancel**. Read the new plan before you continue.

The app changes all the mods or puts all of them back. It does not change settings. The change has an effect the next time that you start the game.

## 6. Problems

### The mod list does not open

1. Check your internet connection.
2. In the app, push r.

If there is a saved list, the app uses it. Browse mods shows the date and time of the last good check. After 24 hours, the mod list is out of date. A failed check does not mean that there are no updates.

If the app cannot find the age of a list, check the clock on your Mac. Then push r.

### The app does not change a mod

If Hades II is open, close it. Then try again.

If a necessary mod is not installed, the app shows its name and does not change the mods.

If the app cannot move a folder, it puts the mods back if this is safe. Do not delete or replace mod files. The app does not replace a folder that is already there.

### An earlier change is not complete

Do not move or delete mod files.

1. If the game is open, close it.
2. Keep the app open until it completes or undoes the change.

If the app needs your help, it shows the problem and the locations of the files on Home. It keeps all the copies. **Do not delete a copy until you know which files to keep.** After you correct the problem, select **Try to undo the earlier change again**.

If the game opened during the change, the mods might not have loaded correctly in that session.

### A mod has a `!`

A `!` shows that the folders of a mod need attention. Open the mod card to see the problem. The app does not correct it automatically. Do not delete a copy until you know which copy to keep.

If the app cannot read the mod folders, it does not say that mods were removed.

### The version of a mod is not confirmed

The app did not install this version of the mod, or the mod changed outside the app. For example, you put a beta version from GitHub in the mods folder. This does not mean that the mod has a problem. The app offers an update only if Thunderstore has a newer version than the one in the mod manifest. Before an update or removal, it saves a copy of the files that it did not install. If the saved list has a newer version, the mod card shows **Update**. An update confirms the version.

### Mac compatibility status

The app downloads the compatibility list, so new results arrive without an app update. Each result is scanned or tested. A scanned result means that a person and a tool examined the mod files, but nobody started the game. A tested result means that a person used the mod in the game on a Mac.

The **C** column in Browse mods shows the status of the installed version, or of the latest version if the mod is not installed. The second line of the list is a key to the marks:

| Mark | Status | Meaning |
|---|---|---|
| ★ (green) | Works | Tested in the game with your Hell2Pomegranate version and game version |
| ● (green) | No problems found | Scanned. It should work. |
| ◐ (orange) | Partly works | Some features do not work. The mod card says which. |
| ✗ (red) | Does not work | The mod, or a mod that it needs, cannot work on a Mac |
| ⊘ (dim) | Not a game mod | A separate app, not a mod for Hades II |
| (blank) | Not tested | The list has no result for this version |

**Needs review** is separate. A local build of Hell2Pomegranate has no known version, so tested results do not apply to it.

The compatibility scanner looks for Windows PE files by their contents. It also looks for Lua that can start programs or load native modules. Those checks can add Does not work or Needs review. When the scanner finds nothing, that does not mean Works.

A result applies only to the tested mod, Hell2Pomegranate, and game versions. After an update, read Not tested as "there is no applicable result," not as a pass. If a needed mod does not work, this mod does not work unless the list has an exception. A missing needed mod is a setup problem. Hell2Modding is not counted as a dependency on a Mac.

### Saved mod copies

When you update or remove a mod, the app can save a copy of changed and added files. The config stays in place. The copies are in the `mod-copies` folder in the h2macmods data folder. Hell2Pomegranate cannot load them.

1. Read the list of files and the space that the copy needs.
2. If the app warns that the update can affect mod data, read the warning. Cancel is selected first.

The app never deletes saved copies. Do not delete a copy until you know that you do not need it. At this time, the app does not show the copies, and it cannot restore them.

### The app tells you to make your terminal larger

The window has fewer than 20 columns or 5 lines. Make the Terminal window larger. If a question was open, the app shows it again, selects **Cancel**, and examines the plan again. To close the app, push Esc or q.

### Get help or report a problem

- If you need help, use [Discord](https://discord.gg/KuMbyrN).
- To report a problem or a mod test result, use the [report form](https://github.com/The-Black-Lodge/h2macmods/issues/new?template=report.yml). You can also use it to request an accessibility feature.
- For a security problem, use the [security instructions](https://github.com/The-Black-Lodge/h2macmods/blob/main/SECURITY.md).

Reports on GitHub are public. Do not include logs, saves, or private data. The app was not tested with screen readers.

## 7. Privacy

The app downloads the full mod list from Thunderstore. It does not send your list of installed mods. The app saves the mod list on your Mac, so you can use it without the internet. When the app finds an existing mod, it records data about the mod and its files on your Mac. It does not send a request for that mod.

If you open a link, your browser sends a request to that site. The app asks with Open browser? and shows the address. Cancel is selected first.

## 8. Removal

To remove h2macmods, use the steps in [Remove h2macmods](#remove-h2macmods). Close the game first.

If you only want to stop mods for one session, use **Start unmodded** instead of removal.

# h2macmods reference

Created by Jowday. This document has all the details about the app. The [README](../README.md) has only the install and start steps.

h2macmods is a Terminal app for Mac. Use it to browse [Thunderstore](https://thunderstore.io/c/hades-ii/) Hades II mods, install and remove mods with Hell2Pomegranate, and start the game modded or unmodded.

The app is one Perl script. It uses only the tools that macOS includes. You do not have to install other software.

## Language

All text that a user can see is in `localization.en.json`. This includes screens, menus, dialogs, the key line, and errors. A release has this English text inside the one app file. A checkout reads the file from the folder of the script.

To add a language, make `localization.<code>.json` in `~/Library/Application Support/h2macmods/languages`. Use the same groups and names as the English file. A group holds texts, and a group can hold other groups. Each name has only the characters a to z, 0 to 9, and an underscore. The app uses the first language in the macOS language setting. A missing key uses the English text. A key also uses English when its text drops a `{value}` of the English text or asks for another value. A bad language file does not stop the app. A missing or damaged English text stops the app before it changes any data.

A count text is a group that has only `one` and `other`. A value has the form `{name}`. Commands, file names, product names, and the status words of the compatibility list stay in English.

**User summary:** supported on Apple silicon, macOS 13.3 or later, Steam Hades II. Install with the `curl` command in the [README](../README.md). Use the installer to update or remove the app. Privacy: the app does not send your installed mod list. License: [MIT](../LICENSE). Links: [Discord](https://discord.gg/KuMbyrN), [wiki](https://sgg-modding.github.io/Hades2ModWiki/), [repository](https://github.com/The-Black-Lodge/h2macmods). Full draft steps: [docs/draft-guide.md](draft-guide.md).

## Supported Macs

The app and its installer support the Steam version of Hades II on an Apple silicon Mac with macOS 13.3 or later. The installer labels other macOS versions as not tested when the version is still new enough.

## Start the app

To get the mod list, connect to the internet. Then open Terminal, go to the h2macmods folder, and run this command:

```sh
./h2macmods
```

The app opens immediately. Then it opens the saved mod list and checks for a new list in the background. You can close the app at any time. If the check fails, the app uses the last good list.

## Compatibility scanner

`scan-compatibility` checks a mod zip with the same content rules as the app. It needs no GitHub access. It never runs package files and never changes the public list. Results are Not tested, Does not work, or could_not_check. Use `--validate` to check a result file. `open-scan-review` validates a result and can open one GitHub review issue. The daily scan workflow is present but its schedule stays off until Jowday approves a start.

## Release tool

`make-release` builds checked release files for a final or test version. Without `--version`, it shows the newest release and the next patch, minor, and major versions. Push Enter for the patch version, or type 2 or 3. Then type y to confirm. The tests and the build start only after you confirm. Use `--version` for a test version or for the first release. It runs the automatic tests and sets the version. It writes the app as one file, with the code from `lib/` and the English text inside it. It also writes the installer, the checksum, LICENSE, and the signed release data. It scans for private paths. It downloads the signed release data of the newest release from GitHub, and checks its signature. That data has all earlier releases. The new data keeps them and gets a higher number. To use a file instead, give it with `--previous`. Use `--first` only for the first release. Without `--outdir`, the tool makes a new folder in the temporary folder, and shows where it is. After it publishes a final release, it sets the version of the app in the repository to that version with `-dev`, for example `0.1.5-dev`. A copy that runs from the repository shows this version at the bottom right, and it is never offered updates. It can create a GitHub draft with `--draft`. Real release keys are not in this repository. The tool reads the path of the key from `--key`, or from the line `key = PATH` in `~/.config/h2macmods/make-release.conf`. That file is outside the repository, so the path is never committed.

In a terminal, the tool also publishes a final release. Before the tests, it checks that all changes are committed and that the commit is on GitHub. After the build, it shows draft release notes. The changes in the notes are the commit titles since the last release, without commits about the release tool. Type `e` to change the notes in your editor, `y` to publish, or `n` to stop. After it publishes, it downloads the app, the installer, and the release data, and compares them with the built files. Then it commits and pushes the new `-dev` version of the repository copy. Without a terminal, or with `--no-publish`, the tool only builds, and does not change the repository copy.

The release notes include the SHA-256 of the installer and the steps to check the installer before you run it. The repository uses immutable releases, so GitHub does not let anyone change or replace the files of a published release.

`--rebuild VERSION --outdir DIR` builds the app, the installer, and LICENSE of a published version again. It does not need the key, does not run the tests, and does not write release data. Use `--repo DIR` to give a clean copy of the release tag. The same tag and version always give the same files. After each published release, the GitHub Actions job `Release attestation` builds the two files again from the tag. If they are the same as the published files, it makes a GitHub build attestation for them. If they are different, the job fails and makes no attestation. To make an attestation for an earlier release, start the job by hand and give its tag.

## App updates

The app reads the signed list of h2macmods releases from the newest GitHub release. If a newer final version is available, Home shows the orange button **Update available** with that version. The app does not offer a bad release, or the version that you restored past with `--restore`. A copy from the repository is never offered an update. The bottom right of the screen shows the Hell2Pomegranate version in the game (h2pom), then the app version (h2mm). It shows "unknown" for a Hell2Pomegranate that is not a release, such as a local build.

The app never updates automatically. Before an update, it checks that Hades II is closed and that no change is incomplete. It downloads the new version, and checks its size, SHA-256, and version. It starts the new version in a check mode that cannot change mods, settings, or game files. Then it saves the current version as the checked previous version, puts the new version in its place in one step, and starts it. The new version shows its version number. If a check fails, the app does not change. Only the copy in `~/.local/bin` updates itself. Another copy tells you to run the install command.

## Installer

`install-h2macmods` installs a checked app release at `~/.local/bin/h2macmods`. Read it before you run it. See [Check the installer](#check-the-installer). The install command is `curl -fsSL https://github.com/The-Black-Lodge/h2macmods/releases/latest/download/install-h2macmods | /usr/bin/perl`. To give the installer an option, add ` - ` and the option after `perl`. For example, add ` - --help` for offline help. The installer asks if you want the shortcut `H2MacMods.command` on the Desktop. It does not replace a different file with that name. If the old shortcut `h2macmods.command` is there, the installer gives it the new name. It checks the Mac and macOS version before it changes any file. It checks the release SHA-256 that is built into the installer. It does not replace an unknown file or a link at that path. When it replaces a recognized app, it keeps one checked previous copy. Use `--restore` to put that copy back. If `~/.local/bin` is not on PATH, it asks before it changes zsh or bash settings. It reads that answer from the Terminal, not from a `curl` pipe. If you refuse or it cannot ask, it still installs the app and shows the full path. To remove the app without the installer, use **Remove H2MacMods and Hell2Pomegranate** in **Advanced options**. Use `--remove` to remove the app file and the Desktop shortcut. Removal keeps a shortcut that you changed. It also keeps mods, saves, backups, and Hell2Pomegranate.

If macOS shows **Possible malware, Paste blocked** for an install command from the official page, make sure that the command is from that page. Select **Paste Anyway** only if you trust the command. If macOS shows **Malware Detected, Paste Blocked**, stop and report the problem. Do not bypass **Malware Detected**.

### Check the installer

You can download the installer and check it before you run it. Use the version of the release, for example `0.3.1`, in place of `VERSION`:

```sh
curl -fsSLo install-h2macmods https://github.com/The-Black-Lodge/h2macmods/releases/download/vVERSION/install-h2macmods
less install-h2macmods
shasum -a 256 install-h2macmods
/usr/bin/perl install-h2macmods
```

The release notes of each release give the SHA-256 of its installer. `shasum` must show the same value. If it shows a different value, do not run the installer.

GitHub Actions builds the app and the installer again from the public code of each release tag. It makes a build attestation only if the files are the same as the published files. If you have the [GitHub CLI](https://cli.github.com), run `gh attestation verify install-h2macmods --repo The-Black-Lodge/h2macmods`. The command shows the workflow and the commit that built the file. An attestation shows where a file comes from. It does not show that the code is safe. Read the installer to know what it does.

The command `curl ... | /usr/bin/perl` is safer than `curl ... | sh` if the download stops early. Perl reads and compiles the full script before it runs any part of it, so a partial download stops with an error and does nothing.

## Keys and mouse

While the app installs, removes, or changes something, the bottom line is orange and has a spinner. For a mod change, it says what the app does, for example **Switching profile to** and the name. For other work, it says Working... The app ignores keys and clicks until the work is complete. If you push q, the app closes after the work is complete.

| Key | Function |
|---|---|
| Up / Down | Select the previous or next mod or line |
| Page Up / Page Down (Fn+Up / Fn+Down) | Move one page |
| Home / End (Fn+Left / Fn+Right) | Select the first or last mod or line |
| Enter or Space | Use the selected line or button, or open the card of the selected mod. Space always does the same as Enter. |
| Tab | Change the sort order and go to the top of the list |
| / | Search the current list |
| f | Open search and filters |
| c | Open the settings of the selected mod, if it is installed |
| r | Check for new lists |
| Esc or q | In a question, do the same as Cancel. On other screens, go back. On the first screen, close the app. |
| Ctrl-C | Ask to close the app |

Terminal can use the Page Up, Page Down, Home, and End keys to move its own window. If this occurs, hold Shift when you push the key.

You can also use the mouse.

- Click a mod row to open its mod card.
- Click a menu line to use that line.
- Click Cancel to cancel the question.
- Click Confirm to confirm the question.
- Use the wheel to scroll the list or the question text. In the mod list, the wheel selects the row under the pointer. In question text, the selected button stays selected. Advanced options, Saves, and Misc have one button on each line. There, the wheel moves the selection up and down, the same as the Up and Down keys.
- In a question with a text box, you can click the buttons while you type. **Enter: save** does the same as Enter, and **Esc: cancel** does the same as Esc.
- Move the pointer onto a Home button to highlight it. The button text turns white, and its border turns light orange. When you push a movement key or open a different screen, the highlight goes away.

Wait a short time after the last click. Then click Confirm one time. Clicks on Confirm that arrive together do nothing. Moving the pointer does not restart the wait.

The app turns on mouse reporting while it is open. It turns mouse reporting off when it closes. In Terminal, hold Fn to select text. To select text for longer, turn off Allow Mouse Reporting in the View menu. Other terminal apps are not tested.

## Use the screens

The app has three screens: Home, Browse mods, and Search and filters.

- **Home** is the first screen. It has these rows of buttons: **Start modded** and **Start unmodded**; **Browse and manage mods** and **Profile options**; **Developer options** and **Advanced options**. **Profile options** opens the profiles question. See [Profiles](#profiles). It also has Discord and GitHub at the bottom left. The app asks before it opens a page.
- **Browse mods** shows all mods that the app does not hide. Push Enter or click a mod row to open the mod card.
- **Search and filters** opens when you push `f` in Browse mods.

The mod card shows the name, the version, and the author in its header. The text shows the downloads, the Mac compatibility, and the description. The Mac compatibility line gives the status. If the result has a reason, the reason is on the next line. If a needed mod causes the status, the card gives the name of that mod. The card has these buttons:
The buttons are on one line, without boxes, so that all of them fit in a window that is 80 columns wide. The arrow and the color show the selected button.


- **Install** or **Remove**
- **Update**
- **Enable** or **Disable**
- **Config**
- **Link**
- **Cancel**

**Remove**, **Update**, and **Enable** or **Disable** show only for an installed mod. **Update** shows only if a newer version can exist. **Config** shows only for an installed mod that has a config file. **Link** shows only if the mod has a Thunderstore page. For a mod that is not installed, **Install** is selected first. While Hades II is open, **Install** does not show.

- **Install** plans the newest version and the mods that it needs. It does not install Hell2Modding. If the plan has warnings or must enable a disabled mod, the app shows the sizes and warnings. Then it asks, with Install selected first. If not, it does not ask again. The app downloads each package from Thunderstore, checks the zip, and then installs the mods. If a later step fails, the app undoes the earlier steps.
  - If a mod in the plan needs Hell2Modding and Hell2Pomegranate is not in the game, the app installs Hell2Pomegranate first. It does not ask. It uses the newest final release from the signed list that this app version supports. It checks the size, the SHA-256, and the signature of the download. It saves the original game library before it puts Hell2Pomegranate in its place. If one of these steps fails, the app does not install the mods, and it shows why.
- **Update** keeps the mod enabled or disabled, and keeps its config. It tells you which downloads Thunderstore will see. After you confirm, the app downloads the new package and checks it before it changes the mod.
- **Remove** asks before it removes the mod. Cancel is selected first. If other installed mods need this mod, the question lists them. **Remove this mod** removes only this mod, and disables the listed mods. **Remove all** removes this mod and the listed mods. The config stays.
- **Enable** and **Disable** open their own question, with Cancel selected first.
- **Config** opens the config of the mod. See [Mod config](#mod-config).
- **Link** asks before it opens the Thunderstore page of the mod in your browser.

The list keeps its position and sort order until you close the app. If the selected mod leaves the list, the app selects the nearest mod.

### Mod config

Hell2Pomegranate keeps the config of each mod in `config/Namespace-Name.cfg` in the mods folder. The mod makes this file the first time that the game starts with the mod. To open the config, select **Config** on the mod card, or select an installed mod in the list and push `c`.

- The list has one button for each setting, with its value now. If the file has more than one section, the section is before the key.
- Select a setting to see its description, section, type, default value, permitted values, and value now.
  - A true or false setting has a button for the other value. A setting with permitted values has a button for each other value.
  - Other settings have **Type a new value**. Type the value, and then push Enter to save it. Esc goes back to the setting and does not save.
  - **Use the default value** shows only if the value now is not the default value.
- The app saves each change immediately. Then it shows the list again. The mod uses the new value the next time that you start the game.
- The app checks each value before it saves it. A true or false setting must be `true` or `false`. A whole number must be in the range of its type, with no `+`. A number can have a decimal point and an exponent. A value cannot start or end with a space. If the value is not correct, the app shows why and does not change the file.
- The app changes only the value. All other text in the file stays the same. The new file replaces the old file in one step and keeps its permissions.
- While Hades II is open, the app does not change the config. The game can write the file again.
- If the file changed after the app read it, the app shows the config again and does not save.
- The app does not read a config file that is a link or is not a file. It also does not read a file larger than 1 MB, or text that is not UTF-8. It also does not read a `config` folder that is a link.

There is no status line, Activity screen, or keyboard help. The last line of each screen shows the keys. When you type text, that line shows the text. The app does not show tasks that are in progress, or their results. When a task is complete, the app does not move you to a different screen.

### Home

Home shows the name of the profile in use at the top left, for example **Profile: default**. If dev mode is on for that profile, the label is **Profile: (DEV)** and the name. If the app cannot find which profile is in use, it shows **Profile: needs attention**. Home shows a light green mark at the top right. The 2 in that mark is light orange. The buttons are centered, and their borders and text are light green. The highlighted button has a light orange border and white text. The buttons in a question work the same way. A button that cannot be used stays gray. Discord and GitHub are between two light green lines, above the keys. A narrow window stacks a pair of buttons.

**Developer options** is next to **Advanced options** on Home. When dev mode is off for the profile in use, it is gray, and selecting it does nothing. Without color (NO_COLOR), its label says not available. It does not turn dev mode on or off. **Profile options** does that. Developer options shows the name of the profile in use. It has these buttons:

- **Include folders** shows the folders that Hell2Pomegranate searches for mod projects, with their subfolders. This is the `IncludePaths` setting.
- **Exclude folders** shows the folders that the search skips, with their subfolders. This is the `ExcludePaths` setting.
- **Install a mod from a file or address** installs a mod that is not from Thunderstore. See [Install a mod from a different source](#install-a-mod-from-a-different-source).
- **Open mod/log folder** opens the Hell2Pomegranate folder in Finder, the same as the button in Misc. Developer options stays open.
- **Close** closes the question.

Each folder list shows one folder on each line. Select **Add a folder** to type a new folder. The path goes in a box with **Folder** in its top border. While you type, the border is light orange, and a block shows where the next letter goes. The profile name box works the same way, with **Name** in its border. Select a folder to change it or remove it. A folder path must be absolute or start with `~/` (your home folder). It cannot have a `;` in it, and each folder can be in a list one time. The app saves the list in the setting, with `;` between the folders. Other text in the file does not change. **Back** goes back one question. Changes apply on game restart. Close the game first.

After you add or change a folder in **Include folders**, the app looks for the mods that the local mods in that folder need. It also does this for all the include folders when you turn on dev mode. The search uses the same rules as Hell2Pomegranate: it finds each `thunderstore.toml` file in the folder and its subfolders, it does not follow links, and it skips the exclude folders. It reads the mods in `[package.dependencies]`. It does not show:

- Hell2Modding.
- A mod that a local mod in an include folder gives. Hell2Pomegranate loads the local mod in its place.
- A mod that is installed and enabled, with the necessary version or a newer one.

If mods are missing, the app shows **Install the needed mods**, with each step and the download size. A disabled mod is enabled, or updated and enabled. The install also gets the mods that each mod needs. **Install** installs them. **Not now** goes back one question. If the Thunderstore list is not loaded, or a mod is not on Thunderstore, the app gives the names. If no mod is missing, the app shows nothing.

#### Install a mod from a different source

Mod authors often publish beta versions on GitHub before Thunderstore. In dev mode, **Install a mod from a file or address** in Developer options installs one of these versions. Without dev mode, a mod that is not on Thunderstore cannot be installed.

The source is a Thunderstore zip file on the Mac, a GitHub release, or a GitHub Actions artifact. Drag the file from Finder into the box, or type or paste its path or address. Then push Enter. A dropped or pasted path never counts as Enter.

- A typed path must start with `/` or `~/`. A relative path is not accepted.
- Terminal adds a backslash before a space or special character in a dropped path. If the text is not the path of a file, the app removes these backslashes and tries again. Thus a typed path with spaces and no backslashes also operates.
- The app removes quotes around the path, and spaces and new lines at its ends.
- The path must go to a file, not to a link or a folder. For a folder with a `manifest.json` file, the message says that it is probably an unzipped package. For a mod folder, add it to **Include folders**.

The app copies the file into a new download folder, and the checks use only the copy. The file must be a valid Thunderstore package with the name `Namespace-Name-Version.zip`. The `name` and `version_number` in its `manifest.json` must agree with that name. The app does not ask for a namespace. It uses all the package checks of a Thunderstore download. A browser or macOS can add a number to the name, such as `A-Mod-1.0.0 (1).zip` or `A-Mod-1.0.0 2.zip`. The app removes one such number.

A GitHub release address must be `https://github.com/OWNER/REPO/releases/tag/TAG`. Other addresses, such as a `/releases/download/` address, are not accepted. The app gets the release from the GitHub API, without a token. It uses only the assets with a package name. If there is more than one, you select one. If there is none, the app says that the release has no Thunderstore package. The app downloads the asset from `github.com`, and the size must agree with GitHub. If GitHub gives a SHA-256 digest, it must agree with the download too. Then the app checks the package in the same way as a file.

A downloaded GitHub Actions artifact is a zip around the package zip. If the zip has only one file, and that file has a package name, the app uses the package in it. Then the name of the outer file has no effect. The app removes only one zip around the package.

A GitHub Actions address must be `https://github.com/OWNER/REPO/actions/runs/RUN_ID`, where `RUN_ID` is a number. GitHub sends artifacts only to a user who is logged in, also for a public repository. Thus the app uses the token of the `gh` command:

- The app looks for `gh` only at `/opt/homebrew/bin/gh` and `/usr/local/bin/gh`, not in `PATH`. The real file must be in the same folder, and only its owner can change it.
- If `gh` is not there or is not logged in, install it, and then run `gh auth login` in Terminal.
- The app keeps the token only in memory. It does not save the token, put it in a log, or show it.
- The token goes to `curl` on its input, not in its arguments, and only to `api.github.com`. `curl` does not send it after a redirect to a different host.

The app uses only the artifacts that are not expired and have a package name. If there is more than one, you select one. GitHub removes an artifact after some days, and some workflows keep it for only one day. If all the packages of a run are expired, the app says so. Start the workflow again to make a new artifact. The download can be a wrapper or the package itself. The package name must agree with the artifact name. The size limit is the artifact size from GitHub, and a SHA-256 digest must agree when GitHub gives one.

Then the app shows one question with the full plan. Cancel is selected first. The needed mods come from Thunderstore. If a needed mod is not on Thunderstore, the question gives its name, and it is not installed. If the mod is installed, the new version replaces it, also when the new version is older. The mod stays enabled or disabled, and the app saves a copy of the files that the mod changed or added. If the new version is older, or the installed version is from Thunderstore, the question shows a warning.

The app does not put the zip in the package cache, and it does not take a zip from the cache. A version from a different source can have different files than the same version on Thunderstore. The compatibility list does not apply to the mod, so its Mac compatibility is Not tested. The mod card shows the source. The app offers an update only when Thunderstore has a newer version.

Both starts are always on Home. You do not have to scan the game first. A start that the app cannot do now is gray, and selecting it does nothing. Without color (NO_COLOR), its label says not available. The first start that is not gray has a right arrow. Before you select a line, the arrow moves to Start modded if that start becomes available.

- Start modded is gray until the app finds Hell2Pomegranate in the game.
- Start unmodded turns Hell2Pomegranate off, unless a library check found only the original library.
- After a start, both starts are gray until the game closes.

A start sends one Steam start request. There is no question first. After the request, the app waits, and it does not say that the game opened. It examines only the log and process of this start. `rom: boot done` alone does not show that mods are on. While the game is open, the app does not change mods.

If the app does not have the Hades II location, Home shows the steps to find it below the buttons.

If there is an update for Hell2Pomegranate or for installed mods, Home shows an orange button below the h2macmods update button. Its label is **Update Hell2Pomegranate and mods**, **Update Hell2Pomegranate**, or **Update mods**.

- Hell2Pomegranate has an update if the newest final release in the signed list is newer than the installed version. A local build does not get updates.
- A mod has an update if the saved Thunderstore list has a newer version. This is the same test as the **Update** button on the mod card. It includes disabled mods, and mods with a version that the app cannot confirm.

Select the button to see the question. Its title is the label with a question mark. It lists each mod, with the current and new versions. It also shows disabled mods that the update would enable, and warnings. Cancel is selected first. The app does not ask while Hades II is open or while a change is not complete.

Select **Update** to install Hell2Pomegranate first, with the same steps as **Reinstall Hell2Pomegranate**. Then the app updates one mod at a time, with the same steps as the mod card. After each mod, it reads the mod records again. If a mod is current by then, the app skips it. If a step fails, the app stops, and shows which step failed and why. Steps that are complete stay complete.

### Advanced options

Select **Advanced options** on Home to open a question with these buttons:

- **Saves** opens a question with the save buttons below.
- **Misc** opens a question with the folder, shortcut, and PATH buttons below.
- **Reinstall Hell2Pomegranate** downloads the newest Hell2Pomegranate release from the signed list, checks it, and puts it in place of the active library. The renamed original does not change. If Hell2Pomegranate is not installed, this installs it.
- **Remove H2MacMods and Hell2Pomegranate** asks first, with Cancel selected. The buttons are **Cancel**, **Remove**, and **Remove with config**. Both remove buttons put the original game library back and remove all installed mods. **Remove** keeps the config files in `config/`. **Remove with config** moves everything in `config/` to a new folder in `removed-settings` in the h2macmods data folder. The name of the folder is the date and time. It does not delete the config files. If the renamed original is missing, the app does not change the game, and it does not remove the app.

  After the game and the mods, it removes the app at `~/.local/bin/h2macmods` and its checked previous copy, the same as `install-h2macmods --remove`. It removes the app file only if it is h2macmods, and never follows a link. It removes the Desktop shortcut only if it has the exact text that the installer or the app wrote. It removes only the exact PATH line that the installer or the app added, and saves a copy of the settings file first. It looks in each file that the installer can change: `.zshrc` (also in `ZDOTDIR`), `.bash_profile`, `.bash_login`, and `.profile`. So it finds the line also if you use a different shell since the install. If it cannot remove the PATH line, it shows the two lines to delete by hand. A problem with the app, the shortcut, or the PATH line does not stop the other two. The message tells what to do by hand. The app data folder stays, because it has the save backups and the other profiles. The app opens it in Finder, so you can delete it if you do not need it. The message shows its path. If the installed copy removed itself, h2macmods closes when you close the message. A copy from the repository removes the installed copy, the shortcut, and the PATH line, but it does not remove itself.
- **Cancel** closes the question.

**Saves** has these buttons:

- **Back up saves** copies the Hades II save folder (`~/Library/Application Support/Supergiant Games/Hades II`) into a new folder. The name of the folder is the date and time. The app checks each copy. It does not change the saves. Close the game first.
- **Open save backups folder** opens the folder that holds the backup folders in Finder.
- **Cancel** closes the question.

**Misc** has these buttons:

- **Open mod/log folder** opens the Hell2Pomegranate folder (`~/Library/Application Support/Hell2Pomegranate`) in Finder. The logs are at the top of this folder: `LogOutput.log` and `lovely.log`. If `LogOutput.log` is there, Finder selects it, so you can send it with a problem report. Hell2Pomegranate always uses this folder, also when `H2_MOD_ROOT` is set.
- **Create desktop shortcut** makes `H2MacMods.command` on the Desktop, the same as the installer. It does not replace a different file. If the shortcut is there, the button is **Remove desktop shortcut**. The app removes the file only if its text did not change.

  The Desktop shows the shortcut as **H2MacMods**, with the h2macmods desktop icon. The app hides the `.command` ending of this one file, so you do not change a Finder setting. If you turned on **Show all filename extensions** in Finder settings, the ending shows. When the app starts, it gives the shortcut the new name if it has the old name `h2macmods.command`. It does not rename the shortcut if a different file has the new name. It adds the icon and hides the ending if the shortcut has no icon of its own. These are Finder settings of the file. Its text does not change.
- **Add h2macmods to PATH** adds the installer's PATH line to the zsh or bash settings file. If the file has that exact line, the button is **Remove h2macmods from PATH**. Before each change, the app saves a copy of the file as `.h2macmods-bak`, or `.h2macmods-bak-2` and so on. It never replaces an earlier copy. It does not change a link.
- **Cancel** closes the question.

When a step is complete or fails, the app shows a message.

### Profiles

A profile is a set of mods, their enabled and disabled states, and their config files. Each profile has its own copy of its files. The first profile is **default**. You can rename it.

Hell2Pomegranate reads only one mod folder. So the files of the profile in use are in the mod folder. The files of each other profile are in the `profiles` folder in the app data folder. Each profile has a folder with a number for a name.

The profiles question shows the profile in use and its dev mode setting. It has these buttons:

- **Use a different profile** asks you to select a profile. Then the question closes, and the switch starts immediately. The key line shows **Switching profile to** and the name until the switch is complete. If the switch cannot start, a message gives the reason. The switch moves `plugins/`, `plugins_data/`, `config/`, and `disabled/` of the profile in use to its profile folder. Then it moves the folders of the selected profile into the mod folder. It also changes the mod records. The switch is one change, so all of it happens or none of it does. It does not download or delete files. Close the game first.
- **Make a new profile** asks for a name. Below the name box is a **Dev mode** check box, off at the start. Down goes from the box to the check box, and Up on the check box goes back to the box. Enter on the check box checks it or clears it. You can also click the check box, also while you type. A click on the box starts the typing again. Enter in the box, or **Enter: save**, makes the profile. Until the name can be used, **Enter: save** is gray, Enter does nothing, and the question gives the reason: the name is empty, too long, has a character that is not permitted, or is used by a different profile. Esc goes back to the profiles question. Then the app switches to the new profile immediately. A new profile has no mods. If Dev mode is checked, the app turns on dev mode for the new profile after the switch.
- **Rename this profile** shows the name of the profile in use in a box. Type the new name, and then push Enter. **Enter: save** is gray until the name can be used, the same as for a new profile.
- **Remove a profile** asks you to select a profile that is not in use, and then asks first. The app removes the profile from the list. It does not delete its files. They stay in the `profiles` folder, in a folder named `removed-` with the number and the date.
- **Toggle dev mode for this profile** turns the dev mode setting of the profile in use on or off. Dev mode is a Hell2Pomegranate setting: `Enabled` in the `[Developer]` section of `config/Hell2Pomegranate-General.cfg`. If the setting is not there, it is off, and the app adds it. The app also adds `IncludePaths` and `ExcludePaths` if they are not there, with empty values. Each setting has comments that tell how to use it. Other text in the file does not change. The config folder belongs to the profile, so each profile has its own setting. Home shows (DEV) before the name of a profile with dev mode on. With dev mode on, Hell2Pomegranate loads mods in development from the folders in `IncludePaths`. Changes apply on game restart. Close the game first.

  Hell2Pomegranate 0.2.0 used other names in the `[General]` section: `DevMode`, `AutoImportLocalModsFromPaths`, and `AutoImportLocalModsExcludePaths`. If a new setting is not there, the app reads the old setting. When the app saves a dev mode setting, it moves the old values to the new settings and removes the old settings. If a new setting is already in the file, it keeps its value.
- **Cancel** closes the question.

**Remove H2MacMods and Hell2Pomegranate** removes only the mods of the profile in use. The other profiles stay in the app data folder.

A name can have a maximum of 32 characters. Two profiles cannot have the same name, with no difference for uppercase and lowercase letters.

When the app downloads a mod, it keeps the zip file in the `packages` folder in `~/Library/Caches/h2macmods`. If a different profile needs the same mod version, the app copies the files from this zip and does not download it again. Each profile gets its own copy of the files, not a link. The app checks the zip each time. If it is damaged, the app downloads it again. macOS can delete files in this folder. Then the app downloads the zip again when it needs it.

### Find Hades II

When the app starts, it looks for the Steam version of Hades II in all Steam libraries. It only reads the files. It makes sure that the Steam record, the Mac files, and the app agree. Other versions of the game are not supported.

If there is one copy and the app can check all the libraries, it uses that copy. In other conditions, Home shows each copy that it found. Select one. The app remembers your selection. If that copy is not available, the app asks again. It does not use a different copy automatically. At this time, you cannot change the selection in the app.

If the app does not find the game, you can enter the location of `Hades II.app`, its folder, or its Steam library. You can paste the location, and then push Enter. If a drive is not connected, the app does not make a folder for it.

The app uses the Steam depot and manifest IDs to identify the version. It shows the Steam build and game version only for information. If Steam is busy or the app cannot read the Steam data, the game is not ready for changes.

### Check the game libraries

After the app finds the game, it identifies `libsdkencryptedappticket.dylib` and `libsdkencryptedappticket.orig.dylib`. The result controls which starts are available, and if the app can install Hell2Pomegranate.

A library is Hell2Pomegranate if its checksum is in the signed list, or if it has the Hell2Pomegranate version mark. A developer can set `H2_LOCAL_DYLIB_SHA256` to one exact local build checksum. The app trusts all other active libraries as the game's own library. It does not compare them with Steam data. If the game files are not correct, you must correct them, for example with **Verify integrity of game files** in Steam.

When the app installs Hell2Pomegranate, it copies the active library to `.orig.dylib`. If a `.orig.dylib` is already there, the app saves a copy in its data folder first. If Hell2Pomegranate is present but `.orig.dylib` is missing, the app does not change the game.

## Read the list

The list shows installed mods first. A green name and a ✓ show that a mod is enabled. A dim name and a ○ show that a mod is disabled. A `!` shows that the folders of a mod need attention.

The **C** column shows the Mac compatibility of the installed version, or of the latest version if the mod is not installed. Each status has a different shape, so you can read it without color:

| Mark | Status |
|---|---|
| ★ (green) | Works |
| ● (green) | No problems found |
| ◐ (orange) | Partly works |
| ✗ (red) | Does not work |
| ⊘ (dim) | Not a game mod |
| (blank) | Not tested |

The second line of the list is a key to the marks. The app never hides the C column. Open the mod card to see the reason.

Push Tab to change the sort order. The app sorts installed mods and other mods separately. These are the sort orders:

1. Name (the first sort order when the app starts)
2. Author (Thunderstore uses the word "owner")
3. Most recent update
4. Number of downloads of all versions

The app does not use capital letters, accents, spaces, or punctuation to sort names and authors. For example, `MoreDuosMod` is before `More Elemental Boons Mod`. If two mods have the same value, the app sorts them by name, then by author.

The top line shows the sort order. The app highlights the heading of the sorted column in light orange.

A wide window shows all columns. If the window is too small, the app hides columns in this order:

1. Downloads and Updated
2. Description
3. Author

The app always shows the Name column and the sorted column. The latest Thunderstore version is after each name. If an older version is installed, the installed version comes first, with an arrow: `DamageMeter 2.9.15 → 2.9.16`. If there is not sufficient space, the app makes the name shorter. In a very small window, the app does not show the version.

The Updated column shows the date in UTC. The Downloads column shows the total for all versions.

Browse mods does not show Hell2Modding or r2modman, because they are not mods. Hell2Pomegranate gives Hell2Modding, and r2modman is a separate mod manager app. If one of them is installed in the mods folder, it shows, so you can remove it. The app hides deprecated mods and NSFW mods that are not installed. The top line of Browse mods shows the number of hidden mods. Push `/` to search the current list. The app examines names, authors, and descriptions as you type. Push Enter, Up, or Down, or click the screen, to keep the search. Up and Down also move in the list. Push Esc to clear the search. When the search field is closed, Esc clears the search before it goes back. It does not use capital letters or accents. It treats spaces and underscores as the same. The best match comes first. A match in the name comes before a match in the author, and a match in the author comes before a match in the description. In each field, a match of all the text comes first. Then a match at the start comes, and then a match at the start of a word. Then installed mods come first, and then the selected sort. When the search text changes, the app selects the first mod. The matching text has a yellow highlight. With `NO_COLOR`, it is underlined. Push `f` to open search and filters. Each filter is a button with one of three states. A green check (✓) includes only mods that have the filter. An orange X (✗) hides mods that have the filter. A blank button has no effect. Select a button to change it from blank, to include, to exclude, and then to blank again. The filters are in groups: Status, Categories, and Content (Deprecated, then NSFW). If a group has included filters, a mod must have one of them. An installed mod with an update has two statuses: Enabled or Disabled, and Update available. Update available uses the same test as the **Update** button on the mod card. The NSFW button is pink red. All filters start blank, but Deprecated and NSFW start as exclude. Browse mods keeps its search, filters, sort, and position until the app closes. The top line shows the active filters and the number of results. Select **Restore defaults** to put the default search and filters back. Exclude on Deprecated and NSFW does not hide installed mods.

## The mods folder

The app uses this folder: `~/Library/Application Support/Hell2Pomegranate`. To use a different folder, set `H2_MOD_ROOT`.

An installed mod has a folder in `plugins/` or `disabled/plugins/`. The name of the folder is the Thunderstore `Namespace-Name`. The list also shows mods that are not on Thunderstore. It does not show `Hell2Modding-GLOBAL`, because Hell2Pomegranate makes this folder.

The app examines these folders when it starts, when you push r, and when you enable or disable a mod. This quick check does not show if files are unchanged. If the app cannot read the folders, it does not say that mods were removed.

If a mod has an enabled copy and a disabled copy, the app does not select one. If only some of its folders moved, the app also does not change the mod. Open the mod card to see the problem.

### Mod records

The app saves data about each mod, but it does not change the mod files. The first time that it finds a mod, it records the size and checksum of each file. This can take some time. These files are only a starting point. They do not show which files came with the mod. The app does not include the files in `config/`.

The app cannot confirm the version of a mod that it did not install. It uses only the saved mod list to look for updates to these mods. It does not send a request for each mod. If a newer version is available, the app shows that there may be an update.

When the app installs or updates a mod, it records the version and where the mod came from. For a mod from a different source, it also records the name and location of the zip, and the SHA-256 of the package. It also records the mods it needs, and the size and checksum of each file. The version is then confirmed.

You can put a different version of a mod in the mods folder yourself, for example a beta version from GitHub. Then the app shows the version in its manifest, but the version is not confirmed. The app keeps its record of the version that it installed. It offers an update only if Thunderstore has a newer version than the one in the manifest. Before an update or removal, the app examines the files, and saves a copy of the files that it did not install.

If you remove a mod outside the app, the app keeps its record. If the mod comes back, its version is not confirmed until you update the mod. If the two copies of the records are damaged, the app keeps them with new names. Then it makes new records.

Hell2Pomegranate does not use `H2_MOD_ROOT`. If you set it to a different folder, the top line of the app shows this.

## App data

The app has a private folder for its data: `~/Library/Application Support/h2macmods`. This folder is separate from the mods, Hell2Pomegranate, and the game. Only your Mac user can open it. The app saves this data:

- The mod records
- The steps of a mod change, so it can complete or undo the change
- Saved copies of changed and added mod files
- The Steam library that you select
- The data that it needs to reject older lists
- The original game library, before the app installs Hell2Pomegranate
- The Hell2Pomegranate release file that it installed, in the `loader-releases` folder
- Save backups, in the `save-backups` folder
- Config files that **Remove with config** moved, in the `removed-settings` folder
- The profiles that are not in use, in the `profiles` folder

The app saves each record in one step. It keeps a backup of the last good copy. If the app cannot read a record, it does not guess or replace it. If a newer app version saved the record, an older version does not replace it.

### Saved mod copies

When the app updates or removes a mod, it can save a copy of changed and added files first. Settings in `config/` stay in place. The copies are in the h2macmods folder, so Hell2Pomegranate cannot load them. Each copy has a mod name, version, and date.

Before a change, the app lists the files, their locations, and the space that the copy needs. It warns that the new version may not use the changes and that a mod may need to create its data again. If there is not enough space, the app does not change the mod. It never skips a copy to save space.

The copies are in the `mod-copies` folder in the app data folder. The app never deletes saved copies. At this time, the app does not show the copies, and it cannot restore them.

## Saved lists

The app saves the current mod list and one earlier good list. You can use them without the internet. The saved lists are in `~/Library/Caches/h2macmods`. macOS can remove files from this folder. When the signed lists are available, the app will keep them in its private data folder.

Browse mods shows the date and time of the last good check. The mod list is out of date after 24 hours. An old list can be missing newer changes or problems. If a check fails, there can be newer data. If the clock on the Mac is wrong, the app tells you that it cannot find the age of the list.

The app examines the full list before it saves it. If part of a list is damaged, the app does not use that list. You can enable and disable mods without a new list.

The app downloads the compatibility list of Mac results from the main branch of the repository. A new list does not need an app update. The app checks for a new list when it opens and when you select Refresh. It keeps the last good list for offline use. If the app has no list, each mod is Not tested, and the automatic checks still operate. In the repository, the list is `data/compatibility.json`. A merge to the main branch publishes it. Before you change that file, run `./check-compatibility --previous-number N`, where N is the old list number, so the list number must rise. The list of tested game versions is not available at this time.

### Mac compatibility

Each result applies to an exact mod version. Each result is **scanned** or **tested**:

- **Scanned:** a person and a tool examined the package files. Nobody started the game. The statuses are **No problems found**, **Partly works**, and **Does not work**. A scanned result applies with any Hell2Pomegranate version.
- **Tested:** a person used the mod in the game on a Mac. The statuses are **Works**, **Partly works**, and **Does not work**. A tested result needs the same Hell2Pomegranate version. Works and Partly works also need the same game files. If a tested result applies, the app does not use a scanned result for the same mod version.

A mod version without an applicable result is **Not tested**. **Needs review** is a separate label. **Not a game mod** marks a separate app, such as an installer. It is not a compatibility status.

A status compares the mod on a Mac with the same mod on Windows. It does not show bugs in a mod that also occur on Windows.

A mod from a different source is always Not tested, also when Thunderstore has the same version. After a mod update, the status is Not tested unless a new result applies. The app can show an older result for reference. Automatic checks can add Does not work, but they cannot give Works, No problems found, or Partly works.

If a needed mod does not work, this mod does not work, unless the list has an exception for those exact versions. If a needed mod partly works, the app shows a warning and keeps the status. The same exception stops this warning. A missing needed mod is a setup problem. The app ignores Hell2Modding as a dependency, because Hell2Pomegranate replaces it.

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

Hell2Pomegranate uses files from the two original locations, so the app must move both folders. When you enable a mod, the app moves its folders back. It does not move the settings in `config/`.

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

These rules prevent an accidental change:

- The app ignores pasted text when a question is open. It also ignores keys that you pushed before the question opened.
- To confirm a change, wait a short time after the last key. Then push Enter one time.
- Before the change, the app examines the plan again. If the plan changed, read the new plan and make your selection again.
- If the window size changes, the app selects Cancel.

The app always shows the question. In a small window, the buttons use less space: first they share borders, then each row of buttons uses one line. If the buttons still do not fit, they scroll, and the app shows which buttons you can see. If the window has fewer than 20 columns or 5 lines, the app shows only "Make the terminal window larger." and how to quit. Then you cannot confirm a change. When the window is larger, the app shows the question again and examines the plan again.

### If there is an error

The app changes all the mods in the plan or puts all of them back. It does not replace a folder. If the plan changes before the app starts, the app does not move the mods. Then it shows the new plan. If a different question is open, the app does not replace it.

If the game opens during the change, the app stops. After the game closes, it puts the mods back. If it is not safe to put a mod back, the app keeps all the copies and shows their locations.

If a mod is disabled, enable it before you install it again. If you do not, there can be two copies of the mod. The app then shows a `!` and does not move the mod. To correct this problem, move one copy to a different location.

## Signed release data

Signed release data lets the app find and check releases. The app has the two approved public release keys (release and backup). It accepts signed data only from those keys. Automatic test keys are not in a user build. [docs/release-data.md](release-data.md) gives the format, limits, and checks.

A signature cannot show that code is safe. Before you use an installer, make sure that you trust its source.

## Changes that are not complete

If the app or the Mac stops during a change, the app finds it at the next start. It completes the cleanup or puts the old files back. It does this before a new change.

If the game is open, the app waits until it closes. The mods might not have loaded correctly in that game session. If a different copy of the app is changing mods, this copy waits.

If you close the app during one of these changes, the app waits until the change is complete or undone. If the Terminal window closes, the change continues. If the game must close first, you can wait or close the app. The app then continues the recovery the next time it starts.

If it is not safe to continue, the app keeps all the copies and shows their locations on Home. Do not delete a copy until you know which files to keep. After you correct the problem, select **Try to undo the earlier change again**.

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

Use `fetch_text` or `fetch_file` in a background task for each download. Both use `fetch`, which permits only HTTPS. It needs a size limit and a time limit.

Use `prepare_package` in a background task to check and unpack a mod package. It reads and checks all data before it makes a file. Then it checks the data again while it unpacks the files. It uses the r2modman rules for file locations. It stops unsafe paths, links, special files, damaged data, and file conflicts. Do not add an option to ignore these checks.

`examine_mod_bytes` finds Windows PE programs and libraries by their contents, not only by extension. The compatibility scanner uses it. It also marks Lua bytecode, program starts, and native module loads for review. A result with no problem does not mean Works. The use of `rom.memory` alone is not a problem.

Use `run_change` for each set of changes to installed mods. It completes all the changes or undoes all of them. It never replaces a file. Before each step, it saves the data that it needs to undo the change. It deletes an old file only after the change is complete, and only if the file did not change. If it is not safe to continue, it keeps all copies.

Use `start_change` to run `run_change` from the app. It runs one change at a time, and it recovers an earlier change first. Users cannot cancel a change after it starts, and the change continues if the Terminal window closes. Use `change_records` to change the mod records. It uses the newest records and the same lock.

Use `start_work` for slow work that does not change files. It uses `start_task`, and it returns an entry with the status and any error. The app does not show the task. A task is a separate process. The app can stop it at any time. Do not use these functions to change mods.

To change the app, edit these items near the top of the script:

| Item | Function |
|---|---|
| `$AUTHOR` and `%LINKS` | Set the author name and the links |
| `$APP_VERSION` | Sets the app version |
| `@RELEASE_KEYS` | Sets the public release keys. Do not add test keys or private keys. |
| `%ZIP_LIMITS` | Sets the limits for mod packages |
| `%LISTS` | Sets the public lists and their limits |
| `%COMMANDS` | Sets the programs that the app uses |
| `@COLUMNS` | Sets the columns |
| `@HIDE_ORDER` | Sets the order in which the app hides columns |
| `@SORTS` | Sets the sort orders |
| `%COLORS` | Sets the colors |
| `%KEYS` | Sets the keys |
| `%SCREENS` | Sets the names of the screens |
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
- To report a problem or a mod test result, use the [report form](https://github.com/The-Black-Lodge/h2macmods/issues/new?template=report.yml). You can also use it to request an accessibility feature. Use this form for h2macmods and Hell2Pomegranate.
- For a security problem, read the [security instructions](../SECURITY.md). Do not make the details public.

Reports on GitHub are public. Do not include logs, saves, or private data. The app does not send reports. It was not tested with screen readers.

## Plan

The plan for the first public release is approved. The [map](https://github.com/The-Black-Lodge/h2macmods/issues/1) has links to the decisions and the build order. Build tickets with the `ready-for-agent` label are ready for an agent when their blockers are closed. Jowday will select the final appearance when the app is almost complete.

- [docs/spec.md](spec.md) tells what the first release must do.
- [CONTEXT.md](../CONTEXT.md) gives the meaning of project terms.
- [docs/agents/issue-tracker.md](agents/issue-tracker.md) tells you how to use the tickets.
- [docs/release-data.md](release-data.md) gives the format of the signed release data.
- [docs/draft-guide.md](draft-guide.md) is the draft text for the wiki.
- [docs/draft-release-notes.md](draft-release-notes.md) is the draft release note text.
- [docs/volunteer-instructions.md](volunteer-instructions.md) is the private volunteer draft (not for the public wiki yet).
- [docs/compatibility-list.md](compatibility-list.md) explains the compatibility list and file-keep rules.
- [docs/writing-style.md](writing-style.md) gives the rules for all project text.

## License

h2macmods uses the [MIT License](../LICENSE).

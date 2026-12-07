# First release specification

This specification tells what the first public release of h2macmods must do. It includes the necessary Hell2Pomegranate work. It does not specify the final look. Jowday will select the final look later.

Use the terms in [CONTEXT.md](../CONTEXT.md). Use the [writing style](writing-style.md) for all text. The [map](https://github.com/The-Black-Lodge/h2macmods/issues/1) has links to all decisions.

Each requirement has an ID. Each build ticket gives the IDs that it completes. The decision tickets give more data. If a decision and this specification do not agree, stop and ask Jowday.

This specification uses the newest approved decisions:

- [Which settings can the app delete?](https://github.com/The-Black-Lodge/h2macmods/issues/28) gives the rule for settings.
- [How do volunteers get test builds?](https://github.com/The-Black-Lodge/h2macmods/issues/29) gives the time when the repositories become public.
- [What needs testing before release?](https://github.com/The-Black-Lodge/h2macmods/issues/22) replaces the first test steps for clean copies of macOS. A test on macOS 13.3 is not necessary for the release.

## 1. Limits for the full project

Decisions: [map](https://github.com/The-Black-Lodge/h2macmods/issues/1), [code and tests](https://github.com/The-Black-Lodge/h2macmods/issues/9), [tests](https://github.com/The-Black-Lodge/h2macmods/issues/22), [accessibility](https://github.com/The-Black-Lodge/h2macmods/issues/26)

- **GEN-01:** Support the Steam version of Hades II on an Apple silicon Mac with macOS 13.3 or later. List the macOS versions that passed the tests. Use the label "not tested" for other versions. If a version has a problem, correct it or increase the minimum version before the release.
- **GEN-02:** Release the app as one Perl script. In the repository, the code is in `h2macmods` and in the files in `lib/`, and `make-release` puts them into one file. Use only tools that macOS includes. Users must not install other software. Do not use tools that need the Apple developer tools.
- **GEN-03:** Use a generic User-Agent. Never send the list of installed mods. Do not use the settings, accounts, or SSH keys of the user for requests or signature checks.
- **GEN-04:** Show "Created by Jowday". Keep the author name and the addresses of Discord, the wiki, and the h2macmods repository together in the code.
- **GEN-05:** The app must never change saves, Steam files, or Hades. It can change only the Hell2Pomegranate files in Hades II. It must never force Steam or a game to close.
- **GEN-06:** Do not use `sudo` or Full Disk Access. Do not remove quarantine. Do not tell users to drag the game into Terminal.
- **GEN-07:** Use the writing style for all app text, documentation, and messages. Change the existing app text to agree with it. Do not change text from mod authors or other software.
- **GEN-08:** Do not show a status line or notes after an action. Show warnings and errors only in a question, on a mod card, or on a screen. Do not add explanations of buttons, steps, or the app. Do not repeat text that another line already shows.

## 2. Code, background tasks, and automatic tests

Decisions: [code and tests](https://github.com/The-Black-Lodge/h2macmods/issues/9), [tests](https://github.com/The-Black-Lodge/h2macmods/issues/22)

- **CODE-01:** Keep the code for functions and safety checks separate from the code that shows the screen. A change to the look must not change a function.
- **CODE-02:** Run slow tasks in separate background processes. They send progress to the app, but they do not draw on the screen. If one check fails, the other checks continue.
- **CODE-03:** Let the user look at mods or cancel during a download. A canceled download must not change installed mods.
- **CODE-04:** Run only one set of mod or Hell2Pomegranate changes at a time. The other changes and a game start must wait, except for an unmodded start that START-03 permits. If the user cancels or quits, complete or undo the changes first when it is safe.
- **CODE-05:** Do not show tasks, progress, or task results. A task keeps its status and the cause of a failure for the code that started it.
- **CODE-06:** The code in the repository is in more than one file. Jowday made this decision in #77 after all functions were complete. Create and approve new tickets before you divide the code in a different way.
- **TEST-01:** Use one command, such as `./run-tests`, to run all automatic tests. Use Perl and other tools that macOS includes. Run all tests before each commit that changes the app, and with the final files.
- **TEST-02:** Each test must use new temporary folders, which include its home folder. Stop before any action if a path points to real mods, saves, game files, or Steam files. Never delete items out of the test folders.
- **TEST-03:** Automatic tests must not use the internet, Steam, the game, or `steam://` links. Use invented mods, sample data, and test versions of Steam and the game.
- **TEST-04:** Use a simulated terminal for a small set of screen tests. Test keys, small windows, and the return to normal Terminal operation. Do not test exact colors or positions.
- **TEST-05:** Add tests with each function. Include errors, a full disk, and an interruption at each step that changes files, with each undo step.
- **TEST-06:** Test spaces, quotes, accents, different alphabets, emoji, and long paths. Include home, mod, save, and Steam folders. Test the two methods that macOS can use to store accented letters.
- **TEST-07:** Automatic text checks must find em dashes, contractions, long sentences, missing warnings, broken local links, and incorrect commands. They must not change text that the writing style protects.

## 3. App data and saved lists

Decisions: [app updates](https://github.com/The-Black-Lodge/h2macmods/issues/10), [mod records](https://github.com/The-Black-Lodge/h2macmods/issues/15), [offline use](https://github.com/The-Black-Lodge/h2macmods/issues/24)

- **DATA-01:** Keep app data in the h2macmods folder, not in the folders of mods, Hell2Pomegranate, or the game. Let only the Mac user open it. Save each record in one step, and keep a backup of the last good copy.
- **DATA-02:** Use data formats that the previous app version can read. Back up the data before a format change. Do not restore old data, because it can remove newer records.
- **DATA-03:** `H2_MOD_ROOT` selects a different mod folder for tests and development. Hell2Pomegranate does not use this variable. If it is set to a different folder, show a warning before a modded start. Prepare files on the same disk as the mod folder.
- **LIST-01:** Download the full Thunderstore and compatibility lists, and the signed list of tested game versions. When the app opens, or the user selects Refresh, check all three lists. Check the first two before each mod installation or update. Check the third before an Hell2Pomegranate installation, update, or repair.
- **LIST-02:** Keep the current list and one earlier good copy. Check a new list, and then save it in one step. If the current copy is damaged, use the earlier copy, show its date, and try again. If both copies are bad, keep the rest of the app available. Tell the user that the data is not available. Never guess.
- **LIST-03:** Show the date of the last successful check and the date of the list. A Thunderstore list is out of date after 24 hours. The other two lists are out of date after 7 days. Age alone does not change a compatibility status.
- **LIST-04:** If a check fails, never say that all items are up to date. Mod installations and updates from Thunderstore need a new list and a connection. Users can enable, disable, and remove mods without the internet.
- **LIST-05:** If the app cannot check the compatibility list, let the user continue with the saved list. Select Cancel first. If there is no list, use Not tested unless an automatic check finds a problem.
- **LIST-06:** If the clock moves backward or a check has a future date, say that the age is unknown. Let the user look at the saved list and check again. Use list numbers, not dates, to reject older signed and compatibility lists.
- **LIST-07:** If a list format is too new, do not delete or replace it. Use a separate copy that the app can read. If the new list is too large or the disk is full, keep the last good copy.
- **LIST-08:** Put a size limit on each saved list. Show the used space and let users clear the lists. Never clear signed lists, list numbers, or other safety data. Keep safety data out of the cache folder, because macOS can clear the cache.

## 4. Downloads and signatures

Decisions: [app updates](https://github.com/The-Black-Lodge/h2macmods/issues/10), [Hell2Pomegranate releases](https://github.com/The-Black-Lodge/h2macmods/issues/12), [compatibility list](https://github.com/The-Black-Lodge/h2macmods/issues/17), [volunteer builds](https://github.com/The-Black-Lodge/h2macmods/issues/29)

- **SEC-01:** Use HTTPS for each download and redirect. Use private temporary folders, size limits, and time limits. Ignore the `curl` settings of the user. Remove text that can control Terminal. Open only `http` and `https` links, and only when the user selects one.
- **SEC-02:** Use the macOS `ssh-keygen` to check signed data. Check the signature first. Then check the project, format, list number, version, and SHA-256. Never accept data for a different project. Do not offer a method to ignore an incorrect check.
- **SEC-03:** The app must have the public release key and the public backup key. Use one pair of keys for the two projects. Use test keys only in automatic tests. A build that users get must not accept an automatic test key.
- **SEC-04:** Signed release data must be available from a constant HTTPS address. The maintainer must be able to update it without a change to published release files. Give each update a higher list number. It must be able to mark a bad release. Reject older or changed data.
- **SEC-05:** Clearly mark test builds. Use pre-release version numbers that follow SemVer, such as `0.1.0-test.1`. A test build can update to a newer test build or to a final release. A final h2macmods build must not offer a test build of h2macmods or Hell2Pomegranate.
- **SEC-06:** Signatures cannot stop bad code that the maintainer signs by mistake or a stolen key. They cannot stop a changed installer before the first installation. Tell users to trust the installer source before they use it.

## 5. Install, update, restore, and remove h2macmods

Decisions: [app updates](https://github.com/The-Black-Lodge/h2macmods/issues/10), [settings](https://github.com/The-Black-Lodge/h2macmods/issues/28), [instructions](https://github.com/The-Black-Lodge/h2macmods/issues/27)

- **APP-01:** Download the installer through HTTPS. The installer must check the Mac and macOS version before changes. It must download a specified app release and check its built-in SHA-256. Users must be able to read the installer before they run it. It must include the necessary offline instructions.
- **APP-02:** Install the app at `~/.local/bin/h2macmods`. Never replace a file that the installer does not recognize. If a different copy would open first, show both locations and do not delete a copy.
- **APP-03:** Use a new Terminal session and a time limit to check `PATH`. If it already has `~/.local/bin`, do not ask or change it. If the check fails, show the manual steps. If a change is necessary, show the exact line, file, and reason, and ask first. The question must work when users run the installer through `curl`.
- **APP-04:** If the user refuses or cannot answer, install the app but do not change shell settings. Show the full path and the manual steps. After a permitted `PATH` change, tell the user how to open the app immediately.
- **APP-05:** For zsh, use `.zshrc` and obey `ZDOTDIR`. For bash, use the file that Terminal reads at login. Create `.bash_profile` only if `.bash_profile`, `.bash_login`, and `.profile` do not exist. Do not change settings for other shells. If a file is a link or is not safe to change, show the manual step.
- **APP-06:** Before a permitted `PATH` change, make a backup of the settings file. Add one labeled line without a change to other lines. Do not add the line two times.
- **APP-07:** Before an app update, check its signature, SHA-256, project, and version. Start the new app in a check mode that cannot change mods, settings, or game files. If a check fails, keep the current app and give the cause.
- **APP-08:** Do not update the app while the game is open or changes are not complete. This includes changes from the last session. Save the current app, replace it in one step, restart it, and show its version. Never update automatically.
- **APP-09:** Keep one checked previous version. Let users restore it from the app or the installer, without the internet if they have the installer. Keep mods and settings. If the previous version cannot use the data, do not restore it and give the reason.
- **APP-10:** After a restore, do not offer the skipped version again unless the user selects it. Continue to offer newer versions. For a bad release, stop offers, warn users, and offer a correction or the previous version. Never change versions automatically.
- **APP-11:** Update only the copy in `~/.local/bin`. Other copies can show that an update is available and explain how to install the app. They must not replace themselves.
- **APP-12:** Let users remove h2macmods from the app or the installer. Show all changes and select Cancel first. Do not remove it while the game is open or changes are not complete.
- **APP-13:** Remove the app, its previous version, temporary files, and the unchanged `PATH` line that the installer added. Do not restore the full settings backup. If `~/.local/bin` has other files, keep the line unless the user selects its removal.
- **APP-14:** Keep mods, mod settings, saves, backups, saved copies, and Hell2Pomegranate. Keep mod records unless the user selects their removal. Keep the Hell2Pomegranate notices and the necessary original files if Hell2Pomegranate stays. Offer Hell2Pomegranate, mod, and setting removal as separate choices.
- **APP-15:** Read all text that a user can see from the English text. This includes screens, menus, dialogs, the key line, and errors. Text for logs, data values, and commands stays English in the code. A release has it inside the app file. A checkout reads `localization.en.json` beside the script. Use the macOS language when `localization.<code>.json` is in the `languages` folder of the data folder. A missing key uses English. A key uses English when its text drops a `{value}` of the English text, asks for another value, or has a different shape. Stop before any data change when the English text is missing, empty, damaged, or a link. Do not follow a link. A bad file for another language does not stop the app. The file has groups inside groups, and a name has only a to z, 0 to 9, and an underscore. The app names a text by its path, with dots between the group names. A count is a group that has only `one` and `other`. A value uses `{name}`. The release tool puts the English text in the app file and checks it. The messages about the language text itself stay in the code.

  Never delete saves. Use SET-01 through SET-03 for settings. Tell users to remove Hell2Pomegranate first if they want to remove both.

## 6. Screens, movement, and confirmations

Decisions: [screens](https://github.com/The-Black-Lodge/h2macmods/issues/21), [details](https://github.com/The-Black-Lodge/h2macmods/issues/20), [saves](https://github.com/The-Black-Lodge/h2macmods/issues/25), [accessibility](https://github.com/The-Black-Lodge/h2macmods/issues/26)

Current build: the app has only Home, Browse mods, and Search and filters. Jowday removed the other screens and their functions. Some functions can return later on an advanced screen. The requirements for those functions stay in this specification until Jowday decides what returns.

- **UI-01:** Supply Landing, Installed mods, Browse mods, Updates, Setup, and Troubleshooting areas. The final look can combine areas and change controls. Users must be able to do all functions with the keyboard.
- **UI-02:** Open Landing immediately. Do not require setup or a scan before Home. Look for the game in the background. q still quits. If the app does not have the Hades II location, show the steps to find it below the Home buttons. Do not ask to scan when the app opens. Show changes that are not complete before other data.
- **UI-03:** After setup is complete, Home shows a light green mark at the top right. The 2 in the mark is light orange. The buttons are centered, and their borders and text are light green. The buttons are Start modded, Start unmodded, and Browse and manage mods. Browse and manage mods opens Browse mods. Both starts are always on Home. When the app would block a start, its button is gray, and selecting it does nothing. With NO_COLOR, its label also says not available. The first start that is not gray is marked first, with a right arrow. Start modded is marked when it becomes available before you choose a line. A narrow window stacks a pair. Up and Down move between rows and keep the column. Left and Right move within a row. The key line uses arrows for move. Discord and GitHub sit between two light green lines. A click uses the button under the pointer. Moving the pointer turns that button text white. A click on empty space does nothing. Check the two library files after the game is found. A start does not wait for this check. After a start, both starts are gray until the game closes. A change that is not finished stays first.
- **UI-04:** Setup must let users find the game, see version results, and install, update, repair, or remove Hell2Pomegranate. It must include file checks, Steam steps, and the restore and removal of h2macmods.
- **UI-05:** Troubleshooting must let users share logs, use troubleshooting lines, make save backups, and find the file check steps. It must show problems, changes that are not complete, and Discord. Show Discord with errors also.
- **UI-06:** There is no status line, Activity screen, or keyboard help. The last line of each screen shows the keys. While the user types, it shows the typed text. Users cannot cancel a task. A task must not move the user to a different screen.
- **UI-07:** Esc and q go back one screen. On Landing, Esc and q quit. Esc cancels a confirmation. During a search, Enter, Up, and Down close the field and keep the text. Up and Down also move in the list. Esc closes the field and clears the search. On a list with a search, Esc clears the search before it goes back. In a text field, q types the letter q and Esc does not. Ctrl-C asks to quit.
- **UI-08:** Keep the selected mod, position, search, filters, and sort order separately for each list until the app closes. Closing a mod card keeps the place in the list. If a mod leaves a list, say so and select the nearest mod. Never change the mod in an open action or confirmation.
- **UI-09:** Select Cancel first in each confirmation. Install is the exception: select Install first on the mod card and in the install question. The title is light orange, and each button uses the Home button border with a right arrow on the selected button. Before a confirmation can continue, the user must be able to see or scroll to its full text, and both buttons must fit. Repeated keys, repeated clicks, and pasted text must never confirm an action by accident. If data changes, check the action again and ask again.
- **UI-10:** Let users scroll to all text and actions. If a window is too small, do not change data and show how to continue or quit. When it is larger, return to the same location. Check any open confirmation again with Cancel selected.
- **UI-11:** Use more than color to show a selection, status, and warning. Obey `NO_COLOR`. Do not say that the app works well with screen readers.
- **UI-12:** While the game is open, show this on each screen. Keep mod search, update checks, and logs available. Give the reason that changes are not available. When it closes, do not start blocked actions automatically. Ask again.
- **UI-13:** Without the internet, open with saved data. Show its date, the functions that need the internet, and a way to try again. Keep safe actions available. Do not promise that Steam can start the game without the internet.
- **UI-14:** When a user quits, complete or undo changes if it is safe. If the game must close first, let the user wait or complete recovery the next time the app opens. Do not close the game, cancel a Steam request, or delete original logs.
- **UI-15:** Show the effect and next step for each problem. Put game file problems on Setup, Troubleshooting, and affected actions. Put mod problems near the mod. Users can hide a warning only if it needs no answer and does not affect safety. Check an action again before a new attempt. Never repeat a game start request automatically.
- **UI-16:** A click on a mod row opens its mod card. A click on a menu line uses that line. A click on a Home button uses that button. Moving the pointer onto a Home button highlights it. A movement key or a change of screen removes that highlight, so only the selected button is white. A click on Cancel cancels. A click on Confirm confirms only after a short wait, and only one time. Moving the pointer does not restart that wait. The wheel scrolls visible rows or question text. In the mod list, it selects the row under the pointer. In other places, it does not change the selection. In a question with one button on each line, the wheel moves the selection, the same as Up and Down. Turn mouse reporting on only while the app runs. Turn it off when the app closes. A mouse event is never read as a key. In Terminal, hold Fn to select text. Other terminal apps are not tested.

## 7. Browse mods, updates, and the mod card

Decisions: [map](https://github.com/The-Black-Lodge/h2macmods/issues/1), [screens](https://github.com/The-Black-Lodge/h2macmods/issues/21), [details](https://github.com/The-Black-Lodge/h2macmods/issues/20), [offline use](https://github.com/The-Black-Lodge/h2macmods/issues/24)

- **FIND-01:** Show installed mods first. Use Tab to change the sort order. Keep the current sort methods.
- **FIND-02:** Update search results as the user types. Examine names, authors, and descriptions. Ignore capital letters and accents. Treat spaces and underscores as the same.
- **FIND-03:** Supply status, category, and Mac compatibility filters. Statuses are not installed, enabled, disabled, and update available. An installed mod with an update has both its enabled or disabled status and update available. Update available uses the same test as the Update button on the mod card. Show Needs review separately. A mod needs only one included category, but a hidden category always hides it. Include **No category**.
- **FIND-04:** Show active filters, the number of results, and one action to restore the defaults. Keep filters between screens until the app closes. Deprecated and NSFW filters are separate and start off. These two settings must not hide installed mods.
- **UPD-01:** Check h2macmods, Hell2Pomegranate, and mods when the app opens, without a delay for the user. Include disabled mods. Show current and new versions with a link to more data. Show failed checks and the time of the last check. Always ask before an update. A game start must never install an update.
- **UPD-02:** h2macmods updates separately, because it starts again after its update. Hell2Pomegranate and mods update together from one Home button, because one step is less work for users. The button and the question name what has updates: Hell2Pomegranate and mods, Hell2Pomegranate, or mods. The question lists each mod with its current and new versions, and shows warnings. Hell2Pomegranate updates first, and then each mod, one at a time. The update includes disabled mods and mods with unconfirmed versions, the same as the Update button on the mod card. If a step fails, stop and say which step and why. Users can also update one mod at a time from its mod card.
- **VIEW-01:** Enter or a click on a mod row opens a mod card over the list. There is no separate page for a mod. The header is the name, the version, "by", and the author. The version is the installed version, or the latest version if the mod is not installed. The text shows the number of downloads, the Mac compatibility, and then the description. A mod that is not on Thunderstore has no downloads line. The Mac compatibility line gives the status. The reason and the warnings of the result follow it.
- **VIEW-02:** The buttons are, in this order, Install or Uninstall, Update, Enable or Disable, Thunderstore, and Cancel. Install shows for a mod that is not installed. Uninstall and Enable or Disable show only for an installed mod. Enable shows for a disabled mod. Update shows only if a newer version can exist. Thunderstore shows only if the mod has a page. Cancel is selected first.
- **VIEW-03:** Install on the card installs the mod with no second question. Ask only if the plan has warnings or must enable a disabled mod. Each other button except Cancel opens its own question, and the question follows the rules for that change. If the app cannot install a mod, the card has no Install button, and the card text gives the reason. This applies to Hell2Modding, to deprecated mods, and to mods that are not on Thunderstore. Do not install Hell2Modding or separate apps as mods.
- **VIEW-04:** If a mod has a problem, such as two copies, show the problem in the text. The card then has only Thunderstore and Cancel. Clean names, authors, and descriptions before the app shows them. Remove terminal control text.

## 8. Mod records

Decisions: [mod records](https://github.com/The-Black-Lodge/h2macmods/issues/15), [mod files](https://github.com/The-Black-Lodge/h2macmods/issues/4)

- **REC-01:** For each mod that h2macmods installs, save its version, source, dependencies, and whether the user chose it. Save the main manifest data separately from the installed manifest. Save the confirmed mod ID separately from the package name. Save the path, size, and SHA-256 of each file.
- **REC-02:** Treat an existing mod as chosen. Save a starting file record and mark its version "not confirmed". Do not change its files or send a request for that mod. This record does not prove which files came with the mod.
- **REC-03:** For an existing mod, use the saved Thunderstore list to show "update may be available" or "version not confirmed". If it is not on Thunderstore, keep it in the list but do not check for updates. After an update, record the new mod as usual, but keep older unidentified files marked.
- **REC-04:** Find installed mods and their states when the app opens, after the game closes, and before mod changes. These quick checks do not show that files are unchanged. Do not list `Hell2Modding-GLOBAL` as a mod. Do not examine CrossOver.
- **REC-05:** Check all mod files before an update or removal, and again immediately before changes. Show progress. Never call a mod unchanged without a full check.

  A settings change is usual. For other changes, do not guess who made them. Keep the original record.
- **REC-06:** Show external changes and missing folders without an automatic repair. If a mod has enabled and disabled copies, show both and do not select one. If only some folders moved, say that the mod needs attention. If the mod root is not available, do not show every mod as removed.
- **REC-07:** Keep the record of a removed mod. If the mod comes back, do not trust the record. Mark its version "not confirmed" until the mod is updated. If both record copies are damaged, show mods as "not tracked yet". Do not change their files.

## 9. Change mods safely

Decisions: [mod changes](https://github.com/The-Black-Lodge/h2macmods/issues/16), [mod files](https://github.com/The-Black-Lodge/h2macmods/issues/4), [mod records](https://github.com/The-Black-Lodge/h2macmods/issues/15), [settings](https://github.com/The-Black-Lodge/h2macmods/issues/28), [map](https://github.com/The-Black-Lodge/h2macmods/issues/1)

- **PKG-01:** Use the approved r2modman file placement rules, but not its deletion rules. Identify folder names at any depth. Let a `plugins/` manifest replace the main manifest. Do not use package data as a path without a check.
- **PKG-02:** Check the download size and read the full zip. Stop damaged data, unsafe paths, links, special files, duplicate paths, path type conflicts, and unsafe Unicode or capital-letter conflicts. Compare the main zip list with each file header. Permit the manifest rule in PKG-01.
- **PKG-03:** Limit the unpacked size, but permit large mods. Unpack only into an app folder that Hell2Pomegranate does not use. Check all files before a mod change. Never run package files. Never let users ignore a blocked unsafe or damaged download.
- **MOD-01:** Show every change and ask once, with Cancel selected. Include the total download size, needed mods, warnings, and space needs. Plan mods that need each other together. If a mod is missing, versions conflict, or different mods use the same file, explain the problem and stop the plan. If a new check changes the plan, show it and ask again.
- **MOD-02:** Make each set of changes all or nothing. This includes mod installation, updates, removal, enabling, and disabling. Use a lock so only one app can change mods. Other copies of the app can still show mods.
- **MOD-03:** Before the first change, make sure that the game is closed and the files agree with the approved plan. Check space for new files, saved copies, and undo data. Show the maximum space that the plan can use. If a check fails, stop and make a new plan.
- **MOD-04:** Prepare files on the same disk. Record each step before the app does it. Move old files away before new files go into place. Never replace a file that the app does not recognize. If these actions are not safe, do not start.
- **MOD-05:** Check the new files and mod states. Then save the app records. The change is complete only after this step. Then remove only old files that are no longer necessary. Keep all saved copies.
- **MOD-06:** If a change fails before completion, undo the steps in reverse order and check the result. After an interruption, examine the saved steps and the files. Keep completed changes or undo incomplete changes before other work. If the game is open, wait until it closes.
- **MOD-07:** If the game opens during a change, stop at a safe point. If the change was complete, clean up after the game closes. Otherwise, undo it after the game closes. Warn that the mods might not have loaded correctly in that session. If files changed during the interruption, keep every copy and show the files that need attention.
- **MOD-08:** Install the newest version and its needed mods, but not Hell2Modding. Update a needed mod only if it is too old. Ask before the app enables a needed mod. Before installation and updates, get a new Thunderstore list. A mod that is not on Thunderstore cannot be installed or updated.
- **MOD-09:** Let users enable or disable a mod. Move its `plugins/` and `plugins_data/` folders together, but keep `config/`. Include needed mods when a user enables a mod. Include all mods that need it when a user disables a mod. An enable action must not enable unrelated mods.
- **MOD-10:** Keep mods enabled or disabled after an update. Keep settings in place. Update an existing mod only to the newest version. Explain which downloads Thunderstore will see.
- **MOD-11:** Include every installed mod that needs the removed mod, even if it is disabled. Keep settings unless the user selects deletion. Suggest unused mods, but never remove them automatically. Remove a mod from its enabled or disabled folders.
- **COPY-01:** When the app updates a mod, replace unchanged package files. Remove old package files that the new version does not have. When it removes a mod, remove unchanged package files. Keep settings in place unless the user selects their removal.
- **COPY-02:** Save a copy of changed package files before an update or removal. Move added and unidentified files to the saved copy, unless a tested rule keeps them in place. For an existing mod, save all current files before an update.
- **COPY-03:** Keep saved copies in the h2macmods folder, where Hell2Pomegranate cannot load them. Give each copy a mod name, version, and date. Show its size and location. Let users open a copy or delete it with a confirmation. Never delete copies automatically.
- **COPY-04:** Before a change, list changed and added files, their locations, and the space they need. Warn that the new version may not use changes and that a mod may need to create data again. If there is not enough space, do not change the mod. Never skip a copy to save space.
- **COPY-05:** A rule can keep a file only after a test for exact files and mod versions. The file must not conflict with the new version. Without a rule, warn that the update can affect mod data and select Cancel first. First test Zagreus Journey and Competitive Speedrunning. Also examine Arcana Tuner. Do not assume that a tested rule is possible.
- **SET-01:** Offer only settings with an exact link to the removed mod. These are recorded files from `config/`, the `config/<mod ID>/` folder, and `config/<mod ID>.cfg`. Use the confirmed Hell2Pomegranate mod ID, not the package name. Do not use part of a name.
- **SET-02:** If a different installed mod has the same ID, do not offer the folder or `.cfg` file. Show each file and do not select a file automatically. Let the user open the settings folder. Do not change other files.
- **SET-03:** Save a copy of each selected setting before deletion. If the app cannot save or check the copy, do not delete the file. Include this action in the same undo plan.

## 10. Mac compatibility and the public list

Decisions: [compatibility list](https://github.com/The-Black-Lodge/h2macmods/issues/17), [compatibility tests](https://github.com/The-Black-Lodge/h2macmods/issues/18), [Windows-only code](https://github.com/The-Black-Lodge/h2macmods/issues/5), [map](https://github.com/The-Black-Lodge/h2macmods/issues/1)

- **COMP-01:** Use Works, No problems found, Partly works, Does not work, and Not tested. Each result is scanned (package files examined, game not started) or tested (used in the game on a Mac). A scan can give No problems found, Partly works, or Does not work. A test can give Works, Partly works, or Does not work. Use one unsigned JSON list in the h2macmods repository, and put it inside the app at release. A new list comes with an app update. Give it a format number and a list number. Increase the list number for each change. Reject the full list if one entry is bad. Do not run data from the list.
- **COMP-02:** Give each result an exact Thunderstore name and mod version, how it was checked, the Hell2Pomegranate version, and the date. Partly works and Does not work need a short reason that names what does not work. Give known problems and useful links. Save applicable game and dependency versions. Tested Works and Partly works need exact game versions. A scan has no game versions. If matching results do not agree, use the worse status and show both.
- **COMP-03:** Use an exact list result before an automatic result. Use a tested result before a scanned result. A scanned result applies to its mod version with any Hell2Pomegranate version. A tested result needs the same Hell2Pomegranate version, and tested Works and Partly works need the same game files. After a mod update, use Not tested unless a new result or check applies. Show the old result for reference. Automatic checks can add Does not work, but cannot give Works, No problems found, or Partly works. An exception applies only to the specified check and versions. It must not hide other problems.
- **COMP-04:** If a needed mod does not work, the mod does not work unless an exact exception applies to both versions. If a needed mod partly works, show a warning but keep the status. Give the name of the mod that causes the problem. A missing mod is a setup problem, not a compatibility result.
- **COMP-05:** Show **Needs review** separately from the status. Show **Not a game mod** for separate apps. Ignore Hell2Modding as a dependency. Before installation, check known problems and missing dependencies.

  Check the list again before each mod installation and update. Let users install a mod that does not work after a warning with Cancel selected. Never let them install unsafe or damaged files.
- **CHECK-01:** Check the contents of every package file for a valid Windows PE header, with its full offset. Do not use only a file extension. Check each package before installation, and check the installed mods. Include mods that are not from Thunderstore. Run these checks on the Mac without a request for an installed mod.
- **CHECK-02:** Find unsupported or unclear Lua, native modules, bytecode, and program starts. Mark unclear results Needs review. If the app cannot check a file, show "could not check". A result without a problem does not mean Works. The use of `rom.memory` alone is not a problem.
- **CHECK-03:** Use the signed Hell2Pomegranate support file for the installed version. If Hell2Pomegranate is not installed, use the file for the version that the app would install. Match the exact file or callback limits, not only a function name. Without data or a clear match, show Needs review. Only a tested replacement can prevent Does not work.
- **COMP-06:** A person must review each result. First, test the eight mods in the Hell2Pomegranate details document. Use the approved short game test, and record the exact versions and test limits. Use an identified build.

  Public results use only released versions. If an app update changes a tested version, test it again. Never copy a result to a new version.
- **COMP-07:** Let users report results through a GitHub form or Discord. One report or vote cannot change a result. A tester name is optional. If reports do not agree, follow the approved review rules. The app must never send a report. Check the list for mistakes, duplicates, and missing data before each change.
- **COMP-08:** Browse mods has a C column, one character wide, that is never hidden. It shows the status of the installed version, or of the latest version if the mod is not installed: green ★ Works, green ● No problems found, orange ◐ Partly works, red ✗ Does not work, dim ⊘ Not a game mod, and blank for Not tested. Each status has a different shape, so it is clear without color. C is the first column, and I (installed) is the second. The second line of the list is a key to these marks.
- **SCAN-01:** After the volunteer tests are satisfactory, scan each new latest version daily. Use the same checks as the app. When the rules change, scan the latest versions again in small groups. Limit size, unpacked size, file count, and time.

  Never run a download or publish a copy. Retry errors later. An error is not a pass.
- **SCAN-02:** Run the scan without GitHub tokens or private keys. A separate step must check the result format before it opens one review request. It must never run result data, change the list, merge a request, or give Works or Partly works. Test with invented packages before use. Keep it off until Jowday approves its start.

## 11. Find and check Hades II

Decisions: [find the game](https://github.com/The-Black-Lodge/h2macmods/issues/3), [check game files](https://github.com/The-Black-Lodge/h2macmods/issues/7), [Hell2Pomegranate changes](https://github.com/The-Black-Lodge/h2macmods/issues/13)

- **GAME-01:** Examine each Steam library in `libraryfolders.vdf` for app `1145350`. Use a safe limited VDF reader, not a pattern for each line. Check `installdir`, Mac depot `1145355`, and bundle ID `com.supergiantgames.macos.hades2`. Never read or share account data that is not necessary.
- **GAME-02:** If there is more than one copy, ask the user. If the app cannot find a copy, ask for its location and run the same checks. If a drive is missing, say that the library is not available. Do not create its folder. Check the location again immediately before changes.
- **GAME-03:** Identify a game version with its depot and manifest IDs. Show its Steam build and game version for information only. If the IDs do not agree or the app cannot read them, the version is not confirmed.
- **GAME-04:** Before changes, Steam must be ready. `StateFlags` must be 4, and `TargetBuildID` must match `buildid` or be missing. Check the game state and Steam data again immediately before and after changes. Tell users that these checks cannot lock Steam.
- **GAME-05:** Read the cached Steam manifest for the installed IDs without keys or a sign-in. Check its IDs, names, lengths, and CRC. If any check fails or the format is unknown, the result is "cannot tell". Never use the newest file as a substitute.
- **GAME-06:** A full check must compare every game file with its size and SHA-1. Follow the manifest rules for user settings. Do not report an empty file with a zero hash as changed. Ignore leftovers, a `Mods/` folder, the modimporter script, and the app code signature. Save the SHA-1 with the file size and file identity after a completed full check. A later full check may reuse that SHA-1 only when the size and identity still match. The first full check reads every file. A size-only check must not use or replace those saved hashes.
- **GAME-07:** Return intact, changed, or cannot tell. The replaced library is expected only if the Hell2Pomegranate version is known and `.orig.dylib` is right. If the library itself is the right original, Hell2Pomegranate needs installation or repair.
- **GAME-08:** Run one game scan before installation or repair, after a game update, after a Steam file check, or when the user asks. Ask before the scan. Cancel is selected first. Show progress and the last full check date. If Steam is busy, wait. If the game opens or files change during the scan, discard the result and scan again later. After a game update, the user can start the game before the full scan finishes. Say that the scan is not complete.
- **GAME-09:** Before a modded start, check only file sizes. If a size is wrong, offer a full check. Do not call a size check an intact result.
- **GAME-10:** For changed or unknown files, explain possible causes and recommend the Steam menu steps for a file check. Do not use the untested `steam://validate` link. Ask the user to say when Steam is done. Scan the files again, and then offer Hell2Pomegranate repair if necessary. Steam can remove Hell2Pomegranate during this check.
- **GAME-11:** For changed or unknown files, warn about possible mod, crash, and save problems. Let the user continue with installation, repair, or a modded start. Select Cancel first. This choice must not bypass the original library check. If the right original is unknown, do not install, update, repair, or remove Hell2Pomegranate.

## 12. Install, update, repair, and remove Hell2Pomegranate

Decisions: [macOS requirements](https://github.com/The-Black-Lodge/h2macmods/issues/2), [Hell2Pomegranate changes](https://github.com/The-Black-Lodge/h2macmods/issues/13), [Hell2Pomegranate releases](https://github.com/The-Black-Lodge/h2macmods/issues/12), [offline use](https://github.com/The-Black-Lodge/h2macmods/issues/24)

- **LOAD-01:** Identify the right original with the cached Steam manifest for the installed depot and manifest IDs. If it is not available, use the signed list entry for the same IDs. If sources disagree or neither source matches a file, do not change a game library.
- **LOAD-02:** Recognize a Hell2Pomegranate library only by a checksum of a known release. If the library or `.orig.dylib` is unknown, leave both files alone. A developer setting can permit only the exact checksum of a local build. It must not bypass the original check.
- **LOAD-03:** Show all changes and their locations with Cancel selected. Ask the user to close the game and Steam. Wait until both are closed. Never force them to close. Check everything again before each change and stop if a state changes.
- **LOAD-04:** Save each right original in a separate folder for its exact game version. Never replace an old saved original. Use full file copies, not hard links. Check the saved file.
- **LOAD-05:** Before installation or update, check signed release data, the SHA-256, the Hell2Pomegranate project name, and the h2macmods version limit. For an update, the Hell2Pomegranate version must be newer. Check the dylib signature and quarantine status. The release files must include the necessary notices and the location of the LGPL source. If h2macmods is too old, ask to update it first.
- **LOAD-06:** Put the checked new file in `Frameworks` under a temporary name. Check it again. Use Perl `rename` to replace the active library. Never use `File::Copy::move`. Never leave the game without its active library.
- **LOAD-07:** For installation or repair, prepare the right `.orig.dylib` before Hell2Pomegranate replaces the library. If a recognized `.orig.dylib` is wrong, save a checked copy first. For an update, keep the right original and replace only Hell2Pomegranate.
- **LOAD-08:** For removal, replace only a known Hell2Pomegranate library with the right original. If Steam already restored the original, keep it. Remove an extra `.orig.dylib` only if it is recognized and has a checked backup. Keep mods, settings, saves, and backups.
- **LOAD-09:** Do not change an existing Hell2Pomegranate installation until the user selects an action. Use the same checks. An old manual installation can stay unknown if its checksum is not in the signed data. Explain this result.
- **LOAD-10:** Record each step before the app does it. If a step fails, restore changes when it is safe. After an interruption, check the files, game version, Steam, and the recorded steps. If Steam updated the game, do not change its new files. Make a new plan. If no safe action is clear, stop and explain.
- **LOAD-11:** If macOS stops a change, undo changes and show the step and error. If App Management is the probable cause, tell the user to permit only the app that runs h2macmods. The user may need to open that app again. Do not say that `EPERM` proves App Management is the cause.
- **LOAD-12:** Check both library files, signatures, quarantine, and the game version when the change is complete. Only then show the new Hell2Pomegranate state. Do not start the game automatically. At the next modded start, check its log.
- **LOAD-13:** Keep a checked copy of the installed Hell2Pomegranate release and its signed data for a repair without the internet. This repair still needs a confirmed original and a full game file check. Keep all notices after installation. Include the location of the matching LGPL source.
- **LOAD-14:** If a saved copy of Hell2Pomegranate fails a check, do not use it. Get a new checked copy before a repair. If the app cannot refresh the tested-version list, let the user continue after a warning. The signed release data and all file checks are still necessary.

## 13. Start the game

Decisions: [Steam test](https://github.com/The-Black-Lodge/h2macmods/issues/8), [game start](https://github.com/The-Black-Lodge/h2macmods/issues/14), [Hell2Pomegranate releases](https://github.com/The-Black-Lodge/h2macmods/issues/12), [saves](https://github.com/The-Black-Lodge/h2macmods/issues/25)

- **START-01:** If the game is already open, say so and do not send a request. If Steam updates or checks the game, wait. If Steam is closed, the start command can open it.
- **START-02:** Before a modded start, finish or undo changes. Make sure that Hell2Pomegranate is installed. A scan is not necessary: the last library check says it is installed, or the active library has the Hell2Pomegranate version mark and the `.orig.dylib` is a file. Neither file can be a link. If results are available, check the tested-version result and compare file sizes. Start modded sends the request when selected. It does not open a question. If Hell2Pomegranate is missing or needs repair, Start modded is gray. Never select an unmodded start for the user.
- **START-03:** An unmodded start does not need a scan or a library check. Send the start that turns Hell2Pomegranate off (`--rom_enabled false`), unless a library check found only the right original library. Then send the plain start. Mod changes that are not complete do not stop a safe unmodded start. Changed game files still affect the game.
- **START-04:** Untested, unknown, and known-failure game versions never block a modded start by themselves. Start modded and Start unmodded do not open a question for them. If Hell2Pomegranate can stop an unmodded start, the user can update or remove it from Setup.
- **START-05:** Do not open a question, and do not suggest a save backup, when the user starts the game.
- **START-06:** For a modded start, use `open "steam://rungameid/1145350"`. Use the same command for an unmodded start if Hell2Pomegranate is not installed. Do not change saved Steam launch options. The app does not ask about them.
- **START-07:** For an unmodded start with Hell2Pomegranate installed, use `open "steam://run/1145350//--rom_enabled%20false/"`. Start unmodded sends this request when selected. It does not open a question. Mods are off for this session. Hell2Pomegranate still loads.
- **START-08:** If `open` is successful, do not claim that the game opened. Do not show a wait. Look for the game in the background.

  This does not cancel the Steam request. If the game opens later, detect it. Never repeat a request automatically. Before a new user request, ask the user to close the earlier Steam message.
- **START-09:** Check that the running game is the copy that passed the checks. Match the log to its process and start time. Never use an older log. If there is no match, say that the result cannot be confirmed. If the saved Steam options turn mods off, show the result from the log. Keep checking the game until it closes, including after h2macmods opens again.
- **START-10:** Say that mod support is on or off only if the log confirms it. The line `rom: boot done` alone does not prove that mod support is on. Use the state data from LOG2-02. If this start has a different state, warn the user to quit before a save loads. Say that Hell2Pomegranate stays loaded when mods are off.
- **START-11:** If there is no matching log, use the result messages in the approved start table. Show that Hell2Pomegranate is not installed only when its absence and the right original are confirmed. If the game closes soon after it opens, show this fact and offer the logs. Do not call a fast exit a crash. If the user starts from Steam, h2macmods cannot show warnings first. If h2macmods is open, it can still check that session.
- **START-12:** Do not add a general check that tries to decide whether installed mods work together. Continue to use the usual compatibility results and dependency checks before mod changes.

## 14. Save backups

Decisions: [save backups](https://github.com/The-Black-Lodge/h2macmods/issues/25), [game start](https://github.com/The-Black-Lodge/h2macmods/issues/14)

- **SAVE-01:** Suggest a backup before mod updates, disabling, and removal, unless one was made since the last game session and the saves did not change. Suggest one before the next modded start after an Hell2Pomegranate or game update. Also suggest one for untested versions, and for changed or unknown game files. START-05 gives the first-start rules. Show the date of an earlier backup and let the user decide. Explain that a backup does not make mod changes safe.
- **SAVE-02:** Let users make a backup from Landing and Troubleshooting. Combine suggestions with other warnings. Let users make a backup, continue without one, or cancel. Select Cancel first. If a requested backup fails, stop until the user tries again or chooses to continue without it.
- **SAVE-03:** Find the save folder. If there are different possible folders, ask the user. Make sure that the game is closed and Steam has completed cloud sync. If the app cannot confirm the sync, ask the user to check it. Steam can stay open. If saves change during the copy, stop and ask the user to try again.
- **SAVE-04:** Copy the full save folder, including its settings and Steam Cloud file. Never change an original. Check the available space first. Do not follow links out of the folder. If a file type is not safe to copy, do not call the backup complete.
- **SAVE-05:** Compare every file name, size, and SHA-256. Make sure that the originals did not change. Then make the finished backup available in one step. Keep previous backups. If a copy fails, label it "incomplete". Do not say that matching files prove that a save will work with different mods.
- **SAVE-06:** Use `~/Library/Application Support/h2macmods/save-backups/` as the default private folder. Save the date and known Hell2Pomegranate, game, and last start data. Include the current mod list, but say that those mods might not have been used with the saves. Never add a backup or account data to logs, troubleshooting lines, or uploads. Warn users not to post backups in public places.
- **SAVE-07:** Let the user select a different folder, but not the save folder itself. Warn if it can sync online or is in the game, Steam, or mod folders. Explain the risk of a backup on the same disk. Show the size, location, and available space. Check files before the app says that a backup is good. Let the user open its folder.
- **SAVE-08:** Never delete a backup automatically. Keep it after updates and removal. To delete one, ask for two separate confirmations, with Cancel selected. Show its date and location.

  Delete only an unchanged backup that the app made and recognizes. If files were changed or added, open the folder but do not delete it. Do not restore a backup or show restore instructions.

## 15. Share logs

Decision: [log sharing](https://github.com/The-Black-Lodge/h2macmods/issues/11)

- **LOG-01:** Select the newest `LogOutput.log` first. Also offer `lovely.log`, the five newest older main logs, and startup logs. Let users show the remaining logs. Show the date and size of each log. Show missing and empty logs. Use only log files from the `backup` folder, because this folder can contain original libraries.
- **LOG-02:** Support the old `probe.log` and the new startup logs. Let users select more than one log. Ask them to check that its time agrees with the problem.
- **LOG-03:** Show a warning each time. List selected logs and say that they can contain the Mac user name and text from mods. Tell users to check them first, especially for public Discord use. Offer **Open logs**, **Continue**, and **Cancel**, with Cancel selected. Do not edit, censor, or upload a log.
- **LOG-04:** For one small log, show the original in Finder. If there are many logs or a log is too large, make a private zip that keeps their contents. Use an adjustable limit of about 10 MB. If the zip is still large, suggest fewer logs or a different method. Never remove part of a log or promise that Discord accepts a file.
- **LOG-05:** If the game is open or a log changes during a copy, recommend that the user closes the game. If the user continues, share a copy and warn that the newest lines can be missing. If Finder fails, show the file path. Remove only the temporary copies of the app that are more than one day old, when the app opens again. Never delete original logs.

## 16. Troubleshooting line

Decision: [troubleshooting line](https://github.com/The-Black-Lodge/h2macmods/issues/19)

- **LINE-01:** Include the creation time, app, Hell2Pomegranate, game, and macOS versions. Include depot, manifest, and compatibility list data. Include mod names, versions, and states. Mark unknown data, missing data, and unconfirmed versions. For a local Hell2Pomegranate build, use only the label "local build".
- **LINE-02:** Include known setup, dependency, duplicate, compatibility, Hell2Pomegranate, game file, and unfinished change problems. For changed game files, include only their number. Include the full check date. Do not call a size check intact. Do not start a new mod file check for the line.
- **LINE-03:** Let users exclude names of mods that are not on Thunderstore, but keep their number. Exclude those names from problem data also. Never include user names, paths, settings, saves, logs, local checksums, or account data. Mod names can still identify a person.
- **LINE-04:** Show all data in a readable form before a copy. Warn that copied text is readable, can be public, and replaces the clipboard. Select Cancel first. Use a format label, a version, compressed data, and an error check value.

  The check value does not prove the source. Do not let Discord change the text. If necessary, tell users to use code format.
- **LINE-05:** If the line has more than 1,900 characters, save its full text in a private temporary file and show it in Finder. Let users copy the full line for a different place. Say that it is too long for one Discord message. Never make it shorter. Use the log rules to clean temporary files.
- **LINE-06:** Accept pasted text or a selected file. Ignore spaces, line breaks, and Discord code marks. Check the label, length, format, limits, and check value before the app shows data. Limit unpacked data and item counts.

  Reject the full line if it is incomplete or damaged. If the format is too new, suggest an app update. Future app versions must read this format.
- **LINE-07:** Treat every imported value as untrusted. Remove terminal control text. Never run imported data, install mods, open links, change files, or look up mods online. Use only saved compatibility data. Save the line only if the user asks.
- **LINE-08:** Show setup problems that the other Mac reported first. Show local compatibility data separately with its date and number. Then show version and mod differences. Hide matching data unless the user selects it. Unknown does not mean different, and a difference does not prove a cause. Keep the format usable for later setup recreation, but do not recreate a setup in this release.

## 17. Required Hell2Pomegranate work

Decisions: [Hell2Pomegranate releases](https://github.com/The-Black-Lodge/h2macmods/issues/12), [logs](https://github.com/The-Black-Lodge/h2macmods/issues/11), [Windows-only code](https://github.com/The-Black-Lodge/h2macmods/issues/5), [licenses](https://github.com/The-Black-Lodge/h2macmods/issues/6), [tests](https://github.com/The-Black-Lodge/h2macmods/issues/22)

- **H2-01:** Add automatic tests for code that does not need the game. Use the safety rules in TEST-02 and TEST-03. Keep tests that use Steam or the game manual. Include the name and path rules in TEST-06.
- **H2-02:** Correct the Hell2Pomegranate file scripts so they never use an unknown original, leave the game without a library, or lose a newer file. Keep the tests while the scripts exist. After h2macmods can install mods, remove `install-mod.sh` and its instructions.
- **H2-03:** Use SemVer for Hell2Pomegranate in one location. Make its version readable without a game start. Keep the Hell2Modding identity that mods see. Show the version and commit in releases and logs.
- **H2-04:** Add a signed list that can change without a new release. Include its format, list number, date, and project. For each exact game, include its IDs and test result. Include the size and SHA-256 of its right original, even if Hell2Pomegranate was not tested with that game. Never invent data for an unknown game.
- **H2-05:** In the signed list, include each published Hell2Pomegranate version, release type, dylib checksum, and oldest h2macmods version. Identify test and bad releases. Keep old checksums. Record if a known problem can stop an unmodded game start. Use the same keys as h2macmods.
- **H2-06:** Make a checked support file for each release from the same data that the loader uses. List the Hell2Pomegranate version, game versions, and commit. List supported, partly supported, and unsupported `rom.memory` functions, with their limits. List full patterns, how they match, replacements, and exact tested mod files.

  Include error behavior and what the loader checks. Put its checksum in the signed release data. Perl must be able to read it without other modules. Do not give a mod a Works status.
- **H2-07:** Apply a mid-function mod patch only to its tested mod callback or file. If it does not match, do not apply it. Record the mod name and reason in the log. Give the correct error reason if the game instructions do not match.
- **LOG2-01:** Make a separate startup log for each game start. Keep the 10 newest, including the current log, and limit its size and the total size. Use a date and time in each name. Give h2macmods a reliable way to find the newest log. Keep the first and newest lines, and mark omitted lines. A crash must keep the newest lines that were already saved.
- **LOG2-02:** Give each start a clear state record for h2macmods. Include its process, start time, Hell2Pomegranate version, and mod state. The state can be unknown, on, off, or failed. Write a final state only after the mod system result is known.

  Keep `rom: disabled by rom_enabled` for old logs. `rom: boot done` must not mean that mods are on. Do not add a setting for one start.
- **LOG2-03:** Keep the old `probe.log` as one older log at first. Clean only logs that Hell2Pomegranate recognizes. Keep the console on the current log. If a log action fails, the game must still start.
- **H2-08:** Make Hell2Pomegranate safe for special characters in user names and paths. Do not let path text change the meaning of console commands. If a path is too long, stop only the affected function and show a clear error. Do not use a shortened path.
- **H2-09:** Rewrite Hell2Pomegranate documentation, user messages, and errors with the writing style. Keep mod names, protected text, and log text that tests or h2macmods use. Add the necessary README data from DOC-02 and automatic text checks.

## 18. Licenses

Decisions: [map](https://github.com/The-Black-Lodge/h2macmods/issues/1), [license research](https://github.com/The-Black-Lodge/h2macmods/issues/6), [Hell2Pomegranate releases](https://github.com/The-Black-Lodge/h2macmods/issues/12), [public release](https://github.com/The-Black-Lodge/h2macmods/issues/23), [tester builds](https://github.com/The-Black-Lodge/h2macmods/issues/29)

- **LEGAL-01:** Replace the `camelCase` code with the approved table of option names. Keep, remove, or replace the specified shared code. Do not wait for more permission. If the existing records do not confirm that the code can use its planned license, replace it. Keep private source findings out of public text. Make sure that the behavior that mods need stays the same.
- **LEGAL-02:** Use the MIT License with `Copyright (c) 2026 Jen Guerra` for code that Jen Guerra owns. Check the year before the release. Add the Hell2Pomegranate license with its complete notices. Never change the license or copyright of work from others.
- **LEGAL-03:** Find the correct notices for all Hell2Pomegranate source and final dylib contents. This includes C, C++, Lua, Rust, Frida, its included libraries, and the Rust standard library. Compare the final build with its notices. Stop if a notice is missing or wrong. Keep the notices after h2macmods installs Hell2Pomegranate.
- **LEGAL-04:** For every Hell2Pomegranate release, including test builds, supply the exact source for its LGPL parts. Supply the other files, texts, versions, and steps that users need to change and rebuild that Hell2Pomegranate version. Do not include game or Valve files. Users use their own game copy. Put the location in the installed notices. Keep the files available for the required time.
- **LEGAL-05:** Early, the maintainer must change each LGPL part and rebuild Hell2Pomegranate with only the release files and a game copy. Check that the game uses the changed code. If this method fails, load the LGPL parts as replaceable libraries or remove them. Then repeat the license checks. Do this before a build is shared.

## 19. Documentation and release tools

Decisions: [instructions](https://github.com/The-Black-Lodge/h2macmods/issues/27), [Hell2Pomegranate releases](https://github.com/The-Black-Lodge/h2macmods/issues/12), [public release](https://github.com/The-Black-Lodge/h2macmods/issues/23)

- **DOC-01:** Keep the h2macmods README short. Include the purpose, supported Macs, installer source, use, update, removal, privacy, license, and links. Show "Created by Jowday". Include the `curl` install command. Jowday approved it on 2026-12-03.
- **DOC-02:** Keep the Hell2Pomegranate README short: a summary, a work-in-progress note, credits, and the license. In the Hell2Pomegranate details document, include its purpose, supported systems, game changes, build steps, licenses, credits, LGPL source, and rebuild steps. Tell users to install Hell2Pomegranate through h2macmods. Include known limits.
- **DOC-03:** Prepare a full Mac wiki guide in the repository. Include all seven parts in the approved instructions ticket and the exact warnings. Include the date, applicable app and Hell2Pomegranate versions, and the supported terminal apps. Remove untested instructions or clearly say that they were not tested. Draft the notes and links between the Mac and CrossOver pages. Do not change the public wiki before Jowday approves it.
- **DOC-04:** Put necessary repair, removal, App Management, and Steam steps in the app or installer. Users must be able to read them without the internet. If macOS says that pasted code may be malware, the guide must use the two approved warnings. Never tell users to bypass **Malware Detected**.
- **DOC-05:** Add a GitHub report form for h2macmods, Hell2Pomegranate, or **I do not know**. Ask for versions, steps, the result, the exact error, and whether the problem occurs again. Ask about a minimum mod setup. Make a troubleshooting line optional. Warn about public data, and ask users not to include logs or saves. Discord is for help, and the form is for reports.
- **DOC-06:** Give users a private way to report security problems. Prepare the instructions before the repositories become public. Turn on GitHub private vulnerability reports immediately after each repository becomes public, when GitHub permits it. Let users request accessibility features, but say that screen readers were not tested.
- **DOC-07:** Update the README and draft wiki text with each applicable function. Replace sample versions and addresses only after the final checks. Use the final release files to follow every instruction and link. Inspect all screenshots for private data. Jowday must approve each wiki page. If a published instruction can cause damage, correct or remove it immediately.
- **DOC-08:** A person must compare the text with the official ASD-STE100 rules and dictionary before the release. Only Jowday can request the official copy with personal details. Do not put the dictionary in the repository. Do not say that the text complies with the standard.
- **REL-01:** Use a clean copy of the release commit, fixed tools and dependencies, and checked downloads for each Hell2Pomegranate build. Check the original game library on the Mac of the maintainer. Never change the game, mods, or main Hell2Pomegranate checkout. Do not upload a library from the game. Remove private paths from the build.
- **REL-02:** Before Hell2Pomegranate signing, check its tests, dylib version, processor type, minimum macOS version, ad-hoc signature, notices, and release files. Stop if there are private paths, or game or Valve files. Put the project, version, commit, and SHA-256 in signed data. Test the exact dylib in the game. If it changes, test it again. Do not publish automatically.
- **REL-03:** Use a release tool for h2macmods that checks its tests and exact files. It must make signed release data, a checksum, the matching installer, and license files. Examine files for private data. Prepare test GitHub release drafts. Publish a final release only after the maintainer reads the notes and confirms in a terminal, and only from a commit that is on GitHub. After it publishes, download the files to check them, and commit the new version of the repository copy. Never replace a published file. Use a new version for a correction.
- **REL-04:** Jowday must use two-factor authentication on GitHub. Jowday must make a new release key with a password, and a separate backup key. Use them only for releases. Keep the private backup key offline. Test a signature with each key, and put both public keys in the app.

  Never put a private key in a repository, a release, or GitHub. If a private key becomes public, stop and replace it. Make and sign the affected files again. Agents must not make or copy these keys.

## 20. Tests and release sequence

Decisions: [test plan](https://github.com/The-Black-Lodge/h2macmods/issues/22), [public release](https://github.com/The-Black-Lodge/h2macmods/issues/23), [tester builds](https://github.com/The-Black-Lodge/h2macmods/issues/29), [compatibility tests](https://github.com/The-Black-Lodge/h2macmods/issues/18)

- **VAL-01:** Use all six areas of the approved maintainer test plan. Before each real game test, compare every game file and folder again with Steam. Turn off Steam Cloud and back up the saves that must stay. Start each game without mods and do not load a save.

  Close the games, and then compare the files again. Use new profiles if a test needs a save. Never use the original saves.
- **VAL-02:** On the Mac of the maintainer, test two signed test builds. Include installation, real Steam and file checks, updates, repair, removal, real mods, logs, and a troubleshooting line. Follow the draft instructions. Do this before the repositories become public. Test the final files again after the volunteer tests. The maintainer may test with a second copy of macOS, but this is optional.
- **VAL-03:** Prepare clear test instructions, risks, data removal steps, and a private result method. Include save backups, Steam Cloud, test profiles, and special characters. Include a permission test with a notarized app that is safe to change. Do not put private data in public results. Volunteers can stop at any time.
- **VAL-04:** Two or three volunteers must test the two published test builds from their public addresses. Together, they must complete each approved test step with only the supplied instructions. Each volunteer must make more save backups, use a new test profile, and turn off Steam Cloud. Before an update test, make sure that the first build operates correctly.
- **VAL-05:** At least one volunteer must use the current macOS version, must not have installed Hell2Pomegranate before, and must have no additional terminal access. Use the approved App Management control test before the Hell2Pomegranate installation. If it cannot give a useful result, record that result as unknown. This unknown result does not stop the release.
- **VAL-06:** Record the Mac, macOS, terminal app, Steam library location, versions, results, and blocked actions. Try to include macOS 13.3, an external Steam library, and a different terminal app. A special-character test with the two projects and the real game is necessary. If no volunteer can do it, the maintainer can use a separate test account. Put all untested conditions in the release notes.
- **VAL-07:** After the test builds are public, a person with a different Mac must rebuild Hell2Pomegranate. They must change each LGPL part and use only the release files and their game copy. They must check that the changed code runs. This person can also do another volunteer test.
- **VAL-08:** Stop the release for each condition in the approved test plan, including data loss, unsafe operation, broken main functions, or incomplete mandatory work. Correct the problem and repeat affected tests. If macOS blocks a change, the app must keep the game safe and give the correct steps. Jowday decides if other recorded problems are acceptable.
- **SHIP-01:** Before the repositories become public, examine all files, commits, branches, issues, comments, edit history, and activity in both repositories. Also examine release files, screenshots, and links. Look for private data, keys, and game or Valve files. Use searches and a manual check. Keep the current repositories and full history. Stop and ask Jowday if a correction would change history.
- **SHIP-02:** Before the volunteer tests, complete the license work, privacy check, automatic tests, and maintainer tests. Complete the test builds, release drafts, documents, and all work that must be ready before this stage. Jowday must approve the exact repository contents, history, and release files. If an item changes, repeat the check and approval.
- **SHIP-03:** Get a separate approval for each public action. Make Hell2Pomegranate public, and then make h2macmods public. Turn on private security reports. Then publish the Hell2Pomegranate test builds, and then the h2macmods test builds.

  Without an account, check the links, signatures, checksums, and license files. Do this after each action. If a check fails, stop. Do not give volunteers the builds yet.
- **SHIP-04:** Do not publish the wiki page while test builds are public. The README install command is public. Jowday approved it on 2026-12-03. Do not start the daily scan or announce the release. Send volunteer instructions in a private channel. Say clearly that other people can find the test builds.
- **SHIP-05:** After satisfactory tests, build, sign, and test the final files. Run every automatic test again. Check the licenses again. Repeat the privacy check for all changes since the first check. Examine the final files, history, tests, documents, compatibility list, and known problems.

  Download the draft files and compare them with the signed files. Use a temporary local copy to test the final addresses. Get approval from Jowday for this exact release. If a real game update was not tested, say so in the release notes.
- **SHIP-06:** Publish the final Hell2Pomegranate release, and then the final h2macmods release. Get a separate approval for each. After each release, check its files without an account. Make the approved compatibility list available with h2macmods. Do the full test from the public addresses with a new test profile. h2macmods must use only the Hell2Pomegranate release that passed its tests. If a file changes, use a new version, sign it, and repeat the applicable tests.
- **SHIP-07:** After the full public test is satisfactory, get approval to publish the wiki page. Put the install command in the wiki page at this time. Add the CrossOver page links, and check all public links and forms without an account. Then start the daily scan with minimum permissions.

  Examine its first result before it operates again. Get separate approval for an announcement. Do not publish the announcement for Jowday.
- **SHIP-08:** Never replace files from a published release. For a bad release, use signed data to warn users and use a new version for a correction. If a problem can cause damage, remove the install command and warn affected users. A private repository does not remove copies that people already made.

## 21. Not in this release

Decisions: [map](https://github.com/The-Black-Lodge/h2macmods/issues/1), [accessibility](https://github.com/The-Black-Lodge/h2macmods/issues/26), [save backups](https://github.com/The-Black-Lodge/h2macmods/issues/25)

- The final look
- Plain text mode, reduced motion, extra accessibility settings, and VoiceOver tests
- Save restoration and instructions for save restoration
- Restoration of saved mod file copies from the app
- Recreation of a shared setup, mod profiles, and imports from r2modman or CrossOver
- Selection of old mod versions, and saved or additional filters
- Homebrew, pip, a paid Apple developer account, and release builds on GitHub
- Epic and Mac App Store versions of Hades II
- The operation or conversion of old-style mods
- A check that decides whether different mods work together

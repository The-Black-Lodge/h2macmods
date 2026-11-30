# Finding the game, its version and its original library

Research for [issue 3](https://github.com/southpawgeek/h2macmods/issues/3). Checked read-only on one Apple silicon Mac on 2026-11-30.

## Short answer

- **Find it:** start with Steam's own folder, then add each `path` from `libraryfolders.vdf`. Look for `steamapps/appmanifest_1145350.acf` in every library, even if that library's `apps` list doesn't mention the game. Join `steamapps/common`, the manifest's `installdir` and `Hades II.app`. Then check the bundle ID and Mac depot `1145355`. Stock Perl can do all of this.
- **Identify the version:** use the **installed manifest ID of depot 1145355** to identify the Mac files. Show the Steam build ID and the game's version too, but neither proves which library is installed.
- **Identify the original:** compare its whole-file SHA-1 and size with the entry for `libsdkencryptedappticket.dylib` in the matching depot manifest. Steam keeps that manifest in `depotcache`. This worked here without a network connection. The file format isn't documented, so the app also needs a safe path for when it can't read it. A backup's name, date, location or recorded build isn't proof.
- **A leftover `.orig.dylib` can be wrong.** If Steam installs a new original, h2macos's current `install.sh` **overwrites that new file without saving it**. `uninstall.sh` can then restore the old one. A run with dummy files confirmed both.
- **What Steam changes:** one file check replaced h2macos's file with the original and deleted nothing. Steam can also run a full check and repair files **during an update**, so an update may remove h2macos's file even if its original didn't change. What happens to extra files during updates and reinstalls, and to this library during updates, **needs testing**.
- **If there's no clear match, change nothing** and explain how to use Steam's file check.

"Confirmed" below means documented, read in source code, or directly seen here. Something seen on this Mac isn't a promise from Valve. "Inferred" and "needs testing" are marked.

## Finding the game

### What Steam's files look like (confirmed here, not guaranteed)

Valve says `appmanifest_[appid].acf` shows an app's current install state in KeyValues format ([Uploading to Steam][upload]). It doesn't promise the fields below. I found no Valve specification for `libraryfolders.vdf`.

| File | Fields used |
|---|---|
| `~/Library/Application Support/Steam/steamapps/libraryfolders.vdf` | `libraryfolders` → numbered entries → `path`. The copy in Steam's `config` folder was identical. |
| `<library>/steamapps/appmanifest_1145350.acf` | `appid`, `installdir`, `StateFlags`, `buildid`, `TargetBuildID`, and `InstalledDepots` → `1145355` → `manifest` |

This Mac has one library, one copy of the game and one installed depot. Both files are ASCII. **I didn't have real examples of extra drives, non-ASCII paths or duplicate installs.** The app should never show, save or send `LastOwner` or details of other apps.

### Parsing them safely

Use a small parser, not a regex for each line:

1. Open files as raw bytes. Limit their size (1 MB is plenty) and nesting. Reject NUL bytes, incomplete input and leftover braces. A UTF-8 byte order mark (BOM) and CRLF line endings are fine.
2. Read quoted strings, `{`, `}` and `//` comments. Braces or slashes inside quotes are part of the value.
3. Decode each escape once, from left to right. Don't use several replacements in a row, which can turn an escaped backslash followed by `n` into a new line.
4. Don't follow `#include` or `#base`, or run any value through a shell. If the file uses something unexpected, including conditionals, treat it as unreadable.
5. Keep pairs in order until duplicates are checked. If a field the app needs appears twice, reject that record instead of picking one.

Escapes vary between programs. Valve's public Source SDK parser leaves them **off** by default and supports `#include` and `#base` ([KeyValues.cpp, lines 462, 566, 2278 and 2294][kv]). SteamKit, a third-party project, decodes `\\`, `\n`, `\r` and `\t`, and otherwise keeps the character after the backslash, so `\"` becomes `"` ([KeyValue.cs, lines 17–22 and 149–160][skv]). Neither is the Steam client's source code. How the Mac client writes quotes and backslashes **needs testing**. Check that decoded paths exist, and if one doesn't, ask for the location instead of trying other spellings.

A throwaway parser written for `/usr/bin/perl` 5.34.1 passed 12 made-up cases. They covered escaped quotes and backslashes, braces and slashes in values, both ways of encoding an accented character (NFC and NFD), BOM with CRLF, duplicate fields, incomplete input, extra braces and unknown escapes. It stopped at unknown escapes instead of guessing. It also read both real files. It didn't test missing drives or Steam's own output for unusual paths.

### Paths, drives and duplicates

These are recommended rules based on the limits above:

- **Non-ASCII paths:** use the original path bytes for file access. Only decode a separate copy for display, and make control characters visible. APFS preserves how a name is encoded and treats equivalent Unicode forms as the same name ([Apple's APFS FAQ][apfs]). Other drive formats may not, so don't change the encoding, or compare paths by changing their case.
- **Missing drives:** "library unavailable" isn't the same as "not installed". Never create a missing library folder: an empty folder in `/Volumes` might only be an old mount point. Keep checking the other libraries, and check again just before making changes. If access is denied, say that instead.
- **Old entries:** the app list in `libraryfolders.vdf` may be out of date, so check for the game's `.acf` file itself. An `.acf` file without a game is an incomplete install. A game without an `.acf` file isn't a confirmed Steam install.
- **Bad values:** library paths must be absolute. `installdir` must be one folder name: reject an empty value, `.`, `..`, `/` or NUL. After resolving links, the app must still be inside that library's `steamapps/common`. Treat unexpected links as unclear.
- **Duplicates:** resolve paths, then use device and inode numbers to combine paths to the same app. If there's more than one real copy, show them all and ask. Don't assume the newest or first one is right, because **I couldn't confirm which one Steam would start**. Use the selected library's `.acf` file, never one from another copy. Don't assume the copy being repaired is the one Steam will start.
- **A location the user chooses:** accept the app, its install folder or its library. Work out which library it's in, then run the same checks. Choosing a location doesn't skip them.

### Telling the Steam version from others

Treat it as Steam's Mac version only if **all** of these match:

1. A readable `.acf` file in the same library has app ID `1145350`, and its `installdir` leads to this app.
2. It lists Mac depot `1145355`. This is the only depot seen here, so if Steam changes it, treat the version as unsupported until it's checked.
3. `CFBundleIdentifier` is `com.supergiantgames.macos.hades2`, and the app and its main program exist.

This matches the app to Steam's install record, but doesn't prove that its files are unchanged. A copy placed over a Steam install could still match.

**The bundle ID alone isn't enough.** I didn't have Epic or Mac App Store copies to compare. Don't identify a store by its libraries either: **the Steam version includes both `libsteam_api.dylib` and `libEOSSDK-Mac-Shipping.dylib`** (Epic's SDK). An app without a matching Steam record isn't confirmed as the Steam version. A Windows copy doesn't have this Mac app and depot.

## Identifying the installed version

| Identifier | What it tells us | Limits |
|---|---|---|
| **Depot + manifest ID** | Which version of the Mac files Steam has recorded. Valve gives each depot version a manifest with a unique 64-bit ID ([upload docs][upload]). **Best version key.** | Doesn't prove the files on disk still match. Keep it as text. |
| **Steam build ID** (`buildid`) | Which Steam build is recorded. A build can contain several depots ([Valve's builds docs][builds]). | It can change without the Mac files changing (inferred). Valve says the ID from `GetAppBuildId` "may change at any time based on backend updates" ([ISteamApps][apps]). The `.acf` field isn't documented as the same value. |
| **`TargetBuildID`** | The build Steam is working toward (inferred from its name and values). | Not the installed version. |
| **`CFBundleVersion`** and **`CFBundleShortVersionString`** | The version the game reports. Good for display and troubleshooting. | No known rule links them to Steam's IDs. They could stay the same when files change. |
| **SHA-1 and size from the manifest** | Whether one file matches Steam's version. | Only works with the right manifest. |
| **Maintainer's SHA-256 list** | Whether a file matches one the maintainer has checked. | Must be updated for each new file. |

All of these matched at the time of the check:

| Item | Value |
|---|---|
| Build ID and target build ID | `25481925` |
| Depot and manifest ID | `1145355` / `6074399018039939872` |
| Game version | `143476`, shown as `1.143476` |
| `Info.plist` SHA-1 | `d266285ab6ef81b579c5599815608e3caa9f5c97` (matches the manifest) |

This is **one known match, not a conversion rule**. Because `Info.plist` matches the manifest, that version does belong to these Steam files. The app can make the same check. A build could keep the same Mac manifest, and several manifests could contain the same library, so a backup from an older build **may still be right**. A backup from the same build could also be damaged. Compare the files themselves.

Finding the right original **doesn't mean h2macos supports this game version**. That's a separate check. h2macos has code tied to specific game builds, and mentions build 1.143476 in places such as [`loader.c`, line 154][loader]. I didn't find an existing version check in its source or docs, but I only did a targeted search.

## Reading Steam's update state

`StateFlags` combines several values by adding bits. I found no Valve documentation for them. Steam's log names and number codes gave these matches:

| Bit | State | Evidence |
|---:|---|---|
| 2 | Update required | Seen in log codes and `.acf` files |
| 4 | Fully installed | Same |
| 8 | Update queued | Seen in log codes |
| 128 (`0x80`) | Files corrupt | Seen in log codes |
| 1024 (`0x400`) | Update started | Seen in log codes |

These meanings are **inferred from matching log entries**. Other states seen in the logs include Files Missing, Update Running, App Running and Uninstalling, but I didn't confirm their numbers. Don't rely on community lists for those numbers.

Across this Mac's `.acf` files, 11 had state `4` and matching build IDs. One had state `4` and no target build ID. Two had state `6` and a different target build ID. State `6` still includes "fully installed", so **checking only bit 4 would miss a pending update**.

Recommended check before changing game files:

1. `StateFlags` is exactly `4`. Treat anything else, including unknown bits, as not ready.
2. `TargetBuildID` matches `buildid`, or is missing. Any other value, including `0`, isn't ready until someone has tested what it means.
3. The app's and depot's IDs are readable, and the game isn't running. Check for the running game separately, because **I don't know how quickly Steam updates the `.acf` file**.
4. Read the `.acf` file and manifest, check the game files, then read the `.acf` file again. Stop if any values used above changed. Check everything again just before making changes.

These checks **can't lock Steam**, so it could still start an update between the last check and the change. [Issues 12](https://github.com/southpawgeek/h2macmods/issues/12), [13](https://github.com/southpawgeek/h2macmods/issues/13) and [14](https://github.com/southpawgeek/h2macmods/issues/14) are waiting on this research, so any of their plans that change game files need to allow for that. One option is asking users to quit Steam before repairs. Even then, the app should check its work afterward and be able to undo it safely.

Don't use download or staging byte counts to tell if Steam is busy: the finished file check left them above zero. Don't use `steamapps/downloading` on its own either. Logs are useful for research, but can be cleared or change format, and can include private details. **The app shouldn't need them.**

## Confirming the original library

### Best check: Steam's cached manifest

Valve says a manifest lists each file's size, SHA-1 hash and flags ([builds docs][builds]). It doesn't document the client's cached file. Here it was:

`~/Library/Application Support/Steam/depotcache/1145355_6074399018039939872.manifest`

The file's sections and fields match SteamKit's reader ([DepotManifest.cs, lines 28–31 and 360–400][manifest]) and the unofficial [manifest definitions, lines 9–41][proto]. A throwaway stock Perl reader found:

| Check | Result |
|---|---|
| Depot and manifest IDs inside the file | Match the `.acf` file |
| File names encrypted | No |
| Entry | `Hades II.app\Contents\Frameworks\libsdkencryptedappticket.dylib` (the manifest uses backslashes) |
| Size | 2,577,120 bytes |
| SHA-1 in the manifest | `fd805cf1d24baaaf3c3b7a9a1b7219323f69910d` |
| `.orig.dylib` and the backup | **Both match** the size and SHA-1 |
| SHA-256 of both copies | `201dcc94402cfe8a40bf4b8e07182c1b0f20512d7eaf24dd407fb3251ae376cb` |

Build the manifest's file name from the IDs in the `.acf` file. Don't pick the newest file. This manifest's modified date was earlier than the install date, so dates don't show which one is current. Check that:

- The depot and manifest IDs inside it match, file names aren't encrypted, every length is within limits, and the end marker is there with nothing after it.
- Exactly one entry has the expected path, with a valid size and a 20-byte SHA-1.
- The library is a regular file, not a link, and its size and **whole-file** SHA-1 match.

This cached manifest has an **empty signature section**. My reader didn't check its checksums either. Matching it shows that a file is the one this manifest describes, but doesn't prove who made it. SHA-1 works for matching Steam's record, but **isn't a security check**. Use SHA-256 for the app's own records and the maintainer's list. Only one manifest was tested, so Steam could clear it, encrypt its names or change its format. If so, the app shouldn't guess, fetch manifests with the user's account or ask for Steam credentials. Checking the rest of the game is covered by [issue 7](https://github.com/southpawgeek/h2macmods/issues/7).

### Other checks

- **Maintainer's list (recommended backup method):** match the exact depot and manifest IDs to the library's size and SHA-256. Only add values from a file checked against that manifest. This can work without a cached manifest. If both are available but disagree, stop.
- **The game's `CodeResources` (supporting evidence only):** it lists the library's code hashes. The original's arm64 hash, `5ffb93fc74bead0edbe5f32a04e1e9bc3f47eb61`, is listed, and h2macos's isn't. `CodeResources` itself matches the manifest. **Don't use this alone:** the code hash covers one architecture's code, not the whole universal file, and this game's overall app signature is already invalid ([injection facts, section 1][injection]).
- **Not proof:** a valid signature on the library, its install name or version, its size alone, its dates or its file name. The original and h2macos's file **both pass** `codesign --verify --strict`, and they have the same install name and version. Both are ad-hoc signed, so neither signature shows who made the file. A backup's recorded hash shows only that it hasn't changed since it was saved, not that it's right for this version.

Don't require `otool` or `lipo`. On this Mac, `/usr/bin/otool` links to the system's developer-tool selector library (`libxcselect`), so it may need Apple's Command Line Tools. I didn't check `lipo` the same way. A developer Mac can't show whether either works without those tools, and these checks don't need them. Everything needed for the manifest check comes with stock Perl, including `Digest::SHA`. The paths used for `plutil` and `codesign` here were `/usr/bin/plutil` and `/usr/bin/codesign`. I only ran them on macOS 27, so test them, and Perl, on macOS 13.3.

### What to do with each combination

Here, "right" means the file matches the installed manifest, or the maintainer's list for that exact manifest. To recognize h2macos's file, use the hashes of known releases. Its link to `.orig.dylib` doesn't prove where it came from. A local build is unknown unless its exact hash was saved at install.

| File the game loads | `.orig.dylib` | Backup | Safe conclusion |
|---|---|---|---|
| Right original | Missing, right or wrong | Any | Steam's file is in place. **Save this file before installing h2macos**, even if an older `.orig.dylib` exists. When uninstalling, **don't replace it** with `.orig.dylib`. |
| Known h2macos file | Right | Any | The right original is available to restore. This doesn't mean h2macos supports the game version. |
| Known h2macos file | Wrong or missing | Right | The backup can be used for a repair. Check it again after copying. |
| Known h2macos file | Wrong or missing | Wrong or missing | There's no right original. Don't restore anything: explain Steam's file check. |
| Missing | Right, or not | Right, or not | A right copy could be used for a repair, but the missing file needs explaining. If there isn't one, use Steam's file check. |
| Unknown | Any | Any | It could be a newer game file, a local build or another change. **Leave it alone**, even if a saved copy is right. |
| Any | Can't check | Can't check | If the loaded file can't be confirmed either, don't guess. If it's confirmed as right, the first row applies. |

Save originals by whole-file SHA-256, along with the depot and manifest IDs, build ID and game version. Never overwrite an older one. Use real copies, not hard links: Steam's log says it shortened some files during checks. **I didn't confirm whether it edits files in place**, but if it does, a hard-linked backup would change too. For changes, prepare a checked copy in the same folder, check the state again, then rename the copy into place. Check the files again afterward. Two renames don't count as one safe change, so the plan also has to cover an interruption between them.

## Why a leftover `.orig.dylib` can be wrong

This can happen with the current scripts ([install.sh, lines 12–17][install]; [uninstall.sh, lines 5–6][uninstall]):

1. The first install saves original **A** as `.orig.dylib` and in the backup. The game now loads h2macos's file.
2. An update changes the library, and Steam replaces h2macos's file with new original **B**. If Steam leaves extra files alone, `.orig.dylib` is still **A**.
3. `install.sh` sees `.orig.dylib`, so it skips saving **B**. It then replaces **B** with h2macos's file. **Both saved copies are A, and B is gone.**
4. h2macos now passes calls on to **A**. `uninstall.sh` also puts **A** back, without checking its version. If it's run right after step 2, it replaces **B** directly.

I ran unchanged copies of both scripts on dummy files in a temporary folder, using text files for A, B and h2macos. Steps 1–4 happened as described, including the loss of B. This proves what the **scripts** do, not that Steam would leave A in place. After a file check that doesn't change the version, the leftover can still be right. The name can't tell these cases apart. `uninstall.sh` also doesn't check whether the game is running.

The ADR says this library rarely changes because the October update didn't change it. The injection notes list an August 13 modified date from before the file check, which matches an update on this Mac. Steam probably wrote the file then, but **that doesn't prove its contents changed**. Don't rely on changes being rare.

## What Steam changes

Valve says updates build new files beside the old ones, then Steam "commits" them by deleting old files and moving new ones in ([upload docs][upload]). It also says `userconfig` files aren't overwritten by updates and don't fail verification for being different ([same page][upload]). This library's manifest flags are `0`. I found no Valve promise about extra files.

| Action | h2macos's file | Renamed original and other extra files |
|---|---|---|
| **File check, same version** | **Restored to the original (confirmed once).** Steam found one wrong file, downloaded its 2,577,120-byte replacement and recorded 1 updated, 0 moved and 0 deleted files. The build and manifest stayed the same. | The ADR says `.orig.dylib` stayed ([consequences][adr]), and no files were recorded as deleted. Other extra files **need testing**. |
| **Update that changes this library** | Probably replaced, perhaps after a failed attempt and full check (inferred). **Needs testing.** | Steam may leave them, making `.orig.dylib` out of date. **Needs testing.** |
| **Update that doesn't change this library** | May stay. If the update starts a full check, Steam may restore the original. **Don't assume it survives.** | Probably left alone (inferred). **Needs testing.** |
| **Uninstall and reinstall** | A fresh install should include the original (inferred). Files left in the folder could affect this. | **Unknown.** The local log had uninstalls of other apps, but their messages didn't say what happened to extra files. The h2macos backup is outside the game folder, so Steam probably leaves it alone, but it could be old. |
| **Moving to another Steam library** | **Unknown.** | **Unknown.** Find the game again afterward. |

**Updates can repair other files too.** In two earlier updates on this Mac, Steam couldn't read the data it expected from an installed file and reported corrupt game files. It stopped, ran a full check, then automatically tried again and finished. Those updates involved other changed files, not this library. They show that **updates can trigger a full check**, but not that every update does or that it would always replace h2macos's file. Check the library after every update, even if its expected hash is the same.

## Steam tests for the maintainer

**The maintainer has to do these.** I didn't start Steam or the game, or change any Steam files. Use a spare Mac or macOS user account if possible, and never edit an `.acf` file or manifest to force a result. Menu names may differ between Steam versions.

### Before each test

1. Quit the game. Check that Steam Cloud has finished, then use Finder to copy `~/Library/Application Support/Supergiant Games/Hades II` somewhere outside the game and Steam folders. Check that the copy opens. Don't restore saves during these tests unless something goes wrong.
2. Copy `~/Library/Application Support/h2macos` somewhere safe too. Don't run the current h2macos install or uninstall script during a test. **If Steam replaces the library, those scripts could lose the new original.**
3. Save this read-only script outside the repo as `snapshot.sh`. Run it with `bash snapshot.sh "/path/to/SteamLibrary"`, using the folder that **contains** `steamapps`. For the usual location, use `"$HOME/Library/Application Support/Steam"`. Run it before and after every test and compare the results. It doesn't print account IDs, logs or full paths.

```bash
#!/bin/bash
set -u
LIB="${1:?Enter the Steam library folder}"
ACF="$LIB/steamapps/appmanifest_1145350.acf"
APP="$LIB/steamapps/common/Hades II/Hades II.app"
FW="$APP/Contents/Frameworks"
date
if [ -f "$ACF" ]; then
  /usr/bin/grep -E '^[[:space:]]*"(StateFlags|buildid|TargetBuildID|1145355|manifest)"' "$ACF"
else
  echo "ACF missing or library unavailable"
fi
if [ -f "$APP/Contents/Info.plist" ]; then
  /usr/bin/plutil -extract CFBundleVersion raw -o - "$APP/Contents/Info.plist"
else
  echo "Game app missing or unavailable"
fi
for name in libsdkencryptedappticket.dylib libsdkencryptedappticket.orig.dylib h2-test-marker.txt; do
  if [ -f "$FW/$name" ]; then
    echo "$name"
    /usr/bin/stat -f 'size=%z modified=%m inode=%i' "$FW/$name"
    /usr/bin/shasum -a 1 < "$FW/$name"
    /usr/bin/shasum -a 256 < "$FW/$name"
  else
    echo "$name: missing"
  fi
done
```

If the folder isn't called `Hades II`, change that part of `APP` to the `installdir` value. If a result is unclear, keep both snapshots and stop. For a file check or update, you can also note Steam's updated, moved and deleted counts, but don't share the log itself.

### Test 1: file check and extra files

1. Start with a working h2macos install whose `.orig.dylib` matches the current manifest. Quit the game.
2. In Finder, open the app's `Contents/Frameworks` folder. Add a plain-text file called `h2-test-marker.txt` containing `test`. Don't change any other files. Take a snapshot.
3. In Steam, open Hades II's **Properties → Installed Files** and choose **Verify integrity of game files**. Wait for it to finish, and for any downloads to finish too. **Don't start the game.** Take another snapshot right away, then again after quitting Steam normally. Record whether `StateFlags` changes between the last two.
4. Expect the main library to match `.orig.dylib`, with the build and manifest unchanged. If the manifest changed, this was also an update, so record it under Test 2. Record whether `.orig.dylib` and the marker stayed the same.
5. After saving the results, move the marker to the Trash in Finder. **Don't rename `.orig.dylib` back over the restored library.** Wait for a fixed installer before reinstalling h2macos.

### Test 2: real updates

Run this for two kinds of update: one that changes this library and one that doesn't. You can't choose which kind arrives. **Don't fake an update or edit Steam's files.** If one of these updates never comes, leave that result untested.

1. When an update is available but hasn't started, quit the game and take a snapshot. Save the right original, named with its SHA-256, outside the Steam and h2macos folders. In Finder, add the same marker, then take another snapshot. If Steam has already started updating, don't change any files and wait for another update.
2. Let Steam finish updating. **Don't start the game, run a file check or install h2macos.** Take a snapshot, quit Steam normally, then take another.
3. Once the prototype is available, use its manifest check to find the new expected size and SHA-1. Until then, compare the files but **don't say which one is right** based on a script or file name.
4. Record whether the expected hash changed, what happened to h2macos's file, `.orig.dylib` and the marker, and whether Steam ran a full check. A leftover with the old hash is out of date only if the expected hash changed.
5. After saving the results, move only the marker to the Trash. If the main library isn't right, use Steam's file check. Leave `.orig.dylib` alone until a fixed installer can check it.

### Test 3: uninstall and reinstall

**Use a spare Mac or macOS user account with its own Steam library.** This deletes the game (about 11.7 GB on disk) and needs another download.

1. Finish the save backup above and check that the copy opens. Add the same marker and take a snapshot.
2. Uninstall only Hades II through Steam. After it finishes, quit Steam normally. Take a snapshot: "missing" results are expected. In Finder, note whether the game folder, `.orig.dylib` and marker are still there. Don't delete anything that's left, because step 3 tests what Steam does with it.
3. Open Steam and install the game in the **same library**. When it finishes, don't start the game. Take a snapshot, then compare everything with the first one. Check that the h2macos backup didn't change. If the manifest changed, a different library hash doesn't by itself show a problem.
4. After saving the results, move the marker to the Trash if it's still there. Compare the saves with the backup, but don't start the game until any differences or Steam Cloud warnings are understood.

### Test 4: another drive, unusual paths and moving the game

1. On the spare setup, use an external drive with nothing important on it. Don't reformat it. In Finder, create a folder with an accented character and a space in its name, such as `Jeux été`. Add it as a library in **Steam → Settings → Storage**. Note the drive's format.
2. If Finder and Steam allow it, repeat with separate folders whose names contain `"` and `\`. If either refuses a name, record that and don't work around it.
3. Quit Steam normally. Check only the matching `path` line in `libraryfolders.vdf`, and record how the special characters were written. Don't share the full path or file.
4. Take a snapshot of the game in its current library. Use Steam's Storage page to move it to the external library. Once it's finished, quit Steam and take snapshots of both libraries. Record whether each has an `.acf` file, and what happened to all three files listed in the snapshot script.
5. With the game and Steam both closed, eject the drive in Finder. Take a snapshot using the same external path. Once the prototype is available, check that it says the library is unavailable, not that the game is uninstalled, and doesn't create anything in `/Volumes`.
6. Reconnect the drive, open Steam and let it finish any work. Quit Steam and take another snapshot. Then use Steam's Storage page to move the game back, and compare again. Remove the test libraries in Steam only after checking that they're empty.

### Test 5: changing states and duplicate copies

1. During the next real update, run only the snapshot script before it starts, while it's queued, downloading and paused, and after it finishes. Don't change files. Take one while the game is running, then one after it quits and one after Steam quits. Note Steam's status beside each result. This tests state numbers and how quickly the `.acf` file changes. It can't show that every state was seen.
2. **Don't create duplicates by copying `.acf` files or changing Steam's library list.** The build phase should use made-up folders to test duplicate and out-of-date entries. If a real duplicate turns up, save both snapshots and note which one Steam opens with **Browse local files**. That still might not be the one it starts.

### Build-phase tests

The builder can do these without Steam, using made-up files:

- Test the parser and manifest reader with incomplete files, huge lengths, duplicate fields and entries, encrypted names, wrong IDs and missing manifests. Every unclear result must leave the files alone.
- Test every row in the original-library table. Include a new original beside an older `.orig.dylib`, a local h2macos build, links, and changes between checking and replacing a file.
- Test paths with spaces, quotes, backslashes and accented characters, and libraries that are missing or can't be read. Run all of this with stock Perl on macOS 13.3.

## What this means for the waiting decisions

These are facts for the decisions, not the decisions themselves:

- **Issues [12](https://github.com/southpawgeek/h2macmods/issues/12), [13](https://github.com/southpawgeek/h2macmods/issues/13) and [14](https://github.com/southpawgeek/h2macmods/issues/14)** all depend on this research. Where they cover installing, starting, repairing or uninstalling, keep four results separate: the selected Steam copy, whether Steam is ready, whether the original is right, and whether h2macos supports the game version. One passing doesn't mean the others do.
- The current h2macos scripts **aren't safe to use for repairs or uninstalls** after Steam changes the library. h2macos needs its own ticket for this. Checking a leftover only by its name doesn't fix the problem.
- For maintainers, the choice is how to handle a missing or unreadable manifest. A SHA-256 list for each manifest covers checked versions. Without a match, the safe result is to leave the files alone. That may also block a first install on a new game version, even if it's a clean install.
- Build ID, manifest ID and game version can all go in the troubleshooting line as separate values. They don't reveal account details.
- Before promising what survives updates, reinstalls or moves, run the tests above. Until then, check everything again after each one.

## What I couldn't find out

- Valve's specification for these local files, or a promise that Steam keeps cached manifests.
- How the Mac client writes unusual paths, which duplicate Steam starts, or exactly when it updates the `.acf` file.
- Whether this library's contents changed in earlier updates. Only the current manifest for this depot was cached.
- How Epic and Mac App Store copies identify themselves, or what happens to extra files during updates, uninstalls and moves.
- Valve's Steam Support page about file checks: the downloaded page didn't include the article. The menu names in the tests came from a web search summary of that page, so they're **unconfirmed**.

## Sources

Valve pages were checked on 2026-11-30. Local results come from this Mac's Steam files and logs, which aren't included here.

[upload]: https://partner.steamgames.com/doc/sdk/uploading
[builds]: https://partner.steamgames.com/doc/store/application/builds
[apps]: https://partner.steamgames.com/doc/api/ISteamApps#GetAppBuildId
[apfs]: https://developer.apple.com/library/archive/documentation/FileManagement/Conceptual/APFS_Guide/FAQ/FAQ.html
[kv]: https://github.com/ValveSoftware/source-sdk-2013/blob/3e957b70b167929f120360115d359d1ecb4c1699/src/tier1/KeyValues.cpp#L462
[skv]: https://github.com/SteamRE/SteamKit/blob/7c6e2f0309aa2d33c0769d18cf799450c0d02f91/SteamKit2/SteamKit2/Types/KeyValue.cs#L149-L160
[manifest]: https://github.com/SteamRE/SteamKit/blob/7c6e2f0309aa2d33c0769d18cf799450c0d02f91/SteamKit2/SteamKit2/Types/DepotManifest.cs#L360-L400
[proto]: https://github.com/SteamDatabase/Protobufs/blob/07b4d132ff66b915164ff47a31e3666f2a73a23b/steam/content_manifest.proto#L9-L41
[install]: https://github.com/The-Black-Lodge/h2macos/blob/dfa8d27e2974713e989d22e0b74451f601fc4da6/scripts/install.sh#L12-L17
[uninstall]: https://github.com/The-Black-Lodge/h2macos/blob/dfa8d27e2974713e989d22e0b74451f601fc4da6/scripts/uninstall.sh#L5-L6
[loader]: https://github.com/The-Black-Lodge/h2macos/blob/dfa8d27e2974713e989d22e0b74451f601fc4da6/src/core/loader.c#L154
[adr]: https://github.com/The-Black-Lodge/h2macos/blob/dfa8d27e2974713e989d22e0b74451f601fc4da6/docs/adr/0001-load-via-proxy-dylib.md#consequences
[injection]: https://github.com/The-Black-Lodge/h2macos/blob/dfa8d27e2974713e989d22e0b74451f601fc4da6/.scratch/v1-loader-spec/research/injection-facts.md

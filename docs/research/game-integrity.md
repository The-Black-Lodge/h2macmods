# Checking and fixing the game's own files

Research for [issue 7](https://github.com/southpawgeek/h2macmods/issues/7). Tested on one Apple silicon Mac with macOS 27.0.1, Steam build 25481925 and depot 1145355, manifest 6074399018039939872.

**Confirmed** means I read it in the linked source or measured it on this Mac. **Inferred** means the evidence supports it, but nobody has tested it. **Needs testing** means nobody should rely on it yet.

## Short answer

**Yes, when Steam has the right manifest cached and its file names aren't encrypted.** Both were true on this Mac. The manifest had the path, size and SHA-1 of every file in the installed depot. A Perl script using only what comes with macOS read it without keys, a sign-in or a network connection.

- **Result:** of 5,988 files, 5,986 matched by SHA-1, and one empty file matched by size. The only real difference was `libsdkencryptedappticket.dylib`, which h2macos replaces. The saved `.orig.dylib` matches the manifest's SHA-1 for the original, so this install is clean according to Steam's cached manifest.
- **Speed:** reading the manifest took 0.2 seconds, checking sizes took about 0.1 seconds, and hashing all 11.7 GB took 18 seconds. Other Macs and drives may be much slower.
- **Check every file.** modimporter can change any file in `Content`, and other mods can replace any game file. Checking only the likely ones can find changes, but can't show that the install is clean. A size check misses changes that keep the same size.
- **The manifest might not be there, and its format is unofficial.** If any part can't be read or doesn't match the installed depot, the app should say **"Can't tell"**, never "clean" or "changed".
- **To fix the files,** use Steam's *Verify integrity of game files*, check them again, then repair h2macos. I didn't find a documented way to tell when Steam's check has finished, so the app can't rely on detecting that yet.

## Steam's local files

### App manifest

`steamapps/appmanifest_1145350.acf` is in the library folder that has the game. Its `InstalledDepots` section lists each depot's ID and manifest ID. Valve describes the file only as the app's [current install state](https://partner.steamgames.com/doc/sdk/uploading), in KeyValues format, so what each field means below is unofficial. The file also contains an account ID, so **never log it, show it or copy it whole**.

**Confirmed on this Mac:**
- `StateFlags` was `4`, and Steam's log called this state fully installed. There was one installed depot. Its size, `SizeOnDisk`, the manifest's total and the sum of its file sizes were all 11,687,224,108 bytes.
- `lastupdated` still showed the last game update, even after a later file check replaced a file.

### Cached manifest

It was at `~/Library/Application Support/Steam/depotcache/<depot ID>_<manifest ID>.manifest`. Here, `depotcache` is in Steam's main folder, the same folder that has this library's `steamapps`. **Needs testing:** where the manifest goes when the game is in another library.

**Use only the manifest IDs listed in `InstalledDepots`, not the newest file in the cache.** Steam downloaded this manifest 18 days before it installed that update (confirmed from file dates and Steam's log). During that time, a newer cached manifest wouldn't have matched the installed game.

**The manifest isn't guaranteed to be there.** [Valve's troubleshooting steps](https://partner.steamgames.com/doc/sdk/uploading) include deleting `depotcache`. **Needs testing:** whether Steam downloads the manifest again after a file check or an update. One Mac can't show how often it's missing.

### Format

I didn't find an official description of the format in the Valve pages I checked. These details come from SteamKit at commit `7c6e2f0309aa2d33c0769d18cf799450c0d02f91`, an **unofficial** open-source project. Its [`DepotManifest.cs`](https://github.com/SteamRE/SteamKit/blob/7c6e2f0309aa2d33c0769d18cf799450c0d02f91/SteamKit2/SteamKit2/Types/DepotManifest.cs#L188-L195) says it reads manifests from Steam's `depotcache`. Valve could change the format at any time.

The file is a series of sections. Each starts with a little-endian 32-bit marker and a 32-bit length, except the end marker, which has no length ([markers](https://github.com/SteamRE/SteamKit/blob/7c6e2f0309aa2d33c0769d18cf799450c0d02f91/SteamKit2/SteamKit2/Types/DepotManifest.cs#L28-L31), [reader](https://github.com/SteamRE/SteamKit/blob/7c6e2f0309aa2d33c0769d18cf799450c0d02f91/SteamKit2/SteamKit2/Types/DepotManifest.cs#L351-L412)).

| Section | Marker | On this Mac |
| --- | --- | --- |
| Payload (protobuf) | `71F617D0` | 1,477,354 bytes |
| Metadata (protobuf) | `1F4812BE` | 50 bytes |
| Signature | `1B81B817` | 0 bytes |
| End | `32C415AB` | Nothing after it |

The sections weren't compressed, and the whole file was 1,477,432 bytes. SteamKit also reads an older format with the marker `16349781`. I didn't test that one, so it should be "can't tell".

[Protobuf fields](https://github.com/SteamRE/SteamKit/blob/7c6e2f0309aa2d33c0769d18cf799450c0d02f91/SteamKit2/SteamKit2/Base/Generated/ContentManifest.cs):

- **Payload:** field 1 repeats once for each entry. In each entry, the fields are 1 path, 2 size, 3 flags, 4 SHA-1 of the path, 5 SHA-1 of the contents, 6 chunks (repeated) and 7 link target.
- **Chunk:** 1 SHA-1, 2 fixed 32-bit checksum, 3 offset, 4 original size, 5 compressed size.
- **Metadata:** 1 depot ID, 2 manifest ID, 3 creation time, 4 whether names are encrypted, 5 original size, 6 compressed size, 7 number of unique chunks, 8 encrypted CRC, 9 clear CRC.

Paths use `\` between folders. [Flags](https://github.com/SteamRE/SteamKit/blob/7c6e2f0309aa2d33c0769d18cf799450c0d02f91/Resources/SteamLanguage/enums.steamd#L1115-L1127) include user config (1), versioned user config (2), folder (64) and link (512). When names aren't encrypted, SteamKit [calculates the clear CRC](https://github.com/SteamRE/SteamKit/blob/7c6e2f0309aa2d33c0769d18cf799450c0d02f91/SteamKit2/SteamKit2/Types/DepotManifest.cs#L542-L565) from the payload's four-byte length followed by the payload.

**Confirmed for this manifest:**
- The depot ID, manifest ID and clear CRC all matched, and names weren't encrypted. The CRC can catch damage, but **doesn't prove Valve made the file**, and the signature section is empty. That means this check can't catch someone changing both a game file and its manifest entry.
- There were 5,988 files with flags `0` and 101 folders with flags `64`, but no links. **No files were marked as user config or versioned user config**, so none were marked as expected to change during use. That could change in a later build.
- **Empty files need their own rule.** `Content/Maps/UnusedMapData.txt` is zero bytes, has no chunks, and has 20 zero bytes instead of the normal SHA-1 of empty data (`da39a3ee…`). A plain SHA-1 comparison wrongly reports it as changed. For this exact case, the installed size should be zero. If a file that isn't empty has an all-zero hash, report "can't tell".
- The chunk sizes added up to the total size. **I didn't check any chunk SHA-1s or checksums.** The app only needs the SHA-1 of each whole file.

### If names are encrypted

SteamKit needs the depot's key to [decrypt names](https://github.com/SteamRE/SteamKit/blob/7c6e2f0309aa2d33c0769d18cf799450c0d02f91/SteamKit2/SteamKit2/Types/DepotManifest.cs#L215-L273). The app shouldn't look for that key. In SteamKit, whole-file sizes and hashes are separate from the encrypted names, so they're still readable (from the source, not tested).

- **What they could still show:** the script could hash every installed file and compare the sizes and hashes with the manifest's list, counting duplicates. An unmatched expected hash means a file is changed or missing, as long as every file could be read and the other checks passed. The expected h2macos replacement needs to be allowed for, which takes its known original hash.
- **What they can't show:** which path has the problem. Extra files add hashes that aren't on the list, so those don't prove a game file changed. Even if every expected hash is found, files could be swapped or in the wrong place. Use "can't tell" unless each path can be checked another way. The manifest also has SHA-1s of names, but I didn't test using them to match known paths.

## Test results

The test script used `/usr/bin/perl` 5.34.1, with `Digest::SHA` 6.02 and `Compress::Raw::Zlib` 2.101. It only read the game and Steam's files. The game wasn't running, but Steam was. I ran one full hash pass at low priority. **Needs testing:** macOS 13.3, its Perl modules, and other versions of macOS the app supports.

| Check | Result |
| --- | --- |
| Reading the manifest | 0.21 seconds |
| Sizes | 0.12 seconds the first time, then 0.06 |
| SHA-1 of all 5,988 installed files (11,708,957,468 bytes) | 18.1 seconds |
| SHA-1 of `Scripts`, `Game` and `Maps` (4,115 expected files, 229,812,097 bytes) | About 1.7 seconds, as part of the full pass |
| Missing files or wrong types | 0 |
| Wrong size | 1 |
| Raw SHA-1 differences | 2 |

The hash pass read 21,733,360 more bytes than the manifest's total because h2macos's library is larger than the original. The 1.7 seconds comes from adding up those folders' times in the full pass, not from a separate run. I don't know how much of the game was already in memory, so **18 seconds isn't a first-read result**.

| File | Difference | Why |
| --- | --- | --- |
| `Contents/Frameworks/libsdkencryptedappticket.dylib` | Size and SHA-1: expected 2,577,120 bytes, found 24,310,480 | The file h2macos replaces. The `.orig.dylib` beside it matches the expected SHA-1, `fd805cf1d24baaaf3c3b7a9a1b7219323f69910d`. I didn't compare the replacement with a specific h2macos release. |
| `Contents/Resources/Content/Maps/UnusedMapData.txt` | Raw SHA-1 only | Not changed. This is the empty-file case above. |

Three files weren't in the manifest: the expected `.orig.dylib` and two `.DS_Store` files. Extra files alone don't show that the game's own files have changed, so they shouldn't cause a warning.

I also tested copies of the manifest outside Steam's folder. After I added the checks that stop on a bad CRC or ID, the script refused to use a manifest with one changed byte, one that was cut short, and one that was missing. The full hash pass came before those checks, and I only kept the end of its output. Separate runs on the same manifest file before and after it showed that the CRC matched. The first also showed that both IDs matched, and the later script required both to match. **I didn't change a real game file** to see whether the script would catch it.

### Rules for the app

1. Read every depot in `InstalledDepots`, and require its exact cached manifest. If any is missing, unreadable or unsupported, report "can't tell" for the whole install.
2. Before using a manifest, check section lengths, the end marker, depot ID, manifest ID, clear CRC, name encryption, flags and hash lengths. Reject absolute paths, `..`, NUL bytes and duplicate paths. My script rejects the first three but **doesn't check for duplicate paths or every invalid field**.
3. Don't start while Steam is updating or checking the game, or while the game is running. Read the app manifest before and after the check. If the depots, manifest IDs or state changed, throw out the result. `4` is the only state value I checked. Also check that each file's size and dates stay the same while it's being hashed.
4. Check each path without following links, including links in parent folders. My script only checks whether the last part of the path is a link. If files are missing or have the wrong type or size, report them without hashing them. Hash the rest. A permission or read error means "can't tell", unless the check has already found a definite change. In that case, also say the check wasn't complete.
5. Only treat the replaced library as expected if it's a known h2macos build **and** `.orig.dylib` matches the manifest's hash for the original. A matching `.orig.dylib` alone doesn't show what the replacement is. If the library itself matches the manifest, the game's file is intact and h2macos needs repair, even if `.orig.dylib` is still there. If a different or missing library isn't a known h2macos build, report the problem.
6. If a file is marked as user config, don't call it changed by old-style mods. Valve says user config files [don't cause a verification error when they differ](https://partner.steamgames.com/doc/sdk/uploading), and that versioned config is similar, except game updates can replace it. These rules need tests if a build uses those flags. Don't ignore whole folders.

**Needs testing:** file names with accents or other non-ASCII characters, manifest IDs above 2^63, several depots, case-sensitive drives, and links.

The result can say which files differ, but **not what changed them**. Damaged files, unfinished updates and other tools can cause the same differences.

## What old-style mods change

### modimporter

I read [SGG-Modding/ModImporter](https://github.com/SGG-Modding/ModImporter/tree/8bda3bbefdc165afc4485db1158a87715b2524b0) at commit `8bda3bbefdc165afc4485db1158a87715b2524b0`, the newest one. I didn't run it or open its Mac build. Its [README](https://github.com/SGG-Modding/ModImporter/blob/8bda3bbefdc165afc4485db1158a87715b2524b0/README.md) links to the Hades 1 page on Nexus Mods and says SGGMI will replace it, but the SGGMI repo is now archived. These details may not match other copies of modimporter. The line numbers below are in [`modimporter.py`](https://github.com/SGG-Modding/ModImporter/blob/8bda3bbefdc165afc4485db1158a87715b2524b0/modimporter.py).

- **Finding the game:** it expects to run inside `Content`. When the Mac build is opened, it switches to its own folder (lines 49–58). It uses the folder above that as the game folder, which is `Hades II.app/Contents/Resources` on a Mac (lines 68–71 and 526–541).
- **Mac default:** it treats the name `Resources` as Hades **1** (lines 65–66). If a mod doesn't name a file to change, the default is `Scripts/RoomManager.lua`, which isn't in this version of Hades II. Choosing `--game "Hades II"` changes the default to `Scripts/RoomLogic.lua`, which is (lines 89–94 and 845–851). **Inferred:** without that option, the default creates an extra file instead of changing `RoomLogic.lua`. Mods that name a target can still change game files.
- **What it changes:** a mod's `To` line can name any path in `Content`. Commands add Lua imports, merge XML or SJSON, change binary maps, or replace any file (lines 531–541, 612–712 and 726–766). Map and SJSON changes need their Python modules (lines 33–46). CSV changes are loaded but **never applied**. If CSV is the first change after sorting, only a marker is added to the file (lines 705–706 and 741–780). It can also create files and folders.
- **Other files:** it uses `Content/Mods` and `Content/Backup`, and creates `modimporter.log.txt` where it runs (lines 22–29, 68–73 and 817–826). None of these is a reason to warn.
- **Backups:** it copies existing files to `Backup/` before changing them. For new files, it adds an empty `.del` file there so cleanup knows to delete them (lines 726–736). Each normal run cleans up old changes before making new ones, while `--clean` only cleans up (lines 813–835).

**modimporter's cleanup doesn't prove the files are restored:**
- For `.lua`, `.xml`, `.sjson` and `.csv`, it only restores the backup if the file contains its marker (lines 714–721 and 802–810). If *Replace* is the first change after sorting, it doesn't add one (lines 768–780). Unless the new contents already have a marker, the next cleanup **deletes the backup and leaves the replacement**. A new normal run can then back up the changed file as if it were the original.
- It treats every other type, including `.pkg`, as changed (lines 715–716). **Inferred:** after a game update, it could replace a new file with an older backup.

The wiki [suggests modimporter's cleanup, then Steam's file check if that fails](https://github.com/SGG-Modding/Hades2ModWiki/blob/c3144c4cc0f3fe55c26d9c87becc9022971297c6/docs/installing-mods/getting-started.md#how-do-i-clean-up-old-modimporter-mods). Check the files afterward, even if modimporter says it's done.

### Other mods

Mods without modimporter can replace any game file. **I didn't find a reliable survey of which files they change, or check any Nexus Mods packages.** Possible targets include:
- **Game packages (`Content/Packages`):** the deppth2 docs explain how to [rebuild or patch `.pkg` files and replace the game's copy](https://github.com/SGG-Modding/deppth/blob/6f402628a865c442b1e6498d5133104c2280069d/README.md). This confirms the method, but not how common it is.
- **Scripts, game data and maps (`Scripts`, `Game` and `Maps`):** modimporter's commands can change them, and tools or people can do the same by hand. They're likely targets, but I can't say how common this is.
- **Audio, movies, models, fonts, shaders and program files:** these can be replaced too, but I found no evidence of how often they are. The wiki says where the game's [`.bank` files](https://github.com/SGG-Modding/Hades2ModWiki/blob/c3144c4cc0f3fe55c26d9c87becc9022971297c6/docs/creating-mods/audio/adding-sounds-music.md) are, but teaches mods to load new ones without replacing them.

**Checking only `Scripts`, `Game` and `Maps` would leave out 98% of the game's data**, including `Packages` and `Audio`. It could work as a fast first check: changes found there matter, but a pass only means "no changes found in these files".

## Ways to check

| Method | Accuracy | Speed | Game updates | Offline | Upkeep | When it can't tell |
| --- | --- | --- | --- | --- | --- | --- |
| **Full SHA-1 check with Steam's manifest** | Catches ordinary file changes. Relies on the local manifest. | 18 seconds here, not from a known cold start | Uses the new installed manifest IDs | Yes, if cached | Support format changes | Say what's missing, unsupported or unreadable, or that Steam or the game is busy. Suggest Steam's check, but don't say files changed. |
| **Sizes only** | Finds missing files and changed sizes, not same-size edits | About 0.1 seconds | Same | Same | Same | Even if nothing differs: "No size differences found. Contents weren't checked." |
| **Likely files only** | Misses changes elsewhere | About 1.7 seconds here for three folders | Same | Same | Keep the list current | If nothing differs: "Only some files were checked." |
| **Our own hash list** | As good as the install and list it came from | Likely similar for a full check (not tested) | Needs a new list for each set of depot manifest IDs, including betas | Yes, if already downloaded | Every game version, plus safe publishing | "There's no list for this version." Never use the closest one. |
| **File dates** | Not proof. The manifest fields above don't include file modification dates. Tools can keep old dates, and updates change them. | Likely fast (not tested) | Dates change | Yes | Low | Always "can't tell". Dates could only help decide whether to reuse an earlier hash result, which is riskier than checking again. |
| **Code signature** | Doesn't cover game content (see below) | Not timed | Comes with the app | Yes | Low | "Can't check the game's content." A failure alone isn't evidence of mods. |
| **Steam's file check** | Steam does the check and repair. Its exact method isn't documented in the pages I checked. | About 19 seconds in one check that repaired a file. Valve says [several minutes](https://help.steampowered.com/en/faqs/view/0C48-FCBD-DA71-93EB). | Steam handles its current version | Needs testing. Repairs may need downloads. | Steam handles it | If it fails or its result isn't clear: "The check wasn't confirmed." Then run our own check if possible. |

### Our own hash list

The maintainer would need a trusted install for each set of depot manifest IDs. After Steam's check and before repairing h2macos, a script could record every path, size and SHA-256. Compare the result with Steam's manifest and, ideally, a second clean install. Include depot and manifest IDs, not just a build ID, and publish the list in a way the app can verify. Don't build a list from users' installs. Updates, beta branches and different depots would need new lists, and unknown versions would stay "can't tell" until then.

**To ask before publishing:** the list wouldn't include game data, but it would include the game's file paths, sizes and hashes. I didn't research Supergiant's or Valve's terms, so I don't know whether this raises any concerns. The maintainer may want to ask Supergiant and check Valve's terms first. This isn't legal advice. Hashes without paths reveal less, but can't check whether the right file is in the right place.

### Code signature

**Confirmed on this Mac:**
- `codesign --verify` fails for both the app and its main program, saying `Info.plist` is invalid. The research request says it fails on the unmodified app too, but I couldn't test an unmodified copy. The manifest check found the program, `Info.plist` and `CodeResources` intact, so on this install, **that failure doesn't mean any of them were changed**. The app's signature is ad hoc, and shows `Info.plist=not bound` and `Sealed Resources=none`.
- `CodeResources` has 28 entries in `files2`: 20 resources and 8 frameworks or libraries. **None are in `Resources/Content`.** The replaced library is listed by code signature hash. The main signature doesn't cover this resource list. I didn't compare its entries with the installed files.
- `.orig.dylib` passes its own signature check, but it's signed ad hoc with no team. That only shows the file matches its own signature, not that Supergiant made it or that it's the right version. Someone could change it and sign it again. Its match with Steam's SHA-1 is much better evidence.

These checks can find some changes to signed code, but can't show whether the game's content is intact. Signing the app again wouldn't restore any game files, so don't suggest it.

## Fixing the files

### Starting Steam's check

Valve's [steps](https://help.steampowered.com/en/faqs/view/0C48-FCBD-DA71-93EB) start with restarting the computer and opening Steam. Next, right-click the game in the library or click its gear icon, then choose **Properties…** > **Installed Files** > **Verify integrity of game files**. Valve says not to check several games at once or run other demanding tasks during the check. It also says some local configuration files may fail the check, and that message is safe to ignore. This build has no files marked as user config, so **don't use that advice to dismiss differences our own check finds**.

`steam://validate/1145350` should start the check. It's listed on the [Valve Developer Community wiki](https://developer.valvesoftware.com/wiki/Steam_browser_protocol), but I only saw that in a search result because the page refused my request (HTTP 403). The same result said some listed commands no longer work. I didn't find the link in Valve's SteamPipe guide or file check article. **I didn't open it, so whether it works on a Mac is unconfirmed.** If tests show it works, the app could ask before opening it. Always show the steps above too. If the link opens, that doesn't mean the check started or finished.

### What it restores and leaves behind

- **Confirmed on this Mac:** in one check on 2026-11-28, Steam reported missing files, replaced one file and deleted none. It downloaded 963,904 bytes and staged 2,577,120. These exactly match the original library's compressed and full sizes in the manifest, so it was almost certainly that library (inferred). The check and repair took about 19 seconds. The log says the file was missing, so this doesn't separately prove Steam repairs a changed file.
- **From h2macos's own notes:** its [ADR 0001](https://github.com/The-Black-Lodge/h2macos/blob/dfa8d27e2974713e989d22e0b74451f601fc4da6/docs/adr/0001-load-via-proxy-dylib.md) says Steam's check restored the original library and left `.orig.dylib` behind.
- **Needs testing:** whether it restores changed script and package files, replaces config files, or leaves other extra files behind. Extra files may remain, including ones modimporter created. They don't mean the game's own files have changed, but the game might still load some of them. This check can't rule that out.

### How to tell it's finished

I didn't find a documented way for another app to tell. Steam's local files aren't enough on their own:
- `lastupdated` didn't change after the check on 2026-11-28, and the download and staging totals from that repair are still in the app manifest. They don't show that a *new* check ran. A check that finds nothing to repair might not change them at all (needs testing).
- `StateFlags` being `4` could mean Steam is done, hasn't started, or hasn't saved the change yet. The app manifest's date changes for other reasons too. On this Mac, it had changed since the check.
- Steam's content log did show this check's stages. But I found no documentation for the log, and it includes other games and may include private details. It's useful for tests, but the app shouldn't rely on it.

Until that's tested, the evidence supports asking users to tell the app **after Steam says it's finished**, then checking the files again. The app shouldn't guess from elapsed time.

### Afterward

1. Make sure the game isn't running and Steam isn't still working on it. Read the app manifest again, since Steam may have updated the game, then do the full check.
2. Before h2macos is repaired, the library should match the manifest. Other differences mean the install **isn't clean**. If the check can't finish, report "can't tell". Never report success just because Steam's check was started.
3. Repair h2macos using the restored library, then check again using rule 5 above.

**Don't use h2macos's current `install.sh` for this repair without first checking `.orig.dylib`.** At commit `dfa8d27e2974713e989d22e0b74451f601fc4da6`, if `.orig.dylib` is already there, [`install.sh`](https://github.com/The-Black-Lodge/h2macos/blob/dfa8d27e2974713e989d22e0b74451f601fc4da6/scripts/install.sh#L12-L19) keeps it without checking it, then replaces the restored library. If a game update changed the library, this would **keep the old one and overwrite the new one in the game folder**. It doesn't update the backup either. The ADR says the installer has to handle an old `.orig.dylib`, but this version doesn't compare the files. A safe repair needs to check the restored library against the installed manifest, then save that exact file as the new original. If that isn't possible, leave both files alone. `docs/research/game-files.md` (issue 3) covers finding the right original.

## Tests for the maintainer

I haven't run any of these. **Only the maintainer should do the Steam steps.** Quit the game first, and don't run any other Steam downloads or file checks. Tests 1–3 restore h2macos's library, so **don't start the game modded until h2macos is repaired**. Don't delete saves, mods or game files, and don't post the app manifest or logs.

In Terminal, set this up once. Keep using the same window. If the game is in another library, change `LIB`:

```sh
LIB="$HOME/Library/Application Support/Steam/steamapps"
GAME="$LIB/common/Hades II/Hades II.app/Contents"
ACF="$LIB/appmanifest_1145350.acf"
FW="$GAME/Frameworks"
show() {
  date
  grep -E '"(StateFlags|lastupdated|buildid|TargetBuildID|BytesToDownload|BytesDownloaded|BytesToStage|BytesStaged)"' "$ACF"
  sed -n '/"InstalledDepots"/,/^[[:space:]]}/p' "$ACF"
  stat -f '%Sm' "$ACF"
  /usr/bin/openssl dgst -sha1 "$FW"/libsdkencryptedappticket*.dylib | sed 's|.*/||'
}
pgrep -x 'Hades II' && echo "STOP: quit the game first"
show
```

**After each of tests 1–3:**

1. Wait until Steam says it's finished, then run `show`.
2. Check that the build and manifest IDs haven't changed. If they have, stop: the hashes in this document no longer apply.
3. For manifest 6074399018039939872, both libraries' SHA-1s should be `fd805cf1d24baaaf3c3b7a9a1b7219323f69910d`. If either is different, **don't run `install.sh`**. Leave both files alone and investigate.
4. If both match, check that the h2macos checkout has the build you want in `build/`. Then run its `scripts/install.sh`, with `GAME` set only for that command if the game is in another library: `GAME="${GAME%/Contents}" ./scripts/install.sh`. This also works for the default library. Run it from the h2macos checkout, and don't `export GAME`. The test's `GAME` ends in `Contents`, while the installer's ends in `Hades II.app`.

### 1. Does the link work, and how can we tell the check finished?

1. Run `show`. Open Steam's downloads page, then run `open 'steam://validate/1145350'`. Note any prompts and whether the check starts.
2. Run `show` every few seconds, and again after Steam says it's finished. Note which values change, when, and Steam's exact message.
3. Follow the steps above, but **don't repair h2macos yet**. Use Valve's steps from the menu to run another check now that nothing needs fixing, and compare how the values change.
4. Follow the steps above again, this time including the h2macos repair.
5. With h2macos installed again, repeat the link test with Steam closed, then while signed out, if that's convenient. Note the results and follow the steps above after each check. Don't record any account details.

This shows whether the link works and whether any value reliably shows that each check finished.

### 2. Does Steam restore a changed file and leave an extra one?

1. With h2macos installed, make sure neither test path exists. Both must print "OK". If either doesn't, stop:

   ```sh
   BACKUP="$HOME/Desktop/h2macmods-RoomLogic-backup.lua"
   SCRIPT="$GAME/Resources/Content/Scripts/RoomLogic.lua"
   EXTRA="$GAME/Resources/Content/h2macmods-test.txt"
   [ ! -e "$BACKUP" ] && echo "OK: no old backup"
   [ ! -e "$EXTRA" ] && echo "OK: no extra test file"
   ```

2. Check the script against the manifest with a full-file check. If it doesn't match, stop. Then make a copy and make sure it matches. **Only continue if this prints "OK to edit"**:

   ```sh
   cp -p "$SCRIPT" "$BACKUP" && cmp "$SCRIPT" "$BACKUP" && echo "OK to edit"
   ```

3. Add a harmless comment and an extra file:

   ```sh
   printf '\n-- h2macmods file check test\n' >> "$SCRIPT"
   printf 'test\n' > "$EXTRA"
   ```

4. **Don't start the game.** Run a full-file check on the changed script and note whether it catches the change. Then run Steam's check with Valve's steps.
5. Run `cmp "$SCRIPT" "$BACKUP" && echo restored`, then `ls -l "$EXTRA"`.
6. If the build and manifest IDs are unchanged but the script wasn't restored, run `cp -p "$BACKUP" "$SCRIPT"`, then run `cmp` again. If either ID changed, don't restore the old script. Run Steam's check again instead.
7. Use Finder to move **only** `h2macmods-test.txt` to the Trash. Keep the backup until a full-file check passes.
8. Follow the steps above.

This tests a changed text file and one extra file. To test packages, repeat steps 1–8 with a small `.pkg` file instead of the script. Use a new, unused backup path, and follow the same checks before editing. Don't use a comment for that test: add one byte to the end with `printf 'x' >> "$SCRIPT"`, after changing `SCRIPT` to the package's path.

### 3. What happens when the manifest is missing?

1. Run `show` and note the depot and manifest IDs. Quit Steam from its menu and wait until it's fully closed. Use Finder to copy only this game's matching manifest from `depotcache` to a new Desktop folder. Make sure the copy has the same size, then move the original to a second new Desktop folder. **Don't move anything else, and stop if either folder already has a file with that name.**
2. Run the checker. It should say "can't tell". Open Steam and see whether the manifest comes back. If not, run Steam's check with Valve's steps and look again. Note which step brought it back, if either did.
3. If it's still missing, check that the manifest ID in `show` is the same as before. Quit Steam completely, then use Finder to move the original back to `depotcache`. If the ID has changed or there's a file in the way, **don't replace anything**. Open Steam.
4. If you ran Steam's check, follow the steps above. Otherwise, h2macos wasn't affected.

### 4. Updates and other setups

These don't involve running Steam's check:

1. **Game update:** before one installs, run `show` and note the `depotcache` file names for this game's depots. While the update is pending or downloading, run `show` and the checker. When it's finished, run both again **before repairing h2macos**. Note whether the manifest IDs, cached files and library changed, and whether the checker refuses to run during the update. Don't use the original library's hash from this document for the new version, and don't run `install.sh` unless the new original is confirmed.
2. **Other Macs and libraries:** run a full read-only check on a second Mac, with macOS 13.3 if possible, and one with the game in a library on an external drive. The tester should note the macOS version, drive type, time, and whether every matching manifest is there. Only share file differences and those notes. For a first-read time, restart the Mac and run the full check before opening the game. This gives a useful time, but doesn't guarantee that nothing is cached.
3. **Beta branches:** if a tester already uses one, run the same check there. Don't switch branches just for this test. Check whether names are encrypted, and note any new flags or extra depots.

## What this means for decisions

- **Checking every file against the cached manifest is practical** for supported manifests. It's the most accurate local method I tested, but can't cover every install. "Can't tell" needs to be separate from "clean" and "changed".
- **Still to decide:** when to run the full check, whether to run a faster check first, what "can't tell" lets users do, and whether a published hash list is worth the upkeep as a backup. A faster check can't be used to call an install clean.
- **Warnings can name the game files that differ**, but shouldn't claim a mod changed them. Extra files, modimporter, `Mods/` and a failed code signature check aren't reasons to warn.
- **Offering Steam's link depends on test 1.** Valve's written steps are the fallback. Detecting when the check finishes also needs that test.
- **Checking again and repairing h2macos are separate steps.** The current h2macos installer needs changes before it's safe to use for every repair, especially after an update. That belongs in h2macos's own issues.

## What I couldn't find out

- How often cached manifests are missing or encrypted on other Macs, and when Steam removes or downloads them.
- Exactly how Steam's check works, whether it works offline, or how to reliably detect when it's finished.
- Which files Nexus Mods packages usually change. I didn't check any packages.
- Whether the Mac build of modimporter behaves exactly like its source, or whether the game would load every extra file it can create.

# Packaged files, files mods create, and how r2modman places them

Research for [issue 4](https://github.com/southpawgeek/h2macmods/issues/4), checked 2026-11-30.

## Short answer

- **Placement:** r2modman sorts files into `plugins/<Namespace-Name>/`, `plugins_data/<Namespace-Name>/` and `config/<Namespace-Name>/`. A folder named `plugins`, `plugins_data` or `config` (any capitalization) is matched at any depth, unless it's inside another matched folder. Everything else goes in `plugins/` with its path kept. File types don't matter. The rules are in r2modman's code; the Thunderstore schema's own list for Hades II is empty.
- **r2modman keeps no list of installed files for Hades II.** An update is an uninstall, then an install. Both delete all of the mod's `plugins/` folder and all of its `plugins_data/` folder **except a top-level `cache/`**. They leave `config/` alone, but installing would overwrite a packaged config file. Disabling adds `.old` to every file in the mod's three folders.
- **`install-mod.sh` differs most in `plugins_data/` and `config/`.** It deletes the old `plugins_data/` folder, including `cache/`, if the new package has one, and otherwise leaves all of it. It never installs `config/`, only recognizes those folders at the top of the zip, and ignores `disabled/`.
- **Current packages are simple but not uniform.** I read the zip listings of all 240 packages' latest versions. None has unsafe paths, links, backslashes, non-ASCII names, names that differ only by capitalization, or a `config/` folder to install. One (SensualCharacterModels) ends up somewhere different with each installer.
- **Two things can't be trusted:** the version in an installed `manifest.json` (three packages overwrite it with a different one), and the folder name as the mod's GUID (two packages use a different GUID, so their settings may have another name).
- **Mods write in all three folders, and some change packaged files.** Arcana Tuner saves the user's changes over its packaged `plugins/…/tweaks.lua`. Zagreus Journey changes a packaged file in `cache/` and creates many files beside packaged ones. So location, file type and "keep `cache/`" can't tell who made a file.
- **Best evidence:** for mods h2macmods installs, a list of each installed path with its size and SHA-256. For older mods, the same comparison works against the exact published version. Neither can say who changed a file. If a file can't be matched, treat it as possibly the user's.

## Sources and method

- **r2modman:** release v3.2.21, commit [`b09ec5a`](https://github.com/ebkr/r2modmanPlus/tree/b09ec5a9deaef85ebae3e9b3040c23cd91fda4e3). Links below use that commit. Its `adm-zip` is locked to 0.5.16.
- **Schema:** the [live schema](https://thunderstore.io/api/experimental/schema/dev/latest/), version 0.3.0 (SHA-256 `0648dfc6…5aa`). Its `games.hades-ii.r2modman[0]` has `packageLoader: "return-of-modding"`, `installRules: []` and `relativeFileExclusions: null`. [r2modman's copy](https://github.com/ebkr/r2modmanPlus/blob/b09ec5a9deaef85ebae3e9b3040c23cd91fda4e3/src/assets/data/ecosystem.json#L7485-L7486) agrees. The schema repo's public [`hades-ii.yml`](https://github.com/thunderstore-io/ecosystem-schema/blob/b04ae233f61d6daad6b5ea7da039673a3642fd6c/games/data/hades-ii.yml) has no r2modman section, so it can't be used alone.
- **h2macos:** commit `dfa8d27`. Paths starting with `src/`, `scripts/` or `docs/adr/` are in that repo, except where they're part of an r2modman link.
- **Packages:** the [package list](https://thunderstore.io/c/hades-ii/api/v1/package/) (SHA-256 `99a81546…d3e`) has 240 packages, including 47 deprecated and 5 NSFW. Thunderstore's file server supports range requests, so I read every latest version's zip listing (5,227 entries) instead of choosing a sample. That covers every category in use, uncategorized packages, and sizes up to 1.3 GB. I also read their Lua and most small text files. It took about 41 MB, with no full download of Zagreus Journey. Package paths below are paths inside the named version's zip.
- **What that doesn't cover:** 1,684 older versions, later uploads, removed packages, mods from elsewhere, or what's inside `.exe`, `.dll`, `.asi`, `.pkg` and other binary files. The safety checks used the main zip listing, not every file's separate header. I searched 2,662 Lua files for common write calls and read the relevant code for the examples below. Indirect writes, Python scripts and programs can be missed, and code that can write a file may never run.

## r2modman's rules (confirmed in code)

**Names and rules.** A package's folder is named `Namespace-Name`, without its version ([ManifestV2](https://github.com/ebkr/r2modmanPlus/blob/b09ec5a9deaef85ebae3e9b3040c23cd91fda4e3/src/model/ManifestV2.ts#L56-L60)). The [Hades II installer](https://github.com/ebkr/r2modmanPlus/blob/b09ec5a9deaef85ebae3e9b3040c23cd91fda4e3/src/installers/ReturnOfModdingInstaller.ts#L67-L98) has three rules, below `ReturnOfModding/` in the profile. All use `SUBDIR_NO_FLATTEN`, with no file extensions or nested rules, and `plugins` is the default. h2macos uses the same folders without `ReturnOfModding/`. Hell2Modding has its own installer, which h2macmods doesn't need.

**Choosing a location** ([code](https://github.com/ebkr/r2modmanPlus/blob/b09ec5a9deaef85ebae3e9b3040c23cd91fda4e3/src/installers/InstallRulePluginInstaller.ts#L93-L212)):

| In the zip | Installed as (`M` is `Namespace-Name`) |
|---|---|
| `manifest.json`, `README.md`, `main.lua` | `plugins/M/…`. Files at the top, including the icon and license, are kept. |
| `src/main.lua` | `plugins/M/src/main.lua` |
| `plugins/a/b.lua` | `plugins/M/a/b.lua` |
| `PLUGINS_DATA/a.pkg` | `plugins_data/M/a.pkg` (capitalization doesn't matter) |
| `x/y/plugins_data/a.pkg` | `plugins_data/M/a.pkg` (`x/y/` is dropped) |
| `x/config/a.cfg` | `config/M/a.cfg`, not `config/a.cfg` |
| `plugins/config/a.lua` | `plugins/M/config/a.lua` (no second match) |
| `plugins/M/main.lua` | `plugins/M/M/main.lua` (a repeated package name isn't removed) |

So "no flatten" keeps paths **inside** a matched folder, but drops everything above it. Empty folders at the top, inside unmatched folders or directly inside a matched folder aren't copied. Deeper ones in a matched folder are (inferred from r2modman's [folder copying code](https://github.com/ebkr/r2modmanPlus/blob/b09ec5a9deaef85ebae3e9b3040c23cd91fda4e3/src-electron/ipc/node-fs-impl.ts#L102-L119)).

Copies replace files with the same path. Files at the top of the zip are copied before folders, so `plugins/manifest.json` replaces the top-level `manifest.json`. If two folders produce the same path, the later one in the folder listing wins, so don't rely on that order.

**State files.** `mods.yml` lists the profile's mods ([code](https://github.com/ebkr/r2modmanPlus/blob/b09ec5a9deaef85ebae3e9b3040c23cd91fda4e3/src/r2mm/mods/ProfileModList.ts#L43-L48)), and extracted packages are kept in a cache for each version. Per-file `_state/<mod>-state.yml` files are only written by the `STATE` rule type, which Hades II doesn't use.

| Action | What happens |
|---|---|
| **Uninstall** | [Deletes](https://github.com/ebkr/r2modmanPlus/blob/b09ec5a9deaef85ebae3e9b3040c23cd91fda4e3/src/installers/ReturnOfModdingInstaller.ts#L104-L143) `plugins/M`. In `plugins_data/M`, deletes everything except a top-level **folder** named `cache` (any capitalization). If there isn't one, deletes the whole folder. Leaves `config/` alone. |
| **Update** | [Uninstalls the mod, installs the new version, then disables it again if needed](https://github.com/ebkr/r2modmanPlus/blob/b09ec5a9deaef85ebae3e9b3040c23cd91fda4e3/src/utils/ProfileUtils.ts#L90-L128). Old files in `cache/` stay, but packaged files with the same names replace them. Packaged config files replace ones with the same path. If the install fails, the old files aren't restored. |
| **Disable / enable** | [Adds or removes `.old`](https://github.com/ebkr/r2modmanPlus/blob/b09ec5a9deaef85ebae3e9b3040c23cd91fda4e3/src/installers/InstallRulePluginInstaller.ts#L313-L337) on every file below `M` in all three folders, including files the mod created and `config/M/`. Files directly in `config/`, such as `config/M.cfg`, aren't renamed. It skips files already ending in `.old` when disabling, but enabling removes **every** `.old`. A file that already ended in `.old` therefore loses it. |

**Two risks, inferred from the code:**
- Updating a disabled mod that packages a file in `config/M/` would install that file, then rename it over the user's `.old` copy. No current package can trigger this.
- A `.pkg` left in a removed mod's `cache/` would still load, because the loader searches all of `plugins_data/`.

**Extraction:** adm-zip [treats `\` as `/` and keeps `..` paths inside the destination](https://github.com/cthackers/adm-zip/blob/1c7860ff5005cd30bf5dc6e557c9b312fedc0a66/util/utils.js#L251-L256) instead of rejecting the package. Its [extraction code](https://github.com/cthackers/adm-zip/blob/1c7860ff5005cd30bf5dc6e557c9b312fedc0a66/adm-zip.js#L787-L868) writes each link entry's contents as a normal file. That changes unsafe packages instead of blocking them, which the map requires.

## How the loader uses the folders

- It looks for files named exactly `main.lua` anywhere in `plugins/` (`src/borrowed/rom/lua/lua_manager.hpp:212-238`). It finds the nearest `manifest.json` by checking the file's own folder and then each folder above it. The **folder holding that manifest** gives the GUID, shortened before any second hyphen (`lua_manager.cpp:23-143`). If two mods have the same GUID, the higher version wins.
- `_PLUGIN` gives each mod paths for `plugins_data/<GUID>`, `config/<GUID>` and the folder holding its manifest (`src/borrowed/rom/lua/lua_module.cpp:67-91`). The GUID isn't always the package name. The loader doesn't create these folders or limit where mods can write.
- It searches all of `plugins_data/` for game files, even without a matching plugin (`src/borrowed/h2m/hades2/plugin_files.cpp:631-703`). It also checks each mod's `Hell2Modding-SJSON/` (`src/borrowed/h2m/sjson_overlay.cpp:204-226`). Disabling a mod therefore has to move both folders. [ADR 0005](https://github.com/The-Black-Lodge/h2macos/blob/dfa8d27e2974713e989d22e0b74451f601fc4da6/docs/adr/0005-v1-rom-api-contract.md) includes these folders in what h2macos supports, and [ADR 0004](https://github.com/The-Black-Lodge/h2macos/blob/dfa8d27e2974713e989d22e0b74451f601fc4da6/docs/adr/0004-mod-root-in-application-support.md) sets the mod root.
- Files left in the live `plugins/` folder can matter: an old `main.lua` could still load, and lovely reads patches from there.

## How `install-mod.sh` differs

Line numbers are for [`scripts/install-mod.sh`](https://github.com/The-Black-Lodge/h2macos/blob/dfa8d27e2974713e989d22e0b74451f601fc4da6/scripts/install-mod.sh).

| Case | r2modman | `install-mod.sh` |
|---|---|---|
| Matched folder below another folder | Matches it at any depth | Only matches at the top (42-51); otherwise copies it into `plugins/M/` |
| `Plugins/`, `Config/` and so on | Matches any capitalization | Doesn't recognize them in its first check. On this Mac, a small local test of lines 42-46 put `Plugins/main.lua` in **both** `plugins/M/` and `plugins/M/Plugins/`, and copied `Config/` into `plugins/M/`. |
| Packaged `config/` | Copies it to `config/M/`, replacing files with the same name | Skips it (44) |
| Update with new `plugins_data/` files | Keeps the top-level `cache/` folder | Deletes the whole old folder, **including `cache/`** (47-50) |
| Update without new `plugins_data/` files | Deletes everything except `cache/` | Leaves all the old data, including outdated packaged files |
| Links | Writes them as normal files | Doesn't check for links before extracting or copying. The same test shows `cp -R` keeps a top-level link; I didn't test `unzip` with one. |
| Disabled mods | Disables them again after updating | Ignores `disabled/`, so it can add a second, enabled copy |
| Failed update | May have already deleted the old files | Same: it deletes the old folder before copying, with no undo (39-50) |

Both replace all of `plugins/M`, keep the files at the top of the zip there, and let `plugins/` files replace them. Neither protects user changes in that folder. `install-mod.sh` has no disable or remove option.

## Current package layouts

These counts include deprecated packages and tools that aren't mods. In each package, I checked which of the three folder names were at the top level, whether there were any other folders, and whether there were loose files besides the usual manifest, icon, readme, changelog and license.

| Top-level layout | Packages |
|---|---:|
| Only `plugins/` | 143 |
| `plugins/` and `plugins_data/` | 47 |
| Loose files only, such as `main.lua` | 29 |
| Other folders and loose files, with none of the three folders at the top | 9 |
| `plugins_data/` and loose files | 3 |
| `plugins/`, `plugins_data/` and another folder | 3 |
| `plugins/` and loose files | 3 |
| Other folders only | 2 |
| `plugins/` and another folder | 1 |

| Check | Result |
|---|---|
| Packages that place files in `config/` using r2modman's rules | 0. Two have a `config/` folder **inside** `plugins/`: Hades_II_Boon_Advisor 0.2.0 and HadesIIAccess 0.6.1. |
| Differently capitalized folder names (`Plugins/`) | 0 |
| Duplicate paths, or paths that differ only by capitalization or Unicode form | 0 |
| Different zip paths with the same destination in r2modman | 14 paths in 9 packages, such as a manifest, icon or readme at the top and in `plugins/` |
| Absolute paths, drive letters, `..` or links | 0 |
| Backslashes, non-ASCII names, characters Windows doesn't allow, or names ending in a space or dot | 0 |
| Encryption, or compression other than stored or deflate | 0 |
| Files ending in `.old` | 0 |
| Packages with top-level `plugins_data/cache/` files | 1: Zagreus Journey 1.3.0 |
| Longest path | 154 characters |

These checks found no problems, but future packages still need them. Zip entries also have no Unix permissions in many packages (920 entries), so h2macmods shouldn't rely on those permissions.

**Unusual layouts worth using as tests:**
- **Different location:** `Kaiser_Emperor-SensualCharacterModels` 1.0.0 has its data in `ReturnOfModding/plugins_data/TestUser-HIISXY/`. r2modman moves it to `plugins_data/Kaiser_Emperor-SensualCharacterModels/TestUser-HIISXY/`. `install-mod.sh` leaves it inside `plugins/`, where the loader's data search won't find it. The package also includes `imgui.ini` and logs, so a log file isn't always one the user's game created.
- **Different GUID:** `SW_ZY-handsomer_portrait_replacement` 1.0.1 and `SW_ZY-more_comfortable_cloth` 1.0.4 keep `main.lua` and another manifest in `plugins/TestUser-…/`. After installing, the nearest manifest's folder is `TestUser-…`, so that's the GUID. Their top-level manifest has the package version, but the one the loader uses says 1.0.0. `Enderclem-Hell2ModdingCG3H` 3.9.0 repeats its own name, so its GUID doesn't change. I checked every package's `main.lua` location; every other one gives a GUID matching the package folder.
- **Wrong installed version:** in `SWu-BoonEdits` 1.2.2, `SWu-MoreDuosMod` 1.2.2 and `zerp-Invulnerability_Identifier` 0.0.3, `plugins/manifest.json` replaces the top-level one. The installed versions become 1.0.0, 1.0.0 and 0.0.1. An update check that trusts them would offer the same update every time. `Gunjou-Hades_II_Approval_Process` 0.1.0 has the same problem with dependencies: its replacement manifest leaves out ENVY.
- **Other folders:** `src/` in Godful 1.0.0 and `lovely/` in Droppable_Gods 3.0.9 stay below the mod's `plugins/` folder.
- **Not every package has `main.lua`:** 8 don't, including asset, tool and native packages. A missing `main.lua` doesn't mean a package is damaged.

## Files created or changed after installation

These examples show what the published code can do, unless stated otherwise. Some need a button, a setting or Windows.

### Settings and data in `config/`

- `config.config_file:new(path, true)` creates missing files, and changes save automatically (`src/borrowed/rom/toml_v2/config_file.hpp:202-269,346-358`). `rom.toml.encodeToFile` can also write files.
- **Chalk 2.1.2** is the main source of settings. It uses `config/<GUID>.cfg`, or `config/<GUID>-<name>` if given a name (`main.lua:293-309`). A text search found its `chalk.auto` call in 166 packages, including Chalk and possibly comments, so that isn't a count of mods that definitely write settings. Its version handling (`main.lua:233-257`) can replace saved values with defaults, so keeping a file doesn't guarantee a mod will keep its values.
- **Names aren't always predictable:**

| Package | File |
|---|---|
| zerp-MelSkin 1.22.0 | `config/<GUID>CustomPresets.cfg`, with no separator |
| BrittisH39-Hades2RogueArchipelago 0.11.0 | `config/Hades2RogueArchipelago.apsettings` and `.apalerts`, with no author or GUID |
| BrittisH39-Hades2Archipelago 0.1.5 | `config/Hades2Archipelago.apsettings` |
| Hades_2_Competitive_Speedrunning 0.6.7 | `config/<GUID>/config.json` |
| FearRandomizer 1.2.1 | `config/<GUID>.cfg`, through a temporary `.cfg.tmp` file |

Matching anything that starts with the package name is unsafe: `zerp-MelSkin` also matches `zerp-MelSkinHelper`. It also misses the Archipelago files. Temporary files can remain after a crash.

### `plugins_data/`

| Package | What it writes |
|---|---|
| **Zagreus Journey 1.3.0** | `cache/hiddenConfig.sjson`, plus movies, audio, maps and SJSON files copied or made from Hades 1. These sit beside packaged files of the same types. It also **rewrites packaged** `cache/sjsonLoads.sjson` (`Scripts/Meta/Utils.lua:480-539` and `Game/MapGroups.sjson.lua:281-283`). When its version changes, it deletes and rebuilds the files it made (`main.lua:331-339`, `Scripts/Meta/Uninstall.lua`). |
| MelSkin 1.22.0 | An `update` marker, and it runs a Windows helper to rebuild its custom textures (I didn't examine the helper) |
| Object_Inspector 0.1.1 | `ObjectTypes.sjson` |
| Argus 1.1.2 | Creates `cache/` **only if its data folder is missing**. It also runs Python, with output files directly in the data folder, so not all of its data is in `cache/`. I didn't check the Python code. |
| Competitive Speedrunning 0.6.7 | Logs, `loadout.json`, `pb.json`, `welcome-seen` and a `races/` folder, all outside `cache/` |
| CG3HBuilder 3.9.3 | `cg3h_mod_state.json`. Its Windows program can also build files. |
| SeerSuite 1.0.4 | An empty `autoexec.txt` for the user to edit |
| DemonDaemon 1.1.1 | Three `latest…sjson` debug files when its SJSON hook runs |

Keeping only `cache/` would lose loadouts, personal bests and other data outside it. Keeping all of `plugins_data/` would leave outdated game files that still load. `rom.path.copy_file` and `create_directory`, SJSON's `encode_file`, and `rom.gpk.decompress_folder` can all write here or elsewhere. `hortWizard-SkipHarvestMinigames` 1.1.0 also defines a function that writes directly to `plugins_data/`, but no published Lua calls it.

### `plugins/`

`dramtic_word-ArcanaTuner` 1.0.3 is the clearest reason not to treat this folder as disposable. It uses `_PLUGIN.plugins_mod_folder_path` to create `arcana_cards.txt` and `arcana_originals.txt` (`plugins/reload.lua:703-716,752-797,873-880`). When the user saves, it replaces its **packaged** `tweaks.lua` (`plugins/panel.lua:495-518`). Both r2modman and `install-mod.sh` delete all three during an update.

### The game folder and other locations

- **No current mod I checked is confirmed to write to the game folder.** Mods can: `rom.paths.Content()` gives them its location, and nothing limits `io.open` or `copy_file`. Zagreus Journey before 1.0.0 could leave files there, and 1.3.0 includes cleanup for them (`Scripts/Meta/Uninstall.lua:82-109`).
- `SimplyHades2` 0.1.5 tries to edit a game file, but `plugins/main.lua:7` uses `Game/Projectiles/Projectiles.lua` as a Lua calculation instead of text. It looks broken, so I'm not counting it as confirmed.
- Other locations: the Twitch Integration 1.1.5 clears an existing event file in the Windows temporary folder. AGON 0.2.0's compatibility check can write where its native code says. Neither is confirmed on a Mac. Programs run through `os.execute` or `io.popen` can write anywhere the user can.

### Files the loader creates

Don't treat these as mod files, or offer to remove them with a mod:

| Location | Files |
|---|---|
| `config/` | `h2macos-General.cfg` (`src/borrowed/rom/config/config.cpp:16`), `Hell2Modding-Hell2Modding-Hotkeys.cfg` (`src/borrowed/rom/input/hotkey.cpp:402-403,491-493`) and `Hell2Modding-Hell2Modding-Windows.cfg` (`src/borrowed/rom/lua/bindings/imgui_window.hpp:25-28`) |
| `plugins/Hell2Modding-GLOBAL/` | `main.lua` and `manifest.json`, both rewritten when mods load (`src/borrowed/rom/lua/lua_manager.hpp:105-141,205`). This isn't an installed mod. |
| Mod root | `LogOutput.log` (`src/core/rom_glue.cpp:127`), `backup/` logs (`src/borrowed/rom/logger/logger.cpp:104-113`), and `lovely.log` and `lovely_dump/` (ADR 0004). lovely rewrites `lovely_dump/` at each launch. |
| Outside the mod root | `~/Library/Logs/h2macos/` has the probe log and console files (`src/core/loader.c:83-108,271-277`). `~/Library/Caches/` has instance lock files (`src/seams/rom/rom.cpp:64-70`). |

Don't put h2macmods's records inside a mod's folder: installers replace those folders, and the loader searches them.

## Telling the files apart

| Method | New installs | Older installs | What it can't tell |
|---|---|---|---|
| **Saved list of paths, sizes and SHA-256** | Best evidence that the original, changed or missing file was packaged | None unless the list already exists | Who changed a file, or whether a file put back with the same contents is the original. A mod could create a packaged path again after it's deleted, so it may look edited. |
| **Exact published zip, with install rules applied** | Creates the saved list | Best evidence if the **exact version** is known and available | The same limits. A wrong version makes old packaged files look edited or created. It also won't show a different installer's changes or leftovers from earlier versions. |
| **Zip listing only (path, size and CRC-32)** | A quick first check; use SHA-256 for decisions | Useful without downloading the whole package | CRC-32 isn't secure: different files can be made to match. It has the same version and authorship limits. |
| **Saved list of paths only** | Shows which paths were packaged | Can be made from the exact zip | **Can't find edits**, so it would treat Arcana Tuner's changes as disposable |
| **Comparing the folder before and after a game session** | Shows what changed between checks | Only works for later changes | Which mod, loader or person made a change, or anything that changed and then changed back. Checking large folders also takes time. |
| **Created and modified times** | A hint only | A hint only | Copying, restoring and reinstalling can change them. Created times can predate later edits, setup can finish within seconds, and modified times can be set to anything. |
| **Folder, name or file type** | Not enough | Not enough | Generated and packaged files share all three. Settings names can be missing the GUID, or match another mod. |
| **Searching Lua for write calls** | Helps explain files | Helps explain files | Calculated paths, programs, and whether the code ran or who made a particular file |
| **r2modman's `mods.yml` and cache** | Not used by h2macmods | Can suggest a version or provide files if available | No list of installed files. The cached files could have changed, and the cache might not match what was copied. |

### What the real mod root showed

I compared this Mac's folder with the saved zip listings locally, including disabled mods, with no extra requests. This checked paths, sizes and CRC-32 in `plugins/` and `plugins_data/`.

- **Files:** of the 25 package folders with current listings, 24 matched exactly. One had extra files and a changed packaged file. No packaged files were missing. Two folders had no current listing, so I couldn't compare them.
- **Dates:** one data folder had many files created over a minute after its first file, but extra files can also appear within that minute. Moving a folder within the same disk normally keeps its files' dates. Copying it usually doesn't keep all of them. Dates alone aren't enough.
- **Settings and links:** the files in `config/` were all `.cfg` files directly inside it, as Chalk and the loader create them. There were no links in the mod root.
- **Game folder:** checking for files created or modified since November 20 found only the library h2macos replaces and its saved original. This doesn't show who changed them, or find older changes or ones with altered dates.

This shows that comparing with published files can work on a real mod root, and that packaged files do change. It **doesn't** show who made any file, or how well the method works with older versions. I'm leaving out mod names and file contents for privacy.

### Older mods: finding the version without sharing the mod list

An installed manifest can suggest a version, but it isn't proof. Check it against the files, and remember that the top-level manifest may have been replaced. The package list has many older versions but no hashes of their files. It does have file sizes, but the zip listing has to be fetched from the package.

Fetching a zip or its listing tells Thunderstore which package and version was requested. Doing that for every older mod would effectively send the user's mod list, **which the map doesn't allow**. Fetching one package after the user chooses to update it shares that package and, if checking the old files, its old version. [Issue 15](https://github.com/southpawgeek/h2macmods/issues/15) (what the app records about installed mods) and [issue 16](https://github.com/southpawgeek/h2macmods/issues/16) (making changes safely) need to cover whether to do that, what to tell the user, and what to do offline. Saving current file hashes the first time h2macmods sees an old mod can help find **later** changes, but doesn't show what came with it.

## What this means for waiting decisions

These are facts and limits, not decisions. Points 2 and 6 matter most for [issue 15](https://github.com/southpawgeek/h2macmods/issues/15), and the rest for [issue 16](https://github.com/southpawgeek/h2macmods/issues/16):

1. **Installing:** following r2modman's placement rules supports every current layout, including the one `install-mod.sh` puts in the wrong place. Before changing any mods, calculate every destination and check for conflicts, including ones caused by capitalization, Unicode or a file and folder sharing a path. A manifest at the top and in `plugins/` is a normal conflict, so blocking all conflicts would reject current packages. Check the original zip names before extraction. Reject unsafe paths and links instead of changing them as adm-zip does.
2. **Saved records:** keep the package name, chosen version, zip hash, original and installed paths, sizes and file hashes outside the mod folders. Save the top-level manifest's version and dependencies separately, because `plugins/manifest.json` can replace it. Keep the actual GUID separate from the package name. A package could contain more than one GUID.
3. **Updates:** both the old packaged files and the current files matter. Removing every old path loses user changes, but keeping every unknown file can leave code or game files that load. Changed and unknown files need a clear rule. Saving a copy outside the loaded folders avoids both silent loss and loading old files, but doesn't settle whether the new version should use them. A packaged file added by an update can also conflict with one the mod already created.
4. **Settings:** include files in `config/<GUID>/` and unusual names directly in `config/`. Deleting by package-name prefix isn't safe. Arcana Tuner's changes are settings in `plugins/`. If "keep settings" covers those, protecting only `config/` isn't enough. Mods can also share or rewrite settings after an update.
5. **Disabling and removing:** disabling has to move both loaded folders. Removing a disabled mod means checking both its enabled and disabled locations, including any leftover data without a plugin. `cache/` isn't a reliable rule for keeping or deleting files. Removal needs to account for generated files, which can be very large, without deleting them unless the user knows.
6. **Older mods:** if the exact published files aren't available, treat unexplained files as unknown, not created by the mod. Be equally careful with packaged files that don't match. Don't describe a match as proof of who made a file.

## Still needs testing

| Test | Who | Steps and expected result |
|---|---|---|
| Placement rules | The person building the installer | Put small made-up zips through the new installer in an empty test folder. Cover every row in the first table, capitalization conflicts, the manifest conflict, a file and folder sharing a path, empty folders, NFC/NFD name conflicts, backslashes, absolute and `..` paths, and links. Compare normal cases with the table. Unsafe zips must change nothing, even outside the test folder. |
| r2modman's actions | A maintainer with a Windows or Linux test profile, without the game running | Install a small local test mod with all three folders. Add and edit files inside and outside `cache/`, and add `config/M.cfg` and `config/M/a.cfg`. Record paths and SHA-256 hashes before and after disabling, enabling, updating while disabled, and removing it. Check the results against the action table. I read the code but didn't run the app. |
| Safe updates and removal | The person building them | In a test mod root, change a packaged file, create another one, and have the next version add a file with that second name. Test update, removal, a failure after each change, and the app closing partway through, for enabled and disabled mods. Nothing the user hasn't approved deleting should be lost, and old files mustn't load by accident. |
| Older mods | The person building the checks | Using made-up old and new zips, test the right version, a wrong manifest version, changed and extra files, a version that's unavailable, and no internet. Unknown files must stay unknown. Check that the app makes no requests for older mods without a user choice covered by issue 15 or 16. |
| Files created on a Mac | The maintainer, using a separate test mod root (`rom_modding_root_folder`) and a backup of their saves | First confirm h2macos is using the test root. For Arcana Tuner, Argus, Competitive Speedrunning and Zagreus Journey, save a list of paths and SHA-256 hashes after installing, after the first launch, after using the feature that saves data, and after quitting. Compare the lists for the mod root and game folder. This shows which code runs on a Mac; changes still aren't proof of which mod made them. Check any online features before using them. |
| Links and other file types in zips | The person building the installer | Make harmless zips with links, special file types, duplicate names, a file used as a folder, and main-listing and file-header names that don't match. Check them before extraction. Each must be blocked without creating anything outside the test folder. |

**Couldn't find out:** how many people use each mod's file-writing features, every path indirect code and programs can write to, the files in past versions, or which version is installed when the available evidence doesn't agree. I didn't run any mods, r2modman, the game or downloaded code.

# Compatibility list and file-keep rules

## Compatibility list (`data/compatibility.json`)

Unsigned JSON for Mac compatibility results (COMP-01). The app downloads this file from the main branch of the repository (#138). A merge to the main branch publishes the list, so users get new results without an app update. The app checks for a new list when it opens and when the user selects Refresh. It keeps the last good list for offline use.

The `Compatibility list` workflow runs `./check-compatibility` on each pull request. A ruleset on the main branch requires this check, so a pull request with a bad list cannot merge. Repository admins can bypass the ruleset. This lets `make-release` push its version commit. Fields:

| Field | Meaning |
|---|---|
| `format` | Must be `1` |
| `number` | List number. Increase for each change |
| `date` | List date |
| `results` | Entries. One bad entry rejects the full list |

Fields of each result:

| Field | Meaning |
|---|---|
| `mod` | Thunderstore name, `Namespace-Name` |
| `version` | Exact mod version |
| `check` | `scanned` (package files examined, game not started) or `tested` (used in the game on a Mac) |
| `status` | For `scanned`: `no_problems_found`, `partly_works`, or `does_not_work`. For `tested`: `works`, `partly_works`, or `does_not_work`. Leave it out for `not_a_game_mod` |
| `hell2pomegranate` | Released Hell2Pomegranate version of the check. Required |
| `date` | Date of the check. Required |
| `reason` | Short reason. Required for `partly_works` and `does_not_work`. It must name what does not work |
| `problems` | Optional. More known problems |
| `game` | `depot` and `manifest`. Required for tested `works` and `partly_works`. Not allowed for `scanned` |
| `not_a_game_mod` | `true` for a separate app, such as an installer |
| `exceptions` | Optional. `check` and `reason`. Stops one automatic check, for example `windows_native` for a package whose Windows program affects only one feature. `dependency` with the exact version in `dependencies` stops the status change and the warning for that needed mod |
| `dependencies`, `links` | Optional |

A scanned result applies to that mod version with any Hell2Pomegranate version. A tested result applies only with the same Hell2Pomegranate version, and tested Works and Partly works also need the same game files. If a tested result applies, the app does not use a scanned result. Do not copy a result to a new mod version. Do not publish a result from an unreleased Hell2Pomegranate build.

When you change the list, update the summary in [COMPATIBILITY.md](../COMPATIBILITY.md) in the same commit.

### Mac problems and mod bugs

A status compares the mod on a Mac with the same mod on Windows. A bug that also occurs on Windows is a mod bug. It does not change the status. You can record it in `problems`, for example "Also on Windows. Reported to the author." If a feature does not do what the mod page says, that is not part of the status.

If a feature fails only on a Mac, the status is Partly works or Does not work. Also create an issue in Hell2Pomegranate. To find which type of bug it is, do these steps:

1. Read the code that fails. Game Lua with ModUtil wraps operates the same on Windows and on a Mac. These items can be different on a Mac: `rom.memory` calls, file paths, file reads and writes, asset packages, Lovely patches, and ImGui.
2. Read `LogOutput.log`. An error about a `rom` function, a memory pattern, or a path usually shows a Mac problem. An error in the game logic of the mod usually shows a mod bug.
3. Look for the same report from Windows users: the Thunderstore page, the mod issues, and the modding Discord.
4. If it is still not clear, ask the mod author or a Windows user to try the same steps.

### Scans

To find the mod versions that need a scan, run `./scan-compatibility --new`. It downloads the Thunderstore package list and shows each latest mod version that has no result in this list. It does not show deprecated packages. To use a saved package list, add `--packages packages.json`.

List number 2 has one scanned result for the latest version of each current Thunderstore package on 2026-12-06, with Hell2Pomegranate 0.1.1. Nobody started the game with these mods. A person examined each problem that the scan found and wrote the reason.

List number 3 adds scanned results for four new mod versions on 2026-12-06, with Hell2Pomegranate 0.1.2: BoonEdits 1.6.2, MoreDuosMod 1.6.2, ArcanaTuner 1.0.4, and FearRandomizer 1.2.12. The results for the earlier versions stay, because users can still have those versions. Hell2Pomegranate 0.1.2 changed no Lua functions, so the 0.1.1 results did not need a new scan.

List number 4 adds scanned results for 11 mod versions on 2026-12-14, with Hell2Pomegranate 0.3.0. These are 3 new mods (SpawnEncounter, CrossroadsFeast, and WeaponModelSwap) and 8 new versions. The scan found no problems. A person also examined the Lua files for calls to programs, Windows paths, and `rom.memory`. WeaponFusion 1.10.0 uses `rom.memory` patterns and a mid hook. Its `memory_patches.lua` has the same SHA-256 as version 1.8.1, so the Hell2Pomegranate Mac patch applies. r2modman 3.2.22 is too large to scan. It is not a game mod, the same as 3.2.21.

List number 5 adds tested Does not work results on 2026-12-14 for SW_ZY-handsomer_portrait_replacement 1.0.1 and SW_ZY-more_comfortable_cloth 1.0.4, with Hell2Pomegranate 0.3.0. An automatic start-up test started the game with these mods. The game log shows that the image packages do not load. Nobody compared the portraits in the game. It also adds a tested Partly works result for JarlUlsfark-AspectYoungMel 1.0.13. In the same test, the game log shows that five enemy models get a temporary model. Nobody looked at these enemies in the game. The causes are in Hell2Pomegranate, so test these three mods again with the version that corrects them.

List number 6 adds scanned results for 10 mod versions on 2026-12-15, with Hell2Pomegranate 0.3.0. These are 2 new mods (LuaMelSkin and Dracon_Familiar) and 8 new versions. The scan found no problems. A person also examined the Lua files for calls to programs, Windows paths, and `rom.memory`. Zagreus Journey 2.0.0 (1.8 GB) is too large for the scanner. A person examined its file types and Lua files. It has no Windows programs. The Hell2Pomegranate patch for its Hades 1 search finds its text one time in `FileHandling.lua`, so the patch applies.

List number 6 also adds a tested Works result for Jowday-LuaMelSkin 0.1.0, with Hell2Pomegranate 0.3.0. LuaMelSkin replaces the colormap.exe step of MelSkin with Lua, so custom color presets work on a Mac. The MelSkin and MelSkinHelper results stay Partly works, because they need LuaMelSkin for that feature. Their reasons tell users to install LuaMelSkin.

List number 7 changes the MelSkin and MelSkinHelper reasons to "Install Jowday-LuaMelSkin for full Mac compatibility." The LuaMelSkin results now have a `dependency` exception for MelSkin 1.23.0. LuaMelSkin replaces the part of MelSkin that does not work, so the LuaMelSkin card shows no warning for MelSkin.

List number 8 adds a `dependency` exception to MelSkin 1.23.0 for MelSkinHelper 0.2.0. The MelSkin reason already tells users about the MelSkinHelper program and LuaMelSkin, so the MelSkin card shows no warning for MelSkinHelper.

List number 9 adds scanned results for 11 mod versions on 2026-12-19, with Hell2Pomegranate 0.3.2. These are 11 new versions and no new mods. A person also examined the Lua files for calls to programs, Windows paths, and `rom.memory`. WeaponFusion 1.10.1 uses `rom.memory` patterns and a mid hook. Its `memory_patches.lua` has the same SHA-256 as version 1.8.1, so the Hell2Pomegranate Mac patch applies. Its Lovely patches have no Windows paths or programs. The Windows paths in LuaMelSkin 0.1.2 and CrossroadsFeast 0.3.57 are only in comments and text files. MelSkin 1.24.0 and MelSkinHelper 0.3.0 stay Partly works, with the same reasons and exceptions as the earlier versions. LuaMelSkin 0.1.2 needs MelSkin 1.24.0 and makes the new crown and feet colors in Lua, so its `dependency` exception now names MelSkin 1.24.0. MelSkin 1.24.0 has a `dependency` exception for MelSkinHelper 0.3.0.

Tested results wait until Jowday approves exact tests on released versions. First mod targets for those tests include the eight mods in the Hell2Pomegranate details document. They also include the file-keep candidates Zagreus Journey, Competitive Speedrunning, and Arcana Tuner (COPY-05).

## File-keep rules (`data/file-keep-rules.json`)

A rule may keep a file across a mod update only after an exact file and version test. Without a rule, the app must warn that an update can affect mod data and select Cancel first.

This repository has no approved keep rules yet (`rules` is empty). Do not add a rule without that exact test.

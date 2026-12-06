# Compatibility list and file-keep rules

## Compatibility list (`data/compatibility.json`)

Unsigned JSON for Mac compatibility results (COMP-01). The list is part of the app: `make-release` puts it inside the app file, and a checkout reads this file. The app does not download a list. Fields:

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
| `exceptions` | Optional. `check` and `reason`. Stops one automatic check, for example `windows_native` for a package whose Windows program affects only one feature |
| `dependencies`, `links` | Optional |

A scanned result applies to that mod version with any Hell2Pomegranate version. A tested result applies only with the same Hell2Pomegranate version, and tested Works and Partly works also need the same game files. If a tested result applies, the app does not use a scanned result. Do not copy a result to a new mod version. Do not publish a result from an unreleased Hell2Pomegranate build.

### Scans

To find the mod versions that need a scan, run `./scan-compatibility --new`. It downloads the Thunderstore package list and shows each latest mod version that has no result in this list. It does not show deprecated packages. To use a saved package list, add `--packages packages.json`.

List number 2 has one scanned result for the latest version of each current Thunderstore package on 2026-12-06, with Hell2Pomegranate 0.1.1. Nobody started the game with these mods. A person examined each problem that the scan found and wrote the reason.

List number 3 adds scanned results for four new mod versions on 2026-12-06, with Hell2Pomegranate 0.1.2: BoonEdits 1.6.2, MoreDuosMod 1.6.2, ArcanaTuner 1.0.4, and FearRandomizer 1.2.12. The results for the earlier versions stay, because users can still have those versions. Hell2Pomegranate 0.1.2 changed no Lua functions, so the 0.1.1 results did not need a new scan.

Tested results wait until Jowday approves exact tests on released versions. First mod targets for those tests include the eight mods in the Hell2Pomegranate details document. They also include the file-keep candidates Zagreus Journey, Competitive Speedrunning, and Arcana Tuner (COPY-05).

## File-keep rules (`data/file-keep-rules.json`)

A rule may keep a file across a mod update only after an exact file and version test. Without a rule, the app must warn that an update can affect mod data and select Cancel first.

This repository has no approved keep rules yet (`rules` is empty). Do not add a rule without that exact test.

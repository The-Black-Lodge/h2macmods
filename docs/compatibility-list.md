# Compatibility list and file-keep rules

## Compatibility list (`data/compatibility.json`)

Unsigned JSON for Mac compatibility results (COMP-01). Fields:

| Field | Meaning |
|---|---|
| `format` | Must be `1` |
| `number` | List number. Increase for each change |
| `date` | List date |
| `results` | Entries. One bad entry rejects the full list |

Each result uses status values that the app maps to Works, Partly works, Does not work, or Not tested. Works and Partly works need an exact released `h2macos` version and game depot/manifest. Do not copy a result to a new version. Do not publish Works from an unreleased Hell2Pomegranate build.

The list in this repository starts empty. Public results wait until Jowday approves exact tests on released versions. First mod targets for those tests include the eight mods in the Hell2Pomegranate details document. They also include the file-keep candidates Zagreus Journey, Competitive Speedrunning, and Arcana Tuner (COPY-05).

## File-keep rules (`data/file-keep-rules.json`)

A rule may keep a file across a mod update only after an exact file and version test. Without a rule, the app must warn that an update can affect mod data and select Cancel first.

This repository has no approved keep rules yet (`rules` is empty). Do not add a rule without that exact test.

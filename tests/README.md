# Automatic tests

Run all of them with `./run-tests`. They use only invented data in a temporary folder. They do not use the game, Steam, or the internet.

## Coverage for TEST-05 and TEST-06

| Area | Tests | Errors / full disk / interrupt | Special paths (TEST-06) |
| --- | --- | --- | --- |
| Private data and records | `data.t`, `records.t` | Yes | Yes |
| Mod enable/disable | `toggle.t`, `changes.t`, `recovery.t` | Yes | Yes |
| Saved mod copies | `copies.t` | Yes | Yes |
| Downloads and lists | `downloads.t`, `lists.t`, `packages.t` | Yes | Yes |
| Game find and Steam paths | `game.t` | Yes | Yes |
| Game file checks | `game_files.t`, `file_checks.t` | Partial | Yes |
| Hell2Pomegranate install/repair | `install_repair.t`, `library_changes.t`, `game_libraries.t` | Interrupt undo | Limited |
| Save backups | `save_backups.t`, `save_manage.t` | Partial | Yes |
| Logs and troubleshooting lines | `logs.t`, `line.t`, `problems.t` | Partial | `special_paths.t` |
| Screens and terminal | `screens.t`, `terminal.t`, `confirm.t`, `mod_card.t` | Dialog cancel | N/A |
| Safety harness | `safety.t` | Path guards | N/A |

`special_names()` in `tests/lib/SafeTest.pm` covers spaces, quotes, accents (NFC and NFD), other alphabets, emoji, and long names.

## Gaps that need later work

These functions are not ready in the app yet, so full automatic sequences are not here:

- Start modded and start unmodded
- Install, update, and remove mods from Thunderstore
- h2macmods self-update and removal

When those land, add interrupt and undo tests at each file-changing step (TEST-05). Track that follow-up from issue #76.

Save backups: ASCII and simple special names are covered. Some non-ASCII save file names still need a dedicated encoding fix and tests on APFS.

## Tests that need a person

Tracked with the maintainer plan in issue #22 and VAL-01..08: real Steam libraries, real game file checks, signed builds, volunteer Macs, and accessibility. Automatic tests never cover those.

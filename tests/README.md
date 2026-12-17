# Automatic tests

Run all of them with `./run-tests`. They use only invented data in a temporary folder. They do not use the game, Steam, or the internet.

## Coverage for TEST-05 and TEST-06

| Area | Tests | Errors / full disk / interrupt | Special paths (TEST-06) |
| --- | --- | --- | --- |
| Private data and records | `data.t`, `records.t` | Yes | Yes |
| Mod enable/disable | `toggle.t`, `changes.t`, `recovery.t` | Yes | Yes |
| Profiles | `profiles.t` | Yes | Limited |
| Saved mod copies | `copies.t` | Yes | Yes |
| Downloads, lists, and the package cache | `downloads.t`, `lists.t`, `packages.t`, `package_download.t` | Yes | Yes |
| Game find and Steam paths | `game.t` | Yes | Yes |
| Mod file checks | `file_checks.t` | Partial | Yes |
| Game library check | `game_libraries.t` | N/A | Limited |
| Hell2Pomegranate install with a mod | `loader_install.t`, `library_changes.t` | Yes | Limited |
| Advanced and save backups | `advanced.t`, `loader_install.t` | Partial | Limited |
| Mod paths | `special_paths.t` | N/A | Yes |
| Screens and terminal | `screens.t`, `terminal.t`, `confirm.t`, `mod_card.t` | Dialog cancel | N/A |
| Mod settings | `mod_config.t` | Yes | Yes |
| Mods from other sources in dev mode | `other_sources.t` | Partial | Limited |
| Safety harness | `safety.t` | Path guards | N/A |

`special_names()` in `tests/lib/SafeTest.pm` covers spaces, quotes, accents (NFC and NFD), other alphabets, emoji, and long names.

## Gaps that need later work

These functions are not ready in the app yet, so full automatic sequences are not here:

- Start modded and start unmodded
- Install, update, and remove mods from Thunderstore

When those land, add interrupt and undo tests at each file-changing step (TEST-05). Track that follow-up from issue #76.

## Tests that need a person

Tracked with the maintainer plan in issue #22 and VAL-01..08: real Steam libraries, signed builds, volunteer Macs, and accessibility. Automatic tests never cover those.

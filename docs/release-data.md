# Signed release data

h2macmods uses signed release data to find and check releases. This includes releases of h2macmods and Hell2Pomegranate. The two projects use the same release key and backup key.

The release data for each project is one file at a constant HTTPS address. The maintainer can update this file without a change to the files of a published release. The address is not selected yet.

## File format

The file has these parts, in this order:

1. The text `H2-SIGNED-1` and a new line
2. One SSH signature, from `-----BEGIN SSH SIGNATURE-----` to `-----END SSH SIGNATURE-----`, and a new line
3. The signed JSON data, up to the end of the file

The signature applies to all bytes of the JSON data. It uses the namespace `h2macmods-release` or `hell2pomegranate-release`. Thus, the app cannot use the data of one project for the other project.

Only the maintainer can sign release data. The maintainer uses a command such as this command. Do not put a private key in this repository.

```text
ssh-keygen -Y sign -f KEY -n h2macmods-release data.json
```

The keys must be Ed25519 keys.

## JSON data

| Field | Contents |
|---|---|
| `project` | `h2macmods` or `hell2pomegranate` |
| `format` | `1` |
| `number` | The list number. Use a higher number for each change. |
| `date` | The date of the list, such as `2026-12-31` |
| `releases` | A list of all published releases |

Each release has these fields:

| Field | Contents |
|---|---|
| `version` | A SemVer version, such as `0.1.0` or `0.1.0-test.1` |
| `type` | `test` if the version ends with `-test.` and a number. If there is no text after the three numbers, use `final`. |
| `commit` | All 40 characters of the Git commit |
| `url` | The address of the release file. It must start with `https://github.com/The-Black-Lodge/PROJECT/releases/download/vVERSION/`. |
| `sha256` | The SHA-256 checksum of the file |
| `size` | The size of the file in bytes |
| `bad` | Only for a bad release: the problem, in a maximum of 500 characters |

Do not use other version types or build data such as `+1`. The app ignores fields that it does not know. Thus, the data for Hell2Pomegranate can include more fields.

### Extra fields for Hell2Pomegranate

The Hell2Pomegranate list can also include:

| Field | Contents |
|---|---|
| `games` | Tested game files for each Hell2Pomegranate version |
| `originals` | Right original libraries by exact game IDs, even when Hell2Pomegranate was not tested with that game |

Each `games` entry has:

| Field | Contents |
|---|---|
| `Hell2Pomegranate` | SemVer version of Hell2Pomegranate |
| `depot` | Mac depot ID, such as `1145355` |
| `manifest` | Manifest ID for those exact files |
| `build` | Steam build ID, for reference only |
| `game_version` | The game's own version string, for reference only |
| `result` | `works` or `does_not_work` |
| `reason` | Required when the result is `does_not_work` (maximum 500 characters) |
| `blocks_unmodded` | Optional. `true` if a known problem can stop an unmodded start |

A game version that is not listed is not tested.

Each `originals` entry has:

| Field | Contents |
|---|---|
| `depot` | Mac depot ID |
| `manifest` | Manifest ID |
| `size` | Size of the right original library in bytes |
| `sha256` | SHA-256 of that library file |

Never invent data for an unknown game.

Each Hell2Pomegranate release can include:

| Field | Contents |
|---|---|
| `dylib_sha256` | SHA-256 of the published dylib |
| `min_h2macmods` | Oldest h2macmods SemVer that can install this release |
| `blocks_unmodded` | Optional. `true` if a known problem can stop an unmodded start |

## Limits

- The full file can have a maximum of 8 MiB.
- The list can have a maximum of 1,000 releases.
- Each release file can have a maximum of 256 MiB.

## Checks

The app does these checks in this order. If a check fails, it does not use the data. There is no option to ignore a check.

1. Check the signature with `/usr/bin/ssh-keygen`. The app does not use the SSH files of the user.
2. Check the project and format.
3. Check the number, date, and each release. If one release is not correct, reject all the data.
4. Reject an older list. Also reject a different list that has the same number.
5. Compare the size and SHA-256 of the downloaded file with the signed data.

A bad release stays in the list, but the app does not offer it. Only a test build of h2macmods can offer test builds. It can also offer final releases. A final build and a copy from the repository cannot offer test builds.

## What signatures cannot do

A signature shows that a person used the release key. It does not show that the code is safe. It cannot stop these problems:

- The maintainer signs bad code by mistake.
- A person steals a private key.
- A person changes the installer before the first installation.

**Before you use the installer, make sure that you trust its source.**

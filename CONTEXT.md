# h2macmods

A macOS terminal app for setting up h2macos, managing Hades II mods, and starting the game. It's the Mod installer that h2macos's own glossary describes. This glossary covers what the app and its tickets talk about.

## Language

### Mods

**Mod**:
A Thunderstore package, or a mod folder added another way, that h2macos can load.
_Avoid_: plugin, addon

**Installed mod**:
A mod in the mod root, whether it's enabled or disabled.

**Enabled mod**:
An installed mod that's in the folders h2macos loads from. "Enabled" doesn't mean it works.
_Avoid_: active mod, turned on

**Disabled mod**:
An installed mod kept where h2macos doesn't look for mods.
_Avoid_: inactive mod, turned off

**Chosen mod**:
An installed mod the user picked, or one that was there before h2macmods. Other installed mods are there only because another mod needed them.
_Avoid_: manual mod, explicit mod

**Unused mod**:
An installed mod that isn't a chosen mod and that no other installed mod needs. The app may suggest removing it, but never removes it automatically.
_Avoid_: orphan

**Old-style mod**:
A mod that changes the game's own content files, such as one installed with modimporter. h2macos doesn't support these.
_Avoid_: Nexus mod (where a mod came from doesn't say how it was made)

**Clean install**:
A Hades II install whose own files are intact, apart from the one h2macos replaces. Leftovers such as a `Mods/` folder or the modimporter script don't matter.
_Avoid_: vanilla install, unmodded install

### Compatibility

**Compatibility list**:
The maintainer's public record of how specific mod versions work on a Mac. It can override automatic checks.
_Avoid_: whitelist, blacklist

**Windows-only code**:
Code in a mod that can't run on a Mac unless h2macos has a replacement for it. This can be a program or library file, or Lua that depends on the Windows version of the game. It's broader than h2macos's "Windows-native mod", which only covers program and library files.

**Works**:
The compatibility status for a mod version that's been tested on a Mac and is on the compatibility list. Automatic checks never give this status.

**Partly works**:
The compatibility status for a tested mod version with some features that don't work. Only the compatibility list gives this status.

**Doesn't work**:
The compatibility status for a mod version that's listed as unusable, has Windows-only code, or needs a mod that doesn't work. The compatibility list can override automatic results. Users can still install it after a warning.

**Not tested**:
The compatibility status for a mod version with no test result and no known reason it wouldn't work.
_Avoid_: compatible, unknown

### Starting the game

**Start modded**:
Start the game through Steam with h2macos's mod support on.

**Start unmodded**:
Start the game through Steam with h2macos's mod support off for that start only. No mods are moved or disabled.
_Avoid_: vanilla mode, safe mode

### Troubleshooting

**Troubleshooting line**:
One line of text describing a user's mods and versions, which they can copy and share. Importing one compares it with your setup without changing anything.
_Avoid_: mod code, profile code

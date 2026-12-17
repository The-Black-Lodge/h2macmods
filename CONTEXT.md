# h2macmods

h2macmods is a Terminal app for Mac. Users can use it to set up Hell2Pomegranate, control Hades II mods, and start the game. The Hell2Pomegranate glossary calls this app the Mod installer. This glossary gives the meaning of terms in the app and its tickets. Some of the functions are in the plan, but they are not in the app at this time.

## Language

### Mods

**Mod**:
A Thunderstore package, or a mod folder from a different source, that Hell2Pomegranate can load.
_Avoid_: plugin, addon

**Installed mod**:
A mod that is in the mods folder. It can be enabled or disabled.

**Mod source**:
Where the app got an installed mod. The values are Thunderstore, a file, a GitHub release, a GitHub artifact, or existing. An existing mod was installed without h2macmods. Only dev mode permits a file, a GitHub release, or a GitHub artifact.
_Avoid_: origin

**Enabled mod**:
An installed mod that is in the folders that Hell2Pomegranate uses. This term does not mean that the mod operates correctly.
_Avoid_: active mod, turned on

**Disabled mod**:
An installed mod that is in a location that Hell2Pomegranate does not use.
_Avoid_: inactive mod, turned off

**Chosen mod**:
An installed mod that the user selected, or that was there before h2macmods. A mod that the user adds without h2macmods is also a chosen mod. Other installed mods are there only because a different mod needed them.
_Avoid_: manual mod, explicit mod

**Unused mod**:
An installed mod that is not a chosen mod and that no other installed mod needs. The app can recommend that the user remove it. The app does not remove it automatically.
_Avoid_: orphan

**Old-style mod**:
A mod that changes the files of the game. For example, modimporter can install this type of mod. Hell2Pomegranate cannot use old-style mods.
_Avoid_: Nexus mod (the source of a mod does not show its type)

**Profile**:
A set of installed mods, their enabled and disabled states, and their config files. Only one profile is in use at a time. Its files are in the mods folder. Each other profile keeps its own copy of its files in the h2macmods folder.
_Avoid_: modpack, preset

**Profile in use**:
The profile whose files are in the mods folder now. Home shows its name.
_Avoid_: active profile, current profile

**Clean install**:
A Hades II installation in which all game files are intact, except the file that Hell2Pomegranate replaces. Other files, such as a `Mods/` folder or the modimporter script, have no effect on this term.
_Avoid_: vanilla install, unmodded install

### Compatibility

**Compatibility list**:
A public list of test results for mod versions on a Mac. The maintainer controls this list. It can replace the result of a specified automatic check.
_Avoid_: whitelist, blacklist

**Windows-only code**:
Code in a mod that cannot operate on a Mac without a replacement in Hell2Pomegranate. It can be a program, a library, or Lua code that needs the Windows version of the game. The Hell2Pomegranate term "Windows-native mod" includes only mods with programs and libraries.

**Works**:
A compatibility status. In a test on a Mac, the main features of this mod version operated as they do on Windows. The result applies only to the tested mod, Hell2Pomegranate, and game versions. Only the compatibility list can give this status.

**No problems found**:
A compatibility status from a scan. The scan found nothing in this mod version that cannot operate on a Mac. Nobody started the game with the mod, so it is not Works. Only the compatibility list can give this status.
_Avoid_: works, compatible

**Scanned**:
How a compatibility result was found: a person and a tool examined the package files of the mod version. Nobody started the game. A scanned result applies to that mod version with any Hell2Pomegranate version. The list records the Hell2Pomegranate version of the scan.

**Tested**:
How a compatibility result was found: a person used the mod in the game on a Mac. A tested result applies only to the tested mod, Hell2Pomegranate, and game versions. If a tested result applies, the app does not use a scanned result for the same mod version.

**Partly works**:
A compatibility status. Some main features of this mod version operate on a Mac as they do on Windows, but other main features do not. The reason must name the features that do not operate. A test or a scan can give this status. Only the compatibility list can give this status.

**Does not work**:
A compatibility status for a mod version that users cannot use. It also applies if a mod has Windows-only code or needs a mod that does not work. The compatibility list can give an exception. The user can install the mod after a warning, if the download is safe and not damaged.

**Not tested**:
A compatibility status for a mod version that has no applicable test or scan result. There is also no known reason that it does not work.
_Avoid_: compatible, unknown

**Needs review**:
A label for a possible problem that a person must examine. It does not change the compatibility status.

### Start the game

**Start modded**:
Use Steam to start the game with Hell2Pomegranate mod support on.

**Start unmodded**:
Use Steam to start the game with Hell2Pomegranate mod support off for that start only. The app does not move or disable mods. If Hell2Pomegranate is installed, the game continues to load it.
_Avoid_: vanilla mode, safe mode

### Troubleshooting

**Troubleshooting line**:
One line of text that gives data about the mods and software versions on a Mac. A user can copy it and share it. If it is too long for one Discord message, the app can put it in a text file. A user can also compare it with their own setup. This comparison does not change their Mac.
_Avoid_: mod code, profile code

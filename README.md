# H2MacMods
TL;DR - Native macOS mod manager for Hades II, using [Hell2Pomegranate](https://github.com/The-Black-Lodge/Hell2Pomegranate) and the [Thunderstore](https://thunderstore.io/c/hades-ii/) mod ecosystem. Steam version of Hades II is required.

Compatible with >94% of Thunderstore Hades II mods! 

Including: \
[Zagreus' Journey](https://thunderstore.io/c/hades-ii/p/NikkelM/Zagreus_Journey/) by NikkelM \
[Pony Menu](https://thunderstore.io/c/hades-ii/p/PonyWarrior/PonyMenu/) by PonyWarrior \
[Dream Dive Tweaks](https://thunderstore.io/c/hades-ii/p/zerp/DreamDiveTweaks/) by zerp \
[Damage Meter](https://thunderstore.io/c/hades-ii/p/Jowday/DamageMeter/) by Jowday (me) \
...and more!

See the [Compatibility list](COMPATIBILITY.md) for more information.

## Install

Open Terminal, and run this command:
```sh
curl -fsSL https://github.com/The-Black-Lodge/h2macmods/releases/latest/download/install-h2macmods | /usr/bin/perl
```

H2MacMods will be installed in `~/.local/bin/h2macmods`. 

You'll have a few options:

**Create a Desktop shortcut** \
Self-explanatory, allows you to start the app without opening Terminal yourself.

**Add to PATH** \
Allows you to start the mod manager by typing `h2macmods` into a Terminal.

That's it! You're ready to mod!
<img width="1157" height="737" alt="image" src="https://github.com/user-attachments/assets/38834a63-1c84-4e69-85f5-21addd2fdd5a" />

## Usage
1. Click `Browse and manage mods` to open the mod browser.
2. Select your mods and press `Enter` or click the row to install.
3. When you're done, press `Esc` or click `Back`.
4. Click `Start modded`.

**Notes** \
Compatibility is in the first column, labeled `C`. Installed mods will appear at the top of the list in green, with a check mark in the `I` column. Available commands are at the bottom of the window.

## Features
- Terminal app with full mouse and keyboard support
- Mod browser with text search and filters
- Profile system for creating different mod configurations
- Automatic dependency downloads
- Developer mode (for mod developers - will write docs soon)

**Mod browser**
<img width="1091" height="671" alt="image" src="https://github.com/user-attachments/assets/1e558c11-d65c-4972-9014-710763245755" />

**Mod filters**
<img width="1157" height="737" alt="image" src="https://github.com/user-attachments/assets/b16ca2e3-da4d-41e7-950e-f95b27cbc8e0" />

## Uninstall
1. Close Hades II.
2. Open h2macmods, and select **Advanced options** on the first screen.
3. Select **Remove H2MacMods and Hell2Pomegranate**, and then select **Remove**.

This removes all mods (including Hell2Pomegranate), the app, the Desktop shortcut, and the PATH line.

## More information

- [Discord](https://discord.gg/KuMbyrN)
- [Private report](https://github.com/The-Black-Lodge/h2macmods/security/advisories/new): for a security problem. Do not put a security problem in a public issue or on Discord.


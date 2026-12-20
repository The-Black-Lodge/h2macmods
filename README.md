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
<img width="995" height="632" alt="image" src="https://github.com/user-attachments/assets/72f100cf-a357-42ee-9ae9-f52aab5ce609" />

## Usage
Click `Browse and manage mods` to open the mod browser. Compatibility is in the first column, labeled `C`. Installed mods will appear at the top of the list in green, with a check mark in the `I` column. Available commands are at the bottom of the window. Click or press Enter on a highlighted mod to install. Press `Esc` in the mod browser to go back to the landing page. Click or press `Start modded` to play with your new mods!

## Features
- Terminal app with full mouse and keyboard support
- Mod browser with text search and filters
- Profile system for creating different mod configurations
- Automatic dependency downloads
- Developer mode (for mod developers - will write docs soon)

**Mod browser**
<img width="1229" height="758" alt="image" src="https://github.com/user-attachments/assets/b01f1a9f-f7c5-4edb-a247-3fd9a4b1e243" />

**Mod filters**
<img width="1229" height="758" alt="image" src="https://github.com/user-attachments/assets/5efd6c70-a7e7-4a4d-817f-45230deb6397" />

## Uninstall
1. Close Hades II.
2. Open h2macmods, and select **Advanced options** on the first screen.
3. Select **Remove H2MacMods and Hell2Pomegranate**, and then select **Remove**.

This removes all mods (including Hell2Pomegranate), the app, the Desktop shortcut, and the PATH line.

## More information

- [Discord](https://discord.gg/KuMbyrN)
- [Private report](https://github.com/The-Black-Lodge/h2macmods/security/advisories/new): for a security problem. Do not put a security problem in a public issue or on Discord.


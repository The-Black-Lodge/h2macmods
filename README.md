# h2macmods

Created by Jowday.

h2macmods is a Terminal app for Mac. Use it to install [Thunderstore](https://thunderstore.io/c/hades-ii/) mods for Hades II, and to start the game with or without mods.

You need an Apple silicon Mac with macOS 13.3 or later, and the Steam version of Hades II.

## Install

Open Terminal, and run this command:

```sh
curl -fsSL https://github.com/The-Black-Lodge/h2macmods/releases/latest/download/install-h2macmods | /usr/bin/perl
```

The installer puts the app at `~/.local/bin/h2macmods`. It can also put a shortcut on your Desktop, add the app to PATH, and start the app. You can read and check the installer before you run it. See [Check the installer](docs/reference.md#check-the-installer).


## Run

Double-click **H2MacMods** on your Desktop. Or open a new Terminal window, and run this command:

```sh
h2macmods
```

1. Select **Browse and manage mods**, and install the mods that you want.
2. Push Esc to go back, and then select **Start modded**.

## Uninstall

1. Close Hades II.
2. Open h2macmods, and select **Advanced options** on the first screen.
3. Select **Remove H2MacMods and Hell2Pomegranate**, and then select **Remove**.

This removes Hell2Pomegranate, all mods, the app, the Desktop shortcut, and the PATH line. Your saves stay. The app opens its data folder in Finder. That folder has your save backups and your other profiles. Delete it if you do not need them.

## More information

- [Reference](docs/reference.md): all the details about the app
- [Guide](docs/draft-guide.md): steps for each task
- [Compatibility](COMPATIBILITY.md): which mods operate on a Mac
- [Discord](https://discord.gg/KuMbyrN)

h2macmods uses the [MIT License](LICENSE).

The h2macmods desktop icon is the Pom of Power icon, modified in Krita.

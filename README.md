# h2macmods

Created by Jowday.

h2macmods is a Terminal app for Mac. Use it to install [Thunderstore](https://thunderstore.io/c/hades-ii/) mods for Hades II, and to start the game with or without mods.

You need an Apple silicon Mac with macOS 13.3 or later, and the Steam version of Hades II.

## Install

Open Terminal, and run this command:

```sh
curl -fsSL https://github.com/The-Black-Lodge/h2macmods/releases/latest/download/install-h2macmods | /usr/bin/perl
```

The installer puts the app at `~/.local/bin/h2macmods`. It can also put a shortcut on your Desktop, add the app to PATH, and start the app. You can read the installer before you run it. It is in the [latest release](https://github.com/The-Black-Lodge/h2macmods/releases/latest).

You do not install Hell2Pomegranate yourself. It is the mod loader. When you install the first mod that needs it, h2macmods installs it.

## Run

Double-click `h2macmods.command` on your Desktop. Or open a new Terminal window, and run this command:

```sh
h2macmods
```

1. Select **Browse and manage mods**, and install the mods that you want.
2. Push Esc to go back, and then select **Start modded**.

To remove Hell2Pomegranate and all mods, select **Advanced options** on the first screen.

## More information

- [Reference](docs/reference.md): all the details about the app
- [Guide](docs/draft-guide.md): steps for each task
- [Discord](https://discord.gg/KuMbyrN)

h2macmods uses the [MIT License](LICENSE).

The Hell2Pomegranate icon (`assets/hell2pomegranate.png`) was generated with ChatGPT.

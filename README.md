# h2macmods

Browse the Hades II mods on [Thunderstore](https://thunderstore.io/c/hades-ii/) from the terminal on a Mac. It only shows the list for now: it can't install mods yet.

It's one Perl script that uses only what comes with macOS, so there's nothing else to install.

## Run it

```sh
./h2macmods
```

It needs an internet connection, and downloads the current list each time it starts.

| Key | What it does |
|---|---|
| Up / Down | Move through the list |
| Page Up / Page Down (Fn+Up / Fn+Down) | Move a page |
| Home / End (Fn+Left / Fn+Right) | Go to the first or last mod |
| q or Ctrl-C | Quit |

Terminal may use the page, Home and End keys to scroll its own window. If it does, hold Shift too.

The most recently updated mods come first. Deprecated and NSFW mods are hidden, and the top line says how many.

## Changing it

The script has separate sections for getting the data, tracking what's selected, drawing the list, and handling the terminal. To change the columns, edit `@COLUMNS` near the top. To change the keys, edit `%KEYS`. Each row keeps its full Thunderstore package, ready for filtering and a details view.

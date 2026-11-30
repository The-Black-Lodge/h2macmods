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
| Tab | Change the sorting and go back to the top |
| q or Ctrl-C | Quit |

Terminal may use the page, Home and End keys to scroll its own window. If it does, hold Shift too.

Installed mods always come first, with a green name and a ✓. Tab changes how the installed mods and the rest are each sorted:

1. Name (the default)
2. Author, which Thunderstore calls the owner
3. Recently updated
4. Most downloaded, counting every version
5. Top rated, by Thunderstore rating score

Names and authors are sorted alphabetically, ignoring capitals, accents, spaces and punctuation, so `MoreDuosMod` comes before `More Elemental Boons Mod`. Ties are sorted by name, then author. The top line shows the current sorting, and the sorted column's heading is highlighted. The script starts with Name each time.

Wide windows show every column. Narrower ones hide Rating, Downloads and Updated, then Description and Author if needed. Name and the sorted column always stay visible. The latest version on Thunderstore comes after each name. If they don't both fit, the name is shortened, and in very narrow windows the version is left out. Updated shows the date in UTC, and Downloads counts every version.

Deprecated and NSFW mods are hidden unless they're installed, and the top line says how many are hidden.

A mod counts as installed if it has a folder in `~/Library/Application Support/h2macos/plugins/` named `Namespace-Name`, as on Thunderstore. This is checked each time the script starts. Folders that don't match a Thunderstore mod aren't listed. To use another mod root, set `H2_MOD_ROOT`. The script only reads this folder and never changes it.

The colors follow your Terminal theme. To turn them off, run `NO_COLOR=1 ./h2macmods`: the ✓ and the selected row's highlight stay.

## Changing it

The script has separate sections for getting the data, finding installed mods, tracking what's selected, drawing the list, and handling the terminal. To change the columns, edit `@COLUMNS` near the top. To change which ones are hidden first in narrow windows, edit `@HIDE_ORDER`. To change the sorting, edit `@SORTS`. To change the colors, edit `%COLORS`, and to change the keys, edit `%KEYS`. Each row keeps its full Thunderstore package, ready for filtering and a details view.

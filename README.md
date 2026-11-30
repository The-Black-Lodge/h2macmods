# h2macmods

Browse the Hades II mods on [Thunderstore](https://thunderstore.io/c/hades-ii/) from the terminal on a Mac, and enable or disable installed mods. It can't install mods yet.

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
| Space | Enable or disable the selected installed mod |
| Tab | Change the sorting and go back to the top |
| q or Ctrl-C | Quit |

Terminal may use the page, Home and End keys to scroll its own window. If it does, hold Shift too.

Installed mods always come first. Active ones have a green name and a ✓, and disabled ones have a dim name and a ○. Tab changes how the installed mods and the rest are each sorted:

1. Name (the default)
2. Author, which Thunderstore calls the owner
3. Recently updated
4. Most downloaded, counting every version
5. Top rated, by Thunderstore rating score

Names and authors are sorted alphabetically, ignoring capitals, accents, spaces and punctuation, so `MoreDuosMod` comes before `More Elemental Boons Mod`. Ties are sorted by name, then author. The top line shows the current sorting, and the sorted column's heading is highlighted. The script starts with Name each time.

Wide windows show every column. Narrower ones hide Rating, Downloads and Updated, then Description and Author if needed. Name and the sorted column always stay visible. The latest version on Thunderstore comes after each name. If they don't both fit, the name is shortened, and in very narrow windows the version is left out. Updated shows the date in UTC, and Downloads counts every version.

Deprecated and NSFW mods are hidden unless they're installed, and the top line says how many are hidden.

The mod root is `~/Library/Application Support/h2macos`. To use another one, set `H2_MOD_ROOT`. A mod counts as installed if it has a folder in `plugins/` or `disabled/plugins/` there, named `Namespace-Name` as on Thunderstore. This is checked when the script starts and each time you enable or disable a mod. Folders that don't match a Thunderstore mod aren't listed.

## Enabling and disabling mods

Quit Hades II first: the script won't move anything while the game is running. Changes apply the next time you start the game.

- **Disabling a mod** moves its folders from `plugins/` and `plugins_data/` to `disabled/plugins/` and `disabled/plugins_data/`. The loader uses files from both folders, so both have to move. Nothing is deleted, and settings in `config/` stay where they are.
- **Enabling a mod** moves its folders back. Any disabled mods it needs are enabled too. If it needs mods that aren't installed, the script says so.

If active mods need the one you're disabling, they can't work without it, so they have to be disabled too. The script lists them all first, including mods that need it through another mod and ones that aren't in the main list. Cancel is selected to start with:

| Key | What it does |
|---|---|
| Left / Right or Tab | Choose Cancel or Disable |
| Enter | Confirm your choice |
| Up / Down, Page Up / Page Down, Home / End | Scroll a long list |
| Esc or q | Cancel |

Space does nothing here, so pressing it twice by accident won't disable anything. The box needs a window at least 40 columns wide and 9 lines tall; in a smaller one, nothing is disabled. Enabling the mod again doesn't enable the mods that were disabled with it, so enable those separately.

What a mod needs comes from its installed `manifest.json`, as in the loader. Optional dependencies aren't checked.

The script never replaces an existing folder. If one of a mod's folders can't be moved, the script tries to put back any it already moved. If it can't, it says so. If it's disabling several mods and one can't be moved, it stops there, and the mods it already disabled stay disabled. Enable a mod before reinstalling it: if it's in both places, it counts as active, and the script won't move it until you've moved one copy away.

Disabling mods can affect saves that use them, so back up your saves first.

## Colors

The colors follow your Terminal theme. To turn them off, run `NO_COLOR=1 ./h2macmods`: the ✓, the ○ and the selected row's highlight stay.

## Changing it

The script has separate sections for getting the data, finding and moving installed mods, tracking what's selected, drawing the list, and handling the terminal. To change the columns, edit `@COLUMNS` near the top. To change which ones are hidden first in narrow windows, edit `@HIDE_ORDER`. To change the sorting, edit `@SORTS`. To change the colors, edit `%COLORS`, and to change the keys, edit `%KEYS`. Each row keeps its full Thunderstore package, ready for filtering and a details view.

## What's next

The first public release is being planned in this repo's issues, starting from the one labeled `wayfinder:map`. New features won't be built until they all have build tickets, and the final look will be decided once the app is mostly built. [CONTEXT.md](CONTEXT.md) explains the terms used, and [docs/agents/issue-tracker.md](docs/agents/issue-tracker.md) explains how the tickets work.

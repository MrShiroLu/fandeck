<p align="center"><img src="docs/icon.png" width="160" alt="Fandeck icon"></p>

<h1 align="center">Fandeck</h1>

<p align="center">A macOS app that sets your wallpaper and matches your terminal and the system accent color to it.</p>

When you pick an image, Fandeck sets it on every Space, picks a 16 color palette from it, reloads kitty or Ghostty with that palette and sets the macOS accent and text highlight colors to match. The app window takes on the same colors.

The name comes from the fan decks painters use to pick paint colors.

![Gallery page](docs/screenshots/gallery.png)

## Features

- Gallery: shows every image in your wallpaper folders. Click one to apply it, or drop an image file onto the window. Previous goes back one wallpaper, and its arrow lists the last ten.
- Favorites and search: star images to find them quickly, search by file name, and sort by date or name.
- Several displays: with more than one display connected, Apply to in the gallery sets an image on all of them or on a single one. An extra display with its own image keeps it when the wallpaper shuffles or a schedule rule fires. The colors follow the main display, the one with the menu bar.
- Trash: right-click an image and choose Move to Trash. The Trash button in the gallery lists trashed images, where you can put them back or delete them for good. Images left there are deleted after 30 days.
- Wallpaper folders: choose which folders Fandeck reads from. It starts with `~/Pictures/Wallpapers`. Subfolders are included, and images you add or delete in Finder show up right away. An image applied from anywhere else is copied into the primary folder, the first one in the list, so it stays available.
- Collage: combine up to 9 images in a grid, feature, column or row layout. You can adjust the spacing, corner radius and background color. Collages are saved at your screen's full resolution.
- Schedule: change the wallpaper by day and time, for example a light image on weekday mornings and a dark one every evening. A rule stays in effect until the next rule fires. If the Mac was asleep when a rule was due, it runs on wake.
- Timed shuffle: pick a random image every 15 minutes, every hour or up to once a day. It can stick to your favorites. It skips the images shown recently, and choosing a wallpaper yourself restarts the countdown.
- Built-in palette: the colors come from the image and are adjusted until they read well as terminal text. If you prefer [pywal16](https://github.com/eylles/pywal16), switch to it on the Setup page. Fandeck keeps using pywal16 if it was already installed.
- Palette style: dark, light, or auto, which uses light colors for bright wallpapers. kitty, Ghostty and the app window follow it.
- System Settings sync: if you change the wallpaper in System Settings, Fandeck updates the colors to match.
- Keyboard shortcuts: ⌃⌥⌘N shuffles and ⌃⌥⌘P goes back, from any app. You can change or turn them off on the Setup page.
- Menu bar: shuffle, go back to the previous wallpaper, regenerate colors or turn the timed shuffle and the schedule on and off. Closing the window leaves Fandeck running in the menu bar.
- Setup page: connects kitty and Ghostty, controls open at login, and installs what pywal16 needs if you choose it.

## Screenshots

![Collage page](docs/screenshots/collage.png)

![Schedule page](docs/screenshots/schedule.png)

![Setup page](docs/screenshots/setup.png)

## Requirements

- macOS 14 or later, on Apple silicon or Intel
- Xcode Command Line Tools to build the app
- Only for pywal16 colors: Homebrew, ImageMagick and pywal16. The Setup page can install the last two for you.

## Install

### Download

Get `Fandeck-<version>.zip` from the [latest release](https://github.com/MrShiroLu/fandeck/releases/latest), unzip it and open Fandeck.

Fandeck is not notarized by Apple, so macOS blocks the first launch. Open System Settings › Privacy & Security and click Open Anyway next to the message about Fandeck. You can also clear the download flag in Terminal instead:

```sh
xattr -dr com.apple.quarantine ~/Downloads/Fandeck.app
```

### Build from source

```sh
git clone https://github.com/MrShiroLu/fandeck.git
cd fandeck
./build.sh
open build/Fandeck.app
```

`./build.sh --install` builds the app and copies it straight to `/Applications`. `./build.sh --zip` packs it for a release.

### First launch

Fandeck moves itself to `/Applications`, opens again from there and turns on open at login so the schedule and System Settings sync keep working after a restart. You can turn open at login off on the Setup page and it will stay off. Go through the rest of the Setup page once.

### Script only

You can also use the script on its own, without the app. It always uses pywal16:

```sh
brew install imagemagick pipx
pipx install pywal16
python3 fandeck.py --set ~/Pictures/some-wallpaper.jpg
```

Without `--set` the script only updates the colors. Without a path it uses the current wallpaper. `--theme light` or `--theme auto` picks the palette style, and `--help` lists every option.

## Terminals

The Connect buttons on the Setup page add one line to the terminal's config and keep a backup of the old file next to it.

For kitty the line goes at the top of `~/.config/kitty/kitty.conf`, so settings further down, such as `background_opacity`, still take effect:

```conf
include ~/.cache/wal/colors-kitty.conf
```

For Ghostty the line goes at the end of the config file Ghostty already uses, or `~/.config/ghostty/config` if there is none. Ghostty loads it after the rest of the file, so the wallpaper colors replace any colors or theme you set there:

```conf
config-file = ?~/.cache/wal/ghostty.conf
```

After a new palette, Fandeck sends kitty a `SIGUSR1` signal and Ghostty a `SIGUSR2` signal, and open windows reload their colors.

## How it works

| File | Role |
| --- | --- |
| `fandeck.py` | The standalone script; the app doesn't use it. Runs `wal` on the image, in light mode when asked or when the image is bright, reloads kitty and Ghostty, picks the most vivid palette color, maps it to the nearest `AppleAccentColor`, sets a matching `AppleHighlightColor` and notifies running apps of the change. With `--set` it also sets the wallpaper on every Space. |
| `app/` | The SwiftUI app. `Engine.swift` does what the script does, `PaletteBuilder.swift` picks the built-in palette. The app watches the wallpaper store to catch changes made in System Settings and watches your wallpaper folders for new images. |
| `tools/make-icon.swift` | Draws the app icon with CoreGraphics. `tools/make-icon.sh` turns the drawing into `AppIcon.icns`. |
| `tests/` | Logic tests for the schedule, shuffle and history, shortcuts, favorites and search, displays, the built-in palette, the wallpaper store, terminal config edits, palette style, trash, collage layouts, thumbnails, folder scanning, file watching, installing and `fandeck.py`. Run them with `./build.sh test`. |

`NSWorkspace.setDesktopImageURL` only changes the wallpaper of the current Space. To cover every Space, Fandeck writes the same entry that the "Show on all Spaces" option in System Settings writes, in `~/Library/Application Support/com.apple.wallpaper/Store/Index.plist`. It then restarts `WallpaperAgent` to load the change.

## Limitations

- macOS has eight accent colors: graphite and seven hues. Fandeck picks the closest one, so the accent will not match the wallpaper exactly. Mostly gray wallpapers end up graphite.
- Other apps can't be recolored from outside. Apps that support pywal, such as VS Code or Firefox with pywalfox, can read the palette from `~/.cache/wal`. The built-in palette writes `colors`, `colors.json`, `colors.sh`, `colors.css` and the kitty and Ghostty files there; pywal16 writes files for more apps.
- Applying a wallpaper from Fandeck replaces separate per-Space wallpapers with one image. An image for a single extra display is set on the active Space, and on the others when you switch to them.
- On a MacBook with a notch the menu bar icon can end up hidden behind it. Opening Fandeck from Spotlight or the Applications folder brings the window back.
- The app is ad-hoc signed, so macOS asks for folder access again after every new build.

## Uninstall

Turn off open at login on the Setup page, quit Fandeck from the menu bar, then run:

```sh
rm -rf /Applications/Fandeck.app ~/Library/Application\ Support/Fandeck
defaults delete com.vyke.fandeck
```

To undo the terminal changes, delete the two Fandeck lines from `kitty.conf` or the Ghostty config, or restore the `.fandeck-backup` file next to it. The accent color stays as it was last set. You can pick another one in System Settings › Appearance.

## License

MIT. See [LICENSE](LICENSE).

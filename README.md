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
- Wallpaper folders: choose which folders Fandeck reads from. It starts with `~/Pictures/Wallpapers`. Subfolders are included, exact copies of an image are shown once, and images you add or delete in Finder show up right away. An image applied from anywhere else is copied into the primary folder, the first one in the list, so it stays available.
- Collage: combine up to 9 images in a grid, feature, column or row layout. You can adjust the spacing, corner radius and background color. Collages are saved at your screen's full resolution.
- Schedule: change the wallpaper by day and time, for example a light image on weekday mornings and a dark one every evening. A rule stays in effect until the next rule fires. If the Mac was asleep when a rule was due, it runs on wake.
- Light and dark mode: give each mode its own wallpaper on the Schedule page, and Fandeck switches when macOS does. It holds until the shuffle, a schedule rule or you change it.
- Timed shuffle: pick a random image every 15 minutes, every hour or up to once a day. It can stick to your favorites. It skips the images shown recently, and choosing a wallpaper yourself restarts the countdown.
- Palette: the colors come from the image and are adjusted until they read well as terminal text. There is nothing else to install.
- Palette preview: point at an image in the gallery to see the colors it would give before you apply it. The dot marks the accent color.
- Accent color: Fandeck uses the most vivid color of the palette for the macOS accent. Click another one under the palette to use that instead. The text cursor in kitty and Ghostty has the accent color too. The choice is remembered for each image, and Auto undoes it.
- Palette style: dark, light, system, which follows the light and dark mode of macOS, or auto, which uses light colors for bright wallpapers. kitty, Ghostty and the app window follow it.
- System Settings sync: if you change the wallpaper in System Settings, Fandeck updates the colors to match.
- Keyboard shortcuts: ⌃⌥⌘N shuffles and ⌃⌥⌘P goes back, from any app. You can change them, turn them off or reset them on the Setup page.
- Menu bar: shuffle, go back to the previous wallpaper, regenerate colors or turn the timed shuffle and the schedule on and off. Closing the window leaves Fandeck running in the menu bar.
- Updates: Fandeck asks GitHub once a day whether there is a newer version and shows a link to it in the window and the menu bar. It never installs anything by itself, and you can turn the check off on the Setup page.
- Setup page: connects kitty, Ghostty, btop, Neovim, VS Code and lazygit and controls open at login.
- Shortcuts: actions to set a wallpaper, shuffle, go back and choose the palette style, for the Shortcuts app and Spotlight.
- Templates: switches for tmux, fzf and bat, and your own templates for any other app that reads a text file.

## Screenshots

![Collage page](docs/screenshots/collage.png)

![Schedule page](docs/screenshots/schedule.png)

![Setup page](docs/screenshots/setup.png)

## Requirements

- macOS 14 or later, on Apple silicon or Intel
- Xcode Command Line Tools to build the app. The Shortcuts actions are only included when Xcode itself is installed and selected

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

## Terminals

The Connect buttons on the Setup page add one line to the terminal's config and keep a backup of the old file next to it. Disconnect removes the line again.

For kitty the line goes at the top of `~/.config/kitty/kitty.conf`, so settings further down, such as `background_opacity`, still take effect:

```conf
include ~/.cache/wal/colors-kitty.conf
```

For Ghostty the line goes at the end of the config file Ghostty already uses, or `~/.config/ghostty/config` if there is none. Ghostty loads it after the rest of the file, so the wallpaper colors replace any colors or theme you set there:

```conf
config-file = ?~/.cache/wal/ghostty.conf
```

After a new palette, Fandeck sends kitty a `SIGUSR1` signal and Ghostty a `SIGUSR2` signal, and open windows reload their colors.

## btop and Neovim

These have Connect and Disconnect buttons on the Setup page too, and also keep a backup of the config.

For btop, Fandeck links a `fandeck` theme into `~/.config/btop/themes` and selects it in `btop.conf`. Disconnect selects the theme you had before. An open btop changes its colors right away, from version 1.3.1 on.

For Neovim, Fandeck links a `fandeck` color scheme into `~/.local/share/nvim/site/colors` and adds one line to the end of `init.lua`, or `init.vim` if you use that:

```lua
pcall(vim.cmd.colorscheme, "fandeck")
```

Open Neovim windows load each new palette by themselves. If you switch to another color scheme, Fandeck leaves that window alone.

## VS Code and lazygit

These connect on the Setup page as well, with a backup of the config.

For VS Code, Fandeck installs a small theme extension with a dark and a light theme and selects the one that fits the palette in `settings.json`. Open windows change their colors right away. Disconnect selects the theme you had before and uninstalls the extension. If `window.autoDetectColorScheme` is on, VS Code ignores the selected theme.

For lazygit, Fandeck adds one `theme` line under `gui` in `config.yml` and rewrites it with each palette. An open lazygit loads it when its window gets the focus. If your config already has a theme, Fandeck leaves it alone.

## Shortcuts

The Shortcuts app lists these actions under Fandeck:

| Action | What it does |
| --- | --- |
| Set Wallpaper and Colors | Sets an image, for example one from an earlier step, and matches the colors to it |
| Shuffle Wallpaper | Sets a random image, from all of them or only your favorites |
| Previous Wallpaper | Goes back to the one before |
| Set Palette Style | Auto, system, dark or light |

Each one waits until Fandeck is done and stops the shortcut if something goes wrong. The first three return the name of the image. From macOS 26 on, an automation in the Shortcuts app can run them, for example when a Focus turns on. The actions are defined in `app/Intents.swift`.

## tmux, fzf and bat

The Templates part of the Setup page has a switch for each of these that is installed. Turning one on adds its template and makes the app load the result, and turning it off undoes both. Configs get a backup first.

- tmux: a `source-file` line at the end of the tmux config. A running tmux changes right away. After you turn it off, restart tmux to get your own colors back.
- fzf: a small `fzf` function for fish, in `~/.config/fish/conf.d/fandeck-fzf.fish`, or a line at the end of `.zshrc` or the bash config. It takes effect in new shells.
- bat: a `fandeck` theme and a line that selects it in `~/.config/bat/config`. If bat complains about its cache after an update, run `bat cache --build`.

You can edit the templates in `~/.config/fandeck/templates`. Turning off an edited one moves it to the `Off` folder there, and turning it on brings it back.

## Your own templates

For other apps, put a template in `~/.config/fandeck/templates`. Open Folder on the Setup page creates the folder with an example. Fandeck fills in the placeholders with every new palette, and Apply does it right away.

This one writes a style sheet:

```css
/* fandeck: ~/site/colors.css */
:root { --background: {{background}}; --accent: rgb({{accent.rgb}}); }
```

The first line says where the result goes, in a comment of the file's own format. Without it, the file goes to `~/.cache/wal` under the template's name, which suits JSON and other formats without comments.

| Placeholder | Value |
| --- | --- |
| `{{background}}`, `{{foreground}}` | The main colors, as `#RRGGBB` |
| `{{color0}}` to `{{color15}}` | The 16 terminal colors |
| `{{accent}}`, `{{cursor}}` | The accent color of the palette |
| `{{selection}}`, `{{border}}` | Shades between background and foreground |
| `{{color4.hex}}` | The color without `#` |
| `{{color4.rgb}}` | The color as `r, g, b` |
| `{{mode}}` | `dark` or `light` |
| `{{wallpaper}}` | The path of the image |

The app still has to load the file, and some only read it when they start. Each template has a switch on the Setup page. If the file already exists, Fandeck keeps a backup the first time. A template can replace any file in your home folder, so read templates from other people before you use them.

## How it works

| File | Role |
| --- | --- |
| `app/` | The SwiftUI app. `Engine.swift` sets the wallpaper on every Space, reloads kitty and Ghostty, maps the accent color of the palette to the nearest `AppleAccentColor`, sets a matching `AppleHighlightColor` and notifies running apps of the change. `PaletteBuilder.swift` picks the palette. The app also watches the wallpaper store to catch changes made in System Settings and your wallpaper folders for new images. |
| `tools/make-icon.swift` | Draws the app icon with CoreGraphics. `tools/make-icon.sh` turns the drawing inturns the drawing into `AppIcon.icns`. `tools/intent-protocols.json` tells the compiler which types describe the Shortcuts actions. |. |
| `tests/` | Logic tests for the schedule, shuffle and history, shortcuts, favorites and search, displays, the update check, the palette preview, the accent choice, light and dark mode, btop, Neovim, VS Code and lazygit, duplicate images, templates, the Shortcuts actions, the palette, the wallpaper store, terminal config edits, palette style, trash, collage layouts, thumbnails, folder scanning, file watching and installing. Run them with `./build.sh test`. |

`NSWorkspace.setDesktopImageURL` only changes the wallpaper of the current Space. To cover every Space, Fandeck writes the same entry that the "Show on all Spaces" option in System Settings writes, in `~/Library/Application Support/com.apple.wallpaper/Store/Index.plist`. It then restarts `WallpaperAgent` to load the change.

## Limitations

- macOS has eight accent colors: graphite and seven hues. Fandeck picks the closest one, so the accent will not match the wallpaper exactly. Mostly gray wallpapers end up graphite.
- Other apps can't be recolored from outside. Fandeck writes `colors`, `colors.json`, `colors.sh`, `colors.css` and the kitty, Ghostty, btop and Neovim files to `~/.cache/wal`, in the format of [pywal](https://github.com/eylles/pywal16), so apps that read those files, such as Firefox with pywalfox, can use the palette.
- Applying a wallpaper from Fandeck replaces separate per-Space wallpapers with one image. An image for a single extra display is set on the active Space, and on the others when you switch to them.
- On a MacBook with a notch the menu bar icon can end up hidden behind it. Opening Fandeck from Spotlight or the Applications folder brings the window back.
- The app is ad-hoc signed, so macOS asks for folder access again after every new build.

## Uninstall

Click Disconnect next to your apps and turn off open at login on the Setup page, quit Fandeck from the menu bar, then run:

```sh
rm -rf /Applications/Fandeck.app ~/Library/Application\ Support/Fandeck
defaults delete com.vyke.fandeck
```

If you already removed the app, delete the two Fandeck lines from `kitty.conf` or the Ghostty config by hand, set another `color_theme` in `btop.conf`, delete the Fandeck lines from the Neovim and lazygit configs, and uninstall the Fandeck extension in VS Code. The accent color stays as it was last set. You can pick another one in System Settings › Appearance.

## License

MIT. See [LICENSE](LICENSE).

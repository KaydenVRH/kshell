# kshell

![kshell on the Eclipse theme: the theme picker, then a workspace switch over the live wallpaper](docs/media/hero.gif)

A scriptable, moldable desktop shell for macOS — the closest thing to
[Quickshell](https://quickshell.org) that macOS allows. A bar, a frame around
the screen, launchers, menus, a music player, a notification centre and
animated workspaces, described in one TOML file and driven by scripts. Written
in Swift (AppKit + SwiftUI), scriptable with JavaScript.

It sits on top of [AeroSpace](https://github.com/nikitabobko/AeroSpace), the
tiling window manager, and gives it what macOS doesn't: workspaces that slide
instead of jumping, windows that fly to another workspace, and a desktop that
can stay live under all of it.

- **A bar per display** with built-in widgets (workspaces, clock, CPU, memory,
  battery, volume, Wi-Fi, Bluetooth, now playing) and your own in JavaScript or
  shell. It follows the notch, hides on its own if you want, and gets out of
  the way of full-screen windows.
- **A frame** around the screen that the bar and every menu are cut from, so
  it all reads as one piece of glass.
- **Menus** for apps (with a calculator), scripts, the clipboard history,
  power, a calendar, a dashboard, Bluetooth, wallpapers, themes, music,
  notifications, and a running conversation with Claude Code.
- **Twelve themes** that each restyle everything — how menus open and close,
  their shapes, the frame, the bar, the pointer trail — and dress kitty,
  neovim, tmux, Claude Code, window borders and the wallpaper to match.
- **Animated workspaces.** `alt-1…9` slide one workspace out and the next in;
  `alt-shift-1…9` send a window off and let the others grow into the room.
- **Its own music player** with YouTube Music search, downloads, a library,
  a queue, playlists and a visualiser.
- **A notification centre** that mirrors macOS's and takes `kshell notify` from
  scripts and coding agents.
- **Scriptable from anywhere:** `kshell trigger <event>` drives any of it, from
  AeroSpace keybindings, shell scripts or another program.

## Install

```sh
brew install kaydenvrh/tap/kshell
kshell setup
```

`kshell setup` writes a starter config to `~/.config/kshell/config.toml`,
puts the themes' files in place for kitty, neovim and Claude Code, makes the
certificate that keeps kshell's permissions across upgrades, starts
kshell at login, asks for Screen Recording and Accessibility, and prints the
lines AeroSpace needs. Run `kshell doctor` any time to check everything kshell
depends on.

You'll also want AeroSpace, and for the live wallpapers the themes are built
around, [lwp](https://github.com/KaydenVRH/lwp):

```sh
brew install --cask nikitabobko/tap/aerospace
brew install kaydenvrh/tap/lwp
```

Needs macOS 14 (Sonoma) or later, on Apple silicon or Intel. The bar's icons
use a Nerd Font: `brew install --cask font-hack-nerd-font`.

If Homebrew says the tap isn't trusted: `brew trust --formula kaydenvrh/tap/kshell`.

## First steps

1. **Hook up AeroSpace.** `kshell setup aerospace` prints the lines to add to
   `~/.aerospace.toml`: the workspace event that keeps the bar in step, and the
   `alt-<n>` / `alt-shift-<n>` bindings that make switches and moves animate.
   [Workspaces](docs/workspaces.md) has the rest of the bindings worth having.
2. **Pick a wallpaper.** kshell's theme is Chameleon, built from the wallpaper:
   pick one with `kshell trigger wallpaper_launcher_toggle` (alt-w) and
   everything re-colours to match. Or put on a flagship from the theme deck
   (alt-t): **Arcane**, **Eclipse**, **Astral** or **Neon**, whole looks with live wallpapers and
   menus that open their own way. See [Themes](docs/themes.md).
3. **Make the bar yours.** Edit `~/.config/kshell/config.toml`; kshell reloads
   it the moment you save. [Configuration](docs/configuration.md) covers every
   section.

## Documentation

| | |
|---|---|
| [Configuration](docs/configuration.md) | The config file, section by section: the bar, widgets, colours, the frame, every menu's settings |
| [Menus and features](docs/features.md) | What each menu does and how to drive it: launchers, clipboard, calendar, dashboard, Claude, music, notifications… |
| [Themes](docs/themes.md) | Chameleon (kshell's theme, made from the wallpaper), the flagships Arcane, Eclipse, Astral and Neon, the archived themes, and writing your own |
| [Workspaces](docs/workspaces.md) | AeroSpace, animated switches and moves, live wallpapers behind them |
| [Scripting](docs/scripting.md) | The `kshell` command, every event, JavaScript and shell widgets, notifications from scripts and agents |
| [How it fits together](docs/ecosystem.md) | kshell with AeroSpace, lwp, yt-tui and the dotfiles |
| [Troubleshooting](docs/troubleshooting.md) | `kshell doctor`, permissions, logs, and what to do when something's off |
| [Internals](docs/internals.md) | How it's built: motion, glass, windows, the transition pipeline |
| [Development](docs/development.md) | Building from source, tests, signing, releasing |

## The whole setup

kshell is one part of a macOS rice: AeroSpace for tiling, lwp for live
wallpapers, [yt-tui](https://github.com/KaydenVRH/yt-tui) for YouTube in the
terminal, kitty, neovim and tmux themed to match. The
[dotfiles](https://github.com/KaydenVRH/MacOS-rice) install all of it with
one command.

## License

Unlicense — public domain.

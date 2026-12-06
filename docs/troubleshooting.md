# Troubleshooting

## Start with `kshell doctor`

```
$ kshell doctor
kshell
  ✓ kshell 0.1.0           running
  ✓ config                 ~/.config/kshell/config.toml
  ✓ resources              …/kshell.app/Contents/Resources

permissions
  ✓ Screen Recording       animated workspace switches
  ✗ Accessibility          pasting from the clipboard history — `kshell setup` asks for it
  ✓ Calendar               today's events on the dashboard
  ✓ signature              kshell local signing: permissions survive upgrades

AeroSpace
  ✓ AeroSpace              running
  ✓ workspace events       the bar's workspaces follow focus at once
  ✓ workspace keys         alt-<n> switches animate
  ✓ move keys              alt-shift-<n> moves animate

optional
  ✓ lwp                    live shader wallpapers, and live wallpapers behind workspace switches
  – termusic               not installed: the media centre's termusic controls
  …
```

It checks the config parses, kshell's permissions and signature (asking the
running kshell, since macOS answers for whoever asks), AeroSpace and the lines
kshell needs in its config, the optional tools and the font — and says what to
do about each `✗`. `–` marks something optional that's missing.

## Logs

| | |
|---|---|
| Installed with Homebrew | `$(brew --prefix)/var/log/kshell.log` |
| Started some other way | wherever its output goes; the dotfiles' launch agent uses `~/Library/Logs/kshell/kshell.log` |
| Scripts kshell runs | `~/Library/Logs/kshell/scripts.log` |

`kshell trigger diagnose` writes what decides whether kshell is on screen — its
displays, windows and full-screen state — into the log.

## kshell isn't running

```sh
brew services start kshell     # or restart
```

`kshell` exits straight away with "already running" if another copy has the
socket; `pgrep -l kshell` finds it. If it starts and exits, the log says why.
After an upgrade, `brew services restart kshell` starts the new version.

## Permissions

kshell asks for three, each for something specific:

| | Needed for |
|---|---|
| **Screen Recording** | Animated workspace switches and moves. |
| **Accessibility** | Pasting from the clipboard history into the app you were in. |
| **Calendar** | Events in the calendar and the dashboard. |

`kshell setup` asks for whatever is missing; you can also allow kshell in System
Settings → Privacy & Security. **Screen Recording takes effect after kshell
restarts.**

If permissions vanish after an upgrade, kshell isn't signed with this Mac's
certificate: `kshell doctor` shows the signature as `adhoc`. Run
`kshell setup signature`, restart kshell, and allow it once more; from then on
upgrades keep them. (macOS may ask whether `codesign` may use the certificate —
choose Always Allow.)

## Workspace switches don't animate

- **No Screen Recording permission**, or kshell hasn't restarted since you gave
  it.
- **The keys don't call kshell.** `kshell doctor` checks the AeroSpace lines;
  `kshell setup aerospace` prints them.
- kshell's animations are off (the `animations` widget reads "still"; `kshell
  trigger animations_on`), or **Reduce motion** is on (System Settings →
  Accessibility → Display).
- **The workspace was already showing** on another display — switching only
  moves focus there.
- `[workspaces] transition = "none"`.

## The wallpaper isn't live, or keeps stopping

`lwp status` says what's running. Every time a wallpaper is stopped, lwp writes
what stopped it to `/tmp/lwp/exits.log`, with the process's command line.
Putting on a theme without a shader stops the wallpaper on purpose.

## The bar overlaps windows

macOS gives a bar no way to reserve space; the window manager has to leave it.
In AeroSpace, set `gaps.outer.top` to the bar's height, plus the frame's
thickness (`inset + thickness`) if the frame is on.

## A theme doesn't change kitty or neovim

- **kitty:** kshell changes the `include` line in `kitty.conf` — the first one
  after `# BEGIN_KITTY_THEME` if that marker is there, otherwise the first in the
  file — and adds one at the top if there's none.
- **neovim:** kshell changes the line `vim.cmd.colorscheme("…")` in `init.lua`.
- The theme's files must exist: `~/.config/kitty/<theme>.conf`,
  `~/.config/nvim/colors/<theme>.lua`. `kshell setup themes` puts the
  flagships' in place. See [Themes](themes.md#the-matching-files).

## Notifications from macOS don't show up

kshell reads macOS's notification database read-only. If the centre only ever
shows kshell's own notifications, it may need **Full Disk Access**: allow it in System
Settings → Privacy & Security, then restart it. `[notifications] mirror_macos =
false` turns the mirror off.

## Starting over

```sh
mv ~/.config/kshell/config.toml ~/config.toml.old
kshell setup        # writes a fresh starter config
```

## Uninstalling

```sh
brew services stop kshell
brew uninstall kshell
rm -rf ~/.config/kshell ~/Library/Caches/kshell ~/Library/Logs/kshell ~/.local/state/kshell
```

The signing certificate is in your login keychain as "kshell local signing";
delete it in Keychain Access if you like. Remove kshell's lines from
`~/.aerospace.toml`.

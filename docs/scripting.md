# Scripting

Everything kshell does can be driven from outside it: from AeroSpace bindings,
shell scripts, other programs, or coding agents.

## The `kshell` command

```sh
kshell                             # run the shell (Homebrew: brew services start kshell)
kshell setup [step]                # first-run setup, or one step: themes | signature | aerospace
kshell doctor                      # check everything kshell depends on

kshell trigger <event> [payload]   # send the running shell an event
kshell reload                      # reload the config
kshell theme [name]                # list the themes, or put one on
kshell workspace <name>            # switch AeroSpace workspace, animated
                                   #   (or next | prev | back-and-forth)
kshell move <workspace>            # send the focused window there, animated
kshell notify <title> [body]       # post a notification (options below)
kshell notifications               # open the notification centre

kshell --diagnose                  # displays, notch, audio, battery, launcher folders
kshell --render <file.png> [h]     # draw the bar to an image, to check a layout
kshell --render-menu kit <file.png> --theme Neon   # draw a menu without opening it (dashboard, calendar, power…)
kshell --version | --help
```

`trigger`, `workspace`, `move` and `notify` talk to the running shell over a
socket at `~/Library/Application Support/kshell/kshell.sock`, and return at
once. With no shell running, `workspace` and `move` run AeroSpace's own command
instead; the others say so and exit with status 1.

## Events

`kshell trigger <event> [payload]`. Every menu has `_toggle`, `_open` and
`_close`.

| Menus | |
|---|---|
| `app_launcher_*` | Apps and the calculator |
| `script_launcher_*` | Your scripts |
| `clipboard_*`, `clipboard_clear` | Clipboard history |
| `power_menu_*` | Lock, sleep, restart… |
| `calendar_*` | The calendar |
| `dashboard_*` | The dashboard |
| `claude_*` | The Claude conversation |
| `bluetooth_menu_*` | Bluetooth devices |
| `wallpaper_launcher_*` | Wallpapers |
| `theme_launcher_*` | Themes |
| `music_launcher_*` | The music player |
| `media_center_*` | The media island |
| `panel_*` + a name | A panel of your own (below) |
| `notification_center_*`, `notification_clear` | Notifications |

| Doing things | Payload | |
|---|---|---|
| `theme_apply` | a theme's name | Put a theme on, as the picker would |
| `workspace` | a workspace, `next`, `prev`, `back-and-forth` | What `kshell workspace` sends |
| `workspace_move` | a workspace | What `kshell move` sends |
| `notify` | JSON: `{"title", "body", "app", "bundle", "action", "tone"}` | What `kshell notify` sends |
| `music_play_pause`, `music_next`, `music_previous`, `music_play_library` | | kshell's own player |
| `media_play_pause`, `media_next`, `media_previous` | | Whatever is playing |
| `bluetooth_toggle` | a device's name or address | Connect or disconnect it |
| `bluetooth_power` | `on`, `off`, `toggle` | The Bluetooth radio |
| `keep_awake_toggle` | | Stop the Mac sleeping, or let it again |
| `clip` | seconds (optional) | Save a clip of the last stretch of the screen (what `kshell clip` sends) |
| `clips_on`, `clips_off`, `clips_toggle` | | Resume or pause clips (what `kshell clips on/off/toggle` sends) |
| `animations_toggle` | | Everything kshell animates, off or back on (also `animations_on`, `animations_off`) |
| `bar_hide`, `bar_show`, `bar_toggle` | | The bars |
| `border_hide`, `border_show`, `border_toggle` | | The frame |
| `visualiser_hide`, `visualiser_show`, `visualiser_toggle` | | The visualiser |
| `widget_hide`, `widget_show`, `widget_toggle` | a widget's `name` | A bar widget |
| `config_reload` | | Reload the config (what `kshell reload` sends) |
| `hud_boot`, `arcane_cast`, `astral_weave`, `neon_boot` | | Replay Stark's, Arcane's, Astral's or Neon's switch-in |
| `aerospace_workspace_change` | `FOCUSED_WORKSPACE=<name>` | What AeroSpace's hook sends |
| `request_permissions` | | Ask macOS for the permissions kshell still lacks |
| `diagnose` | | Write the shell's state to its log |

Any other name is passed on to JavaScript widgets that listen for it (see
`events` below), so scripts can define their own.

## JavaScript widgets

A widget with `type = "js"` shows whatever a script returns:

```toml
[[bar.right]]
type     = "js"
file     = "~/.config/kshell/widgets/git_branch.js"  # or: source = "…"
interval = 1                  # how often render() is called, in seconds
events   = "media_changed"    # optional: events passed to onEvent(name, payload)
```

```js
var branch = "";
exec("cd ~/Projects/app && git rev-parse --abbrev-ref HEAD", 5, function (out) {
  branch = out.trim();
});

function render() {
  return { icon: "", label: branch || "—", iconColor: "$accent", labelColor: "$highlight" };
}
```

**What a script can call:**

| | |
|---|---|
| `exec(cmd, interval, callback)` | Run a shell command every `interval` seconds and hand its output to `callback`. |
| `execOnce(cmd, callback)` | Run it once. |
| `shell(cmd)` | Run it now and return its output (keep it quick). |
| `post(event, payload)` | Send kshell an event, as `kshell trigger` would. |
| `battery()` | `{ percent, charging, present }` |
| `ram()` | Memory in use, 0–100. |
| `volume()` | `{ percent, muted }` |
| `date(pattern)` | The time, formatted like the `clock` widget. |
| `log(message)` | Write to kshell's log. |

**What `render()` may return:** `icon`, `label`, `iconColor`, `labelColor`
(colours or theme tokens), `action` (a shell command to run on click),
`actionEvent` (an event to send on click), `padding`, `flexible` (take up spare
room).

An `onEvent(name, payload)` function gets the events listed in `events`. Scripts
reload when their file changes. kshell ships `scripts/widgets/git_branch.js` as a
starting point.

## Shell widgets

A widget with `type = "script"` runs a command and shows its output:

```toml
[[bar.right]]
type      = "script"
command   = "~/.config/kshell/widgets/weather.sh"
interval  = 600
separator = "|"            # optional: print "icon|label" to set both
action    = "open -a Weather"
```

Commands run with a timeout, so a script that hangs can't wedge the bar.

## Notifications

```sh
kshell notify "Download finished" "song.m4a" --app=Music --bundle=com.apple.Music
kshell notify "Build failed" "3 errors" --tone=error --action="open -a Terminal"
```

- `--tone`: `info` (the default), `success`, `warning` or `error` — the card's
  colour.
- `--app`: the name shown on the card. `--bundle`: an app's bundle id, to borrow
  its icon.
- `--action`: a shell command to run when the notification is chosen.

The same as an event: `kshell trigger notify '{"title":"Hi","body":"…"}'`.

**Coding agents.** A hook can tell you when an agent is done. In Claude Code's
settings:

```json
"hooks": {
  "Stop": [{ "hooks": [{ "type": "command",
    "command": "kshell notify \"Claude\" \"Finished this turn.\" --tone=success --app=Claude" }] }]
}
```

For more, see [`agent-notify.sh`](https://github.com/KaydenVRH/MacOS-rice/blob/main/scripts/agent-notify.sh)
in kshell's author's dotfiles: it wraps `kshell notify`, stays quiet for short
turns and while you're looking at the terminal, speaks up when an agent needs
you, and falls back to a macOS notification when kshell isn't running.

## Panels of your own

A folder in `~/.local/share/kshell/panels` is a panel, named after the folder,
opened with `kshell trigger panel_toggle <name>` (or `panel_open`,
`panel_close`). It is a web page in kshell's panel glass:

```
~/.local/share/kshell/panels/hello/
  index.html     the page; its scripts, styles and images load from the folder
  panel.toml     optional
```

```toml
width  = 1100     # points, at most 90% of the screen
height = 720
feed   = "~/bin/my-feed --every 1"   # optional, runs while the panel is open
```

The page is transparent over the glass, and finds `window.kshell` before its own
scripts run:

| | |
|---|---|
| `kshell.theme` | The theme's colours as CSS strings (`accent`, `highlight`, `foreground`, `dim`, `mid`, `background`), its `name`, and the bar's `font`. |
| `kshell.close()` | Close the panel. Esc does too, unless the page calls `preventDefault()` on it. |
| `kshell.trigger(event, payload)` | Send kshell an event, as `kshell trigger` would. |

Each line the feed prints that is JSON arrives as a `kshell:feed` event:

```js
window.addEventListener("kshell:feed", (e) => draw(e.detail));
```

The feed starts when the panel opens, in the panel's folder, and stops when it
closes: its stdin closes and it is sent SIGTERM. It starts with launchd's PATH,
so name programs by their full path. The folder is outside `~/.config/kshell`
on purpose, so a private panel stays out of a public dotfiles repo.

## Asking the shell

The socket answers questions as well as taking events: a line starting with `?`
gets a reply on the same connection. `kshell doctor` uses `?doctor` to ask the
running shell about its own permissions — macOS answers a permission check for
whoever asks, so a terminal asking for itself would get the terminal's answers.

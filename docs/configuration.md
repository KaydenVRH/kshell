# Configuration

Everything lives in `~/.config/kshell/config.toml` (`$XDG_CONFIG_HOME/kshell`
if you set it). kshell watches the file and reloads the moment you save; a file
that doesn't parse leaves the last good config running and logs why to
`~/Library/Logs/kshell/kshell.log`. `kshell doctor` says whether it parses.

The first run copies the example config kshell ships into place. It is the best
reference there is — every section, commented — and `kshell setup` writes it
again if you delete yours.

## Paths

Any path may be absolute, start with `~`, or be **relative**. A relative path
is your own file in `~/.config/kshell` if it's there, and otherwise what kshell
ships with itself: the example config, its scripts and the themes' wallpapers.
So `wallpaper = "wallpapers/eclipse.png"` finds the Eclipse wallpaper kshell
comes with, and putting your own `~/.config/kshell/wallpapers/eclipse.png`
overrides it.

## Colours and icons

Colours are `#RRGGBB`, `#RRGGBBAA` (alpha last) or `0xAARRGGBB` (alpha first).

Any colour may instead be a **theme token** — `$accent`, `$highlight`,
`$foreground`, `$dim`, `$mid`, `$background` — taken from `[theme]`. Write your
widgets with tokens and switching theme re-colours all of them, because a theme
switch only rewrites `[theme]`.

Icons are a literal glyph (`icon = ""`) or its codepoint (`icon_hex = "f8ff"`),
which is easier than pasting Private Use characters. The bar's icons come from a
Nerd Font.

## `[bar]`

```toml
[bar]
height         = 34
edge           = "top"            # top | bottom
margin_x       = 0                # gap to the screen's sides
margin_y       = 0                # gap to its edge
corner_radius  = 0
style          = "strip"          # strip | plate | float | split | pills | notch | bare | dock
menus          = "unfold"         # with the notch's style, menus unfold out of it | centered
volume_hud     = "kshell"         # kshell: the volume keys show kshell's level, not macOS's HUD | macos
brightness_hud = "kshell"         # kshell: the brightness keys show kshell's level, not macOS's HUD | macos
padding_x      = 10               # inside, at each end
background     = "$background"
blur           = true             # frosted glass behind the background colour
font           = "Hack Nerd Font"
font_size      = 14
icon_font      = "Hack Nerd Font" # defaults to font
icon_font_size = 16               # defaults to font_size
display        = "all"            # all | main — which displays get a bar
notch_width    = 180              # override the detected notch; 0 = no gap
autohide       = false            # slide off the edge until the pointer comes near
autohide_peek  = 2                # points left showing while hidden
autohide_zone  = 6                # how close to the edge brings it back
autohide_delay = 0.4              # seconds before it hides once the pointer leaves
```

`style` is how the bar is cut; the bar deck (`alt-shift-s`, or
`kshell trigger bar_style_toggle`) shows them all and tries each on as you
browse, and `kshell trigger bar_style pills` puts one on straight away:

| style   | what it is | the notch |
|---------|------------|-----------|
| `strip` | edge to edge across the top: the classic | runs behind it |
| `plate` | cut like the theme's panels (below) | runs behind it |
| `float` | a rounded bar with a shadow, floating clear of the edges | hangs below it |
| `split` | two halves of glass, one either side | clear of it |
| `pills` | every widget (or run of alike ones) its own capsule of glass | clear of it |
| `notch` | wings grown out of the notch, black as it is, only as long as their widgets | grows out of it |
| `bare`  | no glass: the widgets over a shade fading out from the edge | — |
| `dock`  | one rounded bar along the bottom, only as long as its widgets | nowhere near it |

`pills`, `notch` and `dock` are compact: the status widgets show only their
icon, and the label slides out under the pointer; the clock, the front app,
the workspaces and what's playing keep theirs. `float` and `dock` set their own
margins (and `dock` its own edge), so `margin_*`, `corner_radius` and `edge`
are for the others. The older `shape = "panel"` still means `plate` when there
is no `style`.

With the bar cut as the notch, `menus = "unfold"` (the default) has every
menu, the media centre and the notification cards unfold black out of the
notch, quickshell-style: the wings stretch to meet a menu, it folds down
empty and its contents drop in once it's open, and as it folds back up the
wings take the knock. `menus = "centered"` opens them in the middle of the
screen instead. With any other style the menus always open the usual way, in
the middle of the screen with the theme's own entrance.

`volume_hud = "kshell"` (the default) has kshell take the keyboard's volume
keys — the same steps as macOS, a quarter of one with ⌥⇧ — and show the level
itself — out of the notch in its style, a card under the bar otherwise — so macOS's
own volume HUD never appears. It needs kshell to have Accessibility
(`kshell setup` asks); until then, and with `"macos"`, the keys stay macOS's.

`brightness_hud = "kshell"` (the default) does the same for the brightness
keys: they dim the display under the mouse, in the same steps, and kshell
shows the level. That's the built-in display and Apple's own; a monitor that
only answers DDC keeps its keys with macOS, or with BetterDisplay and the like.

kshell keeps these keys against other apps that take them too — BetterDisplay
takes the brightness keys, and it and others set up their hold on the keys
again after sleep or a display change, which put them first in line and gave
the keys back to macOS's HUD. kshell checks every couple of seconds, and on
waking, that it's still first, and takes the keys back if not; no restart is
needed. kshell's log says when it has: `taking the volume and brightness keys
again (…)`.

`style = "plate"` cuts the bar in the theme's panel outline, as a plate set in
from the frame's sides: Arcane's scooped corners and breathing outline, Neon's
cut corners, and so on. Arcane and Eclipse dress it as they do their menus —
Eclipse with its moonlit hairline, the corona behind the bitten corner, a
constellation, beads of sunlight and shooting stars along it, and, with its
sky up, the sky's ring of sunlight sweeping across it as it rolls past. It hangs from the frame on curved fillets, or floats a
little clear of it for a theme whose menus float. It needs the frame on.

On a notched display the bar runs behind the notch while its left and right
widgets stay clear of it. `kshell --diagnose` prints what kshell detected for
each display.

macOS has no way for a bar to reserve space, so the window manager must leave
room: with AeroSpace, set `gaps.outer.top` to the bar's height (plus the
frame's thickness if the frame is on). A style kept from the bar deck (or
`bar_style`) does this for you: it rewrites the `outer.top` and `outer.bottom`
values in `~/.aerospace.toml` so windows tile a few points clear of the bar —
on the built-in display, whose notch row macOS already keeps windows out of,
and any other — and reloads AeroSpace. Nothing else in the file changes.

## `[theme]`

```toml
[theme]
name       = "Eclipse"     # written by the theme switcher
accent     = "#E9C46A"     # icons
highlight  = "#C8D3F5"     # labels
foreground = "#E6E9F5"
dim        = "#6A7193"     # muted text
mid        = "#FF9E5E"
background = "#070A18CC"   # the bar's glass; lower alpha, more see-through
effects    = "eclipse"     # optional: a flagship's look on a theme of another name
```

You rarely write this by hand: picking a theme rewrites this section. A theme
named after one of the thirteen flagships (Stark, Arcane, Neon, Eclipse, Astral, Abyss,
Forge, Frost, Phosphor, Sakura, Tempest, Obsidian, Solitude) gets that theme's whole look; `effects`
gives it to a theme with another name (a variant such as Arcane Bloodmoon gets
it written for it). See [Themes](themes.md).

## Widgets

Three rows, left to right: `[[bar.left]]`, `[[bar.center]]` and
`[[bar.right]]`. Each entry is one widget:

```toml
[[bar.left]]
type       = "workspaces"
hide_empty = true

[[bar.right]]
type   = "clock"
format = "EEE h:mm a"
```

| `type` | Fields | |
|---|---|---|
| `apple` | `icon_hex`, `icon_font` | The Apple logo. Clicking it opens the app launcher. |
| `workspaces` | `workspaces`, `focused_color`, `unfocused_color`, `hide_empty` | AeroSpace's workspaces; click one to switch, scroll to step through them. With no `workspaces = "1,2,3"` list they're read from AeroSpace. `hide_empty` (default on) shows only the focused workspace and those with windows. |
| `front_app` | | The frontmost app's name. |
| `clock` | `format`, `interval` | A [date format](https://www.unicode.org/reports/tr35/tr35-dates.html#Date_Field_Symbol_Table) such as `EEE h:mm a`. Clicking opens the calendar. |
| `cpu`, `ram` | `interval` | Percent in use. |
| `battery` | `interval` | Percent, and whether it's charging. |
| `volume` | `interval`, `action` | The output volume and mute; scroll over it to change the volume. |
| `wifi` | `interval` | Whether Wi-Fi is on (and its name, if macOS lets kshell see it). |
| `bluetooth` | `interval` | Whether Bluetooth is on. |
| `caffeine` | `icon_color`, `on_color` | Keep-awake: click to stop the Mac and display sleeping. |
| `clips` | `icon_color`, `on_color` | Lit while clips are recording; flashes "clip" when one is saved. Click to pause or resume. |
| `animations` | `icon_color`, `on_color` | Click to switch kshell's animations off (it reads "still") and on again. |
| `chevron` | `icon_hex` | A separator glyph. |
| `spacer` | | A flexible gap. |
| `text` | `icon`, `text` | Static text. |
| `script` | `command`, `interval`, `icon`, `separator`, `action` | Runs a shell command; its output is the label, or `icon<separator>label`. |
| `js` | `file` or `source`, `interval`, `events` | A widget written in JavaScript. See [Scripting](scripting.md#javascript-widgets). |

Every widget also takes `icon`, `icon_hex`, `icon_color`, `label_color`,
`color` (both at once), `padding`, `spacing`, `icon_font`, and `action` — a
shell command run on click (or for `apple`, `clock` and the now-playing widget,
instead of what they open by default), and `priority` — when the bar runs out
of room, widgets drop their labels (a long one is cut short first) from the
lowest priority up and get them back as room returns, the label sliding out
under the pointer meanwhile. By default the brew count goes first, then the
git branch, memory, CPU, Bluetooth, Wi-Fi, battery, volume, what's playing and
the front app, and the clock last; `priority = 95` keeps one longer than the
clock. Give a widget a `name` to switch it off
and on with `kshell trigger widget_toggle <name>` (also `widget_hide`,
`widget_show`).

The example config's now-playing widget is a `script` widget running
`scripts/widgets/now_playing.sh`, which shows kshell's own player, termusic, or
whatever macOS says is playing. It's named `now_playing`, and
`kshell trigger now_playing_cycle` (alt-p in the suggested AeroSpace bindings)
steps it through three ways of being: the song; the line of it being sung —
for a song of kshell's own player with synced lyrics (see the music panel's
Lyrics tab), in a window of fixed width that a long line scrolls through,
each new line rolling up into it, and the song again where there are none —
and hidden. The choice outlives a restart. `kshell trigger widget_toggle
now_playing` still just hides and shows it.

## `[border]` — the frame

A frame around the screen, thickening into its corners, that the bar nests
inside and every menu is cut from. Toggle it any time with
`kshell trigger border_toggle`.

```toml
[border]
enabled   = true
inset     = 5               # the frame is inset + thickness thick
thickness = 3
radius    = 20              # the rounding of its inner opening
color     = "$background"
blur      = true
```

It lives in the window manager's outer gaps, so give AeroSpace's
`gaps.outer` room for it.

## `[window_border]` — a border round the focused window

```toml
[window_border]
enabled = false   # on: kshell draws it, and stops JankyBorders
gap     = 4       # how far outside the window the line runs
radius  = 12      # the window's corner radius
width   = 1.5
glow    = 1       # 0…2
```

A line round whichever window has focus, in the theme's look. It glides after
focus on a spring when focus moves to another window, and stretches with a
window as the tiling changes. Arcane's is a violet line running into rose with a
heptagram turning at each corner, motes rising off the window's foot and sparks
thrown off it as focus lands; Eclipse's is the slates' moonlit hairline warming
to gold, with a small eclipse on the top corner, a bead of sunlight racing round
and the diamond ring flashing now and then. Astral's runs from starlight to rose with
a star on each corner, light running out to them as focus lands. Neon's is the menus' doubled tube — magenta,
and cyan a hair off it — with chamfered sign tubes bracketing two corners;
focus landing strikes it up and jolts the colours out of register, and now and
then the brackets flicker and a band of it tears sideways like bad tape. Other themes get their accent
running into their highlight. It's hidden during workspace switches and for
full-screen windows, and needs no extra permission. It pairs well with the
frame off (`[border] enabled = false`): the bar, cut as a panel, then floats
at the top of the screen.

## `[workspaces]` — animated switches

```toml
[workspaces]
transition = "slide"   # slide | none
duration   = 0.42      # seconds for a window to settle
glow       = true      # window edges glow in the theme's colours while moving
slant      = true      # windows lean into the motion
glass_blur = 12        # blur behind translucent windows: your terminal's background_blur
```

See [Workspaces](workspaces.md).

## `[clips]` — voice clips

The last stretch of the screen, kept, and saved when you say the phrase (see
[Clips](features.md#clips--jarvis-clip-that)). Off unless turned on.

```toml
[clips]
enabled    = true
seconds    = 30                    # how much is kept: a clip's length (5–300)
phrase     = "jarvis, clip that"   # what to say
voice      = true                  # listen for it (`kshell clip` works either way)
language   = "en-US"               # the language it's heard in
mic        = false                 # your voice too, mixed into the clip's sound (macOS 15+)
mic_apps   = []                    # …only while one of these is open, e.g. ["Discord"]; [] = always
mic_volume = 1.0                   # how loud your voice is in the mix (0–4)
directory  = "~/Movies/Clips"
fps        = 60
resolution = 1080                  # the picture's height in pixels; 0 = the display's own
bitrate    = 0                     # Mb/s; 0 picks one (about 11 for 1080p60)
codec      = "h264"                # h264 plays anywhere; hevc is smaller
sound      = "Pop"                 # a system sound when a clip is taken; "" for none
```

The phrase has to be the last thing said, and a long word in it may be heard
a letter off ("Jervis"); short words must be exact, so "clip this" doesn't
count.

## `[visualiser]`

Bars that rise with whatever kshell's player is playing, and fade when it stops.

```toml
[visualiser]
enabled     = true
layer       = "background"  # background: on the desktop, behind windows | overlay: above them
layout      = "centered"    # centered: mirrored, bass in the middle | sweep: low to high
bars        = 64
height      = 140           # points
gap         = 2
inset       = 0             # extra gap above the frame's bottom edge
opacity     = 0.8
mirror      = 0.35          # the reflection under the baseline; 0 for none
fade        = 0.5           # seconds
display     = "all"         # all | main
placement   = "screen"      # screen: along the bottom | wallpaper: lwp draws it
```

With `placement = "wallpaper"` kshell hands the bands to lwp (in
`/tmp/lwp/spectrum`) and the wallpaper draws them: the Eclipse sky as a ring of
gold filaments round the sun, bass at the top; the Arcane sigil as its ring of
ticks reaching out, its runes glowing and its heart swelling on the bass; the
Neon street as the equaliser on the tower at its end, bass in the middle, the
signs pulsing with it and the wet road mirroring it.

With a tiling window manager, `layer = "background"` is hidden under any window
tiled to the bottom edge; widen the bottom gap or use `overlay`.

## Menus

```toml
[script_launcher]
directory = "~/.config/kshell/scripts"    # each *.sh is a tile

[wallpaper_launcher]
directories = ["wallpapers", "~/Pictures/Wallpapers"]
downloads   = "~/Pictures/Wallpapers/Wallhaven"   # where wallhaven picks are saved

[music]
directory      = "~/Music/kshell"         # where downloads land
search_results = 15
format         = "m4a"
ytdlp          = "yt-dlp"

[media]
termusic = "scripts/termusic/termusic.sh" # how kshell talks to termusic
align    = "leading"                      # the media island: leading | center | trailing

[dashboard]
location = ""                             # for the weather; empty finds you by your network
repos    = ["~/Developer", "~/Projects"]  # searched two levels down for git repositories
devices_url = ""                          # optional: a companion app's battery report (see Menus and features)

[notifications]
enabled       = true
mirror_macos  = true                      # show what macOS delivers, too
toasts        = true                      # a card when one arrives
toast_seconds = 6
history       = 200

[bluetooth]
enabled = true
```

What each menu does is in [Menus and features](features.md). The theme
switcher's settings, `[theme_launcher]` and its themes, are in
[Themes](themes.md).

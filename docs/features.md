# Menus and features

Every menu opens in the middle of the screen with the theme's own motion, takes
the keyboard, and closes with `esc`. Each has `_toggle`, `_open` and `_close`
events, so any of them can be bound to a key (see [Scripting](scripting.md)).
The bindings below are the ones the [dotfiles](https://github.com/KaydenVRH/MacOS-rice)
use; `kshell setup aerospace` prints them.

**Keys in every list:** the arrows or `j`/`k` move, `g`/`G` jump to the ends,
`h`/`l` change tab, `/` goes back to the search field, `⏎` acts, `esc` closes.
None of the letters fire while you're typing in a search box.

## App launcher — `alt-r`, or click the Apple logo

Search your applications; `⏎` launches the first match. It doubles as a
calculator: `12*7.5` (or `=12*7.5`) puts the answer first, and `⏎` copies it
(`+ - * / % ^`, brackets, `sqrt`, `pi`, `e`). Typing a name that matches no app
offers to search the web for it.

`app_launcher_toggle`

## Script launcher — `alt-s`

Every `.sh` file in `[script_launcher] directory` (`~/.config/kshell/scripts`
by default) as a tile. Picking one runs it detached, so it keeps running after
the menu closes — and after kshell quits. Its output goes to
`~/Library/Logs/kshell/scripts.log`.

A script can keep itself out of the grid with a `# kshell-launcher: hidden`
line near its top — for helpers that other things call.

`script_launcher_toggle`

## Clipboard history — `alt-v`

The last 80 things you copied, newest first, searchable, each with the app it
came from. `⏎` copies the entry again and, with Accessibility permission,
pastes it into the app you were in.

The history is kept **in memory only**: nothing you copy is ever written to a
file, and it starts empty with kshell. Anything a password manager marks as
concealed or transient is never recorded. `clipboard_clear` empties it.

`clipboard_toggle`

## Power menu — `alt-x`

Lock, sleep, display off, restart, shut down, log out. Restart, shut down and
log out go through macOS, which asks "Are you sure?" with its usual countdown,
so a stray `⏎` can't take the machine down.

`power_menu_toggle`

## Calendar — click the clock

The month, with today lit and a dot under each day that has something on;
beside it a big clock and the chosen day's events. The arrows walk the days (a
week at a time up and down), `[`/`]` or `h`/`l` the months, `t` comes back to
today. Events need Calendar permission.

`calendar_toggle`

## Dashboard — `alt-d`

The day at a glance: the time and how much of the day has gone; the weather
(from wttr.in — by your network location, or `[dashboard] location`); what's
left of today and tomorrow in your calendars; what's playing, with controls;
your git repositories (those under `[dashboard] repos`), the ones with changes
or unpushed commits first; batteries for the Mac and connected Bluetooth
devices; and the Mac's CPU, memory and disk. `r` refreshes, `space` plays or
pauses.

Other devices' batteries — a phone's, a watch's — can come from a companion
app: set `[dashboard] devices_url` to a URL answering
`{"devices": [{"name": "iPhone", "kind": "phone", "battery": 0.8, "seen": <unix time>}]}`.
Devices not heard from for an hour are left out.

Nothing is fetched while the dashboard is closed.

`dashboard_toggle`

## Claude — `alt-c`

A conversation with [Claude Code](https://claude.com/claude-code) that keeps
going. One `claude` process carries it, started with your first message and
kept for as long as kshell runs, so closing and opening the menu never starts
anything new. It runs in your home folder with your Claude Code settings and
hooks. After a restart, kshell resumes the same session and shows its history.

- Replies stream in as rendered markdown: headings, nested and task lists,
  quotes, tables, rules, and code blocks with their language and a copy
  button. Each tool call is a chip showing what it was given and whether it
  worked.
- `⌃O` (or the bubbles in the header) lists your other conversations in your
  home folder, the newest first, by title — whether they started here or in a
  terminal. Type to narrow it, `↑↓` to choose, `⏎` to switch. The conversation
  you leave stays filed, ready to come back to; Remote Control follows you to
  the new one. The footer shows the open conversation's title.
- `⌃R` turns on **Remote Control**: the same conversation on claude.ai/code and
  in the Claude app, to carry on from your phone. A card shows a QR code and the
  link.
- `⌃S` switches model, `⌃X` the permission mode. The footer shows the mode and
  how much of the context window and your usage limits is used.
- `⏎` sends, `⇧⏎` adds a line, `⌃C` stops a reply, `⌃N` starts a new
  conversation.

It needs Claude Code installed and signed in (`claude` on your PATH).

`claude_toggle`

## Bluetooth — `alt-shift-b`

Your paired devices; `⏎` connects or disconnects the chosen one, `p` turns
Bluetooth on or off, `r` refreshes. From a script:
`kshell trigger bluetooth_toggle "AirPods"` (a name or address) and
`kshell trigger bluetooth_power on|off|toggle`. `[bluetooth] enabled = false`
removes it.

`bluetooth_menu_toggle`

## Wallpapers — `alt-w`

A deck of cards along the bottom of the screen: every image and video in
`[wallpaper_launcher] directories`, fanned round a gentle curve, the chosen
one big in the middle with its name and the colours it would bring. `←` `→`
(or `h` `l`, the wheel, a swipe, a drag) slide the hand along; `⏎` (or a click
on the middle card) puts it on every display; `space` shows it across the
whole screen first; `c` puts it on and dresses everything in its colours
([Chameleon](themes.md#chameleon)); `/` filters; `g` `G` jump to the ends,
`r` to one at random. A still that pictures one of
[lwp](https://github.com/KaydenVRH/lwp)'s shaders (a theme pairs them, or it
is named after one) is that shader, marked LIVE, and is put on live; videos
are played by lwp too.

`tab` turns the deck to [wallhaven.cc](https://wallhaven.cc): its top list,
hot, latest or random (`s`), a search (`/`), wallpapers in your theme's
colour (`m`), anime too (`a`). Safe-for-work only, at least 2560×1440, 16:10
or 16:9, no account needed. Putting one on saves it into
`[wallpaper_launcher] downloads` (`~/Pictures/Wallpapers/Wallhaven`), which
the deck lists with the rest.

`wallpaper_launcher_toggle`

## Themes — `alt-t`

kshell is driven by Chameleon, made from the wallpaper; beside it ship four
flagships, Arcane, Eclipse, Astral and Neon (see [Themes](themes.md#the-flagships-arcane-eclipse-astral-and-neon)),
and the older themes are archived. alt-t deals them as a deck of themes (with
Chameleon the only theme in the config, it deals the wallpapers instead):

A deck like the wallpapers': every theme as a card in a fanned hand along the
bottom of the screen — its wallpaper, its name and palette along the foot,
LIVE when its wallpaper is a shader, WEARING on the one you have on — each
card lit in its own accent, its colours glowing behind the hand. `←` `→` (or
`h` `l`, the wheel, a swipe, a drag) slide the hand; `↑` `↓` (or `j` `k`, or
the chips under it) turn the middle card through its variants; `space` shows
the theme across the whole screen — its wallpaper with a bar and a terminal
in its colours over it — and `⏎` puts it on everywhere. `r` picks one at
random. See [Themes](themes.md).

`theme_launcher_toggle` — and `theme_grid_toggle` for the grid of cards it
replaced, where a theme can be put on and the menu stays open to try the next.

## Quick terminal — `alt-enter`

A real terminal in a panel, for the command you need right now. It's
SwiftTerm's xterm emulation over a PTY running your login shell, so your
prompt, PATH and aliases are there, and colours, the mouse and full-screen
programs (vim, htop, fzf) work. It wears the theme: Chameleon's sixteen
colours (the ones kitty wears), kitty's font, the panel's glass — in the
notch's style it unfolds black out of the notch. One shell lives as long as
kshell: hide the panel mid-command and it's still running when you bring it
back; `exit` ends it and closes the panel, and the next one starts fresh.
`⌘C` `⌘V` copy and paste, `⌘A` selects everything, `⌘K` clears.

`terminal_toggle` (also `terminal_open`, `terminal_close`).

## Bar styles — `alt-shift-s`

Eight ways to cut the bar, as a deck like the themes': strip, plate, float,
split, pills, notch, bare and dock. Each card is a little desktop wearing the
style — your wallpaper, the notch, the bar in your theme's colours, two
windows tiled clear of it — with NOTCH-SAFE on the ones that never go under
the notch. The real bar tries on the middle card as the hand settles, so the
top of the screen shows what you'd get; `space` puts the deck aside to see
the whole screen (and a dock along the bottom), `⏎` keeps it — into the
config, with AeroSpace's gaps moved so windows tile clear of it — and `esc`
puts the old one back. `←` `→` (`h` `l`, `j` `k`, the wheel, a swipe, a
drag) slide the hand, `1`–`8` jump, `r` picks one at random. Bars change
style with a crossfade. See [`[bar]`](configuration.md#bar).

`bar_style_toggle`, and `bar_style <name>` to put one on without the deck;
`bar_style_try <name>` wears one without keeping it (`bar_style_try off`).

## The notch, as an island

With the bar cut as the notch, everything unfolds black out of the notch
and the wings stretch to meet it, so the notch reads as an island growing:
menus, the media centre, notification cards — and moments. A menu folds down
empty, its contents drop in once it's open, and as it folds back up the wings
take the knock. (With any other bar style the menus open the usual way.) The
volume keys show the level here too, in place of macOS's HUD — or, with
another style, as a card under the bar. See `menus` and `volume_hud` in
[`[bar]`](configuration.md#bar).

Moments: When the song
changes the island shows it, artwork and all; turn the volume and it shows
the level as it moves; when a reminder comes due (from an add-on) it says so.
A click on a song opens the media centre. Moments
wait while a menu or a notification card is up.
`kshell trigger notch_moment track|volume|reminder <text>` shows one now.

## Music — `alt-a`

kshell's own music player, with tabs for **Search** (YouTube Music, or paste a
link), **Library**, **Queue** and **Playlists**.

- **Search** runs `yt-dlp`; `⏎` downloads a result. Downloads are converted to
  `m4a` with the cover and tags embedded, and land in `[music] directory`.
- **Playing** happens inside kshell, so the bar, the media island and the
  visualiser all follow it, and it keeps playing with the menu closed. It's the
  system's now-playing app too: the media keys and Control Centre drive it.
- **The now-playing card** takes its colours from the cover, which pulses with
  the bass.
- **Full albums** — a long video with chapters, which yt-dlp embeds from its
  timestamps — play as the songs they are: the card, the bar, the media island
  and Control Centre name the song playing, `SONG 5 OF 8` and a dot per song
  sit under the title, marks along the wave show where each starts (hover it
  to see which), and next/previous step from song to song before leaving the
  album. An **Album** tab appears while one plays: every song, the playing one
  filling as it plays, `⏎` to jump to another. Library rows say how many songs
  an album holds.
- **Lyrics:** a **Lyrics** tab appears while the song playing has words to
  show — an album's songs each looked up on their own. They come from the
  file when it carries them, and otherwise from [LRCLIB](https://lrclib.net),
  an open lyrics database (only the song's title, artist, album and length
  are sent). Synced lyrics follow the song: the line being sung lit in the
  theme's colours and kept in view, those sung fading back; `j`/`k` browse
  (it lets the song lead again a few seconds later), and `⏎` or a click sings
  from a line. Synced lyrics timed to another cut of the song — a music
  video's longer intro — are moved to meet the singing: the file is listened
  to once, on this Mac, with macOS's own sound classifier, and lyrics that
  already fit are left alone. Plain lyrics are just there to read. Songs no one has
  transcribed, and instrumentals, have no tab. Lookups are kept in kshell's
  cache, so each song is asked about once. `kshell lyrics "Artist - Title"`
  says whether a song has any.
- **Queue:** `a` adds a track, `x` removes it, `J`/`K` move it. The queue,
  shuffle and what was playing survive a restart — music that was playing in
  the last 15 minutes carries on from the same moment.
- **Keys:** `space` plays or pauses; hold `⌘` and the arrows become volume and
  ±5 s seeks.

Needs `yt-dlp` and `ffmpeg`. Bindable on their own: `music_play_pause`,
`music_next`, `music_previous`, `music_play_library`.

`music_launcher_toggle`

## Media island — click the now-playing widget

A pill under the bar that grows into a media centre: the cover, the track, a
progress bar and controls, for whatever is playing — kshell's player, termusic
(over its own socket, with `grpcurl` and `jq` installed), or anything macOS
knows is playing (via `nowplaying-cli`). `media_play_pause`, `media_next` and
`media_previous` control it.

`media_center_toggle`

## Notification centre — `alt-n`

A list of notifications, plus a card that slides in under the bar when one
arrives. Two sources feed it:

- **macOS's own.** kshell reads what macOS has delivered (read-only, from
  Notification Center's database) and shows it too. It can't stop macOS showing
  its own banner — no app can — so to make kshell the only place notifications
  appear, set apps to "None" in System Settings → Notifications; macOS still
  records them and kshell still shows them.
- **Yours.** `kshell notify "Title" "Body"` from any script, and coding agents
  through their hooks. See [Scripting](scripting.md#notifications).

The card never takes the keyboard, so it can't interrupt your typing; hovering
holds it, clicking opens the centre. In the centre `⏎` opens a notification, `x`
dismisses it, `C` clears them all.

`notification_center_toggle`

## Browser — `alt-o`

kbrowse, the browser in [`kbrowse/`](../kbrowse), in a panel like every
other: the theme's glass, outline and chrome, opening and closing with the
theme's own motion (it builds on kshell's `HostedPanel`). It's an app of its
own, so restarting kshell never closes a tab or stops a video. It blocks ads
with uBO Lite (YouTube's too), and goes away when you click elsewhere, keeping
its tabs for next time — and across restarts. Build and install it with
`kbrowse/scripts/bundle.sh --install`.

- `⌘L` the address bar (an address, or a DuckDuckGo search), `⌘[` `⌘]` back
  and forward, `⌘R` reload, `⌘F` find, `⌘H` puts it away.
- Tabs: `⌘T` new, `⌘W` close (the last one puts the panel away), `⌘⇧T`
  reopen, `⌃⇥` / `⌘⇧]` next, `⌃⇧⇥` / `⌘⇧[` previous, `⌘1`–`⌘9`. `⌘`-click or
  middle-click a link for a tab behind; middle-click a tab to close it.
- `⌘⇧P` keeps it up when you click elsewhere.
- `⌘⇧M` plays the page's video in mpv; `⌘⇧D` / `⌘⇧A` download it, or its
  audio, with yt-dlp into `~/Downloads`. Downloads arrive in the
  notification centre.
- `⌘,` opens uBO Lite's dashboard; the `uBO` button its popup.
- New-window links and sign-in pop-ups open as tabs (a window would open
  behind the panel).

`browser_toggle`, `browser_close`, and `browser_open <address or search>`.

## The frame, the bar and full screen

The frame and the bar step aside on any display where a window fills the
screen (an AeroSpace full-screen window or a native full-screen app) and come
back when it goes. `kshell trigger bar_toggle` and `border_toggle` hide and
show them by hand.

## Visualiser

Bars along the bottom of the screen (or inside the bar) that rise with whatever
kshell's player is playing and fade out when it stops. They react only to
kshell's own player — nothing is recorded from the system, so it needs no
permission. `visualiser_toggle` hides it. Settings are in
[Configuration](configuration.md#visualiser).

## Clips — "jarvis, clip that"

Like a game clipper: with `[clips] enabled = true`, kshell keeps the last half
minute of the main display (picture, the Mac's sound, and your mic if you
like) and saves it when you say **"jarvis, clip that"**, or run `kshell clip`.
A sound plays, "clip" flashes beside the `clips` widget's camera, and a card
says where it went: a click shows the clip in Finder. Clips land in
`~/Movies/Clips`, named for the app in front (`Minecraft 2026-12-17
21.04.33.mp4`).

- **Always ready.** The picture is encoded by the hardware as it comes (H.264,
  a keyframe a second) and held in memory: half a minute of 1080p60 is
  around 40 MB. Saving copies those frames into an MP4 without encoding them
  again, so a clip is ready within a second.
- **Heard on the Mac.** The phrase is recognised by macOS's on-device speech,
  from your default mic: nothing you say leaves the Mac, or is written down.
  It needs Dictation on (System Settings → Keyboard → Dictation), and the
  Microphone and Speech Recognition permissions, which kshell asks for the
  first time. While it listens, macOS shows the orange mic dot.
- **Pause it** by clicking the camera (or `kshell clips off`): nothing is
  recorded or heard until you resume it, and a pause is kept across restarts.

`kshell clips` shows how it's doing: whether it's recording and listening,
how much is held, and what the mic sends. If the phrase is never caught,
`touch /tmp/kshell-clips-heard.log` makes kshell write what it hears into that
file (delete the file to stop). Settings are in
[Configuration](configuration.md#clips--voice-clips).

## Keep awake

The `caffeine` widget, or `kshell trigger keep_awake_toggle`, keeps the Mac
awake — the display on, and no screensaver or lock — until you turn it off. It
stays on across restarts of kshell.

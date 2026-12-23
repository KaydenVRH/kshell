# Themes

kshell is driven by **Chameleon**: a theme with no colours of its own, built
each time from the wallpaper on the desktop. Pick a wallpaper (alt-w) and
kshell, the terminal, the editor and everything else re-colour to match it.

```sh
kshell theme                         # what you're wearing
kshell trigger theme_apply Chameleon # read the wallpaper on now again (alt-shift-t)
kshell palette [picture]             # what it would take from a picture
```

Beside it ship four flagships, [Arcane, Eclipse, Astral and Neon](#the-flagships-arcane-eclipse-astral-and-neon):
whole looks of their own, live wallpaper and all, to show what a theme can
be. alt-t deals the five as cards. The other flagships and the calm themes
are archived; see [Archived themes](#archived-themes).

## What changes

| | |
|---|---|
| **kshell** | The `[theme]` section of your config — and with it every colour token, so the bar, frame and menus re-colour together. |
| **kitty** | The `include` line in `kitty.conf` (inside `BEGIN_KITTY_THEME` … `END_KITTY_THEME` if you have that block) points at the theme's kitty file, and the theme's `background_opacity`/`background_blur` are set. Running kittys reload at once. |
| **neovim** | The `vim.cmd.colorscheme(...)` line in `init.lua`, and the `fg`, `dim`, `accent` and `mid` entries of a lualine palette table if there is one. |
| **Claude Code** | Its `theme` setting, to the theme's custom Claude theme — or back to `auto` for a theme without one. |
| **tmux** | Whatever `[theme_launcher] tmux_theme` points at is run with the theme's name and palette. |
| **Window borders** | JankyBorders' `active_color` (the accent running into the highlight) and `inactive_color`, in its rc file and in the running `borders`. |
| **The wallpaper** | A still image on every display, and the theme's live wallpaper — an lwp shader (`shader`) or a video (`live_wallpaper`). A theme with neither stops any live wallpaper. |
| **yt-tui** | Follows the theme by itself within a second, for the twelve flagships. |

Only the values change: comments and layout in every file are left as they
were. Anything a theme doesn't name is skipped, and a target whose file isn't
there is reported in the menu rather than created.

## Chameleon

**Chameleon** has no colours of its own. Put on, it reads the wallpaper on
the desktop (the still, a frame of the video, or a still of lwp's shader) and
builds a whole scheme from it, the same table the calm themes are made from:
the ground and the text, three colours of the picture's own for anything that
moves, the syntax, and the terminal's sixteen, their usual hues leaned toward
the picture's. A light picture makes a light scheme. The colours are found by
grouping the picture's pixels in OKLab, once over the whole picture and once
over its most colourful fifth, so a lake's teal or a sign's neon isn't
averaged into grey (`Services/WallpaperPalette.swift`).

It writes `~/.config/kshell/chameleon.json` (the palette, and the picture it
came from), `chameleon.conf` beside kitty.conf and
`~/.claude/themes/chameleon.json`. Neovim's `chameleon` colorscheme, ked
and yt-tui read the JSON, and read it again whenever it changes, so a
running editor changes with the wallpaper. tmux, the window borders and
kshell itself take it from the `[theme]` section, as with any theme; kshell
wears the calm look.

Change the wallpaper while wearing it and everything follows. In the
wallpaper deck, `c` puts the picture on and Chameleon with it. `kshell
palette [picture]` prints what it would take from a picture, the wallpaper by
default. A theme opts in with `from_wallpaper = true`:

```toml
[[theme_launcher.themes]]
name           = "Chameleon"
from_wallpaper = true
kitty          = "chameleon.conf"
nvim           = "chameleon"
claude         = "chameleon"
effects        = "calm"
```

## The flagships: Arcane, Eclipse, Astral and Neon

Beside Chameleon ship four flagships, to show what a theme in kshell can be:
not just colours but a whole look. Each has its own panel shape and motion —
how menus open and close — its own menu chrome, frame, bar trim, pointer
trail, switch-in animation and music card, and a live wallpaper drawn by an
lwp shader of the same name that answers what kshell does. Each has colour
variants, picked from the dots on their card in the theme deck (alt-t).

| | |
|---|---|
| ![Arcane](media/themes/arcane.gif)<br>**Arcane** | ![Eclipse](media/themes/eclipse.gif)<br>**Eclipse** |
| ![Astral](media/themes/astral.png)<br>**Astral** | ![Neon](media/themes/neon.gif)<br>**Neon** |

### Arcane

Magic: violet, rose, a spectral spark. Menus are summoned out of
a spinning circle of runes, swelling from an orb, and dispelled into sparks.
Its wallpaper, an astrolabe sigil, answers: the runes facing the pointer
wake and the motes lean toward it, and when a menu opens the sigil's heart
flares and sends a bolt along a ley line to it, where a circle of runes
writes itself into the sky behind the menu, its seven nodes turning while it
is open. Closing it, the circle unwinds and the light runs home.
The pointer sheds sparks; motes drift up the frame. Switching casts a magic
circle across every display (`arcane_cast`).

Its variants recolour the same spellwork: **Bloodmoon** (crimson spellfire on
a wine-dark night), **Verdant** (fey jade on a forest night) and **Moonsteel**
(steel blue and sand on graphite, nothing pink or purple).

### Eclipse

The sky at totality: gold, moonlight, corona ember. Its
wallpaper is a sky of floating slates of glass round a crescent sun, and
menus are pulled out of it: kshell works out where every slate is right now,
asks lwp to lift a matching one out of the picture, and flies it forward
until it becomes the menu. Closing throws it back into the sky.
Its other skies, from the dots on its card, keep the slates (and pulling
menus out of them): **Blood Moon** (a lunar eclipse, the moon copper-red,
the galaxy blazing), **Ring of Fire** (an annular eclipse over a burning
dusk), **Aurora** (an ice world under rippling aurora) and **Binary** (two
suns, a blue-white companion beside the eclipsed one), each with its own
colours through kitty, neovim and Claude. **Corona** has no slates —
totality close up, the corona streaming round a black moon — and its menus
open the Eclipse way of old, waxing from behind a sliding moon.

### Astral

The cosmos as something woven: blue starlight, hydrogen rose and oxygen teal
on deep night. Everything in it is made of three things: a star with four long
points, threads of light, and an astrolabe. A panel's edges are drawn out to
four sharp tips, and it opens as a star: a point of light throws out its points
and swells until they touch the edges, and the light runs on along them to
the corners, where a star catches on each tip. Closing, it thins back to a
sparkle and winks out. Titles catch light letter by letter over a thread drawn
from a star, and the workspace you're on wears the star's points.

Its wallpaper is a nebula round the guiding star, an astrolabe of light turning
about it and a skein of threads running through, with music in the astrolabe's
rim. Between moments everything is still; every twenty seconds light slides
along the threads and out to the corners. Switching weaves it across every
display (`astral_weave`).

Its variants are other skies: **Supernova** (the star gone off, amber and
crimson on a wine-dark night) and **Pulsar** (emerald and violet ice on a
sea-dark one).

### Neon

A cyberpunk city on tape: magenta, cyan, sunset yellow. Menus strike up like
neon tubes with a stutter, extrude out of a line of light and close like an
old CRT switching off. Everything leans forward; tape glitches tear across now
and then. The bar, cut as a panel, wears the menus' doubled tube and
scanlines, a glint running its foot and its tubes jolting out of register now
and then. Street signs glow behind the windows. Its wallpaper is a
rain-soaked street of blade signs with a neon equaliser at its end, playing
whatever kshell is. Switching glitches it in (`neon_boot`).

Its variant, **Violet**, puts the street's signs in electric violet and
orchid on a violet-black night, the sunset's yellow kept.

## Animations off

`kshell trigger animations_toggle` (or the `animations` bar widget) switches
off everything kshell animates: menus simply appear and go, workspace
switches jump, and the themes' switch-ins, flashes and pointer trails stay
away. It stays off across restarts until you switch it on again. Live
wallpapers keep moving; pick a still one for a completely still screen.

Every theme respects macOS's **Reduce motion** setting the same way: menus
then simply appear.

## The matching files

The flagships name files for the other tools:

| Tool | Where kshell looks | Example |
|---|---|---|
| kitty | next to `kitty.conf` | `~/.config/kitty/eclipse.conf` |
| neovim | a colorscheme | `~/.config/nvim/colors/eclipse.lua` |
| Claude Code | a custom theme | `~/.claude/themes/eclipse.json` |
| lwp | a built-in shader | `lwp set-builtin eclipse` |

kshell ships them all. `kshell setup` copies them in for whichever of
kitty, neovim and Claude Code you have, and `kshell setup themes` copies them
all; neither ever replaces a file that's already there, so your own version of a
theme wins. If `kitty.conf` has no `include` line, the first theme you put on
adds one at the top.

## Archived themes

kshell used to come with a shelf of themes to switch between; it's driven by
Chameleon now, with Arcane, Eclipse, Astral and Neon beside it, and the rest are archived:
the other flagships and the calm ones, with their variants. Their entries are in `config/themes-archive.toml` (and, for an
install that had them, `~/.config/kshell/themes-archive.toml`), which kshell
doesn't read. To wear one again, copy its `[[theme_launcher.themes]]` block
into your config: its kitty, neovim and Claude Code files still ship in
`themes/`, its live wallpaper is still one of lwp's shaders, and its look —
the panels, the bar's trim, the motion — is still in kshell, and it joins
the cards alt-t deals.

### The flagships

Each one switching in, then opening the app launcher in its own style:

| | |
|---|---|
| ![Stark](media/themes/stark.gif)<br>**Stark** | ![Abyss](media/themes/abyss.gif)<br>**Abyss** |
| ![Forge](media/themes/forge.gif)<br>**Forge** | ![Frost](media/themes/frost.gif)<br>**Frost** |
| ![Phosphor](media/themes/phosphor.gif)<br>**Phosphor** | ![Sakura](media/themes/sakura.gif)<br>**Sakura** |
| ![Tempest](media/themes/tempest.gif)<br>**Tempest** | |

Like Arcane, Eclipse, Astral and Neon, each is a whole look of its own, not just colours. It has its own panel shape
and motion — how menus open and close — and its own menu chrome, frame, bar
trim, pointer trail, switch-in animation and music card. Each has a live
wallpaper drawn by an lwp shader of the same name, and a still wallpaper that
is a frame of that same scene.

- **Stark** — a workshop HUD: ice blue, white light, Iron Man gold. Menus are
  projected — corner brackets slam in, a wireframe traces the outline, the
  panel resolves as a hologram out of scanlines and derezzes when it closes.
  Hard-edged cells, a targeting reticle for the selection, a light running
  round the frame. Switching to it plays a boot sequence (`kshell trigger
  hud_boot` replays it).
- **Abyss** — the deep sea: bioluminescent teal, jellyfish violet, plankton
  green. Panels rise from the dark like living things.
- **Forge** — a smithy at night: molten orange and white-gold on soot. Menus are
  hammered out of a white-hot slab, throwing sparks, and cool to their colours;
  closing, they slump molten into a pool.
- **Frost** — the polar night: glacier blue, the aurora's green and pink. Menus
  freeze into being from a corner and shatter when they close; frost ferns grow
  in the frame's corners.
- **Phosphor** — a green-screen terminal: P1 green and its afterglow, a warning
  lamp's amber (or, as Ultraviolet, hot pink and violet). Menus print a raster
  line at a time through a bad signal — tears, dropouts, bands of corrupt
  lines — and degauss, and lose the signal again to close; titles type after
  a `>` prompt; the armed row is inverse video.
- **Sakura** — a garden at dusk in blossom: petal pink, lantern gold, wisteria.
  Menus unroll like hanging scrolls between gilt rollers, shaking petals loose.
- **Tempest** — a thunderstorm at sea: storm blue, the flash, bolt yellow. Menus
  are struck in by lightning and flicker out as the bolt goes back up.
- **Obsidian** — polished volcanic glass: near-black with a violet-grey sheen,
  cold white glints and one ember orange. Panels are knapped glass, their
  corners broken away in curved conchoidal scoops; they crack into being from
  their big corner, the cracks glowing with heat as they fuse shut, and cleave
  away with chips flying. A glint slides along the frame, the bar and the
  focus border together now and then, and rests in between. Switching strikes
  the screen like a pane, then fuses the cracks and polishes it smooth.
- **Solitude** — the quiet one: flat dark slate, crisp hairlines and one
  bone white, like old paper. Panels are square, one corner folded back;
  they snap out of a bone hairline in about a tenth of a second, hard and
  with no overshoot, and shut faster still. A bone caret marks what you've
  picked, a bone tick sits on the focus border, and nothing glows, drifts or
  trails the pointer. Its wallpaper is a still picture — no live wallpaper.
  Switching draws one bone line across the screen and leaves slate behind
  it.

- **Dusk** — the evening seen from orbit: lavender into peach on a
  plum-indigo night, rose between them. Everything wears one outline — the
  bar, the menus and the focused window glow lavender into peach and breathe
  slowly, with a star on each corner — and on the wall clock they gust
  together: stardust rises off them, a shimmer crosses them, a comet traces
  their outlines and their stars glint. Menus are born out of a star as a
  widening portal and collapse back into it; inside, a patch of deep sky
  under a planet's lit horizon. The bar's ends finish in stars; the focused
  workspace is a ringed planet, the clock carries tonight's moon. Workspace
  switches go to warp, stardust trails the pointer, and switching in jumps
  out of hyperspace (`kshell trigger dusk_fall`). Its wallpapers are lwp
  shaders: `dusk-orbit` (a planet's night side, the sunrise along its
  atmosphere, cities glittering), and as variants `dusk-nebula`,
  `dusk-rings` (a ringed giant and its moons) and `dusk` (the evening over a
  lake).

### The calm themes

**Paper** and **Moss** are everyday themes: as quick as Solitude, but warm.
They share one look and differ in colour. Each has two colours that meet, its
accent running into its highlight, and they meet everywhere: along the bar's
foot, round the menus' rims, in the armed row's soft pill and round the
frame's corner. Panels are plain soft rectangles that rise out of 96% of
their size in about a seventh of a second, overshooting by a hair, and close
faster still. Nothing trails the pointer on Paper; Moss has a few fireflies.
Switching to one blooms a wash of its colours across the screen and lets it
go.

- **Paper** — a notebook, and the one light theme: ink on warm cream, rust
  into a deep ink teal. Its wallpaper (`paper`) is an ink-wash range of
  mountains with a rust sun, mist drifting between the ranges.
- **Moss** — a greenhouse at night: sage into terracotta on charcoal green.
  Its wallpaper (`moss`) is a valley of pines going back into the mist, a
  terracotta glow at its far end.

Their kitty, neovim and Claude files, and Dusk's, are built by
`scripts/calm-themes.py` from one table of palettes. Any theme of your own
can wear the look with `effects = "calm"`.

`kshell setup` copies the theme files kshell ships into kitty's, neovim's and
Claude Code's folders. Working on them in a checkout, `scripts/link-themes.sh`
links them there instead, so what the generators write is what those tools
wear.

## Writing your own

A theme is a block in your config. Only `name` is required; everything else
is optional and skipped when missing.

```toml
[theme_launcher]
kitty_config = "~/.config/kitty/kitty.conf"
nvim_init    = "~/.config/nvim/init.lua"
tmux_theme   = "~/bin/tmux-theme.sh"   # optional: gets name accent highlight foreground dim mid background
opacity      = 0.7                     # kitty glass for themes that don't set their own
blur         = 40
# Optional: files of kshell's own for the theme, so kitty.conf and init.lua
# are never rewritten (handy when they're kept in git). See below.
# kitty_theme = "~/.config/kitty/kshell-theme.conf"
# nvim_theme  = "~/.config/nvim/kshell-theme.lua"

[[theme_launcher.themes]]
name           = "Synthwave"
kitty          = "synthwave.conf"           # kitty include target
nvim           = "synthwave"                # neovim colorscheme
claude         = "synthwave"                # ~/.claude/themes/synthwave.json
wallpaper      = "~/Pictures/synthwave.jpg" # a still image
shader         = "neon"                     # an lwp built-in shader to run over it…
# live_wallpaper = "~/Movies/glow.mp4"      # …or a video
accent         = "#ff2a85"
highlight      = "#00d4ff"
foreground     = "#e0d0f0"
dim            = "#9a80aa"
mid            = "#00d4ff"
background     = "#100018AA"                # the bar's glass: lower alpha, more see-through
opacity        = 0.45                       # this theme's kitty glass
blur           = 64
```

### Keeping kitty.conf and init.lua as you wrote them

By default a theme edits two lines in place: kitty.conf's `include` (and its
glass), and init.lua's `vim.cmd.colorscheme(…)` and `local c = { … }` palette.
With `kitty_theme` and `nvim_theme` set, it writes files of its own instead and
leaves both configs alone:

- `kitty_theme` gets the include and the glass. Put `include kshell-theme.conf`
  in kitty.conf where the theme's colours should go.
- `nvim_theme` gets a Lua module,
  `return { colorscheme = "…", palette = { fg = …, dim = …, accent = …, mid = … } }`.
  Read it from init.lua with `dofile`, and watch the file to follow a new
  theme in open editors.

Both files are rewritten whole on every theme (and, under Chameleon, on every
new wallpaper), so they're best left out of git.

To give your theme a flagship's look as well as its own colours, set
`effects = "<flagship>"` on it (the picker writes it into `[theme]` when the
theme goes on).

### Variants

A theme can be a colour variant of another: same look, other colours. A
variant doesn't get a card of its own: its family's card carries a row of
dots, one per variant, and the preview shows them as a row of chips. ⏎ (or a
click on the armed card) steps into the chips: ←→ arm one — the preview
follows — ⏎ wears it, esc steps back out. The card wears whichever variant
you have on.

```toml
[[theme_launcher.themes]]
name       = "Arcane"
variant    = "Amethyst"           # its name in the menu (default: its name)

[[theme_launcher.themes]]
name       = "Arcane Bloodmoon"
variant_of = "Arcane"             # the family it belongs to
variant    = "Bloodmoon"          # default: the name without "Arcane"
# …the usual kitty/nvim/claude/wallpaper/shader and palette
```

A variant wears its family's flagship look unless it sets its own `effects`.
Arcane ships three: **Bloodmoon** (crimson spellfire on a wine-dark night,
amber highlights, lilac sparks), **Verdant** (fey jade on a forest night, gold
highlights, rose sparks) and **Moonsteel** (steel blue on graphite, nothing
pink or purple). Phosphor ships **Ultraviolet**: a hot-pink phosphor on a
violet-black tube, an ultraviolet lamp. Neon ships **Violet**: the street's
signs in electric violet and orchid on a violet-black night, the sunset's
yellow kept. Their kitty, neovim and Claude files are built from the family's
by `scripts/theme-variants.py`, and their wallpapers are lwp's `arcane-*`,
`phosphor-ultraviolet` and `neon-violet` shaders — the family's own shader
recoloured.

A good flagship still is a frame of its own shader:
`lwp shader-check --builtin <name> --size 2940x1912 --out still.bmp`, then
`sips -s format png still.bmp --out still.png`.

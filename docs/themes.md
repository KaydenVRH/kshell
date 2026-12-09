# Themes

A theme is a palette and, for the twelve flagships, a whole look. Putting one on
re-colours kshell and dresses the rest of the setup to match, all at once.

```sh
kshell theme                 # list them; * marks the one you're wearing
kshell theme Eclipse         # put one on
kshell trigger theme_launcher_toggle   # or pick one from the menu (alt-t)
```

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

## The twelve flagships

Each one switching in, then opening the app launcher in its own style:

| | |
|---|---|
| ![Stark](media/themes/stark.gif)<br>**Stark** | ![Arcane](media/themes/arcane.gif)<br>**Arcane** |
| ![Neon](media/themes/neon.gif)<br>**Neon** | ![Eclipse](media/themes/eclipse.gif)<br>**Eclipse** |
| ![Abyss](media/themes/abyss.gif)<br>**Abyss** | ![Forge](media/themes/forge.gif)<br>**Forge** |
| ![Frost](media/themes/frost.gif)<br>**Frost** | ![Phosphor](media/themes/phosphor.gif)<br>**Phosphor** |
| ![Sakura](media/themes/sakura.gif)<br>**Sakura** | ![Tempest](media/themes/tempest.gif)<br>**Tempest** |

Each is a whole look of its own, not just colours. It has its own panel shape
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
- **Arcane** — magic: violet, rose, a spectral spark. Menus are summoned out of
  a spinning circle of runes, swelling from an orb, and dispelled into sparks.
  Its wallpaper, an astrolabe sigil, answers: the runes facing the pointer
  wake and the motes lean toward it, and when a menu opens the sigil's heart
  flares and sends a bolt along a ley line to it, where a circle of runes
  writes itself into the sky behind the menu, its seven nodes turning while it
  is open. Closing it, the circle unwinds and the light runs home.
  The pointer sheds sparks; motes drift up the frame. Switching casts a magic
  circle across every display (`arcane_cast`).
- **Neon** — a cyberpunk city on tape: magenta, cyan, sunset yellow. Menus
  strike up like neon tubes with a stutter, extrude out of a line of light and
  close like an old CRT switching off. Everything leans forward; tape glitches
  tear across now and then. The bar, cut as a panel, wears the menus' doubled
  tube and scanlines, a glint running its foot and its tubes jolting out of
  register now and then. Street signs glow behind the windows. Its wallpaper
  is a rain-soaked street of blade signs with a neon equaliser at its end,
  playing whatever kshell is. Switching glitches it in (`neon_boot`).
- **Eclipse** — the sky at totality: gold, moonlight, corona ember. Its
  wallpaper is a sky of floating slates of glass round a crescent sun, and
  menus are pulled out of it: kshell works out where every slate is right now,
  asks lwp to lift a matching one out of the picture, and flies it forward
  until it becomes the menu. Closing throws it back into the sky.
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
- **Solitude** — the quiet one: flat dark slate, crisp hairlines and one ember.
  Panels are square, one corner folded back; they snap out of an ember
  hairline in about a tenth of a second, hard and with no overshoot, and shut
  faster still. An ember caret marks what you've picked, an ember tick sits on
  the focus border, and nothing glows, drifts or trails the pointer. Its
  wallpaper is all but still: a slate dusk with one faint ember glow on the
  horizon. Switching draws one ember line across the screen and leaves slate
  behind it.

- **Dusk** — the evening, seen from orbit: lavender into peach on a
  plum-indigo night, rose between them. Menus are born out of a star: a
  point of light ignites where the menu will be and bursts into stardust,
  and the menu opens out of it as a widening portal with a shockwave of
  light riding its edge; closing, the portal collapses back into the star,
  which flares and goes out. Each menu is a patch of deep sky — stars on
  three layers drifting at their own speeds, nebulae, the galaxy's band, a
  constellation that draws itself, a crescent moon, the odd meteor — and its
  top edge bows like a planet's horizon seen from orbit, a thin atmosphere
  lit along it and the sun coming up over it. The bar is a beam of light strung
  between two stars — each end narrows and finishes in a four-point star,
  lavender at one end, the afterglow at the other — and a strip of night
  sky: stars, a nebula band warming toward the sunset end, the Plough in the
  middle, meteors, and every few minutes a satellite drifting across. The
  focused workspace is a ringed planet with a moon on its ring, and the clock
  carries tonight's moon in its real phase. Switching workspaces goes to warp
  — the stars stream past behind the windows and each window trails a
  comet's tail. The focused window has a star on each corner, a comet that
  runs round it now and then and a shockwave of light as focus lands; the
  pointer trails stardust. Toggles' knobs are moons — a crescent off, full
  on — and the empty states are ringed planets. Its wallpaper (lwp's `dusk`)
  is the evening over a lake: mountains, a crescent moon with the old moon in
  its arms, the galaxy, fireflies and meteors. Switching jumps out of
  hyperspace into the evening (`kshell trigger dusk_fall`).

## The calm themes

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

#!/usr/bin/env python3
"""Build the calm themes' files — Dusk, Paper and Moss — from one table, and
Chameleon's neovim colorscheme, which takes its table from the wallpaper.

Each palette below makes three files: the kitty theme
(themes/kitty/<name>.conf), the neovim colorscheme
(themes/nvim/colors/<name>.lua, its highlight groups taken from Solitude's so
the two stay in step) and the Claude Code theme (themes/claude/<name>.json).
Edit a palette and run it again:

    scripts/calm-themes.py

kshell's own look for Paper and Moss is `Calm` (Sources/KShellCore/Surfaces/Calm.swift),
for Dusk its own flagship (Dusk.swift, DuskMotion.swift);
their wallpapers are lwp's `dusk`, `paper` and `moss` shaders.
"""

import json
import re
from pathlib import Path

THEMES = Path(__file__).resolve().parent.parent / "themes"

PALETTES = {
    "dusk": {
        "title": "Dusk",
        "blurb": "lavender and peach on a plum-indigo evening",
        "about": "The sky just after sunset: a deep plum-indigo ground, lavender for\n"
                 "#: anything that moves, a warm peach it runs into, rose and mint\n#: for the syntax.",
        "light": False,
        "bg": "16122a", "bg_dark": "110e21", "bg_light": "211b3a", "selection": "342b57",
        "text": "e4dcf3", "dim": "8a80a6", "comment": "6f668f", "doc": "8f86ad",
        "accent": "b39df2", "highlight": "f4ae8a", "mid": "e58fb6",
        "type": "ede7fa", "type_b": "c9bfe6",
        "keyword": "b39df2", "func": "f4ae8a", "string": "9ed4b8", "string_b": "b9e5cf",
        "number": "ebc97f", "number_b": "f4dca2", "kind": "8fb0f5", "property": "e58fb6",
        "label": "8fb0f5", "boolean": "f09a8a", "escape": "f2c38f", "operator": "b4accb",
        "punct": "9890b5", "delim": "6f668f", "special": "f08fa5", "error": "ee7d8e", "error_b": "f59aa8",
        "ansi": ["16122a", "ee7d8e", "9ed4b8", "ebc97f", "8fb0f5", "b39df2", "86d0d8", "d8d0ea",
                 "4a4166", "f59aa8", "b9e5cf", "f4dca2", "aec6fa", "cdbefa", "a8e0e6", "f2edfb"],
    },
    "paper": {
        "title": "Paper",
        "blurb": "ink and rust on warm cream paper",
        "about": "A notebook: warm cream paper, near-black ink, rust for anything\n"
                 "#: that moves and a deep ink teal it runs into; olive, ochre and\n#: plum for the syntax.",
        "light": True,
        "bg": "f4efe4", "bg_dark": "ebe4d5", "bg_light": "ede7da", "selection": "dcd1ba",
        "text": "2b2723", "dim": "8a8175", "comment": "9a9083", "doc": "7f766a",
        "accent": "b5532e", "highlight": "2f6170", "mid": "b8862c",
        "type": "1f1b18", "type_b": "4a443c",
        "keyword": "b5532e", "func": "2f6170", "string": "5e7b3a", "string_b": "72904b",
        "number": "9a6a16", "number_b": "b8862c", "kind": "3a5f8f", "property": "8b4c7a",
        "label": "3a5f8f", "boolean": "b5402e", "escape": "a2771c", "operator": "5d564d",
        "punct": "6f675c", "delim": "9a9083", "special": "a8452a", "error": "b23a2a", "error_b": "c9583f",
        "ansi": ["2b2723", "b5402e", "5e7b3a", "9a6a16", "3a5f8f", "8b4c7a", "2f7a78", "dcd1ba",
                 "8a8175", "c9583f", "72904b", "b8862c", "4f76a8", "a3628f", "3f918e", "f9f6ef"],
    },
    "moss": {
        "title": "Moss",
        "blurb": "sage and terracotta on a charcoal-green night",
        "about": "A greenhouse at night: a charcoal-green ground, sage for anything\n"
                 "#: that moves, terracotta it runs into, wheat and heather for the\n#: syntax.",
        "light": False,
        "bg": "161b17", "bg_dark": "111511", "bg_light": "1f2620", "selection": "2f3b31",
        "text": "dce2d2", "dim": "849082", "comment": "6b7569", "doc": "8e988b",
        "accent": "9dc08b", "highlight": "d88a62", "mid": "e2c98f",
        "type": "eef1e8", "type_b": "c3ccb8",
        "keyword": "d88a62", "func": "9dc08b", "string": "e2c98f", "string_b": "eedaac",
        "number": "c9a0b8", "number_b": "dabacb", "kind": "86afb8", "property": "b9c9a0",
        "label": "86afb8", "boolean": "db7663", "escape": "e0a872", "operator": "a9b0a4",
        "punct": "8e988b", "delim": "6b7569", "special": "e58a70", "error": "db7663", "error_b": "e8917f",
        "ansi": ["161b17", "db7663", "9dc08b", "e2c98f", "86afb8", "c9a0b8", "8cc4b0", "cfd6c4",
                 "434c44", "e8917f", "b7d3a7", "eedaac", "a5c6cd", "dabacb", "a9d6c6", "eef1e8"],
    },
}


def rgb(hex_):
    return tuple(int(hex_[i:i + 2], 16) for i in (0, 2, 4))


def mix(a, b, t):
    """`a` moved `t` of the way to `b`."""
    ca, cb = rgb(a), rgb(b)
    return "".join(f"{round(x + (y - x) * t):02x}" for x, y in zip(ca, cb))


def css(hex_):
    r, g, b = rgb(hex_)
    return f"rgb({r},{g},{b})"


def kitty(name, p):
    a = p["ansi"]
    names = ["black", "red", "green", "yellow", "blue", "magenta", "cyan", "white"]
    basic = "\n\n".join(f"#: {n}\ncolor{i} #{a[i].upper()}\ncolor{i + 8} #{a[i + 8].upper()}"
                        for i, n in enumerate(names))
    U = {k: v.upper() for k, v in p.items() if isinstance(v, str) and re.fullmatch(r"[0-9a-f]{6}", v)}
    return f"""# vim:ft=kitty

## name: {p['title']}
## author: custom
## license: MIT
## blurb: {p['title']} — {p['blurb']}

#: The basic colors
#: {p['about']}

foreground #{U['text']}
background #{U['bg']}
selection_foreground #{U['text']}
selection_background #{U['selection']}

#: Cursor colors

cursor #{U['accent']}
cursor_text_color #{U['bg']}

#: URL underline color when hovering with mouse

url_color #{U['highlight']}

#: kitty window border colors and terminal bell colors

active_border_color #{U['accent']}
inactive_border_color #{U['bg_light']}
bell_border_color #{U['highlight']}
visual_bell_color none

#: OS Window titlebar colors

wayland_titlebar_color system
macos_titlebar_color system

#: Tab bar colors

active_tab_foreground #{U['bg']}
active_tab_background #{U['accent']}
inactive_tab_foreground #{U['dim']}
inactive_tab_background #{U['bg_dark']}
tab_bar_background none
tab_bar_margin_color none

#: Colors for marks (marked text in the terminal)

mark1_foreground #{U['bg']}
mark1_background #{U['accent']}
mark2_foreground #{U['bg']}
mark2_background #{U['highlight']}
mark3_foreground #{U['bg']}
mark3_background #{U['mid']}

#: The basic 16 colors

{basic}
"""


def nvim(name, p):
    source = (THEMES / "nvim" / "colors" / "solitude.lua").read_text()
    body = source[source.index("local hi = vim.api.nvim_set_hl"):]
    # Solitude's single warm colour is its `ember`; here it's the accent
    keys = ["bg", "bg_dark", "bg_light", "text", "dim", "accent", "type", "type_b", "func", "string",
            "string_b", "number", "number_b", "error", "error_b", "selection", "keyword", "kind",
            "property", "label", "boolean", "escape", "comment", "doc", "operator", "punct", "delim",
            "special"]
    table = {k: p[k] for k in keys}
    table.update(accent_b=p["highlight"], info=p["dim"], info_b=p["doc"], ember=p["accent"])
    width = max(map(len, table))
    rows = "\n".join(f'  {k.ljust(width)} = "#{v}",' for k, v in table.items())
    background = "light" if p["light"] else "dark"
    return f"""-- {name}.lua — {p['title']} colorscheme
--
-- {p['title']}: {p['blurb']}. Built by kshell's scripts/calm-themes.py;
-- edit the palette there.

vim.cmd("hi clear")
if vim.fn.exists("syntax_on") then vim.cmd("syntax reset") end
vim.o.background = "{background}"
vim.g.colors_name = "{name}"

local c = {{
{rows}
}}

{body}"""


def claude(name, p):
    bg, text = p["bg"], p["text"]
    toward_text = lambda t: mix(bg, text, t)
    red, green, yellow, blue, magenta, cyan = (p["ansi"][i] for i in (1, 2, 3, 4, 5, 6))
    shimmer = lambda c: mix(c, "ffffff" if not p["light"] else "000000", 0.25)
    o = {
        "claude": p["accent"], "claudeShimmer": shimmer(p["accent"]),
        "clawd_body": p["accent"], "clawd_background": bg,
        "briefLabelClaude": p["accent"],
        "autoAccept": p["mid"], "autoAcceptShimmer": shimmer(p["mid"]),
        "skill": p["highlight"], "merged": p["kind"], "effortUltra": p["highlight"],
        "bashBorder": p["highlight"],
        "claudeBlue_FOR_SYSTEM_SPINNER": p["accent"], "claudeBlueShimmer_FOR_SYSTEM_SPINNER": shimmer(p["accent"]),
        "permission": p["highlight"], "permissionShimmer": shimmer(p["highlight"]),
        "suggestion": p["accent"], "remember": p["mid"], "planMode": cyan, "ide": p["dim"],
        "briefLabelYou": p["highlight"],
        "promptBorder": toward_text(0.25), "promptBorderShimmer": toward_text(0.45),
        "text": text, "inverseText": bg,
        "inactive": p["dim"], "inactiveShimmer": toward_text(0.7),
        "subtle": p["selection"], "background": p["dim"],
        "success": green, "error": p["error"], "warning": yellow, "warningShimmer": shimmer(yellow),
        "diffAdded": mix(bg, green, 0.18), "diffRemoved": mix(bg, red, 0.18),
        "diffAddedDimmed": mix(bg, green, 0.1), "diffRemovedDimmed": mix(bg, red, 0.1),
        "diffAddedWord": mix(bg, green, 0.42), "diffRemovedWord": mix(bg, red, 0.42),
        "userMessageBackground": p["bg_light"], "userMessageBackgroundHover": mix(p["bg_light"], text, 0.06),
        "composerSidebarBackground": p["bg_dark"], "selectionBg": p["selection"],
        "bashMessageBackgroundColor": mix(p["bg_light"], p["highlight"], 0.05),
        "memoryBackgroundColor": p["bg_light"],
        "rate_limit_fill": p["accent"], "rate_limit_empty": p["selection"],
        "fastMode": p["highlight"], "fastModeShimmer": shimmer(p["highlight"]),
        "red_FOR_SUBAGENTS_ONLY": red, "blue_FOR_SUBAGENTS_ONLY": blue, "green_FOR_SUBAGENTS_ONLY": green,
        "yellow_FOR_SUBAGENTS_ONLY": yellow, "purple_FOR_SUBAGENTS_ONLY": magenta,
        "orange_FOR_SUBAGENTS_ONLY": p["highlight"] if not p["light"] else p["accent"],
        "pink_FOR_SUBAGENTS_ONLY": p["mid"] if name == "dusk" else magenta,
        "cyan_FOR_SUBAGENTS_ONLY": cyan,
    }
    theme = {"name": p["title"], "base": "light" if p["light"] else "dark",
             "overrides": {k: css(v) for k, v in o.items()}}
    return json.dumps(theme, indent=2) + "\n"


def chameleon_nvim():
    """Chameleon's colorscheme: no palette of its own — it reads the one kshell
    writes from the wallpaper, and wears the new one whenever kshell writes it."""
    source = (THEMES / "nvim" / "colors" / "solitude.lua").read_text()
    body = source[source.index("local hi = vim.api.nvim_set_hl"):]
    keys = {k: k for k in ["bg", "bg_dark", "bg_light", "text", "dim", "accent", "type", "type_b", "func", "string",
                           "string_b", "number", "number_b", "error", "error_b", "selection", "keyword", "kind",
                           "property", "label", "boolean", "escape", "comment", "doc", "operator", "punct", "delim",
                           "special"]}
    keys.update(accent_b="highlight", info="dim", info_b="doc", ember="accent")
    fallback = PALETTES["dusk"]
    width = max(map(len, keys))
    rows = "\n".join(f'  {k.ljust(width)} = pick("{v}", "#{fallback[v]}"),' for k, v in keys.items())
    return f"""-- chameleon.lua — Chameleon colorscheme
--
-- The wallpaper's own colours. kshell reads them off the desktop and writes
-- ~/.config/kshell/chameleon.json; this wears them, and wears the new ones
-- whenever kshell writes them (the wallpaper changed under it). Built by
-- kshell's scripts/calm-themes.py: the highlight groups are Solitude's, like
-- the calm themes'. Until kshell has written any, it wears Dusk's.

vim.cmd("hi clear")
if vim.fn.exists("syntax_on") then vim.cmd("syntax reset") end

local path = vim.fn.expand("~/.config/kshell/chameleon.json")
local ok, state = pcall(function()
  return vim.json.decode(table.concat(vim.fn.readfile(path), "\\n"))
end)
local palette = (ok and type(state) == "table" and state.palette) or {{}}
local function pick(key, fallback) return palette[key] or fallback end

vim.o.background = palette.light and "light" or "dark"
vim.g.colors_name = "chameleon"

local c = {{
{rows}
}}

{body}
-- ── following the wallpaper ──────────────────────────────────────
-- kshell replaces the file when the wallpaper changes; watch for that, wear
-- the new colours, and watch the new file.
if not _G.__chameleon_watch then
  _G.__chameleon_watch = vim.uv.new_fs_event()
  local function watch()
    local w = _G.__chameleon_watch
    pcall(function() w:stop() end)
    pcall(function()
      w:start(path, {{}}, vim.schedule_wrap(function()
        vim.defer_fn(function()
          if vim.g.colors_name == "chameleon" then pcall(vim.cmd.colorscheme, "chameleon") end
          watch()
        end, 120)
      end))
    end)
  end
  watch()
end
"""


def main():
    (THEMES / "nvim" / "colors" / "chameleon.lua").write_text(chameleon_nvim())
    print("Chameleon: nvim")
    for name, p in PALETTES.items():
        (THEMES / "kitty" / f"{name}.conf").write_text(kitty(name, p))
        (THEMES / "nvim" / "colors" / f"{name}.lua").write_text(nvim(name, p))
        (THEMES / "claude" / f"{name}.json").write_text(claude(name, p))
        print(f"{p['title']}: kitty, nvim, claude")


if __name__ == "__main__":
    main()

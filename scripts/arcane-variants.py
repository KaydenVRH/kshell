#!/usr/bin/env python3
"""Build Arcane's colour variants from Arcane's own theme files.

Each variant is Arcane recoloured: the kitty theme, the neovim colorscheme and
the Claude Code theme are rewritten colour by colour from the table below, so
they stay in step with Arcane whenever it changes. Run it after editing any of
themes/*/arcane.*:

    scripts/arcane-variants.py

Colours Arcane uses that the table doesn't name (Claude's shimmers, mostly)
take the hue shift of the nearest named colour. Errors, successes, warnings,
diffs and the terminal's red/green/yellow/blue/magenta/cyan keep their meaning
and are left alone, unless a variant's `plain` table says otherwise. The
wallpapers are lwp's `arcane-<variant>` shaders.
"""

import colorsys
import re
from pathlib import Path

THEMES = Path(__file__).resolve().parent.parent / "themes"

# Arcane's colours, and what each variant wears in their place.
VARIANTS = {
    "bloodmoon": {
        "title": "Bloodmoon",
        "blurb": "crimson spellfire on a wine-dark night, amber highlights, lilac sparks",
        "words": {"violet": "crimson", "an indigo": "a wine", "indigo": "wine", "rose": "amber",
                  "lavender": "blush", "spectral cyan": "lilac", "crimson": "scarlet"},
        "map": {
            "0d0716": "16060b", "08040f": "0e0307", "170d26": "240c14", "2a1745": "45142a",
            "2a1d3d": "3d1d27", "3d2b57": "572b3a", "ecdfff": "ffe3e8", "f2e6ff": "ffedf0",
            "ffe3f6": "fff0de", "b56cff": "ff4f6e", "d7a6ff": "ff9aae", "9d8cff": "ff8f7a",
            "c2b6ff": "ffc0b3", "ff9fdc": "ffb86b", "ffc6ec": "ffd6a6", "ff7ad9": "ffb86b",
            "ffa8e8": "ffd6a6", "7df0ff": "b98cff", "b8f8ff": "d9c2ff", "6f5a8f": "8f5a68",
            "957cb8": "b47f8c", "7d6a9e": "9e6a78",
        },
    },
    "verdant": {
        "title": "Verdant",
        "blurb": "fey jade on a forest night, gold highlights, rose sparks",
        "words": {"violet": "jade", "an indigo": "a forest", "indigo": "forest", "rose": "gold",
                  "lavender": "mint", "spectral cyan": "fey rose"},
        "map": {
            "0d0716": "05120d", "08040f": "030a07", "170d26": "0b1f17", "2a1745": "143a2b",
            "2a1d3d": "1d3d30", "3d2b57": "2b5745", "ecdfff": "ddfbee", "f2e6ff": "eefff7",
            "ffe3f6": "fff6de", "b56cff": "3fe0a0", "d7a6ff": "96f2cb", "9d8cff": "7fd0ff",
            "c2b6ff": "b8e6ff", "ff9fdc": "f5c76b", "ffc6ec": "fae0a8", "ff7ad9": "f5c76b",
            "ffa8e8": "fae0a8", "7df0ff": "ff9fcf", "b8f8ff": "ffc6e2", "6f5a8f": "4f7d6b",
            "957cb8": "7fa796", "7d6a9e": "5f8a78",
        },
    },
    "moonsteel": {
        "title": "Moonsteel",
        "blurb": "steel-blue spellglow on a graphite night, sand highlights, sage sparks",
        "words": {"violet": "steel blue", "an indigo": "a graphite", "indigo": "graphite", "rose": "sand",
                  "lavender": "silver", "spectral cyan": "sage", "crimson": "red"},
        "map": {
            "0d0716": "0a0d12", "08040f": "06080b", "170d26": "121821", "2a1745": "1f2a38",
            "2a1d3d": "232b36", "3d2b57": "354050", "ecdfff": "e1e7ee", "f2e6ff": "eef2f6",
            "ffe3f6": "f3ead8", "b56cff": "6f9fd8", "d7a6ff": "a9c6ea", "9d8cff": "6fc2c6",
            "c2b6ff": "b3e1e3", "ff9fdc": "d9b98c", "ffc6ec": "ead5b2", "ff7ad9": "d9b98c",
            "ffa8e8": "ead5b2", "7df0ff": "9ccf9f", "b8f8ff": "c9e8ca", "6f5a8f": "58667a",
            "957cb8": "8593a6", "7d6a9e": "66748a",
        },
        # The quiet one: even the colours with a meaning of their own lose
        # their pink. Errors and removed diffs go plain red...
        "plain": {
            "ff5c8a": "e8605a", "ff8aaa": "f2918b", "4c1d34": "4a2224", "2f1326": "2e1618",
            "9e3a5c": "a14a45",
        },
        # ...and the terminal's magenta a dusty slate, its blue a plain blue.
        "ansi": {"ff7ad9": "9c96b8", "ffa8e8": "bdb8d4", "8b7dff": "6e9cf0", "b3a8ff": "a8c4f5"},
    },
}

# Colours that mean something on their own: left as they are.
KEEP = {"ff5c8a", "ff8aaa", "7dffc4", "a8ffd9", "ffd27d", "ffe4a8", "ffe2aa", "ffffff"}
CLAUDE_KEEP = re.compile(r"^(error|success|warning|diff|.*_FOR_SUBAGENTS_ONLY)")
# kitty's ANSI colours (not the blacks and whites, which carry the night)
KITTY_ANSI = re.compile(r"^color(1|2|3|4|5|6|9|10|11|12|13|14)\s")


def hls(hex6):
    r, g, b = (int(hex6[i:i + 2], 16) / 255 for i in (0, 2, 4))
    return colorsys.rgb_to_hls(r, g, b)


def recolour(hex6, mapping, kept=None):
    """A colour's stand-in: named, or shifted like the nearest named colour."""
    hex6 = hex6.lower()
    if kept and hex6 in kept:
        return kept[hex6]
    if hex6 in mapping:
        return mapping[hex6]
    if hex6 in KEEP:
        return hex6
    h, l, s = hls(hex6)
    if s < 0.15:
        return hex6
    # the nearest named colour by hue, among those that have one
    named = [(k, v) for k, v in mapping.items() if hls(k)[2] > 0.3 and hls(k)[1] > 0.3]
    source, target = min(named, key=lambda kv: min(abs(hls(kv[0])[0] - h), 1 - abs(hls(kv[0])[0] - h)))
    sh, _, ss = hls(source)
    th, _, ts = hls(target)
    r, g, b = colorsys.hls_to_rgb((h + th - sh) % 1, l, min(1, s * ts / max(ss, 1e-3)))
    return "".join(f"{round(c * 255):02x}" for c in (r, g, b))


def reword(text, words):
    # one pass, so "violet" → "crimson" isn't then turned into "scarlet"
    pattern = re.compile("|".join(sorted(map(re.escape, words), key=len, reverse=True)), re.I)

    def swap(m):
        new = words[m.group(0).lower()]
        return new[0].upper() + new[1:] if m.group(0)[0].isupper() else new
    return pattern.sub(swap, text)


def plain(text, v):
    """Only the variant's `plain` and `ansi` stand-ins, for the terminal's colours."""
    table = {**v.get("plain", {}), **v.get("ansi", {})}
    return re.sub(r"#([0-9a-fA-F]{6})\b",
                  lambda m: "#" + table.get(m.group(1).lower(), m.group(1).lower()), text)


def hexes(text, mapping, kept=None):
    return re.sub(r"#([0-9a-fA-F]{6})\b",
                  lambda m: "#" + recolour(m.group(1), mapping, kept) if m.group(1).islower()
                  else "#" + recolour(m.group(1), mapping, kept).upper(), text)


def kitty(slug, v):
    lines = []
    for line in (THEMES / "kitty/arcane.conf").read_text().split("\n"):
        if line.startswith("## name:"):
            line = f"## name: Arcane {v['title']}"
        elif line.startswith("## blurb:"):
            line = f"## blurb: Arcane {v['title']} — {v['blurb']}"
        elif line.startswith("#:"):
            line = reword(line, v["words"])
        line = plain(line, v) if KITTY_ANSI.match(line) else hexes(line, v["map"], v.get("plain"))
        lines.append(line)
    (THEMES / f"kitty/arcane-{slug}.conf").write_text("\n".join(lines))


def nvim(slug, v):
    text = (THEMES / "nvim/colors/arcane.lua").read_text()
    head, sep, body = text.partition('vim.cmd("hi clear")')
    head = head.replace("arcane.lua", f"arcane-{slug}.lua")
    text = reword(head, v["words"]) + sep + body
    text = text.replace('colors_name = "arcane"', f'colors_name = "arcane-{slug}"')
    # the palette's comments name the colours
    text = re.sub(r"(=\s*\"#[0-9a-f]{6}\",\s*-- )(.*)", lambda m: m.group(1) + reword(m.group(2), v["words"]), text)
    (THEMES / f"nvim/colors/arcane-{slug}.lua").write_text(hexes(text, v["map"], v.get("plain")))


def claude(slug, v):
    lines = []
    for line in (THEMES / "claude/arcane.json").read_text().split("\n"):
        m = re.match(r'(\s*"([^"]+)":\s*"rgb\()(\d+),(\d+),(\d+)(\).*)', line)
        if m:
            old = "".join(f"{int(c):02x}" for c in m.group(3, 4, 5))
            kept = v.get("plain", {})
            if m.group(2).endswith("_FOR_SUBAGENTS_ONLY"):
                # the subagents' colours are the terminal's, named
                kept = {**kept, **v.get("ansi", {})}
            if CLAUDE_KEEP.match(m.group(2)) and old not in kept:
                lines.append(line)
                continue
            new = recolour(old, v["map"], kept)
            line = m.group(1) + ",".join(str(int(new[i:i + 2], 16)) for i in (0, 2, 4)) + m.group(6)
        lines.append(line.replace('"name": "Arcane"', f'"name": "Arcane {v["title"]}"'))
    (THEMES / f"claude/arcane-{slug}.json").write_text("\n".join(lines))


for slug, variant in VARIANTS.items():
    kitty(slug, variant)
    nvim(slug, variant)
    claude(slug, variant)
    print(f"arcane-{slug}: kitty, nvim, claude")

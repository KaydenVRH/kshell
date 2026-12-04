#!/usr/bin/env python3
"""Build the trademark themes' colour variants from the themes' own files.

Each variant is its family recoloured (Arcane Moonsteel is Arcane, Phosphor
Ultraviolet is Phosphor, Tempest Supercell is Tempest, Neon Violet is Neon):
the kitty theme, the neovim colorscheme and the Claude Code theme are rewritten
colour by colour from the tables below, so they stay in step with their family
whenever it changes. Run it after editing any of themes/*/arcane.*,
themes/*/phosphor.*, themes/*/tempest.* or themes/*/neon.*:

    scripts/theme-variants.py

Colours Arcane uses that the table doesn't name (Claude's shimmers, mostly)
take the hue shift of the nearest named colour. Errors, successes, warnings,
diffs and the terminal's red/green/yellow/blue/magenta/cyan keep their meaning
and are left alone, unless a variant's `plain` table says otherwise. The
wallpapers are lwp's `<family>-<variant>` shaders.
"""

import colorsys
import re
from pathlib import Path

THEMES = Path(__file__).resolve().parent.parent / "themes"

# Arcane's colours, and what each variant wears in their place.
ARCANE = {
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

# Phosphor's.
PHOSPHOR = {
    "ultraviolet": {
        "title": "Ultraviolet",
        "blurb": "a hot-pink phosphor and its blush of afterglow on a violet-black tube, an ultraviolet lamp",
        "words": {"green-screen": "pink-screen", "p1 phosphor": "hot-pink phosphor", "p1 green": "hot pink",
                  "a cooler green": "orchid", "the amber warning lamp": "the ultraviolet lamp",
                  "teal": "periwinkle"},
        "map": {
            "020a05": "0a0209", "010603": "060106", "0a1f12": "1f0a1c", "06140a": "14060f",
            "0f2a18": "2a0f26", "0f3a1e": "3a0f34", "b4f5c6": "f5c6ec", "2e6b44": "6b2e63",
            "4f8f66": "8f4f87", "3f8a5a": "8a3f80", "39ff7a": "ff4fd8", "8cffb0": "ff9ce8",
            "c8ffd8": "ffd0f4", "e8fff0": "fdeaff", "e8ffef": "fdeaff", "7affc8": "c08cff",
            "b8ffe2": "e0c8ff", "ffb000": "a070ff", "ffd066": "c9a8ff", "4ad6c2": "8c9cff",
            "8aebdd": "b9c2ff",
        },
        # The terminal's colours keep their meaning, but its magenta (Phosphor
        # wears lime there) turns pink.
        "ansi": {"b4e85a": "ff4fd8", "d0f590": "ff9ce8"},
    },
}

# Tempest's.
TEMPEST = {
    "supercell": {
        "title": "Supercell",
        "blurb": "a violet supercell: plasma violet charge, orchid rain, cyan bolts",
        "words": {"electric blue": "plasma violet", "storm blue": "plasma violet", "rain cyan": "orchid",
                  "bolt yellow": "bolt cyan", "plasma violet": "hot pink", "a black sea": "a violet sea"},
        "map": {
            "050816": "0c0618", "03040c": "07030e", "0e1630": "1a0f33", "1a2550": "2a1a55",
            "0b1128": "120a26", "3a4a7a": "55407f", "1b2c5a": "33205e", "e4ecff": "efe6ff",
            "5a6a9e": "7a64a6", "6a7ab0": "8b76bb", "7a849c": "8a7f9e", "eef2ff": "f5eeff",
            "5ca8ff": "b27cff", "9ccbff": "d6b8ff", "7fd6ff": "ff8ad8", "b0e7ff": "ffc2ec",
            "ffe45c": "7ff0ff", "fff09a": "c2f8ff", "a873ff": "ff6fd0", "dcc4ff": "ffc4ec",
        },
    },
    "firestorm": {
        "title": "Firestorm",
        "blurb": "dry lightning over a wildfire: ember orange, amber rain, ice-white bolts",
        "words": {"electric blue": "ember orange", "storm blue": "ember orange", "rain cyan": "amber",
                  "bolt yellow": "ice blue", "plasma violet": "orchid", "a black sea": "a burning ridge"},
        "map": {
            "050816": "140805", "03040c": "0b0403", "0e1630": "2a120c", "1a2550": "3d1a12",
            "0b1128": "1c0b07", "3a4a7a": "6b3a2c", "1b2c5a": "4a1f14", "e4ecff": "ffe9e0",
            "5a6a9e": "a06a5a", "6a7ab0": "b07a6a", "7a849c": "9c847a", "eef2ff": "fff1e6",
            "5ca8ff": "ff6a3d", "9ccbff": "ffaa85", "7fd6ff": "ffb86b", "b0e7ff": "ffe0a8",
            "ffe45c": "9fdfff", "fff09a": "cdefff", "a873ff": "e07bff", "dcc4ff": "f2c4ff",
        },
    },
    "aurora": {
        "title": "Aurora",
        "blurb": "a polar storm under the aurora: aurora green, sky-blue rain, pink bolts",
        "words": {"electric blue": "aurora green", "storm blue": "aurora green", "rain cyan": "sky blue",
                  "bolt yellow": "bolt pink", "plasma violet": "violet", "a black sea": "a polar sea"},
        "map": {
            "050816": "03120f", "03040c": "020a08", "0e1630": "0a2620", "1a2550": "123a32",
            "0b1128": "06171a", "3a4a7a": "2f6a5c", "1b2c5a": "154238", "e4ecff": "e2fff5",
            "5a6a9e": "5a9e8c", "6a7ab0": "6ab0a0", "7a849c": "7a9c94", "eef2ff": "eefff8",
            "5ca8ff": "3df5b5", "9ccbff": "9cfbd8", "7fd6ff": "7fb8ff", "b0e7ff": "b0d4ff",
            "ffe45c": "ff8fd8", "fff09a": "ffc4ec", "a873ff": "b98cff", "dcc4ff": "dcc8ff",
        },
    },
}

# Neon's.
NEON = {
    "violet": {
        "title": "Violet",
        "blurb": "electric violet and orchid on violet-black, sunset yellow",
        "words": {"hot magenta": "electric violet", "electric cyan": "orchid", "purple-black": "violet-black",
                  "electric\n-- cyan": "orchid\n--"},
        "map": {
            "0b0418": "0d0320", "070210": "080114", "160a2b": "1a0a33", "2b1640": "2f1450",
            "43285e": "4a2870", "3a1250": "3d1070", "f5e6ff": "f1e4ff", "fff0fa": "f8f0ff",
            "7a5c99": "8060a8", "9d7fbf": "a387cc", "ff2e97": "a83aff", "ff6bb5": "c47bff",
            "00f0ff": "e479ff", "7af8ff": "f0b3ff", "66f6ff": "eca6ff", "03a9ba": "a14fb8",
            "5c7cff": "7466ff", "8fa5ff": "a397ff", "b6c4ff": "c9c0ff",
        },
        # The terminal's colours keep their meaning, but its magenta turns
        # violet with the signs.
        "ansi": {"ff2e97": "a83aff", "ff6bb5": "c47bff"},
    },
}

# Each family: its files' name, what it's called, the colours that mean
# something on their own (left as they are), and its variants.
FAMILIES = {
    "arcane": ("Arcane", {"ff5c8a", "ff8aaa", "7dffc4", "a8ffd9", "ffd27d", "ffe4a8", "ffe2aa", "ffffff"}, ARCANE),
    "phosphor": ("Phosphor", {"ff5f4a", "ff8a78", "ffffff"}, PHOSPHOR),
    "tempest": ("Tempest", {"ff6b7a", "ff98a3", "7fd8a8", "a8eac8", "ffffff"}, TEMPEST),
    "neon": ("Neon", {"ff3b3b", "ff6e6e", "3dffb0", "8affd2", "ffd23f", "ffe48a", "ffe282", "ff9e3d", "ffc27a",
                      "ffffff"}, NEON),
}
CLAUDE_KEEP = re.compile(r"^(error|success|warning|diff|.*_FOR_SUBAGENTS_ONLY)")
# kitty's ANSI colours (not the blacks and whites, which carry the night)
KITTY_ANSI = re.compile(r"^color(1|2|3|4|5|6|9|10|11|12|13|14)\s")


def hls(hex6):
    r, g, b = (int(hex6[i:i + 2], 16) / 255 for i in (0, 2, 4))
    return colorsys.rgb_to_hls(r, g, b)


def recolour(hex6, mapping, kept=None, keep=()):
    """A colour's stand-in: named, or shifted like the nearest named colour."""
    hex6 = hex6.lower()
    if kept and hex6 in kept:
        return kept[hex6]
    if hex6 in mapping:
        return mapping[hex6]
    if hex6 in keep:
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
        # capitalised like the word it replaces (not like a code such as "P1")
        was = m.group(0)
        return new[0].upper() + new[1:] if was[0].isupper() and not was.split()[0].isupper() else new
    return pattern.sub(swap, text)


def plain(text, v):
    """Only the variant's `plain` and `ansi` stand-ins, for the terminal's colours."""
    table = {**v.get("plain", {}), **v.get("ansi", {})}
    return re.sub(r"#([0-9a-fA-F]{6})\b",
                  lambda m: "#" + table.get(m.group(1).lower(), m.group(1).lower()), text)


def hexes(text, mapping, kept=None, keep=()):
    return re.sub(r"#([0-9a-fA-F]{6})\b",
                  lambda m: "#" + recolour(m.group(1), mapping, kept, keep) if m.group(1).islower()
                  else "#" + recolour(m.group(1), mapping, kept, keep).upper(), text)


def kitty(family, slug, v):
    name, keep, _ = FAMILIES[family]
    lines = []
    for line in (THEMES / f"kitty/{family}.conf").read_text().split("\n"):
        if line.startswith("## name:"):
            line = f"## name: {name} {v['title']}"
        elif line.startswith("## blurb:"):
            line = f"## blurb: {name} {v['title']} — {v['blurb']}"
        elif line.startswith("#:"):
            line = reword(line, v["words"])
        line = plain(line, v) if KITTY_ANSI.match(line) else hexes(line, v["map"], v.get("plain"), keep)
        lines.append(line)
    (THEMES / f"kitty/{family}-{slug}.conf").write_text("\n".join(lines))


def nvim(family, slug, v):
    _, keep, _ = FAMILIES[family]
    text = (THEMES / f"nvim/colors/{family}.lua").read_text()
    head, sep, body = text.partition('vim.cmd("hi clear")')
    head = head.replace(f"{family}.lua", f"{family}-{slug}.lua")
    text = reword(head, v["words"]) + sep + body
    text = text.replace(f'colors_name = "{family}"', f'colors_name = "{family}-{slug}"')
    # the palette's comments name the colours
    text = re.sub(r"(=\s*\"#[0-9a-f]{6}\",\s*-- )(.*)", lambda m: m.group(1) + reword(m.group(2), v["words"]), text)
    (THEMES / f"nvim/colors/{family}-{slug}.lua").write_text(hexes(text, v["map"], v.get("plain"), keep))


def claude(family, slug, v):
    name, keep, _ = FAMILIES[family]
    lines = []
    for line in (THEMES / f"claude/{family}.json").read_text().split("\n"):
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
            new = recolour(old, v["map"], kept, keep)
            line = m.group(1) + ",".join(str(int(new[i:i + 2], 16)) for i in (0, 2, 4)) + m.group(6)
        lines.append(line.replace(f'"name": "{name}"', f'"name": "{name} {v["title"]}"'))
    (THEMES / f"claude/{family}-{slug}.json").write_text("\n".join(lines))


for family, (_, _, variants) in FAMILIES.items():
    for slug, variant in variants.items():
        kitty(family, slug, variant)
        nvim(family, slug, variant)
        claude(family, slug, variant)
        print(f"{family}-{slug}: kitty, nvim, claude")

#!/usr/bin/env python3
"""Build the trademark themes' colour variants from the themes' own files.

Each variant is its family recoloured (Arcane Moonsteel is Arcane, Phosphor
Ultraviolet is Phosphor, Tempest Supercell is Tempest, Neon Violet is Neon):
the kitty theme, the neovim colorscheme and the Claude Code theme are rewritten
colour by colour from the tables below, so they stay in step with their family
whenever it changes. Run it after editing any of themes/*/arcane.*,
themes/*/phosphor.*, themes/*/tempest.*, themes/*/neon.*, themes/*/eclipse.* or
themes/*/astral.*:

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

# Arcane's colours, and what each variant wears in their place. ("181024" is
# kitty's background, a shade over the panels' tint so that at opacity 0.76 it
# lands on an Arcane panel's colour: each variant's was measured the same way.)
ARCANE = {
    "bloodmoon": {
        "title": "Bloodmoon",
        "blurb": "crimson spellfire on a wine-dark night, amber highlights, lilac sparks",
        "words": {"violet": "crimson", "an indigo": "a wine", "indigo": "wine", "rose": "amber",
                  "lavender": "blush", "spectral cyan": "lilac", "crimson": "scarlet"},
        "map": {
            "0d0716": "16060b", "181024": "221015", "08040f": "0e0307", "170d26": "240c14", "2a1745": "45142a",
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
            "0d0716": "05120d", "181024": "111e1a", "08040f": "030a07", "170d26": "0b1f17", "2a1745": "143a2b",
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
            "0d0716": "0a0d12", "181024": "161a21", "08040f": "06080b", "170d26": "121821", "2a1745": "1f2a38",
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

# Eclipse's: its other skies (lwp's eclipse-* shaders).
ECLIPSE = {
    "bloodmoon": {
        "title": "Blood Moon",
        "blurb": "a lunar eclipse: copper and crimson on a wine-black night, rose-silver moonlight",
        "words": {"the sun's gold": "the blood moon's copper", "gold": "copper", "moonlight blue": "rose", "the corona's ember": "crimson", "midnight": "wine-black", "moonlit": "rose-lit"},
        "map": {"e9c46a": "e8734a", "f5dc9c": "f5b096", "f1d99e": "f5b39a", "c8d3f5": "f2c4c4", "e1e7fb": "fae1e1", "a9bcff": "e89aa8", "cdd8ff": "f5c2cb", "ff9e5e": "ffb07a", "ffc29a": "ffcfa8", "f4f1e8": "fbeee8", "e6e9f5": "f5e4e4", "6a7193": "8a5a62", "8d94b8": "b08890", "070a18": "12060a", "04060f": "0b0306", "0f1426": "1f0c12", "1c2340": "3a1420", "0d0c0a": "100606", "1b1914": "1f1010", "46402f": "4a2a2a", "2e2817": "3a1a18", "fff6dc": "ffe6dc", "b8c8ff": "f0b8c4", "8fa8ff": "e07a8f", "c9a0ff": "d98cc4", "ddc4ff": "ecc0e0", "9ee7ff": "f5b88a", "c6f2ff": "fad6b8"},
    },
    "annular": {
        "title": "Ring of Fire",
        "blurb": "an annular eclipse: flame orange and red on a smoke-black dusk, a pale flame for the light",
        "words": {"the sun's gold": "the ring's flame orange", "gold": "flame orange", "moonlight blue": "amber", "the corona's ember": "red", "midnight": "smoke-black", "moonlit": "flame-lit"},
        "map": {"e9c46a": "ff8a3d", "f5dc9c": "ffbf8a", "f1d99e": "ffc28d", "c8d3f5": "ffd9a8", "e1e7fb": "ffe9cc", "a9bcff": "ffcf7a", "cdd8ff": "ffe2a8", "ff9e5e": "ff4d2e", "ffc29a": "ff8a70", "f4f1e8": "fff3e6", "e6e9f5": "fbebdd", "6a7193": "8c6a55", "8d94b8": "b0927e", "070a18": "120804", "04060f": "0a0402", "0f1426": "1f100a", "1c2340": "3d1d10", "0d0c0a": "110805", "1b1914": "1f140f", "46402f": "4d3626", "2e2817": "3d2214", "fff6dc": "fff1e0", "b8c8ff": "ffc8a0", "8fa8ff": "ff9a5c", "c9a0ff": "ff8fa8", "ddc4ff": "ffc4d0", "9ee7ff": "ffd07a", "c6f2ff": "ffe6b0"},
    },
    "aurora": {
        "title": "Aurora",
        "blurb": "an eclipse over an ice world: aurora mint and its violet fringe on a polar night, ice for the light",
        "words": {"the sun's gold": "the aurora's mint", "gold": "mint", "moonlight blue": "violet", "the corona's ember": "pale gold", "midnight": "polar", "moonlit": "ice-lit"},
        "map": {"e9c46a": "6ff2c2", "f5dc9c": "aaf7dc", "f1d99e": "a6f5d8", "c8d3f5": "b7e6ff", "e1e7fb": "dcf3ff", "a9bcff": "c09cff", "cdd8ff": "dcc6ff", "ff9e5e": "ffd27d", "ffc29a": "ffe3a8", "f4f1e8": "eefcf8", "e6e9f5": "e3f6f5", "6a7193": "5f8a8c", "8d94b8": "86aeb0", "070a18": "03111a", "04060f": "020a10", "0f1426": "0a1f26", "1c2340": "123a40", "0d0c0a": "040e12", "1b1914": "0d1c20", "46402f": "2a4a4a", "2e2817": "15333a", "fff6dc": "e8fff8", "b8c8ff": "b8e2ff", "8fa8ff": "7fb8ff", "c9a0ff": "c09cff", "ddc4ff": "dcc6ff", "9ee7ff": "7fffd4", "c6f2ff": "b8fff0"},
    },
    "binary": {
        "title": "Binary",
        "blurb": "two suns: warm gold and a blue-white companion on a midnight sky",
        "words": {"the sun's gold": "the eclipsed sun's gold", "moonlight blue": "the companion's blue", "the corona's ember": "coral"},
        "map": {"e9c46a": "ffc86b", "f5dc9c": "ffe0a6", "f1d99e": "ffdea3", "c8d3f5": "8fc2ff", "e1e7fb": "c2dcff", "a9bcff": "7fd0ff", "cdd8ff": "b2e2ff", "ff9e5e": "ff7f6b", "ffc29a": "ffb0a3", "f4f1e8": "f4f6fb", "e6e9f5": "e6ecf8", "6a7193": "6a7a99", "8d94b8": "8d9cba", "070a18": "060a16", "04060f": "04060e", "0f1426": "0e1425", "1c2340": "1a2442", "0d0c0a": "0a0c10", "1b1914": "161a22", "46402f": "3a4250", "2e2817": "26303f", "fff6dc": "f2f6ff", "b8c8ff": "b8d4ff", "8fa8ff": "6fa8ff", "c9a0ff": "c9a0ff", "ddc4ff": "ddc4ff", "9ee7ff": "9ee7ff", "c6f2ff": "c6f2ff"},
    },
}

# Astral's: its other skies (lwp's astral-* shaders).
ASTRAL = {
    "supernova": {
        "title": "Supernova",
        "blurb": "the star gone off: white-hot amber and crimson on a wine-dark night",
        "words": {"starlight blue": "amber", "blue starlight": "amber light", "hydrogen rose": "crimson", "oxygen teal": "pale gold", "deep night": "wine-dark night", "cold white": "hot white", "a warm star": "coral"},
        "map": {"8fb4ff": "ffae57", "c0d5ff": "ffd3a1", "bcd2ff": "ffd09c", "f29fd5": "ff6b70", "f9cdea": "ffb0b0", "7cf0d4": "ffdc8f", "b4f7e6": "ffebbd", "ffc58a": "ff9a7a", "ffdcb8": "ffc4b0", "dbe5ff": "ffe9d6", "eaf0ff": "fff0e6", "66709c": "946a62", "8b95c0": "b98d84", "060818": "14070a", "04050f": "0c0406", "0e1230": "261014", "1e2650": "47202a", "090a18": "130809", "171a2e": "261416", "3a4168": "573433", "252c56": "4a2420", "f4f7ff": "fff6ee", "b3c6ff": "ffc49a", "7f9dff": "ff9e6b", "262b4a": "432626", "10132a": "200d10"},
    },
    "pulsar": {
        "title": "Pulsar",
        "blurb": "a neutron star's emerald and violet ice on a sea-dark night",
        "words": {"starlight blue": "emerald", "blue starlight": "emerald light", "hydrogen rose": "violet ice", "oxygen teal": "pale blue", "deep night": "sea-dark night"},
        "map": {"8fb4ff": "5ce6c0", "c0d5ff": "a6f5de", "bcd2ff": "a1f3da", "f29fd5": "a59cff", "f9cdea": "d0cbff", "7cf0d4": "7ccbff", "b4f7e6": "b8e2ff", "ffc58a": "f5d58a", "ffdcb8": "fae8b8", "dbe5ff": "d9faf2", "eaf0ff": "e6fbf6", "66709c": "567f82", "8b95c0": "7ea6a8", "060818": "031214", "04050f": "020b0c", "0e1230": "0a2226", "1e2650": "123c40", "090a18": "051013", "171a2e": "0f2024", "3a4168": "2b4d50", "252c56": "163c3e", "f4f7ff": "effffb", "b3c6ff": "a8d4ff", "7f9dff": "72aeff", "262b4a": "183335", "10132a": "08191c"},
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
    "eclipse": ("Eclipse", {"ff6b6b", "ff9a9a", "9fe0b0", "c4f0d0", "ffffff"}, ECLIPSE),
    "astral": ("Astral", {"ff6b6b", "ff9a9a", "9fe0b0", "c4f0d0", "ffffff"}, ASTRAL),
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

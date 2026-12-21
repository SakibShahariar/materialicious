#!/usr/bin/env python3
"""Extract Material Symbols glyph outlines used by the ii file manager.

Reads KIND_MAP icon names from the Quickshell config, pulls their codepoints
from material_symbols.json, instantiates the Material Symbols Rounded variable
font at FILL=1/wght=400/opsz=24, and writes normalized SVG paths to
symbols.json. Requires fontTools (use a venv, e.g. /tmp/opencode/ftenv).
"""
import json
import os
import re

from fontTools.pens.boundsPen import BoundsPen
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

II = os.path.expanduser("~/.config/quickshell/ii")
FONT = "/usr/share/fonts/ttf-material-symbols-variable/MaterialSymbolsRounded[FILL,GRAD,opsz,wght].ttf"
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "symbols.json")

# Glyph box inside the 120x96 file card.
CX, CY, TARGET = 58.5, 52.0, 30.0


def kind_icon_names():
    src = open(os.path.join(II, "apps/filemanager/FileManagerFormat.js")).read()
    names = set(re.findall(r'icon:\s*"([a-z0-9_]+)"', src))
    # Also cover the glyphs the folder art uses.
    names.update({"folder", "download", "code_blocks", "desktop_windows"})
    return sorted(names)


def main():
    meta = json.load(open(os.path.join(II, "assets/data/material_symbols.json")))
    cps = {m["n"]: m["cp"] for m in meta}

    font = TTFont(FONT)
    font = instantiateVariableFont(font, {"FILL": 1, "wght": 400, "opsz": 24, "GRAD": 0})
    glyphset = font.getGlyphSet()
    cmap = font.getBestCmap()

    out = {}
    missing = []
    for name in kind_icon_names():
        cp = cps.get(name)
        glyph = cmap.get(cp) if cp else None
        if not glyph:
            missing.append(name)
            continue
        bounds_pen = BoundsPen(glyphset)
        glyphset[glyph].draw(bounds_pen)
        if bounds_pen.bounds is None:
            missing.append(name)
            continue
        xmin, ymin, xmax, ymax = bounds_pen.bounds
        w, h = xmax - xmin, ymax - ymin
        scale = TARGET / max(w, h)
        cx, cy = (xmin + xmax) / 2, (ymin + ymax) / 2
        transform = (f"translate({CX:g} {CY:g}) scale({scale:.5f} {-scale:.5f}) "
                     f"translate({-cx:.3f} {-cy:.3f})")
        path = SVGPathPen(glyphset)
        glyphset[glyph].draw(path)
        out[name] = {"d": path.getCommands(), "transform": transform}

    json.dump(out, open(OUT, "w"), indent=1, sort_keys=True)
    print(f"wrote {len(out)} symbols to {OUT}")
    if missing:
        print("missing:", ", ".join(missing))


if __name__ == "__main__":
    main()

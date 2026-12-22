#!/usr/bin/env python3
"""
Materialicious duotone icon generator
====================================

Generates the Material-Grad theme: a duotone re-paint of Material-Solo's
flat accent app icons, in the style of Omarchy's `icon-mono.sh`: instead of
painting every app icon one flat accent colour, each icon keeps its internal
light/dark structure and that structure is remapped onto a two-colour ramp.

The source is a flat monochrome SVG set. For every distinct fill/stroke
colour in the SVG we compute its relative luminance (Rec.709) and remap it
onto dark -> (accent) -> light, where:

  dark  = ink / deep tone  (the panel frame colour, kept in the palette)
  light = accent           (what the dock/theme foreground should carry)

Black artwork (shadows, outlines) lands on `dark`; white/highlights land on
`light`; mid tones spread between them through an S-curve, so a red/green/blue
logo becomes a tonal sculpture of the palette instead of a flat stamp.

Output is written next to the input as `<name>.mono.svg` (or into --outdir),
and the coat of original colours is never modified.

USAGE
-----
    mono-icons.py --dark #000000 --light #c9bfff [--radius 0.5]
                   [--outdir dir] svg1 [svg2 ...]

    mono-icons.py --dark #1a2733 --light #c9bfff --out ./Material-Mono/apps/scalable \
        apps/scalable/org.gnome.Nautilus.svg apps/scalable/firefox.svg

Colour mapping
--------------
    lum = 0.2126 R + 0.7152 G + 0.0722 B      (linear, but on the sRGB value
                                              so it matches human-perceived
                                              "how light is this swatch")
    t   = smoothstep(0, 1, (lum - dark_lum) / (1 - dark_lum))   # 0..1
    t   = s_curve(t)         # sharpen the body/detail boundary
    out = lerp(dark, light, t)

`--radius` (default 0.5) controls the S-curve knee: 0 = linear ramp,
larger = more contrast between body and detail. Values 0.3..0.7 look best.

Only `#rgb`, `#rrggbb`, `#rgba` and `#rrggbbaa` (alpha preserved),
`rgb(r,g,b)` and `rgba(r,g,b,a)` (alpha preserved) fills/strokes are
remapped, plus gradient `stop-color`s (style or attribute form) so
gradient-bearing artwork is recolored onto the ramp too instead of leaking
the source palette. `currentColor` and `url(#...)` layer refs are left as-is,
but the gradient <stop> colors they resolve to are remapped. Named CSS colors,
`hsl()`/`hsla()`, modern space-separated color functions, and other
unsupported color syntax are left unchanged and reported as warnings so
source colors do not fail silently.

Outputs are never overwritten unless `--force` is given. `--check` writes
nothing and reports whether existing `<name>.mono.svg` outputs already match
what the current inputs and options would generate, so deterministic
regeneration can be verified locally or in CI. `--outdir` is validated (and
created) before any input is processed. In `--jobs` mode, per-job flags are
parsed strictly: unknown, duplicated, or out-of-range flags fail that job
with the jobs-file line number instead of being silently ignored.

`--autoscale` (recommended): instead of mapping every icon onto the same
global dark/light scale, each icon's brightest colour is stretched to the
light end and its darkest to the dark end. This keeps foreground/background
contrast consistent across icons even when the source art is all-mid-tone
(e.g. a white glyph on a light-blue Telegram circle). Without it, those two
tones collapse together near the light end.
"""

import argparse
import math
import os
import re
import sys
from functools import lru_cache

_COLOR_VALUE = (
    r"(?:#[0-9a-f]{8}|#[0-9a-f]{6}|#[0-9a-f]{4}|#[0-9a-f]{3}"
    r"|rgb\(\s*\d+\s*,\s*\d+\s*,\s*\d+\s*\)"
    r"|rgba\(\s*\d+\s*,\s*\d+\s*,\s*\d+\s*,\s*(?:\d+(?:\.\d+)?|\.\d+)%?\s*\))"
)
COLOR_RE = re.compile(
    r"(?i)(fill|stroke|stop-color):\s*(" + _COLOR_VALUE + r")"
    r"""|(?:\b(fill|stroke|stop-color)\s*=\s*)(["'])(""" + _COLOR_VALUE + r""")\4""",
)
RGBA_RE = re.compile(
    r"(?i)^rgba\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*,\s*([^)]+?)\s*\)$"
)
RGB_RE = re.compile(r"(?i)^rgb\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*\)$")

# A shape element whose tag carries no fill or stroke at all: give its
# (black-default) rendering an explicit ink fill so the ramp can own it.
SHAPE_TAG_RE = re.compile(
    r"(?i)<((?:path|rect|circle|ellipse|polygon|polyline)\b[^>]*?)(/?>)",
)

SVG_RE = re.compile(r"(?i)<svg\b[^>]*>")
TAG_RE = re.compile(r"(?i)<(/?)svg\b")


@lru_cache(maxsize=8192)
def hex_to_rgb(h: str) -> tuple[int, int, int]:
    """RGB components of a hex color; any alpha digits are ignored here and
    preserved separately by parse_color_value()."""
    h = h.lstrip("#")
    if len(h) in (3, 4):
        return (int(h[0], 16) * 17, int(h[1], 16) * 17, int(h[2], 16) * 17)
    return int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)


def rgb_to_hex(r: int, g: int, b: int) -> str:
    return "#%02x%02x%02x" % (r, g, b)


def rgb_str(rgb: str) -> tuple[int, int, int]:
    m = RGB_RE.match(rgb) or RGBA_RE.match(rgb)
    return int(m.group(1)), int(m.group(2)), int(m.group(3))


@lru_cache(maxsize=8192)
def parse_color_value(val: str):
    """Parse a supported color token.

    Returns (r, g, b, alpha, is_rgba_function) where alpha is the preserved
    alpha token for rgba()/alpha-hex inputs (None otherwise) and
    is_rgba_function marks comma rgba() output, which keeps its functional
    form instead of collapsing to hex.
    """
    if val.startswith("#"):
        digits = val[1:].lower()
        r, g, b = hex_to_rgb(val)
        if len(digits) == 4:
            return r, g, b, digits[3] * 2, False
        if len(digits) == 8:
            return r, g, b, digits[6:8], False
        return r, g, b, None, False
    m = RGBA_RE.match(val)
    if m:
        return int(m.group(1)), int(m.group(2)), int(m.group(3)), m.group(4).strip(), True
    r, g, b = rgb_str(val)
    return r, g, b, None, False


def luminance(r: int, g: int, b: int) -> float:
    # Perceived luminance on the sRGB gamma-encoded values; good enough to
    # rank "dark vs light" swatches inside a logo.
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def smoothstep(t: float) -> float:
    t = max(0.0, min(1.0, t))
    return t * t * (3 - 2 * t)


def s_curve(t: float, radius: float) -> float:
    # Sigmoid around 0.5 -> compresses the mid band, pushes tones toward the
    # dark or light end (same spirit as Omarchy's -sigmoidal-contrast 4x50%).
    t = max(0.0, min(1.0, t))
    # Sigmoid through (0.5, 0.5): t' = 1/(1+exp(-k*(t-0.5))), k from radius.
    k = 4.0 * radius * 10.0 / (1.0 + 4.0 * radius)

    return 1.0 / (1.0 + math.exp(-k * (t - 0.5)))


def piecewise_raster(lum: float, table: list[tuple[float, float]]) -> float:
    """Piecewise-linear luminance -> ramp-position lookup.

    `table` is a list of (source_luminance, ramp_t) sorted by luminance.
    Source tone outside the table clamps to the nearest endpoint.
    """
    if not table:
        return lum
    lo_lum, lo_t = table[0]
    hi_lum, hi_t = table[-1]
    if lum <= lo_lum:
        return lo_t
    if lum >= hi_lum:
        return hi_t
    for (l1, t1), (l2, t2) in zip(table, table[1:]):
        if l1 <= lum <= l2:
            frac = (lum - l1) / (l2 - l1) if l2 > l1 else 0.0
            return t1 + (t2 - t1) * frac
    return hi_t


def build_ramp(dark, light, radius, autoscale=False, src_min=0.0, src_max=1.0,
               linear=False, min_t=0.0, max_t=1.0, invert=False,
               piecewise=None):
    dark_rgb = hex_to_rgb(dark)
    light_rgb = hex_to_rgb(light)
    dark_lum = luminance(*dark_rgb) / 255.0
    light_lum = luminance(*light_rgb) / 255.0
    global_span = light_lum - dark_lum or 1.0

    # Per-icon: stretch the source's own tone range across the ramp so the
    # darkest and brightest tones in THIS icon land on the dark/light ends
    # (telegram's light-blue circle + white plane no longer collapse together).
    # A degenerate span falls back to the global palette normalization below.
    src_span = src_max - src_min

    def ramp(r, g, b):
        lum = luminance(r, g, b) / 255.0
        if piecewise is not None:
            # Hand-tuned luminance -> ramp-position table for sources whose
            # dominant body tone would be blown to accent (or sunk to ink) by
            # the generic s-curve (e.g. flat single-colour logos). The table
            # lists ascending luminance breakpoints with the ramp position to
            # land there; positions between breakpoints are interpolated.
            t = piecewise_raster(lum, piecewise)
            if min_t or max_t < 1.0:
                t = min_t + (max_t - min_t) * t
            return tuple(
                round(dark_rgb[i] + (light_rgb[i] - dark_rgb[i]) * t)
                for i in range(3)
            )
        if invert:
            # Invert path: pure source-tone normalization (the icon's own
            # darkest/brightest fills sit at the ramp ends regardless of the
            # accent ink/light window), then swap dark/light roles so a white
            # paper (source light) becomes the ink body and the dark pencil
            # strokes become the accent highlight. A hard sigmoid (through
            # ~0.45) re-spreads the inverted tones so both the page body and
            # the pencil accents keep contrast instead of flattening to
            # midtones.
            if src_span > 1e-12:
                t = (lum - src_min) / src_span
            else:
                t = (lum - dark_lum) / global_span
            t = 1.0 - t
            t = 1.0 / (1.0 + math.exp(-9.0 * (t - 0.45)))
        else:
            if autoscale and src_span > 1e-12:
                # src_min/src_max are source luminance coordinates, not
                # palette-normalized ramp coordinates. Normalize in the same
                # coordinate space to avoid shifting the endpoints.
                t = (lum - src_min) / src_span
            else:
                t = (lum - dark_lum) / global_span
            if linear:
                t = max(0.0, min(1.0, t))
            else:
                t = s_curve(t, radius)
        # Clamp into [min_t, max_t]: keeps the darkest ramp position above
        # near-black and the lightest below full accent where a flat or
        # dark-dominant icon needs a body instead of blown-out highlights.
        if min_t or max_t < 1.0:
            t = min_t + (max_t - min_t) * t
        return tuple(
            round(dark_rgb[i] + (light_rgb[i] - dark_rgb[i]) * t) for i in range(3)
        )

    return ramp


def extract_colors(content: str) -> list[tuple[int, int, int]]:
    colors = []
    for m in COLOR_RE.finditer(content):
        val = m.group(2) if m.group(1) is not None else m.group(5)
        r, g, b, _alpha, _is_rgba = parse_color_value(val)
        colors.append((r, g, b))
    return colors


PROTECTED_RE = re.compile(
    r"(?is)<(defs|mask|clipPath|pattern|marker|symbol)\b.*?</\1>",
)

COMMENT_RE = re.compile(r"(?s)<!--.*?-->|/\*.*?\*/")
COLOR_VALUE_RE = re.compile(
    r"""(?ix)\b(fill|stroke|stop-color)\s*:\s*([^;}]+)|"""
    r"""\b(fill|stroke|stop-color)\s*=\s*(["'])(.*?)\4"""
)


VALUE_HEX_RE = re.compile(r"#[0-9a-f]{3}(?:[0-9a-f]{3}(?:[0-9a-f]{2})?|[0-9a-f])?")
VALUE_RGB_RE = re.compile(r"rgb\(\s*\d+\s*,\s*\d+\s*,\s*\d+\s*\)")
VALUE_RGBA_RE = re.compile(
    r"rgba\(\s*\d+\s*,\s*\d+\s*,\s*\d+\s*,\s*(?:\d+(?:\.\d+)?|\.\d+)%?\s*\)")


def unsupported_color_values(content: str) -> list[str]:
    """Return color syntaxes this recolorer intentionally leaves unchanged."""
    if "<!--" in content or "/*" in content:
        content = COMMENT_RE.sub("", content)
    unsupported = []
    allowed_keywords = {
        "none", "currentcolor", "inherit", "initial", "unset", "revert",
        "revert-layer", "transparent", "context-fill", "context-stroke",
    }
    for match in COLOR_VALUE_RE.finditer(content):
        value = (match.group(2) if match.group(1) else match.group(5)).strip().lower()
        if VALUE_HEX_RE.fullmatch(value):
            continue
        if VALUE_RGB_RE.fullmatch(value):
            continue
        if VALUE_RGBA_RE.fullmatch(value):
            continue
        if value in allowed_keywords or value.startswith(("url(", "var(")):
            continue
        if value not in unsupported:
            unsupported.append(value)
    return unsupported

# A shape element whose tag carries no fill or stroke at all: give its
# (black-default) rendering an explicit ink fill so the ramp can own it.
SHAPE_TAG_RE = re.compile(
    r"(?i)<((?:path|rect|circle|ellipse|polygon|polyline)\b[^>]*?)(/?>)",
)


def inject_default_fill(content: str) -> str:
    # SVG default fill is black; shape elements that carry an opacity (or
    # nothing) without an explicit fill/stroke would render as ink-black
    # regardless of the ramp. Give them an explicit black so the ramp
    # recolors them like any other source tone. Shapes inside <defs>/<mask>/
    # <clipPath>/<pattern>/<marker>/<symbol> are left alone, anything that
    # already sets fill or stroke (attribute or style) is skipped, and a bare
    # shape whose colour comes from an ancestor group (inheritance) is also
    # left alone so it keeps the group colour instead of default black.
    # Example: OBS's white <g fill="#ffffff"> glyphs must inherit white and
    # be remapped against it, not forced to ink.
    TAG_RE = re.compile(r"(?i)<(/?)([a-zA-Z][a-zA-Z0-9]*)\b([^>]*?)(/?)(>)")
    SHAPES = ("path", "rect", "circle", "ellipse", "polygon", "polyline")

    protected: list[str] = []

    def stash(m):
        protected.append(m.group(0))
        return f"@@PROTECT{len(protected) - 1}@@"
    stashed = COMMENT_RE.sub(stash, content)
    stashed = PROTECTED_RE.sub(stash, stashed)

    out: list[str] = []
    stack: list[tuple[str, bool]] = []  # (tag name, provides a fill)
    pos = 0
    for m in TAG_RE.finditer(stashed):
        out.append(stashed[pos:m.start()])
        slash, tag, body, selfclose_slash = m.group(1), m.group(2).lower(), m.group(3), m.group(4)
        if slash:
            for i in range(len(stack) - 1, -1, -1):
                if stack[i][0] == tag:
                    stack.pop(i)
                    break
            out.append(m.group(0))
        elif tag not in SHAPES:
            if not selfclose_slash:
                stack.append((tag, bool(re.search(r"\bfill\b", body, re.I))))
            out.append(m.group(0))
        elif re.search(r"\bfill\b|\bstroke\b", body, re.I) or any(
            fill for _, fill in stack
        ):
            out.append(m.group(0))  # uses its own colour or inherits one
        else:
            out.append(f"<{tag}{body} fill=\"#000000\"{selfclose_slash and '/' or ''}>")
        pos = m.end()
    out.append(stashed[pos:])
    injected = "".join(out)
    for i, block in enumerate(protected):
        injected = injected.replace(f"@@PROTECT{i}@@", block)
    return injected


SVG_NS_PREFIX_RE = re.compile(
    r"""xmlns:([A-Za-z_][\w.-]*)\s*=\s*(["'])http://www\.w3\.org/2000/svg\2"""
)
SVG_DEFAULT_NS_RE = re.compile(
    r"""(?<![\w.:-])xmlns\s*=\s*(["'])http://www\.w3\.org/2000/svg\1"""
)


def normalize_svg_namespace(content: str) -> str:
    # Some sources (ElementTree-style serialization) prefix every SVG
    # element: <ns0:svg xmlns:ns0="http://www.w3.org/2000/svg">. That is
    # valid XML and librsvg/glycin render it fine, but GTK4's icon-theme
    # loader fails on the prefixed tags when realizing a window icon
    # (gtk_window_realize_icon -> icon_list_from_theme dereferences the
    # missing texture and the app segfaults on launch; observed with
    # org.gnome.Extensions and Extension Manager under Material-Grad).
    # Rewrite the prefixed default namespace to a plain default xmlns,
    # leaving other namespaces (inkscape:, sodipodi:, xlink:) untouched.
    for prefix in {m.group(1) for m in SVG_NS_PREFIX_RE.finditer(content)}:
        escaped = re.escape(prefix)
        if SVG_DEFAULT_NS_RE.search(content):
            content = re.sub(
                r"""\s+xmlns:""" + escaped + r"""\s*=\s*(["'])http://www\.w3\.org/2000/svg\1""",
                "",
                content,
            )
        else:
            content = re.sub(
                r"""xmlns:""" + escaped + r"""\s*=\s*(["'])http://www\.w3\.org/2000/svg\1""",
                r"xmlns=\1http://www.w3.org/2000/svg\1",
                content,
            )
        content = re.sub(r"<(/?)" + escaped + r":", r"<\1", content)
    return content


def recolor_content(content: str, ramp) -> tuple[str, int]:
    content = normalize_svg_namespace(content)
    # The same source tone repeats across paths of one logo; the ramp is pure,
    # so remember its result instead of recomputing luminance + s-curve.
    ramp_cache = {}

    def cached_ramp(r, g, b):
        key = (r, g, b)
        out = ramp_cache.get(key)
        if out is None:
            out = ramp(r, g, b)
            ramp_cache[key] = out
        return out

    def repl(m):
        if m.group(1) is not None:
            prop, val = m.group(1), m.group(2)
        else:
            prop, val = m.group(3), m.group(5)
        r, g, b, alpha, is_rgba = parse_color_value(val)
        nr, ng, nb = cached_ramp(r, g, b)
        if is_rgba:
            out = f"rgba({nr}, {ng}, {nb}, {alpha})"
        elif alpha is not None:
            out = rgb_to_hex(nr, ng, nb) + alpha
        else:
            out = rgb_to_hex(nr, ng, nb)
        if m.group(1) is not None:
            return f"{prop}:{out}"
        else:
            quote = m.group(4)
            return f"{prop}={quote}{out}{quote}"

    recolorable = inject_default_fill(content)
    comments = []

    def stash_comment(match):
        comments.append(match.group(0))
        return f"@@COMMENT{len(comments) - 1}@@"

    if "<!--" in recolorable or "/*" in recolorable:
        masked = COMMENT_RE.sub(stash_comment, recolorable)
    else:
        masked = recolorable
    new, n = COLOR_RE.subn(repl, masked)
    for index, comment in enumerate(comments):
        new = new.replace(f"@@COMMENT{index}@@", comment)
    return new, n


def parse_piecewise(spec: str) -> list[tuple[float, float]]:
    """Parse and validate a --piecewise LUM:T,LUM:T,... specification."""
    table = []
    for pair in spec.split(","):
        parts = pair.split(":")
        if len(parts) != 2:
            raise ValueError("expected LUM:T pairs")
        lum, t = (float(part) for part in parts)
        if not (0.0 <= lum <= 1.0 and 0.0 <= t <= 1.0):
            raise ValueError("luminance and ramp positions must be between 0 and 1")
        table.append((lum, t))
    table.sort()
    if any(left[0] == right[0] for left, right in zip(table, table[1:])):
        raise ValueError("source luminance breakpoints must be unique")
    return table


def parse_job_flags(flags: str) -> dict:
    """Strictly parse one --jobs line's flags into per-job overrides.

    Accepts the documented compact form (`invert min-t 0.30`) and the dashed
    forms (`--invert`, `--min-t 0.30`, `--min-t=0.30`). Unknown, duplicated,
    valueless, non-numeric, or out-of-range flags raise ValueError so the
    caller can report the jobs file and line instead of silently ignoring
    a misspelled flag.
    """
    boolean_flags = {"invert": "invert", "autoscale": "autoscale", "linear": "linear"}
    value_flags = {"min-t": "min_t", "max-t": "max_t", "radius": "radius", "piecewise": "piecewise"}
    overrides: dict = {}
    tokens = flags.split()
    i = 0
    while i < len(tokens):
        tok = tokens[i]
        name = tok.lstrip("-")
        inline_value = None
        if "=" in name:
            name, inline_value = name.split("=", 1)
        if name in boolean_flags:
            if inline_value is not None:
                raise ValueError(f"flag {tok!r} does not take a value")
            key = boolean_flags[name]
            if key in overrides:
                raise ValueError(f"duplicate flag {name!r}")
            overrides[key] = True
            i += 1
            continue
        if name in value_flags:
            key = value_flags[name]
            if key in overrides:
                raise ValueError(f"duplicate flag {name!r}")
            if inline_value is not None:
                raw = inline_value
                i += 1
            elif i + 1 < len(tokens):
                raw = tokens[i + 1]
                i += 2
            else:
                raise ValueError(f"flag {name!r} requires a value")
            if key == "piecewise":
                try:
                    overrides[key] = parse_piecewise(raw)
                except ValueError as exc:
                    raise ValueError(f"invalid piecewise {raw!r}: {exc}") from exc
            else:
                try:
                    value = float(raw)
                except ValueError:
                    raise ValueError(f"flag {name!r} expects a number, got {raw!r}") from None
                if not 0.0 <= value <= 1.0:
                    raise ValueError(f"flag {name!r} value {value} is outside 0..1")
                overrides[key] = value
            continue
        raise ValueError(f"unknown flag {tok!r}")
    if "min_t" in overrides and "max_t" in overrides and overrides["min_t"] > overrides["max_t"]:
        raise ValueError("min-t must be less than or equal to max-t")
    return overrides


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--dark", default="#000000", help="dark end of the ramp (ink)")
    ap.add_argument("--light", default="#c9bfff", help="light end of the ramp (accent)")
    ap.add_argument("--radius", type=float, default=0.5, help="S-curve knee (0..1)")
    ap.add_argument("--autoscale", action="store_true",
                    help="stretch each icon's own tone range onto the ramp")
    ap.add_argument("--linear", action="store_true",
                    help="map tones proportionally without re-sharpening "
                         "(for re-colouring an existing duotone icon)")
    ap.add_argument("--outdir", default=None, help="write <name>.mono.svg here")
    ap.add_argument("--force", action="store_true",
                    help="overwrite existing <name>.mono.svg outputs "
                         "(by default existing outputs are left untouched and reported as skipped)")
    ap.add_argument("--check", action="store_true",
                    help="write nothing; report whether each existing output already "
                         "matches what the current inputs and options would generate "
                         "(exit 1 if any output is missing or would change)")
    ap.add_argument("--min-t", type=float, default=0.0,
                    help="floor tone: final t = min_t + (1-min_t)*t  (raise the "
                         "darkest end; 0.25 keeps no pixel below ~25%% of ramp)")
    ap.add_argument("--max-t", type=float, default=1.0,
                    help="ceiling tone: t lands in [min_t, max_t] instead of "
                         "[min_t, 1.0]; 0.62 caps the lightest end so a page "
                         "reads as a body instead of blown-out accent")
    ap.add_argument("--invert", action="store_true",
                    help="swap dark/light roles (white paper -> ink body, dark "
                         "pencil -> accent) for light-dominant artwork")
    ap.add_argument("--piecewise", default=None, metavar="SPEC",
                    help="hand-tuned luminance->ramp table as LUM:T,LUM:T,... "
                         "(ascending source luminance with the ramp position to "
                         "land there; interpolated between, clamped outside). "
                         "Use for flat single-colour sources whose body tone "
                         "would otherwise be blown to accent or sunk to ink.")
    ap.add_argument("svgs", nargs="*", help="source SVG files (optional with --jobs)")
    ap.add_argument("--jobs", default=None, metavar="FILE",
                    help="batch mode: process many icons in ONE interpreter "
                         "(avoids 60+ Python startups). Each line is "
                         "<src-svg>\\t<space-separated extra flags>, e.g.\n"
                         "  /p/sources/a.svg\\t--invert --min-t 0.30\n"
                         "Ramp args (--dark/--light/--radius/--autoscale) come "
                         "from the CLI and apply to every job.")
    args = ap.parse_args()

    if args.jobs and args.svgs:
        ap.error("--jobs cannot be combined with positional SVG inputs")
    if not args.jobs and not args.svgs:
        ap.error("provide SVG input files or use --jobs FILE")
    if args.jobs and not os.path.isfile(args.jobs):
        ap.error(f"jobs file does not exist or is not a file: {args.jobs}")

    for option, value in (("--dark", args.dark), ("--light", args.light)):
        if not re.fullmatch(r"#[0-9a-fA-F]{3}(?:[0-9a-fA-F]{3})?", value):
            ap.error(f"{option} must be a valid #rgb or #rrggbb color")
    if not 0.0 <= args.radius <= 1.0:
        ap.error("--radius must be between 0 and 1")
    if not (0.0 <= args.min_t <= 1.0 and 0.0 <= args.max_t <= 1.0):
        ap.error("--min-t and --max-t must be between 0 and 1")
    if args.min_t > args.max_t:
        ap.error("--min-t must be less than or equal to --max-t")

    global_piecewise = None
    if args.piecewise:
        try:
            global_piecewise = parse_piecewise(args.piecewise)
        except ValueError as exc:
            print(f"mono-icons: invalid --piecewise value {args.piecewise!r}: {exc}", file=sys.stderr)
            return 1

    # Validate (and create) --outdir before any input is processed so an
    # unusable output path fails early instead of mid-batch.
    if args.outdir:
        try:
            os.makedirs(args.outdir, exist_ok=True)
        except OSError as exc:
            print(f"mono-icons: output directory {args.outdir!r} is not usable: {exc}", file=sys.stderr)
            return 2
        if not os.path.isdir(args.outdir) or not os.access(args.outdir, os.W_OK):
            print(f"mono-icons: output directory {args.outdir!r} is not a writable directory", file=sys.stderr)
            return 2

    def output_path(src):
        out_dir = args.outdir or os.path.dirname(src)
        base = os.path.splitext(os.path.basename(src))[0]
        return os.path.join(out_dir, f"{base}.mono.svg")

    def run_job(src, overrides=None):
        """Process one input; return (status, out_path).

        Status is one of "generated", "unchanged", "changed", "skipped",
        or "failed". Per-job overrides never mutate the CLI defaults, so
        flags from one --jobs line cannot leak into the next.
        """
        overrides = overrides or {}
        out = output_path(src)
        if not args.check and not args.force and os.path.exists(out):
            print(f"mono-icons: skip (output exists, use --force to overwrite): {out}", file=sys.stderr)
            return "skipped", out
        try:
            with open(src, encoding="utf-8", errors="ignore") as fh:
                content = fh.read()
        except OSError as exc:
            print(f"mono-icons: cannot read {src}: {exc}", file=sys.stderr)
            return "failed", out
        for value in unsupported_color_values(content):
            print(
                f"mono-icons: warning: unsupported SVG color value {value!r} "
                f"left unchanged: {src}",
                file=sys.stderr,
            )
        autoscale = overrides.get("autoscale", args.autoscale)
        src_min, src_max = 0.0, 1.0
        if autoscale:
            try:
                colors = extract_colors(content)
                lums = [luminance(r, g, b) / 255.0 for r, g, b in colors]
                # Only stretch when the source actually spans several tones.
                # A near-flat icon (one dominant colour) must keep its natural
                # luminance position on the ramp instead of collapsing to the
                # dark end or the light end.
                if lums and max(lums) - min(lums) > 0.03:
                    src_min, src_max = min(lums), max(lums)
            except ValueError:
                pass
        ramp = build_ramp(args.dark, args.light, overrides.get("radius", args.radius),
                          autoscale=autoscale, src_min=src_min, src_max=src_max,
                          linear=overrides.get("linear", args.linear),
                          min_t=overrides.get("min_t", args.min_t),
                          max_t=overrides.get("max_t", args.max_t),
                          invert=overrides.get("invert", args.invert),
                          piecewise=overrides.get("piecewise", global_piecewise))
        new, n = recolor_content(content, ramp)
        if n == 0:
            print(f"mono-icons: skip (no supported colours): {src}", file=sys.stderr)
            return "skipped", out
        if args.check:
            try:
                with open(out, "rb") as fh:
                    existing = fh.read()
            except FileNotFoundError:
                print(f"mono-icons: check: would change (no output yet): {src} -> {out}")
                return "changed", out
            except OSError as exc:
                print(f"mono-icons: cannot read {out}: {exc}", file=sys.stderr)
                return "failed", out
            if existing == new.encode("utf-8"):
                print(f"mono-icons: check: unchanged: {src} -> {out}")
                return "unchanged", out
            print(f"mono-icons: check: would change: {src} -> {out}")
            return "changed", out
        try:
            with open(out, "w", encoding="utf-8") as fh:
                fh.write(new)
        except OSError as exc:
            print(f"mono-icons: cannot write {out}: {exc}", file=sys.stderr)
            return "failed", out
        print(f"{src} -> {out}   ({n} colours remapped)")
        return "generated", out

    counts = {"generated": 0, "unchanged": 0, "changed": 0, "skipped": 0, "failed": 0}
    failed_paths = []

    def record(status, src):
        counts[status] += 1
        if status == "failed":
            failed_paths.append(src)

    def print_summary():
        if args.check:
            print(f"mono-icons: {counts['unchanged']} unchanged, {counts['changed']} changed, "
                  f"{counts['failed']} failed, {counts['skipped']} skipped")
        else:
            print(f"mono-icons: {counts['generated']} generated, {counts['failed']} failed, "
                  f"{counts['skipped']} skipped")
        if failed_paths:
            print("mono-icons: failed paths:")
            for path in failed_paths:
                print(f"  {path}")

    def has_problems():
        return counts["failed"] > 0 or counts["skipped"] > 0 or counts["changed"] > 0

    # --jobs batched mode: one interpreter for all icons.
    if args.jobs:
        with open(args.jobs, encoding="utf-8") as fh:
            for lineno, raw in enumerate(fh, 1):
                line = raw.strip()
                if not line or line.startswith("#"):
                    continue
                parts = line.split("\t", 1)
                src, flags = parts[0].strip(), parts[1] if len(parts) > 1 else ""
                try:
                    overrides = parse_job_flags(flags)
                except ValueError as exc:
                    print(f"mono-icons: {args.jobs}:{lineno}: {exc} (source: {src})", file=sys.stderr)
                    record("failed", src)
                    continue
                # Effective per-job tone window must also be sane against
                # the CLI defaults it inherits.
                eff_min = overrides.get("min_t", args.min_t)
                eff_max = overrides.get("max_t", args.max_t)
                if eff_min > eff_max:
                    print(f"mono-icons: {args.jobs}:{lineno}: min-t must be less than or equal to max-t (source: {src})", file=sys.stderr)
                    record("failed", src)
                    continue
                if not os.path.isfile(src):
                    print(f"mono-icons: missing input: {src}", file=sys.stderr)
                    record("failed", src)
                    continue
                status, _out = run_job(src, overrides)
                record(status, src)
        print_summary()
        return 1 if has_problems() else 0

    if any(os.path.isdir(s) for s in args.svgs):
        print("mono-icons: pass SVG files, not a directory", file=sys.stderr)
        return 2
    if not any(os.path.isfile(s) for s in args.svgs):
        print("mono-icons: no input files found", file=sys.stderr)
        return 2

    for src in args.svgs:
        if not os.path.isfile(src):
            print(f"mono-icons: missing input: {src}", file=sys.stderr)
            record("failed", src)
            continue
        status, _out = run_job(src)
        record(status, src)
    if len(args.svgs) > 1:
        print_summary()
    return 1 if has_problems() else 0


if __name__ == "__main__":
    sys.exit(main())
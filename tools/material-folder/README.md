# Folder and file icon generator

Generates the baked folder and file/mimetype icons used by `Material-Solo`
and `Material-Grad` from a Material You / Matugen palette. Folder art is
recreated from the Quickshell file manager in
[illogical-impulse](https://github.com/end-4/dots-hyprland) (`FolderArt.qml`):
a layered back silhouette, peeking paper sheets, a rounded front flap and a
glyph. File icons mirror that file manager's `KIND_MAP` (Material Symbol +
hue per file kind).

## Requirements

- Python 3.11+ (uses `tomllib` only in the surrounding repo tooling; this
  script itself needs no third-party packages to generate icons)
- `fontTools` only when regenerating `symbols.json`

## Usage

`regenerate-from-matugen.sh` is the supported entry point: it derives the
palette JSON from the current matugen CSS, generates into a temporary
directory and copies the results into the `Material-Solo`/`Material-Grad`
slots. `grad_icon.sh` calls it after every recolor.

```sh
# update the baked folder/file icons in Solo and Grad
./regenerate-from-matugen.sh

# or generate into a directory yourself (nothing is installed as a theme)
python3 generate.py --out /tmp/icon-build \
    --source ./Material-Solo --source ./Material-Grad
```

Useful flags:

- `--colors PATH` — Matugen `colors.json` (default:
  `~/.local/state/quickshell/user/generated/colors.json`)
- `--source PATH` — icon theme root whose folder names should be mirrored
  (repeatable; default: `/usr/share/icons/Qogir-Dark`)
- `--inherit VALUE` — `Inherits=` written to `index.theme`
- `--no-mimetypes` — generate folder icons only
- `--keep-folder-hues` — keep per-type folder hues instead of uniform primary

## Glyphs

`symbols.json` holds normalized Material Symbols Rounded outlines at
`FILL=1, wght=400, opsz=24`. To regenerate it after changing the font or the
icon mapping:

```sh
python3 -m venv /tmp/ftenv && /tmp/ftenv/bin/pip install fonttools
/tmp/ftenv/bin/python extract_symbols.py
```

`extract_symbols.py` reads the icon names from
`~/.config/quickshell/ii/apps/filemanager/FileManagerFormat.js` and the
codepoints from `~/.config/quickshell/ii/assets/data/material_symbols.json`,
so it needs an illogical-impulse checkout. Alternatively, fetch the
variable font from Google Fonts and extract by glyph name (as done for
`dataset`, `lock`, `memory`, `mail` and `link`): the outlines match the
ii-extracted ones at the same `FILL=1, wght=400, opsz=24` instance.

# Material-Folder generator

Generates the `Material-Folder` icon theme from a Material You / Matugen
palette. Folder art is recreated from the Quickshell file manager in
[illogical-impulse](https://github.com/end-4/dots-hyprland) (`FolderArt.qml`):
a layered back silhouette, peeking paper sheets, a rounded front flap and a
glyph. File icons mirror that file manager's `KIND_MAP` (Material Symbol +
hue per file kind).

## Requirements

- Python 3.11+ (uses `tomllib` only in the surrounding repo tooling; this
  script itself needs no third-party packages to generate icons)
- `fontTools` only when regenerating `symbols.json`

## Usage

```sh
# standalone theme for the current desktop palette
python3 generate.py --out ~/.local/share/icons/Material-Folder

# theme bundled in this repo, covering every folder name in Solo/Grad
python3 generate.py --out ./Material-Folder \
    --source ./Material-Solo --source ./Material-Grad \
    --inherit "Material-Grad,Adwaita,hicolor"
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
so it needs an illogical-impulse checkout.

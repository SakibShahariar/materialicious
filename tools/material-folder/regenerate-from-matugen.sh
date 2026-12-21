#!/usr/bin/env bash
# Regenerate the baked folder/file icons in Material-Solo and Material-Grad
# from the current matugen palette.
#
# Mirrors the EndeavourOS/ii setup, where matugen writes a flat
# colors.json to ~/.local/state/quickshell/user/generated/colors.json:
# here the same file is derived from ~/.config/matugen/matugen-colors.css,
# then tools/material-folder/generate.py renders the folder/file SVGs.
# The generator emits <ctx>/scalable layout internally (scalable/places);
# the repo themes use places/scalable, so files are copied across.
# The generator's output is temporary: nothing is installed as a separate
# "Material-Folder" icon theme.
set -euo pipefail

repo="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
colors_css="$HOME/.config/matugen/matugen-colors.css"
colors_json="$HOME/.local/state/quickshell/user/generated/colors.json"

mkdir -p -- "$(dirname -- "$colors_json")"
python3 - "$colors_css" "$colors_json" <<'PY'
import json
import re
import sys

css = open(sys.argv[1]).read()
keys = [
    "primary", "on_primary", "primary_container", "on_primary_container",
    "secondary", "on_secondary", "secondary_container", "on_secondary_container",
    "tertiary", "on_tertiary", "tertiary_container", "on_tertiary_container",
]
out = {}
for k in keys:
    m = re.search(rf"--{k}:\s*(#[0-9a-fA-F]{{6}})", css)
    if not m:
        sys.exit(f"regenerate-from-matugen: --{k} not found in {sys.argv[1]}")
    out[k] = m.group(1).lower()
with open(sys.argv[2], "w") as f:
    json.dump(out, f, indent=4)
    f.write("\n")
PY

tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT

python3 "$repo/tools/material-folder/generate.py" \
    --colors "$colors_json" \
    --out "$tmp/out" \
    --source "$repo/Material-Solo" \
    --source "$repo/Material-Grad" \
    --inherit "Material-Grad,Adwaita,hicolor"

# Copy only into slots that already exist in Solo/Grad.
for dest in \
    "$repo/Material-Grad/places/scalable" \
    "$repo/Material-Solo/places/scalable" \
    "$repo/Material-Solo/places/16"; do
    for f in "$tmp/out/scalable/places"/*.svg; do
        b="$(basename -- "$f")"
        # Remove first: dest may be a symlink to a shared target, and cp
        # would otherwise write through it and clobber the target icon.
        [[ -e "$dest/$b" ]] && { rm -f -- "$dest/$b"; cp -- "$f" "$dest/$b"; }
    done
done

# Same for the baked file/mimetype icons in their mimetypes/scalable slots.
for dest in \
    "$repo/Material-Grad/mimetypes/scalable" \
    "$repo/Material-Solo/mimetypes/scalable"; do
    for f in "$tmp/out/scalable/mimetypes"/*.svg; do
        b="$(basename -- "$f")"
        # Remove first: dest may be a symlink to a shared target, and cp
        # would otherwise write through it and clobber the target icon.
        [[ -e "$dest/$b" ]] && { rm -f -- "$dest/$b"; cp -- "$f" "$dest/$b"; }
    done
done

if [[ -x "$repo/install.sh" ]]; then
    (cd "$repo" && ./install.sh >/dev/null) || true
fi

echo "regenerate-from-matugen: folder icons regenerated from $colors_json"

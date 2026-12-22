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

# Copy only into the active theme's slots. One Python pass: the old per-file
# rm+cp loops forked thousands of processes and dominated the run (~4 s),
# while the copies themselves are milliseconds of I/O. Slots may be symlinks
# to shared targets, so unlink the entry itself instead of writing through it,
# and skip icons whose content is already identical.
active=$(gsettings get org.gnome.desktop.interface icon-theme 2>/dev/null | tr -d "'" || true)
python3 - "$tmp/out" "$repo" "$active" <<'PY'
import glob
import os
import shutil
import sys

out, repo, active = sys.argv[1], sys.argv[2], sys.argv[3]
# Only the theme in use needs fresh icons; the other one is updated by its
# own path when it becomes active.
wanted = "Material-Solo" if active.startswith("Material-Solo") else "Material-Grad"
targets = [
    ("scalable/places", os.path.join(repo, "Material-Grad/places/scalable")),
    ("scalable/places", os.path.join(repo, "Material-Solo/places/scalable")),
    ("scalable/places", os.path.join(repo, "Material-Solo/places/16")),
    ("scalable/mimetypes", os.path.join(repo, "Material-Grad/mimetypes/scalable")),
    ("scalable/mimetypes", os.path.join(repo, "Material-Solo/mimetypes/scalable")),
]
targets = [t for t in targets if f"/{wanted}/" in t[1]]

copied = skipped = 0
for src_dir, dest in targets:
    for src in glob.glob(os.path.join(out, src_dir, "*.svg")):
        target = os.path.join(dest, os.path.basename(src))
        # Same rule as before: only fill slots that already exist (-e follows
        # symlinks, so dangling ones are left alone).
        if not os.path.exists(target):
            continue
        try:
            with open(src, "rb") as fsrc, open(target, "rb") as fdst:
                if fsrc.read() == fdst.read():
                    skipped += 1
                    continue
        except OSError:
            pass
        os.unlink(target)
        shutil.copyfile(src, target)
        copied += 1
print(f"regenerate-from-matugen: copied {copied} icons, {skipped} already up to date")
PY

if [[ -x "$repo/install.sh" ]]; then
    (cd "$repo" && ./install.sh >/dev/null) || true
fi

echo "regenerate-from-matugen: folder icons regenerated from $colors_json"

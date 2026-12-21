#!/usr/bin/env python3
"""Generate baked folder and file/mimetype icons from a Material You palette.

Folder art is recreated from ii's Quickshell file manager (FolderArt.qml):
layered back silhouette + peeking paper sheets + front flap + glyph. File
icons mirror its KIND_MAP (Material Symbol + hue per file kind), with glyph
outlines extracted from the Material Symbols Rounded font.

The output is normally temporary: regenerate-from-matugen.sh copies the
generated icons into the Material-Solo/Material-Grad themes.

Examples:
    # build into a scratch directory, covering Solo/Grad folder names
    python3 generate.py --out /tmp/icon-build \
        --source ./Material-Solo --source ./Material-Grad
"""
import argparse
import colorsys
import json
import os
import shutil

DEFAULT_OUT = os.path.expanduser("~/.cache/material-folder")
DEFAULT_COLORS = os.path.expanduser(
    "~/.local/state/quickshell/user/generated/colors.json")
DEFAULT_SOURCES = ["/usr/share/icons/Qogir-Dark"]


def rgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def hx(c):
    return "#%02x%02x%02x" % tuple(max(0, min(255, round(v))) for v in c)


def mix(a, b, t):
    a, b = rgb(a), rgb(b)
    return hx(tuple(a[i] + (b[i] - a[i]) * t for i in range(3)))


def with_hue(src, target):
    """Keep S/L of src, take the hue of target (Qt colorWithHueOf)."""
    r, g, b = [v / 255 for v in rgb(src)]
    h, l, s = colorsys.rgb_to_hls(r, g, b)
    tr, tg, tb = [v / 255 for v in rgb(target)]
    th, _tl, _ts = colorsys.rgb_to_hls(tr, tg, tb)
    return hx(tuple(v * 255 for v in colorsys.hls_to_rgb(th, l, s)))


def lift_lightness(color, min_l):
    """Raise HSL lightness to at least min_l, preserving hue/saturation.

    Dark-mode palettes otherwise push the folder back layer near-black,
    where it disappears against dark file-manager backgrounds.
    """
    r, g, b = [v / 255 for v in rgb(color)]
    h, l, s = colorsys.rgb_to_hls(r, g, b)
    if l >= min_l:
        return color
    return hx(tuple(v * 255 for v in colorsys.hls_to_rgb(h, min_l, s)))


def parse_args():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", default=DEFAULT_OUT,
                    help="output theme directory")
    ap.add_argument("--colors", default=DEFAULT_COLORS,
                    help="matugen colors.json")
    ap.add_argument("--source", action="append", default=None,
                    help="icon theme root to mirror folder names from "
                         "(repeatable; default: Qogir-Dark)")
    ap.add_argument("--inherit", default="Qogir-Dark",
                    help="index.theme Inherits value")
    ap.add_argument("--no-mimetypes", action="store_true",
                    help="only generate folder icons")
    ap.add_argument("--keep-folder-hues", action="store_true",
                    help="use per-type folder hues instead of uniform primary")
    return ap.parse_args()


def main():
    args = parse_args()
    out_dir = os.path.abspath(os.path.expanduser(args.out))
    colors_file = os.path.abspath(os.path.expanduser(args.colors))
    sources = [os.path.abspath(os.path.expanduser(s))
               for s in (args.source or DEFAULT_SOURCES)]

    with open(colors_file) as f:
        c = json.load(f)

    def pair(container, on):
        front = c[container]
        icon = c[on]
        return {
            "front": front,
            "icon": icon,
            "back": lift_lightness(mix(front, "#000000", 0.68), 0.16),
            "paper1": mix(icon, front, 0.60),
            "paper2": mix(icon, front, 0.40),
        }

    hues = {
        "primary": pair("primary_container", "on_primary_container"),
        "secondary": pair("secondary_container", "on_secondary_container"),
        "tertiary": pair("tertiary_container", "on_tertiary_container"),
    }
    for name, base in (("blue", "#4a8cff"), ("amber", "#e5a034"),
                       ("rose", "#e85d87"), ("violet", "#9370ff")):
        hues[name] = {
            "front": with_hue(c["primary_container"], base),
            "icon": with_hue(c["on_primary_container"], base),
        }
        hues[name]["back"] = lift_lightness(
            mix(hues[name]["front"], "#000000", 0.68), 0.16)
        hues[name]["paper1"] = mix(hues[name]["icon"], hues[name]["front"], 0.60)
        hues[name]["paper2"] = mix(hues[name]["icon"], hues[name]["front"], 0.40)

    BACK = ("M10 16a10 10 0 0 1 10-10h25c3.6 0 6.2 1.4 8.4 3.8L59.6 16H100"
            "a10 10 0 0 1 10 10v56a10 10 0 0 1-10 10H20a10 10 0 0 1-10-10Z")

    glyphs = {
        "folder": '<path d="M49 41h9.5l3.5 3.5H71a2.5 2.5 0 0 1 2.5 2.5v11A2.5 2.5 0 0 1 71 60.5H49A2.5 2.5 0 0 1 46.5 58V43.5A2.5 2.5 0 0 1 49 41z"/>',
        "download": '<path d="M56 40h8v10h6L60 61 50 50h6z"/><rect x="47" y="62" width="26" height="3" rx="1.5"/>',
        "documents": '<path d="M50 42h20v3H50zm0 7h20v3H50zm0 7h14v3H50z"/>',
        "image": '<path d="M48 42h24v16H48zm4 12 5-6 4 5 3-3 4 4z"/><circle cx="56" cy="47" r="2.5"/>',
        "music": '<path d="M63 41v13a4 4 0 1 1-3-3.87V44l10-2v10a4 4 0 1 1-3-3.87V41z"/>',
        "movie": '<path d="M49 42h22v16H49zm9 4v8l7-4z"/>',
        "desktop": '<path d="M48 43h24v12H48zm8 12h8v3h-8zM45 58h30v2H45z"/>',
        "code": '<path d="m56 43-7 7 7 7 2-2-5-5 5-5zm8 0 7 7-7 7-2-2 5-5-5-5z"/>',
        "home": '<path d="m60 41 12 10h-4v9H52v-9h-4z"/>',
        "trash": '<path d="M53 42h14v3h5v3H48v-3h5zm-3 8h20l-2 12H52z"/>',
    }

    def svg(p, glyph="folder", open_=False):
        if open_:
            front = ('<path d="M10 40h100L98 88a4 4 0 0 1-4 4H16a4 4 0 0 1-4-4Z" '
                     f'fill="{p["front"]}"/>')
            gx, gy = 0, 6
        else:
            front = (f'<rect x="10" y="29.8" width="100" height="62.2" rx="10.2" '
                     f'fill="{p["front"]}"/>')
            gx, gy = 0, 0
        return f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 96">
  <path d="{BACK}" fill="{p["back"]}"/>
  <rect x="21.6" y="17.3" width="50.4" height="49.9" rx="5" fill="{p["paper1"]}"/>
  <rect x="48" y="21.1" width="50.4" height="49.9" rx="5" fill="{p["paper2"]}"/>
  {front}
  <g transform="translate({gx} {gy})" fill="{p["icon"]}" fill-rule="evenodd">{glyphs[glyph]}</g>
</svg>
'''

    # icon name -> (hue, glyph, open)
    icons = {
        "folder": ("primary", "folder", False),
        "inode-directory": ("primary", "folder", False),
        "folder-open": ("primary", "folder", True),
        "folder-home": ("primary", "home", False),
        "user-home": ("primary", "home", False),
        "folder-desktop": ("secondary", "desktop", False),
        "user-desktop": ("secondary", "desktop", False),
        "folder-documents": ("amber", "documents", False),
        "user-documents": ("amber", "documents", False),
        "folder-download": ("blue", "download", False),
        "folder-downloads": ("blue", "download", False),
        "user-download": ("blue", "download", False),
        "folder-pictures": ("tertiary", "image", False),
        "user-pictures": ("tertiary", "image", False),
        "folder-music": ("rose", "music", False),
        "user-music": ("rose", "music", False),
        "folder-videos": ("violet", "movie", False),
        "user-videos": ("violet", "movie", False),
        "folder-projects": ("secondary", "code", False),
        "folder-publicshare": ("tertiary", "folder", False),
        "folder-templates": ("secondary", "documents", False),
        "user-trash": ("secondary", "trash", False),
        "user-trash-full": ("secondary", "trash", False),
    }

    # Cover every folder name the source themes provide, so nothing silently
    # falls back to a fixed-color icon.
    names = set()
    for source in sources:
        if not os.path.isdir(source):
            continue
        for dirpath, _dirs, files in os.walk(source):
            if "/places" not in dirpath:
                continue
            for f in files:
                if f.endswith(".svg") and (
                        f.startswith(("folder", "user-")) or f == "inode-directory.svg"):
                    names.add(f[:-4])

    for name in sorted(names):
        if name in icons or name.endswith("-symbolic"):
            continue
        low = name.lower()
        if "download" in low:
            hue, glyph = "blue", "download"
        elif any(k in low for k in ("document", "doc", "text", "book", "note")):
            hue, glyph = "amber", "documents"
        elif any(k in low for k in ("picture", "image", "photo", "camera", "draw")):
            hue, glyph = "tertiary", "image"
        elif any(k in low for k in ("music", "audio", "sound")):
            hue, glyph = "rose", "music"
        elif any(k in low for k in ("video", "movie", "film")):
            hue, glyph = "violet", "movie"
        elif any(k in low for k in ("desktop", "computer", "monitor")):
            hue, glyph = "secondary", "desktop"
        elif any(k in low for k in ("project", "code", "develop", "git", "build")):
            hue, glyph = "secondary", "code"
        elif any(k in low for k in ("home", "user-home")):
            hue, glyph = "primary", "home"
        elif "trash" in low:
            hue, glyph = "secondary", "trash"
        else:
            hue, glyph = "primary", "folder"
        icons[name] = (hue, glyph, "-open" in low)

    if not args.keep_folder_hues:
        # Uniform look: every folder uses the primary Material You tone.
        icons = {name: ("primary", glyph, open_)
                 for name, (_hue, glyph, open_) in icons.items()}

    places = os.path.join(out_dir, "scalable", "places")
    if os.path.isdir(places):
        shutil.rmtree(places)
    os.makedirs(places)

    for name, (hue, glyph, open_) in icons.items():
        with open(os.path.join(places, name + ".svg"), "w") as f:
            f.write(svg(hues[hue], glyph, open_))

    file_kinds = {}
    if not args.no_mimetypes:
        # ── File / mimetype icons: mirror the ii file manager's KIND_MAP ──
        # Each kind maps to a Material Symbol and a hue, exactly as in
        # FileManagerFormat.js. Glyph outlines come from the real Material
        # Symbols Rounded font (symbols.json, produced by extract_symbols.py).
        symbols = {}
        sym_path = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                                "symbols.json")
        if os.path.isfile(sym_path):
            with open(sym_path) as f:
                symbols = json.load(f)

        KIND_ICON = {
            "folder": "folder", "image": "image", "video": "movie",
            "audio": "music_note", "pdf": "picture_as_pdf", "doc": "description",
            "sheet": "table_chart", "slides": "slideshow", "code": "code",
            "archive": "folder_zip", "app": "deployed_code", "text": "article",
            "design": "design_services", "iso": "album", "markdown": "markdown",
            "font": "font_download", "model": "view_in_ar", "ebook": "menu_book",
            "calendar": "event", "contact": "contact_page", "database": "database",
            "log": "receipt_long", "key": "key", "subtitle": "closed_caption",
            "vector": "draw", "rom": "videogame_asset",
            "data": "dataset", "encrypted": "lock", "firmware": "memory",
            "mail": "mail", "script": "terminal", "android": "android",
            "executable": "install_desktop", "science": "science",
            "finance": "account_balance", "language": "language",
            "link": "link",
        }
        KIND_HUE = {
            "folder": "primary", "image": "tertiary", "video": "violet",
            "audio": "rose", "pdf": "rose", "doc": "blue", "sheet": "primary",
            "slides": "amber", "code": "secondary", "archive": "amber",
            "app": "blue", "text": "secondary", "design": "violet",
            "iso": "secondary", "markdown": "secondary", "font": "amber",
            "model": "blue", "ebook": "rose", "calendar": "rose",
            "contact": "blue", "database": "tertiary", "log": "secondary",
            "key": "violet", "subtitle": "amber", "vector": "violet",
            "rom": "violet",
            "data": "secondary", "encrypted": "violet",
            "firmware": "secondary", "mail": "blue", "script": "secondary",
            "android": "blue", "executable": "primary", "science": "tertiary",
            "finance": "primary", "language": "secondary", "link": "tertiary",
        }

        file_kinds = {
            "text-x-generic": "text", "text-plain": "text",
            "text-markdown": "markdown",
            "text-rtf": "doc", "application-rtf": "doc",
            "x-office-document": "doc", "application-msword": "doc",
            "text-html": "code", "text-css": "code", "text-x-script": "code",
            "text-x-shellscript": "code", "text-x-python": "code",
            "text-x-csrc": "code", "text-x-c++src": "code",
            "text-x-java": "code", "text-javascript": "code",
            "application-json": "code", "application-xml": "code",
            "application-javascript": "code",
            "application-x-executable": "app", "application-x-sharedlib": "app",
            "application-x-appimage": "app",
            "application-pdf": "pdf",
            "application-zip": "archive", "application-x-tar": "archive",
            "application-gzip": "archive", "application-x-gzip": "archive",
            "application-x-compressed-tar": "archive",
            "application-x-7z-compressed": "archive",
            "application-x-rar": "archive", "application-x-deb": "archive",
            "application-x-rpm": "archive", "package-x-generic": "archive",
            "image-x-generic": "image", "image-png": "image",
            "image-jpeg": "image", "image-svg+xml": "vector",
            "audio-x-generic": "audio", "audio-mpeg": "audio",
            "video-x-generic": "video", "video-mp4": "video",
            "font-x-generic": "font",
            "application-x-generic": "text", "unknown": "text",
            "inode-x-generic": "text",
            "application-x-sqlite3": "database",
            "application-x-cd-image": "iso",
            # Full mime coverage (all regular icons in Solo/Grad sets).
            "application-vnd.nintendo.snes.rom": "rom",
            "application-x-atari-2600-rom": "rom",
            "application-x-atari-lynx-rom": "rom",
            "application-x-gameboy-color-rom": "rom",
            "application-x-gamecube-rom": "rom",
            "application-x-nintendo-ds-rom": "rom",
            "application-msonenote": "doc", "libreoffice-text": "doc",
            "application-x-lyx": "doc", "application-vnd.ms-infopath": "doc",
            "x-office-document-template": "doc", "viewps": "doc",
            "application-x-gzpostscript": "doc", "text-xmcd": "doc",
            "application-x-quattropro": "sheet",
            "application-vnd.oasis.opendocument.formula-template": "sheet",
            "application-vnd.oasis.opendocument.presentation": "slides",
            "application-vnd.afdesigner": "design",
            "application-vnd.scribus": "design",
            "application-x-designer": "design",
            "application-x-fusioncomp": "design", "application-xmind": "design",
            "application-x-theme": "design", "application-x-plasma": "design",
            "application-x-blender": "model", "application-x-godot-scene": "model",
            "application-dxf": "vector",
            "application-vnd.oasis.opendocument.drawing": "vector",
            "text-csharp": "code", "text-x-go": "code",
            "text-x-haskell": "code", "text-x-kotlin": "code",
            "text-x-lua": "code", "text-x-objcsrc": "code",
            "text-x-octave": "code", "text-x-pascal": "code",
            "text-x-php": "code", "text-x-rust": "code", "text-x-scala": "code",
            "text-x-R": "code", "text-x-arduino": "code",
            "text-x-c++hdr": "code", "text-x-chdr": "code", "text-x-sass": "code",
            "application-x-awk": "code", "application-x-perl": "code",
            "application-x-ruby": "code", "text-dockerfile": "code",
            "text-x-makefile": "code", "text-x-pkgbuild": "code",
            "application-x-cmakecache": "code", "gnome-mime-text-css": "code",
            "text-sgml": "code", "text-x-opml+xml": "code",
            "text-json": "code", "javascript": "code", "text-x-python3": "code",
            "application-x-codelite-project": "code",
            "text-x-copying": "text", "text-x-readme": "text",
            "text-x-bak": "text", "authors": "text",
            "text-x-generic-template": "text", "application-x-webarchive": "text",
            "text-x-log": "log", "text-vnd.kde.kcrash-report": "log",
            "text-x-markdown": "markdown",
            "application-x-kexiproject-sqlite3": "database",
            "application-x-mobipocket-ebook": "ebook",
            "application-vnd.comicbook+zip": "ebook",
            "text-calendar": "calendar",
            "x-office-address-book": "contact", "x-office-addressbook": "contact",
            "application-pgp": "key", "application-x-x509-ca-cert": "key",
            "application-x-openvpn-profile": "key", "application-pkcs10": "key",
            "application-pgp-encrypted": "encrypted",
            "audio-prs.sid": "audio", "audio-x-mpegurl": "audio",
            "audio-x-vorbis+ogg": "audio", "x-media-podcast": "audio",
            "application-vnd.recordare.musicxml+xml": "audio",
            "application-x-audacity-project": "audio",
            "application-bitwig-preset": "audio",
            "application-bitwig-project-folder": "audio",
            "org.rncbc.qpwgraph.application-x-qpwgraph-patchbay": "audio",
            "application-x-shockwave-flash": "video",
            "image-x-adobe-dng": "image",
            "application-mac-binhex40": "archive",
            "application-x-bittorrent": "archive",
            "x-package-repository": "archive",
            "fonts-package": "font",
            "application-vnd.appimage": "app",
            "application-x-ms-shortcut": "app", "application-x-xpinstall": "app",
            "application-x-apkg": "android",
            "application-x-msdownload": "executable",
            "application-x-executable-script": "script",
            "text-x-install": "script",
            "application-x-jaspstats-jasp": "science",
            "application-x-labplot2": "science",
            "application-x-kcachegrind": "science", "viewbib": "science",
            "application-x-kmymoney": "finance",
            "application-octet-stream": "data", "application-rdata": "data",
            "application-x-rdata": "data", "binary": "data", "none": "data",
            "application-x-marble": "data",
            "application-x-firmware": "firmware",
            "application-msoutlook": "mail", "message-x-gnu-rmail": "mail",
            "text-x-po": "language", "text-vnd.trolltech.linguist": "language",
            "inode-directory": "folder", "inode-symlink": "link",
        }

        def file_svg(p, kind):
            icon = p["icon"]
            sym = symbols.get(KIND_ICON[kind])
            if sym:
                glyph = (f'<g transform="{sym["transform"]}">'
                         f'<path d="{sym["d"]}"/></g>')
            else:
                glyph = '<rect x="46" y="44" width="25" height="20" rx="3"/>'
            return f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 96">
  <rect x="33" y="14" width="62" height="76" rx="10" fill="{p["back"]}"/>
  <path d="M27 20a10 10 0 0 1 10-10h29l24 24v44a10 10 0 0 1-10 10H37a10 10 0 0 1-10-10z" fill="{p["front"]}"/>
  <path d="M66 10l24 24H76a10 10 0 0 1-10-10z" fill="{mix(p["front"], icon, 0.22)}"/>
  <g fill="{icon}">{glyph}</g>
</svg>
'''

        mimes = os.path.join(out_dir, "scalable", "mimetypes")
        if os.path.isdir(mimes):
            shutil.rmtree(mimes)
        os.makedirs(mimes)
        for name, kind in file_kinds.items():
            with open(os.path.join(mimes, name + ".svg"), "w") as f:
                f.write(file_svg(hues[KIND_HUE[kind]], kind))

    os.makedirs(out_dir, exist_ok=True)
    dirs = "scalable/places"
    if file_kinds:
        dirs += ",scalable/mimetypes"
    with open(os.path.join(out_dir, "index.theme"), "w") as f:
        f.write(f"""[Icon Theme]
Name=Material Folder
Comment=Material 3 Expressive folder and file icons generated from the Material You palette
Inherits={args.inherit}
Example=folder
FollowsColorScheme=false

Directories={dirs}

[scalable/places]
Size=128
Type=Scalable
MinSize=16
MaxSize=512
Context=Places
""")
        if file_kinds:
            f.write("""
[scalable/mimetypes]
Size=128
Type=Scalable
MinSize=16
MaxSize=512
Context=MimeTypes
""")
    print(f"Wrote {len(icons)} folder icons and {len(file_kinds)} file icons to {out_dir}")


if __name__ == "__main__":
    main()

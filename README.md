# Materialicious

A monochrome icon theme family for Linux desktops, with two Matugen-aware color styles.

<p align="center">
  <img src="screenshots/hero.png" alt="Material-Solo and Material-Grad icon themes" width="800">
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: GPL-3.0-only" src="https://img.shields.io/badge/license-GPL--3.0--only-blue.svg"></a>
  <img alt="Icon themes" src="https://img.shields.io/badge/themes-Solo%20%7C%20Grad-8b6cef">
  <img alt="Matugen" src="https://img.shields.io/badge/Matugen-supported-6c9">
</p>

## Styles

- **Material-Solo** — flat icons with a single baked-in accent color. It does not automatically change when Matugen updates.
- **Material-Grad** — duotone icons mapped from dark to accent colors. The included Matugen hook recolors this variant when the palette changes.

Both themes use Material 3 Expressive layered folders with Material Symbols file icons, generated from a Material You palette by [tools/material-folder](tools/material-folder).

The themes combine a monochrome icon set with Material folder shapes and additional application glyphs. Application artwork is derived from upstream icons; see [Sources](#sources).

## Preview

Examples below are the actual SVG assets shipped in each theme.

| Context | Material-Solo | Material-Grad |
|---|---|---|
| Firefox | <img src="Material-Solo/apps/scalable/firefox.svg" alt="Firefox application icon in Material-Solo" width="64"> | <img src="Material-Grad/apps/scalable/firefox.svg" alt="Firefox application icon in Material-Grad" width="64"> |
| Files | <img src="Material-Solo/apps/scalable/org.gnome.Nautilus.svg" alt="Files application icon in Material-Solo" width="64"> | <img src="Material-Grad/apps/scalable/org.gnome.Nautilus.svg" alt="Files application icon in Material-Grad" width="64"> |
| Terminal | <img src="Material-Solo/apps/scalable/org.gnome.Terminal.svg" alt="Terminal application icon in Material-Solo" width="64"> | <img src="Material-Grad/apps/scalable/org.gnome.Terminal.svg" alt="Terminal application icon in Material-Grad" width="64"> |
| Folder | <img src="Material-Solo/places/scalable/folder.svg" alt="Folder icon in Material-Solo" width="64"> | <img src="Material-Grad/places/scalable/folder.svg" alt="Folder icon in Material-Grad" width="64"> |
| Downloads folder | <img src="Material-Solo/places/scalable/folder-download.svg" alt="Downloads folder icon in Material-Solo" width="64"> | <img src="Material-Grad/places/scalable/folder-download.svg" alt="Downloads folder icon in Material-Grad" width="64"> |
| Computer device | <img src="Material-Solo/devices/scalable/computer.svg" alt="Computer device icon in Material-Solo" width="64"> | <img src="Material-Grad/devices/scalable/computer.svg" alt="Computer device icon in Material-Grad" width="64"> |

## Install

Clone or download this repository, then run:

```sh
./install.sh
gsettings set org.gnome.desktop.interface icon-theme Material-Grad
```

Choose `Material-Solo` instead if you prefer the static flat style. The installer links the themes into `~/.icons`.

For Matugen integration and dependency setup, follow [SETUP.md](SETUP.md). Only Material-Grad is recolored by the provided hook; regenerate the baked folder/file icons in both themes from the palette with [tools/material-folder](tools/material-folder).

## Recolor and add icons

The generator `mono-icons.py` recolors SVG artwork. For example, to recolor an existing Grad icon:

```sh
python3 mono-icons.py --dark "#000000" --light "#c9bfff" --radius 0.5 \\
  --linear Material-Grad/apps/scalable/<icon>.svg
```

To create a duotone icon from source artwork, place the source SVG in `sources/` and run:

```sh
python3 mono-icons.py --dark "#000000" --light "#c9bfff" --radius 0.5 \\
  --autoscale --outdir Material-Grad/apps/scalable sources/<app>.svg
```

The generator writes a `.mono.svg` output and never overwrites an existing output unless `--force` is given. Review it before replacing an existing theme icon. The `sources/` directory is used when adding icons, not during normal Matugen recoloring. Run with `--check` to verify, without writing anything, whether existing outputs already match what the current inputs and options would generate.

### Supported SVG color formats

- **Recolored:** `#rgb`, `#rrggbb`, `#rgba`, `#rrggbbaa`, `rgb(r,g,b)`, and `rgba(r,g,b,a)` — alpha is preserved for the alpha formats. Gradient `stop-color`s in these formats are recolored too.
- **Preserved as-is:** `currentColor`, `url(#...)` references, `var(...)`, and CSS keywords such as `none`, `inherit`, and `transparent`.
- **Left unchanged with a warning:** named colors, `hsl()`/`hsla()`, modern space-separated color functions, and other unsupported syntax.

See the header of [`mono-icons.py`](mono-icons.py) for the full generator documentation, including `--jobs` batch mode.

## Request an icon

Check whether the icon already exists, then use the [missing-icon issue template](.github/ISSUE_TEMPLATE/missing-icon.yml). Provide the app or icon name and explain what's missing; links and screenshots are optional.

## License

**Project license:** [GPL-3.0-only](LICENSE)

Third-party artwork retains its respective upstream licenses and attribution requirements. Required YAMIS attribution is preserved in both themes’ `Authors` files.

## Sources

Materialicious incorporates or derives artwork from these projects:

- [Yet Another Monochrome Icon Set (YAMIS)](https://bitbucket.org/dirn-typo/yet-another-monochrome-icon-set) — by dirn, loosely based on Orion by Storm Rosenaa.
- [Tela](https://github.com/vinceliuice/Tela-icon-theme) — folder shapes and source glyphs.
- [Papirus](https://github.com/PapirusDevelopmentTeam/papirus-icon-theme) — selected application and fallback glyphs.
- [illogical-impulse](https://github.com/end-4/dots-hyprland) — layered folder art (`FolderArt.qml`) and file-manager `KIND_MAP` file-kind mapping.
- [Material Symbols](https://fonts.google.com/icons) — Rounded glyph outlines used by the folder and file icons.
- [GNOME Adwaita / hicolor](https://gitlab.gnome.org/GNOME/adwaita-icon-theme) — selected system glyphs.
- [Bibata](https://github.com/ful1e5/Bibata_Cursor) — reference for the sibling cursor themes’ Matugen-accent workflow.
- Application icons from Flathub and their respective upstream projects.
- [Matugen](https://github.com/InioX/matugen) — palette generation.

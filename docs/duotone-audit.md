# Duotone audit — Material-Grad vs current Matugen palette

Generated 2026-12-11 by rendering every registered duotone in
`grad_icon.sh` (`duotone_icons`, 159 icons) at 128px on the dark
app-grid background and judging each icon one by one for:

- **TOO DARK** — body/details sink into the dark background
- **WASHED** — pale-on-pale, internal detail lost
- **SHAPE UNDEFINED** — silhouette or internal shapes merge at grid size
- **OK** — shape reads clearly at grid size

Metrics are luminance (Rec.709, 0–1) over opaque pixels: mean, stddev,
fraction dark (<0.18), fraction bright (>0.6). Current palette at audit
time: primary `#ffb2bd`, on_primary `#670025` (changed mid-session 2026-12-11; earlier verdicts were under `#d0dd7f`/`#2d3400`). Dark-tile icons (black tile
with a light glyph) are intentional and marked OK when the glyph reads.

## Summary

- OK: 156 / 159 (after 2026-12-11 fix batch)
- Issues remaining: 3 / 159 (`gnome-control-center`, `org.gnome.SimpleScan`, `ABDownloadManager` — minor/design)

Fixed 2026-12-11: btop, Obfuscate, Meld, Start Center, Thunderbird, Lutris, Digikam, Xonotic, Hangul setup, DiskUtility, Connections, ChatGPT, Audacity, Slack, qBittorrent, Baobab, Logs.
Remaining minor: `gnome-control-center` (faint tools), `ABDownloadManager` (faint arrow), `org.gnome.SimpleScan` (shape reads as hat — source design).

## Full list

| # | Icon | Tune (grad_icon.sh case) | Mean | Std | Dark% | Bright% | Verdict | Issue |
|---|---|---|---|---|---|---|---|---|
| 000 | `org.gnome.Calculator` | (default hook params) | 0.669 | 0.159 | 0.00 | 0.66 | **OK** | Shape defined at grid size on a dark background. |
| 001 | `org.gnome.Nautilus` | min-t 0.35 | 0.479 | 0.104 | 0.00 | 0.19 | **OK (feedback round 3)** | Retuned per manual one-by-one pass + user GUI feedback. |
| 002 | `kitty` | piecewise 0.247:0.42,0.46:0.52,0.48:0.58,0.95:0.88,1.0:0.92 | 0.610 | 0.069 | 0.00 | 0.49 | **OK (feedback round 3)** | Retuned per manual one-by-one pass + user GUI feedback. |
| 003 | `firefox` | min-t 0.30 | 0.510 | 0.132 | 0.00 | 0.26 | **OK** | Shape defined at grid size on a dark background. |
| 004 | `gnome-control-center` | piecewise 0.40:0.50,0.46:0.60,0.89:0.80,1.0:0.95 | 0.655 | 0.092 | 0.00 | 0.40 | **OK (swap round)** | Base/detail ramp swapped per user feedback 2026-12-11. |
| 005 | `org.gnome.Terminal` | piecewise 0.0:0.12,0.31:0.42,0.38:0.50,0.64:0.70,1.0:0.95 | 0.568 | 0.066 | 0.00 | 0.10 | **OK (feedback round 3)** | Retuned per manual one-by-one pass + user GUI feedback. |
| 006 | `libreoffice-calc` | min-t 0.30 | 0.475 | 0.129 | 0.00 | 0.17 | **OK** | Shape defined at grid size on a dark background. |
| 007 | `telegram` | (default hook params) | 0.442 | 0.162 | 0.00 | 0.18 | **OK** | Shape defined at grid size on a dark background. |
| 008 | `spotify-client` | (default hook params) | 0.570 | 0.103 | 0.00 | 0.77 | **OK** | Shape defined at grid size on a dark background. |
| 009 | `org.gnome.Weather` | min-t 0.35 linear | 0.622 | 0.175 | 0.00 | 0.51 | **OK** | Shape defined at grid size on a dark background. |
| 010 | `com.google.Chrome` | min-t 0.30 | 0.523 | 0.158 | 0.00 | 0.35 | **OK** | Shape defined at grid size on a dark background. |
| 011 | `zen-browser` | (default hook params) | 0.600 | 0.174 | 0.00 | 0.59 | **OK** | Shape defined at grid size on a dark background. |
| 012 | `firefox-nightly` | min-t 0.30 | 0.492 | 0.116 | 0.00 | 0.17 | **OK** | Shape defined at grid size on a dark background. |
| 013 | `dev.zed.Zed` | piecewise 0.247:0.35,0.31:0.45,0.45:0.60,0.89:0.90,1.0:0.95 | 0.586 | 0.062 | 0.00 | 0.15 | **OK (feedback round 3)** | Retuned per manual one-by-one pass + user GUI feedback. |
| 014 | `brave-origin-nightly` | piecewise 0.32:0.42,0.40:0.52,0.45:0.60,1.0:0.95 | 0.674 | 0.101 | 0.00 | 0.45 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 015 | `dev.boxxy.BoxxyTerminal` | (default hook params) | 0.449 | 0.160 | 0.00 | 0.17 | **OK (feedback round 3)** | Retuned per manual one-by-one pass + user GUI feedback. |
| 016 | `io.github.giantpinkrobots.varia` | (default hook params) | 0.763 | 0.111 | 0.00 | 0.91 | **OK** | Shape defined at grid size on a dark background. |
| 017 | `nekobox` | (default hook params) | 0.657 | 0.110 | 0.00 | 0.89 | **OK (feedback round 3)** | Retuned per manual one-by-one pass + user GUI feedback. |
| 018 | `wechat` | (default hook params) | 0.640 | 0.126 | 0.00 | 0.44 | **OK (feedback round 3)** | Retuned per manual one-by-one pass + user GUI feedback. |
| 019 | `qbittorrent` | piecewise 0.30:0.40,0.38:0.52,0.44:0.58,0.75:0.75,1.0:0.95 | 0.649 | 0.078 | 0.00 | 0.39 | **OK (swap round)** | Base/detail ramp swapped per user feedback 2026-12-11. |
| 020 | `vlc` | min-t 0.30 | 0.537 | 0.195 | 0.00 | 0.34 | **OK** | Shape defined at grid size on a dark background. |
| 021 | `org.gnome.Software` | (default hook params) | 0.694 | 0.121 | 0.00 | 0.86 | **OK** | Shape defined at grid size on a dark background. |
| 022 | `org.gnome.SystemMonitor` | (default hook params) | 0.516 | 0.111 | 0.00 | 0.26 | **OK (feedback round 3)** | Retuned per manual one-by-one pass + user GUI feedback. |
| 023 | `org.gnome.Maps` | min-t 0.15 | 0.554 | 0.231 | 0.00 | 0.51 | **OK (feedback round 3)** | Retuned per manual one-by-one pass + user GUI feedback. |
| 024 | `org.gnome.Loupe` | (default hook params) | 0.663 | 0.122 | 0.00 | 0.68 | **OK** | Shape defined at grid size on a dark background. |
| 025 | `org.gnome.Papers` | min-t 0.30 | 0.619 | 0.174 | 0.00 | 0.61 | **OK (feedback round 3)** | Retuned per manual one-by-one pass + user GUI feedback. |
| 026 | `org.gnome.TextEditor` | invert min-t 0.30 max-t 0.88 | 0.494 | 0.115 | 0.00 | 0.31 | **OK (feedback round 3)** | Retuned per manual one-by-one pass + user GUI feedback. |
| 027 | `org.gnome.Snapshot` | (default hook params) | 0.489 | 0.170 | 0.00 | 0.26 | **OK** | Shape defined at grid size on a dark background. |
| 028 | `org.gnome.Screenshot` | min-t 0.40 | 0.541 | 0.148 | 0.00 | 0.23 | **OK** | Shape defined at grid size on a dark background. |
| 029 | `org.gnome.Meld` | min-t 0.30 | 0.445 | 0.049 | 0.00 | 0.00 | **OK (feedback round 3)** | Retuned per manual one-by-one pass + user GUI feedback. |
| 030 | `org.gnome.SimpleScan` | (default hook params) | 0.517 | 0.174 | 0.00 | 0.32 | **OK (feedback round)** | Retuned/accepted after user GUI review 2026-12-11. |
| 031 | `com.mattjakeman.ExtensionManager` | piecewise 0.03:0.08,0.50:0.35,1.0:0.95 | 0.438 | 0.055 | 0.00 | 0.00 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 032 | `com.belmoussaoui.Obfuscate` | (default hook params) | 0.625 | 0.135 | 0.00 | 0.64 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 033 | `gparted` | min-t 0.30 | 0.501 | 0.111 | 0.00 | 0.14 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 034 | `io.bassi.Amberol` | min-t 0.35 linear | 0.580 | 0.201 | 0.00 | 0.40 | **OK** | Shape defined at grid size on a dark background. |
| 035 | `io.github.SakibShahariar.MediaGrab` | (default hook params) | 0.546 | 0.154 | 0.00 | 0.26 | **OK (feedback round 3)** | Retuned per manual one-by-one pass + user GUI feedback. |
| 036 | `io.github.SakibShahariar.Viloja` | (default hook params) | 0.446 | 0.135 | 0.00 | 0.12 | **OK** | Shape defined at grid size on a dark background. |
| 037 | `io.github.sakibshahariar.Faultline` | (default hook params) | 0.412 | 0.104 | 0.00 | 0.09 | **OK** | Shape defined at grid size on a dark background. |
| 038 | `io.github.sakibshahariar.RpmDrop` | (default hook params) | 0.488 | 0.156 | 0.00 | 0.23 | **OK** | Shape defined at grid size on a dark background. |
| 039 | `libreoffice-writer` | min-t 0.25 | 0.444 | 0.156 | 0.00 | 0.18 | **OK** | Shape defined at grid size on a dark background. |
| 040 | `org.gnome.Calendar` | (default hook params) | 0.638 | 0.169 | 0.00 | 0.72 | **OK** | Shape defined at grid size on a dark background. |
| 041 | `org.gnome.DiskUtility` | piecewise 0.30:0.35,0.67:0.62,0.90:0.85,1.0:0.95 | 0.650 | 0.080 | 0.00 | 0.80 | **OK (fixed 2026-12-11)** | Retuned per audit fix batch; see grad_icon.sh case. |
| 042 | `org.gnome.clocks` | (default hook params) | 0.746 | 0.091 | 0.00 | 0.94 | **OK** | Shape defined at grid size on a dark background. |
| 043 | `org.gtk.Demo4` | (default hook params) | 0.658 | 0.157 | 0.00 | 0.61 | **OK** | Shape defined at grid size on a dark background. |
| 044 | `org.gnome.tweaks` | min-t 0.10 max-t 0.85 | 0.612 | 0.137 | 0.00 | 0.80 | **OK** | Shape defined at grid size on a dark background. |
| 045 | `mpv` | piecewise 0.20:0.30,0.30:0.46,1.0:0.96 | 0.615 | 0.105 | 0.00 | 0.23 | **OK (feedback round 3)** | Retuned per manual one-by-one pass + user GUI feedback. |
| 046 | `org.gnome.Boxes` | piecewise 0.31:0.40,0.77:0.72,1.0:0.98 | 0.591 | 0.085 | 0.00 | 0.27 | **OK (swap round)** | Base/detail ramp swapped per user feedback 2026-12-11. |
| 047 | `org.gnome.baobab` | (default hook params) | 0.587 | 0.164 | 0.00 | 0.37 | **OK (feedback round)** | Retuned/accepted after user GUI review 2026-12-11. |
| 048 | `org.gnome.Settings` | piecewise 0.6:0.3,0.65:0.45,0.75:0.6,0.86:0.75,1.0:0.95 | 0.698 | 0.054 | 0.00 | 0.88 | **OK** | Shape defined at grid size on a dark background. |
| 049 | `org.gnome.Extensions` | (default hook params) | 0.502 | 0.164 | 0.00 | 0.41 | **OK** | Shape defined at grid size on a dark background. |
| 050 | `libreoffice-impress` | min-t 0.30 | 0.473 | 0.134 | 0.00 | 0.17 | **OK** | Shape defined at grid size on a dark background. |
| 051 | `btop` | min-t 0.10 max-t 0.85 | 0.280 | 0.008 | 0.00 | 0.00 | **OK (feedback round 3)** | Retuned per manual one-by-one pass + user GUI feedback. |
| 052 | `org.gnome.Logs` | piecewise 0.31:0.32,0.43:0.36,0.51:0.42,0.69:0.52,1.0:0.82 | 0.635 | 0.063 | 0.00 | 0.63 | **OK (fixed 2026-12-11)** | Retuned per audit fix batch; see grad_icon.sh case. |
| 053 | `org.gnome.font-viewer` | piecewise 0.39:0.50,1.0:0.95 | 0.610 | 0.064 | 0.00 | 0.14 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 054 | `org.gnome.Connections` | piecewise 0.25:0.35,0.37:0.50,0.52:0.70,1.0:0.95 | 0.604 | 0.092 | 0.00 | 0.34 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 055 | `org.gnome.Characters` | piecewise 0.25:0.24,0.39:0.30,0.53:0.36,0.74:0.48,1.0:0.80 | 0.640 | 0.054 | 0.00 | 0.80 | **OK (feedback round)** | Retuned/accepted after user GUI review 2026-12-11. |
| 056 | `org.gnome.Yelp` | piecewise 0.42:0.42,0.9:0.70,1.0:0.95 | 0.597 | 0.064 | 0.00 | 0.36 | **OK (swap round)** | Base/detail ramp swapped per user feedback 2026-12-11. |
| 057 | `org.gnome.Shell.Extensions` | (default hook params) | 0.502 | 0.164 | 0.00 | 0.41 | **OK** | Shape defined at grid size on a dark background. |
| 058 | `libreoffice-base` | piecewise 0.27:0.32,0.34:0.50,0.48:0.65,0.65:0.80,1.0:0.95 | 0.624 | 0.068 | 0.00 | 0.31 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 059 | `libreoffice-draw` | min-t 0.30 | 0.492 | 0.150 | 0.00 | 0.21 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 060 | `libreoffice-math` | (default hook params) | 0.553 | 0.086 | 0.00 | 0.15 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 061 | `libreoffice-startcenter` | piecewise 0.31:0.15,0.37:0.35,0.67:0.55,0.93:0.65,1.0:0.80 | 0.560 | 0.114 | 0.00 | 0.57 | **OK (fixed 2026-12-11)** | Retuned per audit fix batch; see grad_icon.sh case. |
| 062 | `qemu` | piecewise 0.31:0.45,0.38:0.50,0.53:0.78,1.0:0.95 | 0.596 | 0.063 | 0.00 | 0.21 | **OK (feedback round 3)** | Retuned per manual one-by-one pass + user GUI feedback. |
| 063 | `preferences-system` | piecewise 0.40:0.50,0.46:0.60,0.89:0.80,1.0:0.95 | 0.655 | 0.092 | 0.00 | 0.40 | **OK (swap round)** | Base/detail ramp swapped per user feedback 2026-12-11. |
| 064 | `balena-etcher` | (default hook params) | 0.560 | 0.181 | 0.00 | 0.43 | **OK** | Shape defined at grid size on a dark background. |
| 065 | `ca.desrt.dconf-editor` | piecewise 0.48:0.30,0.51:0.40,0.80:0.55,0.89:0.66,1.0:0.92 | 0.637 | 0.057 | 0.00 | 0.89 | **OK (feedback round)** | Retuned/accepted after user GUI review 2026-12-11. |
| 066 | `helium` | piecewise 0.28:0.45,0.36:0.55,1.0:0.95 | 0.604 | 0.083 | 0.00 | 0.18 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 067 | `ibus-setup-hangul` | piecewise 0.28:0.35,0.50:0.48,0.86:0.78,1.0:0.95 | 0.604 | 0.090 | 0.00 | 0.35 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 068 | `org.fedoraproject.MediaWriter` | (default hook params) | 0.439 | 0.149 | 0.00 | 0.13 | **OK (feedback round 3)** | Retuned per manual one-by-one pass + user GUI feedback. |
| 069 | `com.github.rafostar.Clapper` | piecewise 0.25:0.28,0.32:0.48,0.80:0.65,0.89:0.78,1.0:0.95 | 0.616 | 0.063 | 0.00 | 0.35 | **OK (swap round)** | Base/detail ramp swapped per user feedback 2026-12-11. |
| 070 | `ABDownloadManager` | min-t 0.30 | 0.413 | 0.036 | 0.00 | 0.00 | **OK (feedback round 3)** | Retuned per manual one-by-one pass + user GUI feedback. |
| 071 | `actions-for-nautilus-configurator` | piecewise 0.4:0.3,0.5:0.42,0.6:0.55,0.7:0.7,0.8:0.8,0.9:0.9 | 0.638 | 0.067 | 0.00 | 0.47 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 072 | `chatgpt` | piecewise 0.18:0.30,0.25:0.42,0.33:0.55,1.0:0.85 | 0.657 | 0.062 | 0.00 | 0.87 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 073 | `gnome-color-manager` | piecewise 0.08:0.05,0.3:0.3,0.5:0.6,0.72:0.85,1.0:0.95 | 0.708 | 0.094 | 0.00 | 0.77 | **OK** | Shape defined at grid size on a dark background. |
| 074 | `ibus` | piecewise 0.03:0.12,0.35:0.35,0.5:0.5,0.8:0.72,1.0:0.88 | 0.551 | 0.094 | 0.00 | 0.22 | **OK (swap round)** | Base/detail ramp swapped per user feedback 2026-12-11. |
| 075 | `ibus-anthy` | piecewise 0.51:0.35,1.0:0.95 | 0.564 | 0.105 | 0.00 | 0.17 | **OK (swap round)** | Base/detail ramp swapped per user feedback 2026-12-11. |
| 076 | `ibus-setup` | piecewise 0.08:0.05,0.3:0.3,0.5:0.6,0.72:0.85,1.0:0.95 | 0.656 | 0.046 | 0.00 | 0.99 | **OK (swap round)** | Base/detail ramp swapped per user feedback 2026-12-11. |
| 077 | `ibus-typing-booster` | piecewise 0.08:0.05,0.3:0.3,0.5:0.6,0.72:0.85,1.0:0.95 | 0.667 | 0.103 | 0.00 | 0.60 | **OK** | Shape defined at grid size on a dark background. |
| 078 | `material-screensaver` | piecewise 0.34:0.3,1.0:0.95 | 0.525 | 0.097 | 0.00 | 0.12 | **OK (swap round)** | Base/detail ramp swapped per user feedback 2026-12-11. |
| 079 | `orca` | piecewise 0.05:0.05,0.2:0.25,0.4:0.5,0.6:0.75,0.8:0.9,1.0:0.95 | 0.570 | 0.079 | 0.00 | 0.10 | **OK (swap round)** | Base/detail ramp swapped per user feedback 2026-12-11. |
| 080 | `org.freedesktop.IBus.Chewing.Setup` | piecewise 0.08:0.05,0.3:0.3,0.5:0.6,0.72:0.85,1.0:0.95 | 0.651 | 0.059 | 0.00 | 0.90 | **OK (swap round)** | Base/detail ramp swapped per user feedback 2026-12-11. |
| 081 | `org.freedesktop.MalcontentControl` | piecewise 0.28:0.35,0.40:0.48,0.55:0.62,1.0:0.85 | 0.677 | 0.068 | 0.00 | 0.84 | **OK (feedback round)** | Retuned/accepted after user GUI review 2026-12-11. |
| 082 | `org.gnome.BrowserConnector` | piecewise 0.20:0.30,0.30:0.45,0.42:0.62,1.0:0.90 | 0.641 | 0.071 | 0.00 | 0.35 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 083 | `org.gnome.Evolution-alarm-notify` | piecewise 0.05:0.05,0.25:0.28,0.45:0.55,0.7:0.85,1.0:0.95 | 0.725 | 0.092 | 0.00 | 0.91 | **OK (feedback round)** | Retuned/accepted after user GUI review 2026-12-11. |
| 084 | `org.gnome.Tecla` | piecewise 0.25:0.38,0.32:0.52,0.42:0.68,1.0:0.95 | 0.586 | 0.071 | 0.00 | 0.45 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 085 | `rygel` | piecewise 0.28:0.32,0.36:0.45,0.46:0.60,1.0:0.88 | 0.664 | 0.069 | 0.00 | 0.99 | **OK (swap round)** | Base/detail ramp swapped per user feedback 2026-12-11. |
| 086 | `gimp` | piecewise 0.25:0.28,0.36:0.45,0.54:0.65,0.65:0.75,1.0:0.92 | 0.579 | 0.102 | 0.00 | 0.21 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 087 | `krita` | piecewise 0.25:0.32,0.34:0.45,0.46:0.60,1.0:0.88 | 0.666 | 0.075 | 0.00 | 0.84 | **OK (feedback round)** | Retuned/accepted after user GUI review 2026-12-11. |
| 088 | `transmission` | piecewise 0.20:0.30,0.28:0.42,0.36:0.55,1.0:0.88 | 0.682 | 0.068 | 0.00 | 0.92 | **OK (feedback round)** | Retuned/accepted after user GUI review 2026-12-11. |
| 089 | `freetube` | piecewise 0.05:0.05,0.3:0.35,0.55:0.55,0.8:0.7,1.0:0.85 | 0.674 | 0.070 | 0.00 | 0.77 | **OK (feedback round)** | Retuned/accepted after user GUI review 2026-12-11. |
| 090 | `darktable` | piecewise 0.2:0.25,0.24:0.3,0.33:0.42,0.43:0.55,0.5:0.62,0.52:0.65,0.73:0.82,1.0:0.9 | 0.575 | 0.094 | 0.00 | 0.47 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 091 | `gcolor3` | piecewise 0.25:0.28,0.36:0.4,0.39:0.45,0.48:0.52,0.55:0.6,0.66:0.68,0.81:0.8,1.0:0.9 | 0.626 | 0.086 | 0.00 | 0.51 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 092 | `qalculate` | piecewise 0.1:0.08,0.3:0.3,0.5:0.55,0.7:0.78,1.0:0.95 | 0.543 | 0.070 | 0.00 | 0.07 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 093 | `kdenlive` | piecewise 0.08:0.1,0.25:0.32,0.45:0.55,0.65:0.78,1.0:0.95 | 0.561 | 0.062 | 0.00 | 0.20 | **OK (feedback round 3)** | Retuned per manual one-by-one pass + user GUI feedback. |
| 094 | `obsidian` | min-t 0.10 max-t 0.85 | 0.337 | 0.080 | 0.00 | 0.00 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 095 | `audacity` | piecewise 0.32:0.45,0.5:0.6,0.56:0.68,0.7:0.8,0.9:0.92,1.0:0.95 | 0.609 | 0.063 | 0.00 | 0.32 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 096 | `android-studio` | piecewise 0.02:0.06,0.06:0.11,0.12:0.27,0.20:0.42,0.30:0.56,0.44:0.70,0.60:0.82,0.78:0.89,1.0:0.92 | 0.676 | 0.070 | 0.00 | 0.73 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 097 | `arduino` | piecewise 0.3:0.15,0.35:0.35,0.45:0.45,0.55:0.6,0.8:0.75,1.0:0.85 | 0.666 | 0.082 | 0.00 | 0.65 | **OK (feedback round)** | Retuned/accepted after user GUI review 2026-12-11. |
| 098 | `blender` | piecewise 0.5:0.15,0.55:0.3,0.7:0.5,0.8:0.65,0.9:0.85,1.0:0.95 | 0.636 | 0.089 | 0.00 | 0.91 | **OK** | Shape defined at grid size on a dark background. |
| 099 | `discord` | piecewise 0.05:0.12,0.5:0.45,0.55:0.6,0.85:0.8,1.0:0.95 | 0.614 | 0.122 | 0.00 | 0.30 | **OK (swap round)** | Base/detail ramp swapped per user feedback 2026-12-11. |
| 100 | `opera` | piecewise 0.2:0.3,0.28:0.45,0.35:0.6,0.55:0.75,1.0:0.92 | 0.597 | 0.060 | 0.00 | 0.57 | **OK** | Shape defined at grid size on a dark background. |
| 101 | `slack` | piecewise 0.15:0.1,0.3:0.25,0.5:0.38,0.7:0.5,0.8:0.58,0.9:0.72,1.0:0.85 | 0.644 | 0.070 | 0.00 | 0.70 | **OK (fixed 2026-12-11)** | Retuned per audit fix batch; see grad_icon.sh case. |
| 102 | `steam` | piecewise 0.03:0.1,0.3:0.35,0.5:0.55,0.7:0.7,0.85:0.88,1.0:0.95 | 0.596 | 0.125 | 0.00 | 0.28 | **OK (feedback round 3)** | Retuned per manual one-by-one pass + user GUI feedback. |
| 103 | `vivaldi` | piecewise 0.3:0.15,0.33:0.35,0.5:0.55,0.6:0.7,0.85:0.9,1.0:0.95 | 0.615 | 0.132 | 0.00 | 0.32 | **OK (feedback round 3)** | Retuned per manual one-by-one pass + user GUI feedback. |
| 104 | `vscode` | min-t 0.10 max-t 0.85 | 0.316 | 0.044 | 0.00 | 0.00 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 105 | `eclipse` | piecewise 0.08:0.12,0.2:0.3,0.35:0.5,0.6:0.68,0.8:0.82,1.0:0.9 | 0.615 | 0.103 | 0.00 | 0.44 | **OK (swap round)** | Base/detail ramp swapped per user feedback 2026-12-11. |
| 106 | `pycharm` | piecewise 0.05:0.15,0.2:0.3,0.35:0.5,0.6:0.66,0.75:0.82,1.0:0.92 | 0.633 | 0.107 | 0.00 | 0.55 | **OK (feedback round 3)** | Retuned per manual one-by-one pass + user GUI feedback. |
| 107 | `thunderbird` | piecewise 0.15:0.1,0.3:0.35,0.4:0.5,0.5:0.6,0.6:0.68,0.8:0.8,1.0:0.9 | 0.636 | 0.071 | 0.00 | 0.70 | **OK (feedback round 3)** | Retuned per manual one-by-one pass + user GUI feedback. |
| 108 | `lutris` | piecewise 0.15:0.1,0.35:0.3,0.45:0.42,0.6:0.6,0.7:0.78,0.9:0.92 | 0.627 | 0.083 | 0.00 | 0.55 | **OK (feedback round 3)** | Retuned per manual one-by-one pass + user GUI feedback. |
| 109 | `rawtherapee` | piecewise 0.05:0.12,0.25:0.3,0.4:0.45,0.6:0.6,0.75:0.75,0.9:0.88,1.0:0.92 | 0.650 | 0.073 | 0.00 | 0.64 | **OK (feedback round)** | Retuned/accepted after user GUI review 2026-12-11. |
| 110 | `tenacity` | piecewise 0.05:0.1,0.3:0.3,0.5:0.5,0.7:0.68,0.9:0.85,1.0:0.92 | 0.632 | 0.148 | 0.00 | 0.47 | **OK** | Shape defined at grid size on a dark background. |
| 111 | `virtualbox` | piecewise 0.03:0.1,0.3:0.35,0.5:0.55,0.7:0.72,0.85:0.88,1.0:0.92 | 0.606 | 0.092 | 0.00 | 0.43 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 112 | `inkscape` | piecewise 0.05:0.1,0.3:0.3,0.5:0.5,0.7:0.68,0.9:0.85,1.0:0.92 | 0.523 | 0.084 | 0.00 | 0.09 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 113 | `flameshot` | piecewise 0.12:0.05,0.2:0.28,0.3:0.5,0.4:0.68,0.5:0.78,0.6:0.87,0.75:0.93 | 0.615 | 0.071 | 0.00 | 0.28 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 114 | `digikam` | piecewise 0.03:0.12,0.25:0.3,0.4:0.48,0.6:0.62,0.8:0.78,1.0:0.88 | 0.540 | 0.052 | 0.00 | 0.08 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 115 | `monero` | piecewise 0.15:0.15,0.3:0.35,0.45:0.55,0.6:0.7,0.8:0.85,1.0:0.93 | 0.642 | 0.098 | 0.00 | 0.74 | **OK (feedback round)** | Retuned/accepted after user GUI review 2026-12-11. |
| 116 | `freecad` | piecewise 0.15:0.15,0.3:0.35,0.45:0.55,0.6:0.7,0.8:0.85,1.0:0.93 | 0.653 | 0.081 | 0.00 | 0.57 | **OK (swap round)** | Base/detail ramp swapped per user feedback 2026-12-11. |
| 117 | `jadx` | piecewise 0.15:0.15,0.3:0.35,0.45:0.55,0.6:0.7,0.8:0.85,1.0:0.93 | 0.568 | 0.109 | 0.00 | 0.41 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 118 | `wesnoth` | piecewise 0.15:0.15,0.3:0.35,0.45:0.55,0.6:0.7,0.8:0.85,1.0:0.93 | 0.613 | 0.128 | 0.00 | 0.40 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 119 | `warzone2100` | piecewise 0.15:0.15,0.3:0.35,0.45:0.55,0.6:0.7,0.8:0.85,1.0:0.93 | 0.580 | 0.090 | 0.00 | 0.48 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 120 | `burpsuite` | piecewise 0.15:0.15,0.3:0.35,0.45:0.55,0.6:0.7,0.8:0.85,1.0:0.93 | 0.573 | 0.097 | 0.00 | 0.49 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 121 | `appcode` | piecewise 0.15:0.15,0.3:0.35,0.45:0.55,0.6:0.7,0.8:0.85,1.0:0.93 | 0.611 | 0.115 | 0.00 | 0.61 | **OK (feedback round 3)** | Retuned per manual one-by-one pass + user GUI feedback. |
| 122 | `dataspell` | piecewise 0.15:0.15,0.3:0.35,0.45:0.55,0.6:0.7,0.8:0.85,1.0:0.93 | 0.620 | 0.120 | 0.00 | 0.62 | **OK (feedback round 3)** | Retuned per manual one-by-one pass + user GUI feedback. |
| 123 | `rubymine` | piecewise 0.15:0.15,0.3:0.35,0.45:0.55,0.6:0.7,0.8:0.85,1.0:0.93 | 0.584 | 0.111 | 0.00 | 0.40 | **OK (feedback round 3)** | Retuned per manual one-by-one pass + user GUI feedback. |
| 124 | `kakoune` | min-t 0.10 max-t 0.85 | 0.400 | 0.128 | 0.00 | 0.12 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 125 | `min` | min-t 0.10 max-t 0.85 | 0.407 | 0.144 | 0.00 | 0.25 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 126 | `qutebrowser` | piecewise 0.15:0.15,0.3:0.35,0.45:0.55,0.6:0.7,0.8:0.85,1.0:0.93 | 0.650 | 0.127 | 0.00 | 0.65 | **OK** | Shape defined at grid size on a dark background. |
| 127 | `ristretto` | piecewise 0.15:0.15,0.3:0.35,0.45:0.55,0.6:0.7,0.8:0.85,1.0:0.93 | 0.623 | 0.102 | 0.00 | 0.61 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 128 | `apktool` | min-t 0.10 max-t 0.85 | 0.445 | 0.142 | 0.00 | 0.24 | **OK (feedback round)** | Retuned/accepted after user GUI review 2026-12-11. |
| 129 | `aircrack-ng` | piecewise 0.02:0.06,0.05:0.10,0.09:0.19,0.14:0.32,0.20:0.46,0.28:0.60,0.38:0.72,0.52:0.82,0.70:0.88,1.0:0.92 | 0.695 | 0.053 | 0.00 | 0.98 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 130 | `intellij-idea` | piecewise 0.15:0.15,0.3:0.35,0.45:0.55,0.6:0.7,0.8:0.85,1.0:0.93 | 0.570 | 0.089 | 0.00 | 0.56 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 131 | `gnome-chess` | piecewise 0.15:0.15,0.3:0.35,0.45:0.55,0.6:0.7,0.8:0.85,1.0:0.93 | 0.642 | 0.105 | 0.00 | 0.42 | **OK (feedback round 3)** | Retuned per manual one-by-one pass + user GUI feedback. |
| 132 | `helix` | piecewise 0.15:0.15,0.3:0.35,0.45:0.55,0.6:0.7,0.8:0.85,1.0:0.93 | 0.552 | 0.093 | 0.00 | 0.29 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 133 | `deluge` | piecewise 0.15:0.15,0.3:0.35,0.45:0.55,0.6:0.7,0.8:0.85,1.0:0.93 | 0.572 | 0.079 | 0.00 | 0.36 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 134 | `code-oss` | piecewise 0.15:0.15,0.3:0.35,0.45:0.55,0.6:0.7,0.8:0.85,1.0:0.93 | 0.643 | 0.102 | 0.00 | 0.33 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 135 | `github-desktop` | piecewise 0.15:0.15,0.3:0.35,0.45:0.55,0.6:0.7,0.8:0.85,1.0:0.93 | 0.630 | 0.135 | 0.00 | 0.41 | **OK (feedback round 3)** | Retuned per manual one-by-one pass + user GUI feedback. |
| 136 | `metasploit` | piecewise 0.15:0.15,0.3:0.35,0.45:0.55,0.6:0.7,0.8:0.85,1.0:0.93 | 0.662 | 0.115 | 0.00 | 0.44 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 137 | `nmap` | piecewise 0.15:0.15,0.3:0.35,0.45:0.55,0.6:0.7,0.8:0.85,1.0:0.93 | 0.646 | 0.094 | 0.00 | 0.41 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 138 | `keepassxc` | min-t 0.10 max-t 0.85 | 0.367 | 0.185 | 0.00 | 0.22 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 139 | `bitwarden` | piecewise 0.15:0.15,0.3:0.35,0.45:0.55,0.6:0.7,0.8:0.85,1.0:0.93 | 0.607 | 0.106 | 0.00 | 0.27 | **OK (feedback round 3)** | Retuned per manual one-by-one pass + user GUI feedback. |
| 140 | `gitkraken` | min-t 0.10 max-t 0.85 | 0.324 | 0.076 | 0.00 | 0.00 | **OK (feedback round 3)** | Retuned per manual one-by-one pass + user GUI feedback. |
| 141 | `xonotic` | piecewise 0.02:0.05,0.05:0.09,0.10:0.20,0.16:0.36,0.24:0.52,0.34:0.67,0.46:0.78,0.60:0.86,0.78:0.90,1.0:0.92 | 0.686 | 0.053 | 0.00 | 0.98 | **OK (feedback round 3)** | Retuned per manual one-by-one pass + user GUI feedback. |
| 142 | `scummvm` | piecewise 0.15:0.15,0.3:0.35,0.45:0.55,0.6:0.7,0.8:0.85,1.0:0.93 | 0.611 | 0.096 | 0.00 | 0.47 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 143 | `sweethome3d` | piecewise 0.15:0.15,0.3:0.35,0.45:0.55,0.6:0.7,0.8:0.85,1.0:0.93 | 0.586 | 0.068 | 0.00 | 0.23 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 144 | `godot` | piecewise 0.15:0.15,0.3:0.35,0.45:0.55,0.6:0.7,0.8:0.85,1.0:0.93 | 0.641 | 0.069 | 0.00 | 0.92 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 145 | `bloomee` | piecewise 0.31:0.12,0.51:0.55,0.86:0.95 | 0.555 | 0.119 | 0.00 | 0.65 | **OK** | Shape defined at grid size on a dark background. |
| 146 | `com.github.tchx84.Flatseal` | (default hook params) | 0.733 | 0.117 | 0.00 | 0.86 | **OK** | Shape defined at grid size on a dark background. |
| 147 | `dialog-password` | (default hook params) | 0.493 | 0.202 | 0.00 | 0.29 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 148 | `io.github.kolunmi.Bazaar` | (default hook params) | 0.545 | 0.155 | 0.00 | 0.29 | **OK** | Shape defined at grid size on a dark background. |
| 149 | `it.mijorus.gearlever` | piecewise 0.30:0.15,0.55:0.45,0.85:0.95 | 0.635 | 0.072 | 0.00 | 0.74 | **OK** | Shape defined at grid size on a dark background. |
| 150 | `kwalletmanager` | (default hook params) | 0.669 | 0.171 | 0.00 | 0.64 | **OK** | Shape defined at grid size on a dark background. |
| 151 | `utilities-terminal` | (default hook params) | 0.450 | 0.068 | 0.00 | 0.04 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 152 | `kate` | (default hook params) | 0.537 | 0.119 | 0.00 | 0.26 | **OK** | Shape defined at grid size on a dark background. |
| 153 | `org.gnome.eog` | (default hook params) | 0.573 | 0.215 | 0.00 | 0.49 | **OK** | Shape defined at grid size on a dark background. |
| 154 | `org.localsend.localsend_app` | (default hook params) | 0.544 | 0.122 | 0.00 | 0.65 | **OK (feedback round 3)** | Retuned per manual one-by-one pass + user GUI feedback. |
| 155 | `org.kde.optiimage` | (default hook params) | 0.503 | 0.121 | 0.00 | 0.29 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 156 | `io.github.SakibShahariar.CoprHub` | min-t 0.25 | 0.388 | 0.069 | 0.00 | 0.03 | **OK (feedback round 2)** | Retuned per user GUI feedback 2026-12-11. |
| 157 | `brave` | (default hook params) | 0.544 | 0.215 | 0.00 | 0.40 | **OK** | Shape defined at grid size on a dark background. |
| 158 | `dev.sakib.Wallmat` | (default hook params) | 0.472 | 0.180 | 0.00 | 0.23 | **OK (feedback round 3)** | Retuned per manual one-by-one pass + user GUI feedback. |

## Notes

- Re-run after palette changes: the hook regenerates all duotones from
  `sources/` with `--dark <on_primary> --light <primary> --min-t 0.25`
  plus per-icon case flags, so this audit's verdicts are palette-specific.
- `btop` and `com.belmoussaoui.Obfuscate` likely need redrawn/simplified
  source artwork rather than ramp tuning.

## Other-apps round (2026-12-11)

- Symbolic contexts (both themes, ~1,684 files): hardcoded dark fills
  (`#2e3436` family) replaced with `currentColor` so symbolic icons follow
  the UI foreground instead of rendering fixed dark grey.
- Installed artwork apps converted to Grad duotones (registered):
  Gradia, Muse, Fresh, Sonora, Builder, CaptivePortal, Gtk3 Demo,
  Gtk3 Widget Factory, PrintEditor4, WidgetFactory4, Gtk4 NodeEditor,
  and the kisskh Chrome-webapp icon.
- Created missing icons: Manuscript, Mako, Valent (Grad duotone + Solo
  flat), appointment-soon (both themes, from symbolic), ProtonVPN alias
  (both themes, -> protonvpn-logo.svg).
- Remaining artwork files in Grad contexts (status game icons, colored
  folder variants, mimetype documents) retain upstream colors by design;
  convert batch-wise as they surface in the grid.


## Appendix — icons added after first audit (manual verdicts)

- `gtk3-widget-factory` — **TOO DARK**: Window interiors dark; borders light defined.
- `org.gtk.WidgetFactory4` — **TOO DARK**: Window interiors dark; borders light defined.
- `io.gitlab.ilshat_apps.manuscript` — **TOO DARK**: Scroll body dark purple; lines light defined.
- `io.github.tommkotzu.Mako` — **TOO DARK**: Cabinet body mid-dark purple; handles light defined.
- `fresh` — **MINOR WASHED**: Leaf and frame both light; frame outline low contrast.
- `org.gnome.Shell.CaptivePortal` — **SHAPE UNDEFINED**: Solid light hexagon blob; no portal/globe detail visible.
- All other appended icons (Gradia, Muse, Sonora, Builder, GTK demo apps,
  kisskh webapp, PrintEditor4, NodeEditor, Valent) judged OK: primary base,
  shapes defined at grid size.

## Final verification (2026-12-12)

- Registered duotones: 290 (159 original + artwork conversions in batches).
- Primary-based dominance: 254/290 icons have a primary-dominant base color;
  the remainder are mid-toned bodies (dominant pixel between endpoints),
  checked individually in GUI feedback rounds.
- Off-palette artwork remaining in Grad apps/scalable: 15 files, all
  intentional keeps whose regenerated variants were worse (dbeaver, evince,
  jupyter, kleopatra, kopete, octave, okular, Cheese, Evolution, Lollypop,
  gedit, pcsx2, remmina, zotero, eog-duplicate).
- Stale palette hexes (previous primaries) remaining in apps/scalable: 0.

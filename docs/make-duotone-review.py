#!/usr/bin/env python3
"""Generate docs/duotone-review.html — a tick-box review GUI for duotones.

Run from the repository root after regenerating icons:

    python3 docs/make-duotone-review.py

The page embeds one card per registered duotone (from grad_icon.sh),
each with the icon rendered live from Material-Grad/, its current
grad_icon.sh tune, luminance metrics, and per-issue checkboxes
(too-dark / washed / shape / not-an-icon) plus a free-text note.
Selections persist in localStorage and can be exported as JSON
(duotone-feedback.json) for an agent/human to work through.
Page colors follow the current Matugen palette
(~/.config/matugen/matugen-colors.css) at generation time.
"""
import json
import pathlib
import re
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "docs" / "duotone-review.html"

# Post-audit remaining issues (see docs/duotone-audit.md), pre-ticked.
PREFILL = {}
FIXED = {
    "btop", "com.belmoussaoui.Obfuscate", "org.gnome.Meld",
    "libreoffice-startcenter", "thunderbird", "lutris", "digikam",
    "xonotic", "ibus-setup-hangul", "org.gnome.DiskUtility",
    "org.gnome.Connections", "chatgpt", "audacity", "slack",
    "qbittorrent", "org.gnome.baobab", "org.gnome.Logs",
    "keepassxc", "kakoune", "apktool", "org.gnome.tweaks", "gitkraken",
    "obsidian", "vscode", "min", "vlc", "gparted", "firefox",
    "firefox-nightly", "libreoffice-impress", "libreoffice-calc",
    "libreoffice-draw", "com.google.Chrome", "org.gnome.Papers",
    "org.gnome.Nautilus", "io.github.SakibShahariar.CoprHub",
    "com.mattjakeman.ExtensionManager", "org.gnome.Extensions",
    "org.gnome.Shell.Extensions", "kate", "org.gnome.eog",
    "org.localsend.localsend_app", "org.kde.optiimage", "brave",
    "dev.sakib.Wallmat", "org.gnome.Weather", "io.bassi.Amberol",
    "org.gnome.Screenshot", "it.mijorus.gearlever", "bloomee",
}

FIXED.update({'org.gnome.baobab', 'gitkraken', 'burpsuite', 'com.belmoussaoui.Obfuscate', 'lutris', 'gnome-control-center', 'apktool', 'btop', 'keepassxc', 'kitty', 'brave-origin-nightly', 'org.freedesktop.IBus.Chewing.Setup', 'libreoffice-draw', 'vscode', 'gcolor3', 'ristretto', 'transmission', 'freetube', 'jadx', 'darktable', 'eclipse', 'ABDownloadManager', 'freecad', 'wesnoth', 'digikam', 'thunderbird', 'mpv', 'min', 'qalculate', 'libreoffice-base', 'org.gnome.BrowserConnector', 'rawtherapee', 'org.gnome.Characters', 'android-studio', 'flameshot', 'qbittorrent', 'gparted', 'dev.zed.Zed', 'io.github.SakibShahariar.CoprHub', 'actions-for-nautilus-configurator', 'org.gnome.Terminal', 'ibus-setup', 'ibus-anthy', 'warzone2100', 'chatgpt', 'helium', 'utilities-terminal', 'audacity', 'nekobox', 'material-screensaver', 'obsidian', 'org.gnome.Yelp', 'dev.sakib.Wallmat', 'org.gnome.font-viewer', 'kakoune', 'org.gnome.Evolution-alarm-notify', 'preferences-system', 'libreoffice-math', 'sweethome3d', 'qemu', 'com.github.rafostar.Clapper', 'org.gnome.Boxes', 'orca', 'xonotic', 'ibus', 'monero', 'aircrack-ng', 'org.gnome.Tecla', 'kdenlive', 'org.kde.optiimage', 'ca.desrt.dconf-editor', 'krita', 'rygel', 'org.freedesktop.MalcontentControl', 'discord', 'pycharm', 'com.mattjakeman.ExtensionManager', 'arduino'})


def _hex_to_rgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def _mix(a, b, t):
    ca, cb = _hex_to_rgb(a), _hex_to_rgb(b)
    return "#" + "".join(
        f"{round(x + (y - x) * t):02x}" for x, y in zip(ca, cb))


# GUI scope: only the 100 icons added after the original 302 (those are
# already reviewed/perfect). Remove this filter to restore the full list.
NEW_ICONS = frozenset({
    'co.anysphere.cursor', 'net.davidotek.pupgui2', 'bashtop', 'org.gnome.design.Emblem', 'kwrite',
    'micro', 'nuclear', 'natron', 'jetbrains-toolbox', 'net.sf.VICE',
    'kalarm', 'QMPlay2', 'simplenote', 'io.github.celluloid_player.Celluloid', 'calf',
    'ru.linux_gaming.PortProton', 'org.gnome.Showtime', 'com.github.robertsanseries.ciano', 'showtime', 'hypnotix',
    'openarena', 'kasts', 'com.leinardi.gwe', 'mullvad-browser', 'com.dec05eba.gpu_screen_recorder',
    'org.srb2.SRB2', 'distributor-logo-manjaro', 'manjaro', 'org.wireshark.Wireshark', 'fm.reaper.Reaper',
    'org.kde.kget', 'sweeper', 'kazam', 'kfind', 'utilities-log-viewer',
    'cups', 'net.xm1math.Texmaker', 'org.xfce.appfinder', 'org.xfce.catfish', 'texmaker',
    're.sonny.Commit', 'bulky', 'gtkwave', 'SuperSlicer', 'ktip',
    'com.github.bajoja.indicator-kdeconnect', 'hatari', 'net.scribus.Scribus', 'freeoffice-textmaker', 'com.poweriso.PowerISO',
    'io.github.OpenToonz', 'scribus', 'sticky', 'gnote', 'org.gnome.Decibels',
    'com.system76.Popsicle', 'ventoy', 'org.kde.isoimagewriter', 'kup', 'xiphos',
    'bottles_winetricks', 'wavebox', 'bottles_wine-winecfg', 'winecfg', 'org.winehq.Wine',
    'bottles_wine-uninstaller', 'bottles_wine', 'wine', 'org.xfce.settings.display', 'kontact',
    'kaddressbook', 'gnome-tweak-tool', 'utilities-tweak-tool', 'unity-tweak-tool', 'io.github.seadve.Mousai',
    'Alacritty', 'com.makemkv.MakeMKV', 'doublecmd', 'prusa-slicer', 'org.xfce.settings.mouse',
    'org.gnome.Podcasts', 'org.shotcut.Shotcut', 'info.cemu.Cemu', 'jamovi', 'org.xfce.volman',
    'cmake', 'org.freedesktop.Piper', 'dev.mufeed.Wordbook', 'info.febvre.Komikku', 'com.belmoussaoui.Decoder',
    'com.mitchellh.ghostty', 'Zoom', 'gitter', 'org.gnome.design.Lorem', 'net.shadps4.shadPS4',
    'ibus-keyboard', 'multimedia-photo-viewer', 'openbox', 'org.xfce.powermanager', 'org.gnome.gitlab.YaLTeR.VideoTrimmer',
    'com.lunarclient.LunarClient', 'org.kde.audiotube', 'accessories-dictionary', 'org.fcitx.Fcitx5', 'app.drey.Warp',
    'insync', 'sh.ppy.osu', 'accessories-character-map', 'gnome-characters', 'applets-screenshooter',
    'org.freedesktop.fwupd', 'org.avidemux.Avidemux', 'io.github.realmazharhussain.GdmSettings', 'io.github.hmlendea.geforcenow-electron', 'utilities-system-monitor',
    'io.missioncenter.MissionCenter', 'org.xfce.taskmanager', 'akregator', 'org.ghidra_sre.Ghidra', 'org.gnome.dspy',
    'org.gnome.World.Citations', 'snap.telegram-desktop.', 'org.kde.kcalc', 'accessories-calculator', 'gnome-calculator',
    'org.gnome.World.Secrets', 'cantata', 'muondiscover', 'pop-shop', 'dev.aunetx.deezer',
    'org.gnome.Solanum', 'io.github.pwr_solaar.solaar', 'ua.org.brezblock.q4wine', 'quassel', 'mini.xterm',
    'org.xfce.terminalemulator', 'com.raggesilver.BlackBox', 'tilda', 'org.xfce.terminal-settings', 'org.gnome.Polari',
    'gnome-contacts', 'org.gnome.Contacts', 'io.github.Soundux', 'io.github.TransmissionRemoteGtk', 'transmission-gtk',
    'transmission-qt', 'transmission-remote-gtk', 'org.kde.krdc', 'ark', 'file-roller',
    'archivemanager', 'com.playonlinux.PlayOnLinux4', 'user-admin', 'config-users', 'org.kde.kolourpaint',
    'shotwell', 'multimedia-photo-manager', 'net.blockbench.Blockbench', 'klipper', 'com.play0ad.zeroad',
    'office-calendar', 'accessories-screenshot', 'gnome-screenshot', 'akonadi', 'org.kde.drawy',
    'net.cozic.joplin_desktop', 'com.snes9x.Snes9x', 'sparkleshare', 'pcmanfm-qt', 'org.xfce.filemanager',
    'org.xfce.thunar', 'plasma', 'application-default-icon', 'io.github.dvlv.boxbuddyrs', 'org.cryptomator.Cryptomator',
    'org.mamedev.MAME', 'io.gitlab.librewolf-community', 'user-info', 'fifteenpuzzle', 'time-admin',
    'com.rafaelmardojai.WebfontKitGenerator', 'im.riot.Riot', 'help-faq', 'password-manager', 'com.valvesoftware.SteamLink',
    'com.rafaelmardojai.SharePreview', 'com.moonlight_stream.Moonlight', 'libreoffice-main', 'com.github.ADBeveridge.Raider', 'org.jeffvli.feishin',
    'org.mozilla.thunderbird_esr', 'org.kde.gcompris', 'chromium-browser', 'cs-backgrounds', 'io.github.jonmagon.kdiskmark',
    'tauonmb', 'com.github.taiko2k.tauonmb', 'workspace-switcher', 'io.lmms.LMMS', 'org.thonny.Thonny',
    'io.github.peazip.PeaZip', 'org.gnome.Shotwell', 'knotes', 'org.gnome.World.Iotas', 'plasmavault',
    'net.rpcs3.RPCS3', 'io.github.arunsivaramanneo.GPUViewer', 'deja-dup', 'io.mrarm.mcpelauncher', 'corectrl',
    'page.tesk.Refine', 'yakuake', 'setroubleshoot_icon', 'web-browser', 'internet-web-browser',
    'help-browser', 'org.freedownloadmanager.Manager', 'io.github.ungoogled_software.ungoogled_chromium', 'kruler', 'org.kde.yakuake',
    'net.retrodeck.retrodeck', 'internet-mail', 'dev.vlinkz.NixSoftwareCenter', 'dev.geopjr.Collision', 'net.epson.epsonscan2',
    'net.kuribo64.melonDS', 're.sonny.Junction', 'multimedia-video-player', 'text-editor', 'accessories-text-editor',
    'multimedia-audio-player', 'dropbox', 'com.dropbox.Client', 'org.qgis.qgis', 'com.parsecgaming.parsec',
    'net.mullvad.MullvadBrowser', 'fusion-icon', 'kmail', 'io.ente.auth', 'io.github.seadve.Kooha',
    'org.gnome.PowerStats', 'gnome-power-manager', 'ktorrent', 'gnome-software', 'com.github.taiko2k.avvie',
    'TeamViewer', 'rs.ruffle.Ruffle', 'kgpg', 'com.steamgriddb.SGDBoop', 'io.github.antimicrox.antimicrox',
    'multimedia-volume-control', 'net.agalwood.Motrix', 'org.gnome.Aisleriot', 'io.github.flattool.Warehouse', 'net.nymtech.NymVPN',
    'com.mojang.Minecraft', 'org.gnome.NetworkDisplays', 'ru.yandex.Browser', 'org.vinegarhq.Vinegar', 'com.ktechpit.whatsie',
    'xyz.xclicker.xclicker', 'edu.mit.Scratch', 'tv.plex.PlexHTPC', 'me.proton.Pass', 'org.apache.netbeans',
    'org.polymc.PolyMC', 'tv.kodi.Kodi', 're.sonny.Tangram', 'krusader_user', 'rnote',
    'preferences-desktop', 'system-shutdown', 'preferences-desktop-emoticons', 'org.musescore.MuseScore', 'Musescore',
    'org.perezdecastro.Revolt', 'preferences-desktop-locale', 'rest.insomnia.Insomnia', 'org.kde.kleopatra', 'org.zotero.Zotero',
    'evolution', 'system-config-samba', 'preferences-sound', 'system-switch-user', 'org.jdownloader.JDownloader',
    'org.xfce.ristretto', 'system-reboot', 'no.mifi.losslesscut', 'system-software-update', 'system-lock-screen',
    'info.smplayer.SMPlayer', 'preferences-system-parental-controls', 'preferences-desktop-default-applications', 'baobab', 'preferences-desktop-keyboard',
    'preferences-desktop-keyboard-shortcuts', 'system-log-out', 'system-suspend', 'io.mpv.Mpv', 'builder',
})


def load_palette():
    """Current Matugen palette (for GUI colors), with sane fallbacks."""
    css_path = pathlib.Path.home() / ".config/matugen/matugen-colors.css"
    vars_ = {}
    if css_path.exists():
        vars_ = dict(re.findall(r"--([\w-]+):\s*(#[0-9a-fA-F]{6})",
                                css_path.read_text(errors="ignore")))
    primary = vars_.get("primary", "#cfbfee")
    on_primary = vars_.get("on_primary", "#362a4f")
    background = vars_.get("background", _mix(on_primary, "#000000", 0.55))
    text = vars_.get("on_surface", _mix(primary, "#ffffff", 0.55))
    pal = {
        "BG": background,
        "PANEL": vars_.get("surface_container",
                           _mix(on_primary, primary, 0.16)),
        "PANEL2": vars_.get("surface_container_low",
                            _mix(background, on_primary, 0.35)),
        "LINE": vars_.get("surface_variant",
                          _mix(vars_.get("primary_container", primary),
                               on_primary, 0.4)),
        "ACCENT": primary,
        "TEXT": text,
        "DIM": vars_.get("on_surface_variant", _mix(text, background, 0.45)),
        "ONACCENT": on_primary,
        "HEADERBG": background + "ee",
        "PALETTE": f"primary {primary} / on_primary {on_primary}",
    }
    return pal


def load_duotones():
    text = (ROOT / "grad_icon.sh").read_text()
    duo = [d for d in re.findall(r"duotone_icons=\((.*?)\)", text, re.S)[0].split()
           if not d.startswith("#")]
    cases = dict(re.findall(r'^\s*([A-Za-z0-9_.\-]+)\)\s+flags="([^"]*)"', text, re.M))
    return duo, cases


def metrics_for(name):
    svg = ROOT / "Material-Grad" / "apps" / "scalable" / f"{name}.svg"
    if not svg.exists():
        return None
    try:
        from PIL import Image
        import numpy as np
    except ImportError:
        return None
    with tempfile.NamedTemporaryFile(suffix=".png", delete=False) as tf:
        tmp = tf.name
    r = subprocess.run(["rsvg-convert", "-w", "96", "-h", "96", str(svg), "-o", tmp],
                       capture_output=True)
    if r.returncode != 0:
        return None
    im = np.array(Image.open(tmp).convert("RGBA")).astype(float)
    a = im[:, :, 3] > 128
    if a.sum() < 50:
        return None
    lum = (0.2126 * im[:, :, 0] + 0.7152 * im[:, :, 1] + 0.0722 * im[:, :, 2]) / 255
    o = lum[a]
    return {"mean": round(float(o.mean()), 3), "std": round(float(o.std()), 3)}


def main():
    duo, cases = load_duotones()
    duo = [d for d in duo if d in NEW_ICONS]
    cards = []
    for name in duo:
        m = metrics_for(name) or {"mean": None, "std": None}
        cards.append({
            "name": name,
            "tune": cases.get(name, ""),
            "mean": m["mean"], "std": m["std"],
            "prefill": PREFILL.get(name, []),
            "audit": "fixed 2026-12-11" if name in FIXED else (
                "issue: " + ", ".join(PREFILL[name]) if name in PREFILL else "OK"),
        })
    html = TEMPLATE.replace("/*__DATA__*/", json.dumps(cards)).replace(
        "__COUNT__", str(len(cards)))
    for key, value in load_palette().items():
        html = html.replace(f"__{key}__", value)
    OUT.write_text(html)
    print(f"wrote {OUT} ({len(cards)} icons, {OUT.stat().st_size} bytes)")


TEMPLATE = r"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>Materialicious duotone review</title>
<style>
  :root { --bg:__BG__; --panel:__PANEL__; --panel2:__PANEL2__; --line:__LINE__; --accent:__ACCENT__; --text:__TEXT__; --dim:__DIM__; --onaccent:__ONACCENT__; }
  * { box-sizing:border-box; }
  body { margin:0; background:var(--bg); color:var(--text); font:15px system-ui, sans-serif; }
  header { position:sticky; top:0; z-index:5; background:__HEADERBG__; border-bottom:1px solid var(--line); padding:12px 18px; }
  h1 { font-size:17px; margin:0 0 4px; color:var(--accent); }
  .sub { color:var(--dim); font-size:13px; margin-bottom:10px; }
  .bar { display:flex; flex-wrap:wrap; gap:8px; align-items:center; }
  input[type=search] { background:var(--panel); color:var(--text); border:1px solid var(--line); border-radius:8px; padding:7px 10px; min-width:220px; }
  button { background:var(--panel); color:var(--text); border:1px solid var(--line); border-radius:8px; padding:7px 12px; cursor:pointer; }
  button:hover { border-color:var(--accent); }
  button.primary { background:var(--accent); color:var(--onaccent); font-weight:700; border-color:var(--accent); }
  .chip { border-radius:999px; padding:5px 11px; font-size:13px; }
  .chip.on { background:var(--accent); color:var(--onaccent); border-color:var(--accent); font-weight:700; }
  #stats { color:var(--dim); font-size:13px; margin-left:auto; }
  #stats b { color:var(--accent); }
  main { padding:16px; }
  .grid { display:grid; grid-template-columns:repeat(auto-fill,minmax(210px,1fr)); gap:12px; }
  .card { background:var(--panel); border:1px solid var(--line); border-radius:12px; padding:10px; }
  .card.flagged { border-color:var(--accent); box-shadow:0 0 0 1px var(--accent) inset; }
  .card.perfect { border-color:#7fb069; box-shadow:0 0 0 1px #7fb069 inset; }
  .perfect-badge { position:relative; }
  .perfect-badge::after { content:"✓ PERFECT"; position:absolute; top:8px; right:8px; background:#7fb069; color:#14160e; font-size:11px; font-weight:800; padding:3px 8px; border-radius:999px; }
  .card img { width:100%; height:132px; object-fit:contain; background:var(--panel2); border-radius:8px; }
  .name { font-weight:700; font-size:13px; word-break:break-all; margin:8px 0 2px; }
  .meta { color:var(--dim); font-size:11px; margin-bottom:6px; }
  .tune { color:var(--accent); font-size:11px; font-family:monospace; word-break:break-all; }
  .audit { font-size:11px; color:var(--dim); margin:4px 0 8px; }
  .audit.bad { color:#ffb4ab; }
  fieldset { border:0; padding:0; margin:0 0 8px; display:grid; grid-template-columns:1fr 1fr; gap:4px 8px; }
  label { font-size:13px; display:flex; gap:6px; align-items:center; cursor:pointer; }
  input[type=checkbox] { width:16px; height:16px; accent-color:var(--accent); }
  .note { width:100%; background:var(--bg); color:var(--text); border:1px solid var(--line); border-radius:8px; padding:6px 8px; font-size:13px; }
  .help { color:var(--dim); font-size:13px; max-width:900px; margin:0 18px 14px; line-height:1.5; }
  .help code { color:var(--accent); }
  #toast { position:fixed; bottom:18px; left:50%; transform:translateX(-50%); background:var(--accent); color:var(--onaccent); padding:10px 18px; border-radius:10px; font-weight:700; display:none; z-index:9; }
</style>
</head>
<body>
<header>
  <h1>Materialicious — duotone review (__COUNT__ icons)</h1>
  <div class="sub">Tick the issues you see on each icon, then export. Drop the JSON in the repo root or paste it in chat and I will work through exactly those.</div>
  <div class="bar">
    <input type="search" id="q" placeholder="Search icon name…">
    <button class="chip on" data-filter="all">All</button>
    <button class="chip" data-filter="flagged">Flagged</button>
    <button class="chip" data-filter="unflagged">Unflagged</button>
    <button class="chip" data-filter="too-dark">Too dark</button>
    <button class="chip" data-filter="washed">Washed</button>
    <button class="chip" data-filter="shape">Shape undefined</button>
    <button class="chip" data-filter="not-an-icon">Not an icon</button>
    <button class="chip" data-filter="perfect">✓ Perfect</button>
    <button class="chip" data-filter="nonperfect">Non-perfect</button>
    <button class="chip" data-filter="nonselected">Non-selected</button>
    <span id="stats"></span>
  </div>
  <div class="bar" style="margin-top:10px">
    <button id="export" class="primary">Export JSON</button>
    <button id="copy">Copy summary</button>
    <button id="audit">Reset to audit flags</button>
    <button id="clear">Clear all ticks</button>
  </div>
</header>
<p class="help">Checks save automatically in this browser (localStorage) — reload-safe.
Export downloads <code>duotone-feedback.json</code>; put it in
<code>~/Projects/materialicious/</code> and tell the agent, or paste its contents in chat.
Audit column shows the last automated audit verdict per icon (see <code>docs/duotone-audit.md</code>).</p>
<main><div class="grid" id="grid"></div></main>
<div id="toast"></div>
<script>
const ICONS = /*__DATA__*/;
const ISSUES = [["too-dark","Too dark"],["washed","Washed"],["shape","Shape undefined"],["not-an-icon","Doesn't look like icon"]];
const KEY = "duotone-review-v1";
let state = {};
try { state = JSON.parse(localStorage.getItem(KEY) || "{}"); } catch(e) { state = {}; }
function save() { localStorage.setItem(KEY, JSON.stringify(state)); }
function entry(name) { return state[name] || {issues:[], note:"", perfect:false}; }
function auditFlags(name) { const c = ICONS.find(i=>i.name===name); return c ? c.prefill : []; }
const ISSUE_KEYS = ISSUES.map(i => i[0]);
function ensure(name) {
  if (!state[name]) state[name] = {issues:auditFlags(name).slice(), note:"", perfect:false};
  if (state[name].perfect === undefined) state[name].perfect = false;
  state[name].issues = (state[name].issues || []).filter(x => ISSUE_KEYS.includes(x));
  if (state[name].perfect) state[name].note = "";
  return state[name];
}
ICONS.forEach(c => ensure(c.name));
save();

const grid = document.getElementById("grid");
function render(filter="all", q="") {
  grid.innerHTML = "";
  let shown = 0;
  for (const c of ICONS) {
    const e = ensure(c.name);
    const flagged = e.issues.length > 0 || e.note.trim() !== "";
    if (filter === "flagged" && !flagged) continue;
    if (filter === "unflagged" && flagged && !e.perfect) continue;
    if (filter === "perfect" && !e.perfect) continue;
    if (filter === "nonperfect" && e.perfect) continue;
    if (filter === "nonselected" && (flagged || e.perfect)) continue;
    if (["too-dark","washed","shape","not-an-icon"].includes(filter) && !e.issues.includes(filter)) continue;
    if (q && !c.name.toLowerCase().includes(q)) continue;
    shown++;
    const card = document.createElement("div");
    card.className = "card" + (flagged ? " flagged" : "") + (e.perfect ? " perfect perfect-badge" : "");
    const img = document.createElement("img");
    img.src = "../Material-Grad/apps/scalable/" + c.name + ".svg";
    img.alt = c.name;
    card.appendChild(img);
    const nm = document.createElement("div"); nm.className = "name"; nm.textContent = c.name; card.appendChild(nm);
    const meta = document.createElement("div"); meta.className = "meta";
    meta.textContent = `mean ${c.mean ?? "?"} · std ${c.std ?? "?"}`; card.appendChild(meta);
    if (c.tune) { const t = document.createElement("div"); t.className = "tune"; t.textContent = c.tune; card.appendChild(t); }
    const au = document.createElement("div");
    au.className = "audit" + (c.audit.startsWith("issue") ? " bad" : "");
    au.textContent = "audit: " + c.audit; card.appendChild(au);
    const fs = document.createElement("fieldset");
    for (const [val,label] of ISSUES) {
      const lab = document.createElement("label");
      const cb = document.createElement("input"); cb.type = "checkbox"; cb.checked = e.issues.includes(val);
      cb.onchange = () => {
        const cur = ensure(c.name);
        if (cb.checked) { if (!cur.issues.includes(val)) cur.issues.push(val); cur.perfect = false; }
        else { cur.issues = cur.issues.filter(x => x !== val); }
        save(); render(currentFilter, currentQ);
      };
      lab.appendChild(cb); lab.appendChild(document.createTextNode(label));
      fs.appendChild(lab);
    }
    card.appendChild(fs);
    const plab = document.createElement("label");
    plab.style.cssText = "font-weight:700; color:#7fb069; margin-bottom:8px; display:flex;";
    const pcb = document.createElement("input"); pcb.type = "checkbox"; pcb.checked = !!e.perfect;
    pcb.onchange = () => {
      const cur = ensure(c.name);
      cur.perfect = pcb.checked;
      if (pcb.checked) { cur.issues = []; cur.note = ""; }
      save(); render(currentFilter, currentQ);
    };
    plab.appendChild(pcb); plab.appendChild(document.createTextNode("✓ Perfect"));
    card.appendChild(plab);
    const note = document.createElement("input");
    note.className = "note"; note.placeholder = "Note (optional)…"; note.value = e.note || "";
    note.oninput = () => { ensure(c.name).note = note.value; save(); updateStats(); };
    card.appendChild(note);
    grid.appendChild(card);
  }
  updateStats(shown);
}
function flaggedList() {
  return ICONS.filter(c => { const e = ensure(c.name); return e.issues.length || e.note.trim(); })
    .map(c => ({icon:c.name, issues:ensure(c.name).issues, note:ensure(c.name).note.trim(), tune:c.tune}));
}
function perfectList() {
  return ICONS.filter(c => ensure(c.name).perfect).map(c => c.name);
}
function updateStats(shown) {
  const f = flaggedList().length;
  const p = perfectList().length;
  document.getElementById("stats").innerHTML =
    `showing <b>${shown ?? ICONS.length}</b> · flagged <b>${f}</b> · ✓ perfect <b>${p}</b> / ${ICONS.length}`;
}
function toast(msg) {
  const t = document.getElementById("toast"); t.textContent = msg; t.style.display = "block";
  setTimeout(() => t.style.display = "none", 2400);
}
let currentFilter = "all", currentQ = "";
document.querySelectorAll(".chip").forEach(b => b.onclick = () => {
  document.querySelectorAll(".chip").forEach(x => x.classList.remove("on"));
  b.classList.add("on"); currentFilter = b.dataset.filter; render(currentFilter, currentQ);
});
document.getElementById("q").oninput = e => { currentQ = e.target.value.toLowerCase(); render(currentFilter, currentQ); };
document.getElementById("export").onclick = () => {
  const payload = {exported_at: new Date().toISOString(), palette:"__PALETTE__", selections: flaggedList(), perfect: perfectList()};
  const a = document.createElement("a");
  a.href = URL.createObjectURL(new Blob([JSON.stringify(payload, null, 2)], {type:"application/json"}));
  a.download = "duotone-feedback.json"; a.click();
  toast(`Exported ${payload.selections.length} flagged icons`);
};
document.getElementById("copy").onclick = async () => {
  const lines = flaggedList().map(s => `- ${s.icon}: ${s.issues.join(", ") || "note"}${s.note ? " — " + s.note : ""}`);
  const perf = perfectList();
  await navigator.clipboard.writeText("Duotone issues to fix:\n" + (lines.join("\n") || "- (none flagged)") +
    "\n\n✓ Perfect (" + perf.length + "): " + (perf.join(", ") || "- (none)"));
  toast("Summary copied — paste it in chat");
};
document.getElementById("audit").onclick = () => {
  ICONS.forEach(c => { state[c.name] = {issues: auditFlags(c.name).slice(), note:"", perfect:false}; });
  save(); render(currentFilter, currentQ); toast("Reset to audit flags");
};
document.getElementById("clear").onclick = () => {
  ICONS.forEach(c => { state[c.name] = {issues:[], note:"", perfect:false}; });
  save(); render(currentFilter, currentQ); toast("Cleared");
};
render();
</script>
</body>
</html>
"""

if __name__ == "__main__":
    main()

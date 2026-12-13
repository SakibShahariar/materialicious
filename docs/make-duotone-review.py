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


# GUI scope: newest 300 registry icons (indices 902-1201 of 1202).
# This remains the working review set; batches of five were only a
# presentation narrowing. Browser ticks persist by icon name across
# scope changes. Remove this filter to restore the full list.
NEW_ICONS = frozenset({
    'org.raspberrypi.rpi-imager', 'mkvtoolnix-gui', 'org.kde.ktouch', 'kwin', 'org.jellyfin.JellyfinDesktop',
    'org.kde.konsole', 'org.kde.kwrite', 'preferences-ubuntu-panel', 'preferences-desktop-screensaver', 'preferences-color',
    'cheese', 'org.videolan.VLC', 'eog', 'org.telegram.desktop', 'preferences-system-sharing',
    'org.eclipse.Java', 'io.github.shiftey.Desktop', 'system-software-install', 'system-software-installer', 'org.xfce.terminal',
    'preferences-system-privacy', 'com.transmissionbt.Transmission', 'preferences-desktop-remote-desktop', 'rhythmbox', 'system-users',
    'com.tencent.WeChat', 'org.kde.falkon', 'system-file-manager', 'eu.betterbird.Betterbird', 'net.waterfox.waterfox',
    'preferences-system-search', 'preferences-desktop-wallpaper', 'preferences-system-notifications', 'preferences-desktop-display', 'display',
    'system-help', 'preferences-system-power', 'org.tenacityaudio.Tenacity', 'preferences-system-network', 'preferences-system-time',
    'com.mastermindzh.tidal-hifi', 'preferences-system-network-proxy', 'kget', 'com.sweethome3d.Sweethome3d', 'preferences-system-windows',
    'steam_icon_1086940', 'steam_icon_1096530', 'steam_icon_1105670', 'steam_icon_1145360-alt', 'steam_icon_1145360',
    'steam_icon_1184370', 'steam_icon_1262560', 'steam_icon_1270580', 'steam_icon_1313140', 'steam_icon_1336490',
    'steam_icon_1575940', 'steam_icon_1581770', 'steam_icon_1590910', 'steam_icon_1604030', 'steam_icon_1669000',
    'steam_icon_1882240', 'steam_icon_1882280', 'steam_icon_1934680', 'steam_icon_200510', 'steam_icon_203160',
    'steam_icon_2071280', 'steam_icon_2118810', 'steam_icon_2186680', 'steam_icon_2325290', 'steam_icon_2344520',
    'steam_icon_2478970', 'steam_icon_2525380', 'steam_icon_2623190', 'steam_icon_268500', 'steam_icon_2694490',
    'steam_icon_2807150', 'steam_icon_2816950', 'steam_icon_281990', 'steam_icon_2820820', 'steam_icon_2842040',
    'steam_icon_3017860', 'steam_icon_368260', 'steam_icon_379720', 'steam_icon_391220', 'steam_icon_424370',
    'steam_icon_455910', 'steam_icon_489830', 'steam_icon_7000', 'steam_icon_750130', 'steam_icon_750920',
    'steam_icon_782330', 'steam_icon_8000', 'steam_icon_8140', 'steam_icon_990080', 'dev.fredol.open-tv',
    'com.jeffser.Alpaca', 'org.kde.iconexplorer', 'io.github.ilya_zlobintsev.LACT', 'io.github.TheWisker.Cavasik', 'io.github.nokse22.high-tide',
    'net.nokyan.Resources', 'eu.fortysixandtwo.chessclock', 'gg.minion.Minion', 'org.pgadmin.pgadmin4', 'org.kde.ktrip',
    'org.rncbc.qpwgraph', 'org.kde.telly-skout', 'dev.geopjr.Tuba', 'xyz.safeworlds.hiit', 'io.gitlab.theevilskeleton.Upscaler',
    'io.github.wivrn.wivrn', 'io.github.diegoivan.pdf_metadata_editor', 'io.github.totoshko88.RustConn', 'io.github.nokse22.inspector', 'me.iepure.devtoolbox',
    'org.mozilla.vpn', 'io.github.shiiion.primehack', 'io.github.mrvladus.List', 'com.pokemmo.PokeMMO', 'dev.edfloreshz.Tasks',
    'io.github.amit9838.mousam', 'org.squidowl.halloy', 'io.gitlab.news_flash.NewsFlash', 'io.github.fizzyizzy05.binary', 'dev.bragefuglseth.Fretboard',
    'org.siril.Siril', 'page.kramo.Sly', 'io.gitlab.adhami3310.Impression', 'org.kde.audex', 'io.github.wartybix.Constrict',
    'io.github.finefindus.Hieroglyphic', 'org.gnome.Manuals', 'io.gitlab.elescoute.spacelaunch', 'io.github.wiiznokes.fan-control', 'io.gitlab.liferooter.TextPieces',
    'org.vinegarhq.Sober', 'dev.eden_emu.eden', 'studio.planetpeanut.Bobby', 'io.github.revisto.drum-machine', 'org.waywallen.waywallen',
    'dev.goats.xivlauncher', 'org.zdoom.UZDoom', 'jp.nonbili.noutube', 'io.github.giantpinkrobots.flatsweep', 'com.bambulab.BambuStudio',
    'io.github.CyberTimon.RapidRAW', 'io.gitlab.adhami3310.Converter', 'io.github.fastrizwaan.WineZGUI', 'com.modrinth.ModrinthApp', 'com.pojtinger.felicitas.Sessions',
    'org.kde.plasmatube', 'org.azahar_emu.Azahar', 'com.ktechpit.ultimate-media-downloader', 'com.usebruno.Bruno', 'ca.vlacroix.Tally',
    'io.github.idevecore.Valuta', 'org.fkoehler.KTailctl', 'com.onepassword.OnePassword', 're.sonny.Workbench', 'io.github.flattool.Ignition',
    'org.kde.kcharselect', 'io.itch.itch', 'io.github.tobagin.karere', 'de.haeckerfelix.gradio', 'se.sjoerd.Graphs',
    'io.github.diegopvlk.Cine', 'io.github.hakandundar34coding.system-monitoring-center', 'de.schmidhuberj.DieBahn', 'org.deskflow.deskflow', 'io.github.prateekmedia.appimagepool',
    'io.github.zarestia_dev.rclone-manager', 'net.codelogistics.clicker', 'io.github.streetpea.Chiaki4deck', 'de.haeckerfelix.AudioSharing', 'hu.irl.cameractrls',
    'io.github.aandrew_me.ytdn', 'network.loki.Session', 'io.github.ryubing.Ryujinx', 'io.gdevelop.ide', 'io.github.nozwock.Packet',
    'com.vixalien.sticky', 'rocks.shy.VacuumTube', 'com.ranfdev.DistroShelf', 'io.github.chnapy.pkvault', 'dev.lizardbyte.app.Sunshine',
    'io.github.benjamimgois.goverlay', 'io.github.idescriptor.iDescriptor', 'com.surfshark.Surfshark', 'org.cubocore.CoreKeyboard', 'io.github.tanaybhomia.Whisp',
    'com.opera.opera-gx', 'org.gnome.gitlab.wwarner.Solitaire', 'org.angryip.ipscan', 'dev.deedles.Trayscale', 'net.mkiol.SpeechNote',
    'io.github.alper_han.crossmacro', 'io.github.seinedkoda.kisel', 'dev.edfloreshz.CosmicTweaks', 'com.markopejic.downloader', 'com.wps.Office',
    'org.equicord.equibop', 'com.mikrotik.WinBox', 'io.github.cosmic_utils.camera', 'com.rustdesk.RustDesk', 'nl.emphisia.icon',
    'io.github.chidiwilliams.Buzz', 'nl.andreasknoben.Laser', 'page.codeberg.M23Snezhok.Vinyl', 'dev.skynomads.Seabird', 'io.github.mfat.sshpilot',
    'io.github.fastrizwaan.WineCharm', 'io.gitlab.secu_design.usb-imager', 'org.kde.dragonplayer', 'com.supermodel3.Supermodel', 'com.thincast.client',
    'no.bragefuglseth.Keypunch', 'com.qq.QQ', 'org.luanti.luanti', 'org.libreoffice.LibreOffice', 'io.github.debasish_patra_1987.linuxthemestore',
    'com.orcaslicer.OrcaSlicer', 'moe.launcher.an-anime-game-launcher', 'io.github.hkdb.Aerion', 'io.github.linx_systems.ClamUI', 'com.nuclearplayer.Nuclear',
    'com.sublimehq.SublimeText', 'io.github.astralvixen.geforce-infinity', 'space.bigrat.mocktail', 'io.github.unknownskl.greenlight', 'io.github.radiolamp.mangojuice',
    'io.github.dzheremi2.lrcmake-gtk', 'page.codeberg.impromptux.ytdl-gui', 'com.warlordsoftwares.media-downloader', 'xyz.ketok.Speedtest', 'me.proton.Mail',
    'com.tomjwatson.Emote', 'org.dupot.easyflatpak', 'com.super_productivity.SuperProductivity', 'com.stremio.Service', 'io.github.giantpinkrobots.bootqt',
    'top.akizip.akizip', 'com.warlordsoftwares.wallpaper-app-4kwall', 'com.mardojai.ForgeSparks', 'my-weather-indicator', 'org.kde.kweather',
    'plasma-browser-integration', 'tools-report-bug', 'kitty-alt', 'repoman', 'preferences-wireless',
    'org.gnome.lollypop', 'ytdlp-gui', 'preferences-workspaces', 'windsurf', 'org.kde.krfb',
    'dolphin.old', 'the-honkers-railway-launcher', 'furmark', 'firedragon', 'handbrake',
    'krecorder', 'faugus-launcher', 'luanti', 'floorp', 'wayland',
    'boxes', 'grayjay', 'org.ladybird.Ladybird', 'equibop', 'olive',
    'simplescan', 'identity', 'inspector', 'moonplayer', 'bottles',
    'dolphin', 'planify', 'byte', 'NoMachine', 'halloy',
    'foliate', 'secrets', 'ferdi', 'zen', 'fractal',
    'loupe', 'recordbox', 'vice', 'curseforge', 'anytype',
    'protontricks', 'org.cutwire.Drift', 'com.bilelmoussaoui.Authenticator', 'sound', 'start-here',
    'org.kde.konqueror', 'ibus-hangul', 'kew', 'krita-alt', 'lutris-alt',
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

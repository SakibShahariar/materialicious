#!/usr/bin/env bash
set -uo pipefail

# Grad duotone theme recolor — runs after matugen regenerates the accent.
# 1. Re-color Material-Grad's ColorScheme-flagged SVGs (folders + ~963 apps)
# 2. Regenerate the 10 duotone app icons from Papirus sources via mono-icons.py
# 3. Rebuild the icon cache

# Resolve the project from an explicit override or the installed theme
# symlink. Do not assume a particular clone location.
mono_theme="${XDG_DATA_HOME:-$HOME/.local/share}/icons/Material-Grad"
if [[ ! -e "$mono_theme" && -e "$HOME/.icons/Material-Grad" ]]; then
    mono_theme="$HOME/.icons/Material-Grad"
fi
if [[ -n ${MATERICIOUS_PROJECT:-} ]]; then
    project=$MATERICIOUS_PROJECT
elif [[ -L "$mono_theme" ]]; then
    theme_realpath=$(readlink -f -- "$mono_theme" 2>/dev/null || true)
    if [[ -n "$theme_realpath" ]]; then
        project=$(dirname -- "$theme_realpath")
    else
        echo "grad_icon: cannot resolve $mono_theme; set MATERICIOUS_PROJECT" >&2
        exit 1
    fi
else
    script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
    project=$script_dir
fi
repo=$project
colors_file="$HOME/.config/matugen/matugen-colors.css"
state="$HOME/.local/share/matugen-icon-themes/state"

if [[ ! -f "$repo/mono-icons.py" || ! -d "$repo/sources" ]]; then
    echo "grad_icon: project root '$repo' must contain mono-icons.py and sources/; set MATERICIOUS_PROJECT" >&2
    exit 1
fi
if [[ ! -d "$mono_theme/apps/scalable" || ! -d "$mono_theme/places" ]]; then
    echo "grad_icon: installed theme is missing apps/scalable or places under $mono_theme" >&2
    exit 1
fi
if ! mkdir -p -- "$(dirname -- "$state")"; then
    echo "grad_icon: cannot create state directory" >&2
    exit 1
fi
if [[ ! -w "$(dirname -- "$state")" ]]; then
    echo "grad_icon: state directory is not writable" >&2
    exit 1
fi
if [[ ! -f "$colors_file" ]]; then
    echo "grad_icon: matugen colors file not found at $colors_file" >&2
    exit 1
fi

required_commands=(rg grep tr head find xargs sed nproc gsettings python3 mktemp gtk-update-icon-cache)
missing_commands=()
for command_name in "${required_commands[@]}"; do
    command -v "$command_name" >/dev/null 2>&1 || missing_commands+=("$command_name")
done
if (( ${#missing_commands[@]} > 0 )); then
    printf 'grad_icon: missing required command(s): %s\n' "${missing_commands[*]}" >&2
    exit 1
fi

active=""
theme_switched=0
jobs_file=""
state_tmp=""
cleanup() {
    if [[ -n "${jobs_file:-}" ]]; then
        rm -f -- "$jobs_file"
    fi
    if [[ -n "${state_tmp:-}" ]]; then
        rm -f -- "$state_tmp"
    fi
    if [[ "${theme_switched:-0}" == "1" && -n "${active:-}" ]]; then
        gsettings set org.gnome.desktop.interface icon-theme "$active" ||
            echo "grad_icon: failed to restore icon theme '$active'" >&2
    fi
}
trap cleanup EXIT

# ── 1. Read matugen accent ──────────────────────────────────────────────────
target_hex=""
on_primary_hex=""
colors_css=$(<"$colors_file")
if [[ $colors_css =~ (--primary:[[:space:]]*#([0-9a-fA-F]{6})) ]]; then
    target_hex=#${BASH_REMATCH[2]}
fi
if [[ $colors_css =~ (--on_primary:[[:space:]]*#([0-9a-fA-F]{6})) ]]; then
    on_primary_hex=#${BASH_REMATCH[2]}
fi
[[ -n "$target_hex" && -n "$on_primary_hex" ]] || exit 1

# ── 2. Read previous accent state ──────────────────────────────────────────
old_hex=""
old_on=""
if [[ -f $state ]]; then
    { read -r old_hex; read -r old_on; } < "$state"
fi

# Detect what accent is actually on disk (self-heal on partial/failed swap).
actual_hex=""
actual_on=""
color_src=$(rg -l -F "ColorScheme-Highlight" "$mono_theme/apps" -g '*.svg' 2>/dev/null | head -1)
if [[ -n "$color_src" ]]; then
    actual_hex=$(grep -ozP 'ColorScheme-Highlight\s*\{\s*color:\s*\K#[0-9a-fA-F]+' "$color_src" | tr '\0' '\n' | head -1)
fi
bg_src=$(rg -l -F "ColorScheme-Background" "$mono_theme/apps" -g '*.svg' 2>/dev/null | head -1)
if [[ -n "$bg_src" ]]; then
    actual_on=$(grep -ozP 'ColorScheme-Background\s*\{\s*color:\s*\K#[0-9a-fA-F]+' "$bg_src" | tr '\0' '\n' | head -1)
fi

# Fast path: accent unchanged on disk AND emblem matches → skip the ColorScheme
# sweep; the duotone regeneration below always runs (10 icons, cheap) so icons
# hardened to the current accent always exist.
if [[ -n "$actual_hex" && "$actual_hex" == "$target_hex" && "$old_hex" == "$target_hex" && "$old_on" == "$on_primary_hex" ]]; then
    need_sweep=0
else
    need_sweep=1
    # Repair: swap from the color that is really in the files, not the
    # state-tracked one.
    if [[ -n "$actual_hex" && "$actual_hex" != "$target_hex" ]]; then
        old_hex="$actual_hex"
    fi
    if [[ -n "$actual_on" && "$actual_on" != "$on_primary_hex" ]]; then
        old_on="$actual_on"
    fi
fi

# ── 3. Pre-toggle to Adwaita (only when the ColorScheme sweep will run) ────
active=$(gsettings get org.gnome.desktop.interface icon-theme | tr -d "'") || {
    echo "grad_icon: cannot read the current icon theme" >&2
    exit 1
}
if [[ "$need_sweep" == "1" ]]; then
    # Arm the EXIT trap before changing the setting, so even a partially
    # successful gsettings failure attempts to restore the previous theme.
    theme_switched=1
    if ! gsettings set org.gnome.desktop.interface icon-theme Adwaita; then
        echo "grad_icon: cannot switch temporarily to Adwaita" >&2
        exit 1
    fi
fi

# ── 4. ColorScheme sweep — places (folders) ─────────────────────────────────
places_dir="$mono_theme/places"
if [[ "$need_sweep" == "1" && -d $places_dir ]]; then
    psample=$(find "$places_dir" -path '*/places/*.svg' -print -quit)
    if [[ -n "$psample" ]]; then
        p_old_hex=$(grep -ozP 'ColorScheme-Highlight\s*\{\s*color:\s*\K#[0-9a-fA-F]+' "$psample" | tr '\0' '\n' | head -1)
        pe_bg=$(find "$places_dir/scalable" "$places_dir/symbolic" -path '*/places/*.svg' -print -quit 2>/dev/null)
        if [[ -n "$pe_bg" ]]; then
            p_old_on=$(grep -ozP 'ColorScheme-Background\s*\{\s*color:\s*\K#[0-9a-fA-F]+' "$pe_bg" | tr '\0' '\n' | head -1)
        fi
        # Places diverge from apps? Fix first.
        if [[ -n "$p_old_hex" && "$p_old_hex" != "$old_hex" && "$p_old_hex" != "$target_hex" ]]; then
            rg -0 -l -F "$p_old_hex" "$places_dir" -g '*.svg' 2>/dev/null \
                | xargs -r -0 -P 6 sed -i "s/$p_old_hex/$target_hex/gI"
        fi
        # Folder emblem self-heal.
        if [[ -n "$p_old_on" && "$p_old_on" != "$on_primary_hex" ]]; then
            rg -0 -l -F "color:$p_old_on" "$places_dir" -g '*.svg' 2>/dev/null \
                | xargs -r -0 -P "$(nproc)" sed -i "s/color:$p_old_on/color:$on_primary_hex/gI"
        fi
    fi
fi

# ── 5. ColorScheme sweep — apps ─────────────────────────────────────────────
if [[ "$need_sweep" == "1" ]]; then
    if [[ -n "$old_hex" && "$old_hex" == "#"?????? ]]; then
        rg -0 -l -F "$old_hex" "$mono_theme/apps" "$places_dir" -g '*.svg' 2>/dev/null \
            | xargs -r -0 -P 6 sed -i "s/$old_hex/$target_hex/gI"
    fi
    # Flat app glyphs track the primary accent (sweep above), not on_primary:
    # every app icon's main color is the accent. on_primary is only kept for
    # contrast details — folder emblems (places sweep above) and duotone
    # ramp dark ends — so there is deliberately no on_primary sweep for apps.
fi

# ── 6. Regenerate the duotone app icons from the repo's own sources ────────
# The ramps are re-derived from the color art vendored in $repo/sources/ (part
# of this git repo — no external Papirus fetch needed). Using the S-curve +
# autoscale path reproduces the exact tonal sculpture that was originally
# approved, and is idempotent: re-running with the same accent yields the same
# file, so repeated matugen runs never darken or collapse the ramps.
#
# Batching: all 61 icons go through ONE python interpretizer call (--jobs),
# which turns ~4s of interpreter startups into ~0.4s. When the accent on disk
# already equals the target AND the emblem matches, the duotone set is already
# hardened to the current accent — skip regeneration entirely.
generator="$repo/mono-icons.py"
sources_dir="$repo/sources"
target_apps="$mono_theme/apps/scalable"

duotone_icons=(
    org.gnome.Calculator
    org.gnome.Nautilus
    kitty
    firefox
    gnome-control-center
    org.gnome.Terminal
    libreoffice-calc
    telegram
    spotify-client
    org.gnome.Weather
    com.google.Chrome
    zen-browser
    firefox-nightly
    dev.zed.Zed
    brave-origin-nightly
    dev.boxxy.BoxxyTerminal
    io.github.giantpinkrobots.varia
    nekobox
    wechat
    qbittorrent
    vlc
    org.gnome.Software
    org.gnome.SystemMonitor
    org.gnome.Maps
    org.gnome.Loupe
    org.gnome.Papers
    org.gnome.TextEditor
    org.gnome.Snapshot
    org.gnome.Screenshot
    org.gnome.Meld
    org.gnome.SimpleScan
    com.mattjakeman.ExtensionManager
    com.belmoussaoui.Obfuscate
    gparted
    io.bassi.Amberol
    io.github.SakibShahariar.MediaGrab
    io.github.SakibShahariar.Viloja
    io.github.sakibshahariar.Faultline
    io.github.sakibshahariar.RpmDrop
    libreoffice-writer
    org.gnome.Calendar
    org.gnome.DiskUtility
    org.gnome.clocks
    org.gtk.Demo4
    org.gnome.tweaks
    mpv
    org.gnome.Boxes
    org.gnome.baobab
    org.gnome.Settings
    org.gnome.Extensions
    libreoffice-impress
    btop
    org.gnome.Logs
    org.gnome.font-viewer
    org.gnome.Connections
    org.gnome.Characters
    org.gnome.Yelp
    org.gnome.Shell.Extensions
    libreoffice-base
    libreoffice-draw
    libreoffice-math
    libreoffice-startcenter
    qemu
    preferences-system
    balena-etcher
    ca.desrt.dconf-editor
    helium
    ibus-setup-hangul
    org.fedoraproject.MediaWriter
    com.github.rafostar.Clapper
    ABDownloadManager
    actions-for-nautilus-configurator
    chatgpt
    gnome-color-manager
    ibus
    ibus-anthy
    ibus-setup
    ibus-typing-booster
    material-screensaver
    orca
    org.freedesktop.IBus.Chewing.Setup
    org.freedesktop.MalcontentControl
    org.gnome.BrowserConnector
    org.gnome.Evolution-alarm-notify
    org.gnome.Tecla
    rygel
    gimp
    krita
    transmission
    freetube
    darktable
    gcolor3
    qalculate
    obsidian
    audacity
    android-studio
    arduino
    blender
    discord
    opera
    slack
    steam
    vivaldi
    vscode
    eclipse
    pycharm
    thunderbird
    lutris
    rawtherapee
    tenacity
    virtualbox
    inkscape
    flameshot
    digikam
    monero
    freecad
    jadx
    wesnoth
    warzone2100
    burpsuite
    appcode
    dataspell
    rubymine
    kakoune
    min
    qutebrowser
    ristretto
    apktool
    aircrack-ng
    intellij-idea
    gnome-chess
    helix
    deluge
    code-oss
    github-desktop
    metasploit
    nmap
    keepassxc
    bitwarden
    gitkraken
    xonotic
    scummvm
    sweethome3d
    godot
    bloomee
    com.github.tchx84.Flatseal
    dialog-password
    io.github.kolunmi.Bazaar
    it.mijorus.gearlever
    kwalletmanager
    utilities-terminal
    kate
    org.gnome.eog
    org.localsend.localsend_app
    org.kde.optiimage
    io.github.SakibShahariar.CoprHub
    brave
    dev.sakib.Wallmat
    be.alexandervanhee.gradia
    chrome-mcbgimfmfocbgcgpmaldlkfnabhlgbop-Default
    com.pocoguy.Muse
    fresh
    gtk3-demo
    gtk3-widget-factory
    io.github.nolight132.sonora
    org.gnome.Builder
    org.gnome.Shell.CaptivePortal
    org.gtk.PrintEditor4
    org.gtk.WidgetFactory4
    org.gtk.gtk4.NodeEditor
    io.gitlab.ilshat_apps.manuscript
    io.github.tommkotzu.Mako
    ca.andyholmes.Valent
    abiword
    ai.jan.Jan
    ai.lmstudio.lm-studio
    ai.opencode.opencode
    amarok
    anki
    anydesk
    app.comaps.comaps
    app.drey.Biblioteca
    app.drey.EarTag
    app.drey.Elastic
    app.organicmaps.desktop
    app.polychromatic.controller
    app.twintaillauncher.ttl
    app.xemu.xemu
    app.xmcl.voxelum
    app.ytmdesktop.ytmdesktop
    ardour
    at.vintagestory.VintageStory
    cc.arduino.IDE2
    ch.openboard.OpenBoard
    chat.simplex.simplex
    chromium
    cinny
    clementine
    clion
    com.adamcake.Bolt
    com.adobe.Reader
    com.atlauncher.ATLauncher
    com.bilingify.readest
    com.calibre_ebook.calibre
    com.cassidyjames.clairvoyant
    com.collaboraoffice.Office
    com.dosbox_x.DOSBox-X
    com.feaneron.Boatswain
    com.fightcade.Fightcade
    com.freerdp.FreeRDP
    com.geeks3d.furmark
    com.github.KRTirtho.Spotube
    com.github.Matoking.protontricks
    com.github.Rosalie241.RMG
    com.github.d4nj1.tlpui
    com.github.hugolabe.Wike
    com.github.huluti.Curtail
    com.github.jeromerobert.pdfarranger
    com.github.jkotra.eovpn
    com.github.k4zmu2a.spacecadetpinball
    com.github.marhkb.Pods
    com.github.marktext.marktext
    com.github.mtkennerly.ludusavi
    com.github.qarmin.czkawka
    com.github.tenderowl.frog
    com.github.zocker_160.SyncThingy
    com.google.ChromeDev
    com.indomitusgroup.indipdf
    com.keepsolid.VpnUnlimited
    datagrip
    dino
    dolphin-emu
    dosbox
    duckstation
    elisa
    etcher
    falkon
    filezilla
    geany
    gnumeric
    goland
    gthumb
    gufw
    gwenview
    heroic
    insomnia
    jellyfin
    kcachegrind
    kdeconnect
    kicad
    konversation
    librewolf
    mattermost
    microsoft-edge
    minigalaxy
    mullvad-vpn
    musescore
    nextcloud
    nheko
    nvim
    obs
    org.gnome.Console
    org.gnome.Epiphany
    org.gnome.Music
    org.gnome.SoundRecorder
    org.gnome.Totem
    phpstorm
    pidgin
    pitivi
    plex
    postman
    protonmail
    revolt
    rstudio
    signal-desktop
    spotify
    strawberry
    stremio
    sublime-text
    supertuxkart
    synaptic
    teams
    telegram-desktop
    timeshift
    vesktop
    vim
    waterfox
    webstorm
    youtube-music
    dbeaver
    evince
    jupyter
    kleopatra
    kopete
    octave
    okular
    org.gnome.Cheese
    org.gnome.Evolution
    org.gnome.Lollypop
    org.gnome.gedit
    pcsx2
    zotero
    kdenlive
    devilutionx
    dsda-doom
    otter-browser
    supertux
    easytag
    masterpdfeditor
    com.github.neithern.g4music
    kmymoney
    conky
    hwloc
    qmmp
    turbowarp
    dconf-editor
    org.prismlauncher.PrismLauncher
    partitionmanager
    vscodium
    jasp
    fish
    openmw-cs
    hwinfo
    worldofpadman
    mumble
    atom
    de.haeckerfelix.Shortwave
    com.frac_tion.teleport
    hotspot
    com.github.phase1geo.minder
    kalzium
    geogebra
    warmux
    audacious
    openmw
    resolve
    freeorion
    gdlauncher
    nitrogen
    xnview
    software-properties
    filelight
    plank
    nexuiz
    xnconvert
    btrfs-assistant
    tidal-hifi
    com.github.sdv43.whaler
    deltachat
    io.github.jeffshee.Hidamari
    converseen
    kdiamond
    stardew-valley
    org.olivevideoeditor.Olive
    bitwig-studio
    teamspeak3
    mpc-qt
    deadbeef
    polychromatic
    org.gnome.Tour
    unityhub
    org.fooyin.fooyin
    org.nickvision.tubeconverter
    jdownloader
    mixxx
    pragha
    kid3
    ckb-next
    java
    stoken-gui
    clamav
    skanlite
    onboard
    viber
    rkward
    cinnamon-virtual-keyboard
    umbrello
    okteta
    pinta
    pacseek
    denemo
    com.rafaelmardojai.Blanket
    com.github.maoschanz.drawing
    cisco-anyconnect
    de.haeckerfelix.Fragments
    freeoffice-presentations
    menulibre
    kmenuedit
    4kyoutubetomp3
    tor
    jockey
    tokodon
    redeclipse
    hardinfo2
    mailspring
    pulseeffects
    warpinator
    copyq
    librecad
    betterbird
    compton
    dust3d
    chrome-agimnkijcaahngcdmfeangaknmldooml-Default
    kpat
    xyz.z3ntu.razergenie
    io.github.thetumultuousunicornofdarkness.cpu-x
    org.musicbrainz.Picard
    endeavouros
    org.gnome.Mahjongg
    com.vysp3r.ProtonPlus
    claws-mail
    com.github.flxzt.rnote
    org.gnome.SoundJuicer
    org.xfce.mousepad
    psensor
    org.octave.Octave
    qtoctave
    drawio
    app.drey.Dialect
    org.xfce.webbrowser
    org.buddiesofbudgie.Settings
    googleearth
    com.tracktion.Waveform
    NotepadNext
    mediainfo
    ubuntu-cleaner
    bleachbit
    org.kde.kclock
    org.scummvm.ScummVM
    org.xfce.about
    xreader
    io.podman_desktop.PodmanDesktop
    alacarte
    com.belmoussaoui.Authenticator
    net.redeclipse.RedEclipse
    me.timschneeberger.jdsp4linux
    org.xfce.xfdesktop
    org.xfce.xfwm4
    soundconverter
    nm-device-wireless
    org.librecad.librecad
    net.supertuxkart.SuperTuxKart
    ktnef
    protonvpn-logo
    webapp-manager
    SysMonTask
    org.libretro.RetroArch
    org.xfce.parole
    studio-3t
    qpdfview
    smplayer
    org.gnome.World.PikaBackup
    org.inkscape.Inkscape
    org.gaphor.Gaphor
    org.linux_hardware.hw-probe
    androidstudio
    distributor-logo-endeavouros
    endeavouros-icon
    featherpad
    qv4l2
    upscayl
    lollypop
    com.github.Bleuzen.FFaudioConverter
    mpd
    kde
    nvidia-settings
    kdiff3
    losslesscut
    org.kde.neochat
    pdfstudio
    org.keepassxc.KeePassXC
    rustrover
    mega
    org.xonotic.Xonotic
    stacer
    io.mgba.mGBA
    com.rtosta.zapzap
    org.xfce.notification
    org.gnome.Photos
    vmware-player
    freedownloadmanager
    easyeffects
    org.gnome.Sysprof
    alienarena
    grub-customizer
    obconf-qt
    systemsettings
    bluemail
    com.github.finefindus.eyedropper
    xorg
    firewall-config
    kcolorchooser
    lightdm-settings
    openrgb
    gmic_qt
    codelite
    vmware-netcfg
    org.openshot.OpenShot
    yad
    plasmadiscover
    osmo
    com.github.unrud.VideoDownloader
    onlyoffice-desktopeditors
    kteatime
    knights
    octopi
    org.gnome.gitlab.somas.Apostrophe
    fr.free.Homebank
    kfontview
    bluefish
    org.coolercontrol.CoolerControl
    fs-uae
    org.virt_manager.virt-manager
    virt-manager
    7z
    freeoffice-planmaker
    enve
    dupeguru
    org.xfce.workspaces
    org.xfce.screenshooter
    screengrab
    ksnapshot
    calibre-gui
    spectacle
    org.gnome.seahorse.Application
    xournal
    lightworks
    org.freedesktop.Bustle
    nicotine-plus
    qtdesigner
    pix
    qtdbusviewer
    4kvideodownloader
    pasystray
    ferdium
    step
    org.xfce.settings.accessibility
    org.xfce.mailreader
    gzdoom
    rider
    krfb
    stock_xfburn
    brasero
    k3b
    asunder
    gvim
    toolbox
    gnucash-icon
    stella
    qtassistant
    kphotoalbum
    showfoto
    com.notesnook.Notesnook
    cozy
    sublime-merge
    Notesnook
    remmina
    htop
    korganizer
    kmix
    kamoso
    cura-icon
    a7800
    idea
    org.kde.kwalletmanager5
    1password
    stellarium
    thingy
    session-properties
    org.xfce.session
    xscreensaver
    org.xfce.ScreenSaver
    org.xfce.PanelProfiles
    gnome-pie
    pycharmedu
    feh
    org.xfce.panel
    qtlinguist
    gnome-online-accounts-gtk
    lximage-qt
    kvantum
    cider
    org.freac.freac
    tutanota-desktop
    org.gnome.FileRoller
    sublime_text
    libreoffice-chart
    engrampa
    org.gnome.Rhythmbox
    blueman
    org.xfce.settings.appearance
    grsync
    logseq
    org.gnome.Firmware
    vmware
    haruna
    org.flycast.Flycast
    mugshot
    printer
    qps
    ppsspp
    ibus-engine
    co.anysphere.cursor
    net.davidotek.pupgui2
    bashtop
    org.gnome.design.Emblem
    kwrite
    micro
    nuclear
    natron
    jetbrains-toolbox
    net.sf.VICE
    kalarm
    QMPlay2
    simplenote
    io.github.celluloid_player.Celluloid
    calf
    ru.linux_gaming.PortProton
    org.gnome.Showtime
    com.github.robertsanseries.ciano
    showtime
    hypnotix
    openarena
    kasts
    com.leinardi.gwe
    mullvad-browser
    com.dec05eba.gpu_screen_recorder
    org.srb2.SRB2
    distributor-logo-manjaro
    manjaro
    org.wireshark.Wireshark
    fm.reaper.Reaper
    org.kde.kget
    sweeper
    kazam
    kfind
    utilities-log-viewer
    cups
    net.xm1math.Texmaker
    org.xfce.appfinder
    org.xfce.catfish
    texmaker
    re.sonny.Commit
    bulky
    gtkwave
    SuperSlicer
    ktip
    com.github.bajoja.indicator-kdeconnect
    hatari
    net.scribus.Scribus
    freeoffice-textmaker
    com.poweriso.PowerISO
    io.github.OpenToonz
    scribus
    sticky
    gnote
    org.gnome.Decibels
    com.system76.Popsicle
    ventoy
    org.kde.isoimagewriter
    kup
    xiphos
    bottles_winetricks
    wavebox
    bottles_wine-winecfg
    winecfg
    org.winehq.Wine
    bottles_wine-uninstaller
    bottles_wine
    wine
    org.xfce.settings.display
    kontact
    kaddressbook
    gnome-tweak-tool
    utilities-tweak-tool
    unity-tweak-tool
    io.github.seadve.Mousai
    Alacritty
    com.makemkv.MakeMKV
    doublecmd
    prusa-slicer
    org.xfce.settings.mouse
    org.gnome.Podcasts
    org.shotcut.Shotcut
    info.cemu.Cemu
    jamovi
    org.xfce.volman
    cmake
    org.freedesktop.Piper
    dev.mufeed.Wordbook
    info.febvre.Komikku
    com.belmoussaoui.Decoder
    com.mitchellh.ghostty
    Zoom
    gitter
    org.gnome.design.Lorem
    net.shadps4.shadPS4
    ibus-keyboard
    multimedia-photo-viewer
    openbox
    org.xfce.powermanager
    org.gnome.gitlab.YaLTeR.VideoTrimmer
    com.lunarclient.LunarClient
    org.kde.audiotube
    accessories-dictionary
    org.fcitx.Fcitx5
    app.drey.Warp
    insync
    sh.ppy.osu
    accessories-character-map
    gnome-characters
    applets-screenshooter
    org.freedesktop.fwupd
    org.avidemux.Avidemux
    io.github.realmazharhussain.GdmSettings
    io.github.hmlendea.geforcenow-electron
    utilities-system-monitor
    io.missioncenter.MissionCenter
    org.xfce.taskmanager
    akregator
    org.ghidra_sre.Ghidra
    org.gnome.dspy
    org.gnome.World.Citations
    snap.telegram-desktop.
    org.kde.kcalc
    accessories-calculator
    gnome-calculator
    org.gnome.World.Secrets
    cantata
    muondiscover
    pop-shop
    dev.aunetx.deezer
    org.gnome.Solanum
    io.github.pwr_solaar.solaar
    ua.org.brezblock.q4wine
    quassel
    mini.xterm
    org.xfce.terminalemulator
    com.raggesilver.BlackBox
    tilda
    org.xfce.terminal-settings
    org.gnome.Polari
    gnome-contacts
    org.gnome.Contacts
    io.github.Soundux
    io.github.TransmissionRemoteGtk
    transmission-gtk
    transmission-qt
    transmission-remote-gtk
    org.kde.krdc
    ark
    file-roller
    archivemanager
    com.playonlinux.PlayOnLinux4
    user-admin
    config-users
    org.kde.kolourpaint
    shotwell
    multimedia-photo-manager
    net.blockbench.Blockbench
    klipper
    com.play0ad.zeroad
    office-calendar
    accessories-screenshot
    gnome-screenshot
    akonadi
    org.kde.drawy
    net.cozic.joplin_desktop
    com.snes9x.Snes9x
    sparkleshare
    pcmanfm-qt
    org.xfce.filemanager
    org.xfce.thunar
    plasma
    application-default-icon
    io.github.dvlv.boxbuddyrs
    org.cryptomator.Cryptomator
    org.mamedev.MAME
    io.gitlab.librewolf-community
    user-info
    fifteenpuzzle
    time-admin
    com.rafaelmardojai.WebfontKitGenerator
    im.riot.Riot
    help-faq
    password-manager
    com.valvesoftware.SteamLink
    com.rafaelmardojai.SharePreview
    com.moonlight_stream.Moonlight
    libreoffice-main
    com.github.ADBeveridge.Raider
    org.jeffvli.feishin
    org.mozilla.thunderbird_esr
    org.kde.gcompris
    chromium-browser
    cs-backgrounds
    io.github.jonmagon.kdiskmark
    tauonmb
    com.github.taiko2k.tauonmb
    workspace-switcher
    io.lmms.LMMS
    org.thonny.Thonny
    io.github.peazip.PeaZip
    org.gnome.Shotwell
    knotes
    org.gnome.World.Iotas
    plasmavault
    net.rpcs3.RPCS3
    io.github.arunsivaramanneo.GPUViewer
    deja-dup
    io.mrarm.mcpelauncher
    corectrl
    page.tesk.Refine
    yakuake
    setroubleshoot_icon
    web-browser
    internet-web-browser
    help-browser
    org.freedownloadmanager.Manager
    io.github.ungoogled_software.ungoogled_chromium
    kruler
    org.kde.yakuake
    net.retrodeck.retrodeck
    internet-mail
    dev.vlinkz.NixSoftwareCenter
    dev.geopjr.Collision
    net.epson.epsonscan2
    net.kuribo64.melonDS
    re.sonny.Junction
    multimedia-video-player
    text-editor
    accessories-text-editor
    multimedia-audio-player
    dropbox
    com.dropbox.Client
    org.qgis.qgis
    com.parsecgaming.parsec
    net.mullvad.MullvadBrowser
    fusion-icon
    kmail
    io.ente.auth
    io.github.seadve.Kooha
    org.gnome.PowerStats
    gnome-power-manager
    ktorrent
    gnome-software
    com.github.taiko2k.avvie
    TeamViewer
    rs.ruffle.Ruffle
    kgpg
    com.steamgriddb.SGDBoop
    io.github.antimicrox.antimicrox
    multimedia-volume-control
    net.agalwood.Motrix
    org.gnome.Aisleriot
    io.github.flattool.Warehouse
    net.nymtech.NymVPN
    com.mojang.Minecraft
    org.gnome.NetworkDisplays
    ru.yandex.Browser
    org.vinegarhq.Vinegar
    com.ktechpit.whatsie
    xyz.xclicker.xclicker
    edu.mit.Scratch
    tv.plex.PlexHTPC
    me.proton.Pass
    org.apache.netbeans
    org.polymc.PolyMC
    tv.kodi.Kodi
    re.sonny.Tangram
    krusader_user
    rnote
    preferences-desktop
    system-shutdown
    preferences-desktop-emoticons
    org.musescore.MuseScore
    Musescore
    org.perezdecastro.Revolt
    preferences-desktop-locale
    rest.insomnia.Insomnia
    org.kde.kleopatra
    org.zotero.Zotero
    evolution
    system-config-samba
    preferences-sound
    system-switch-user
    org.jdownloader.JDownloader
    org.xfce.ristretto
    system-reboot
    no.mifi.losslesscut
    system-software-update
    system-lock-screen
    info.smplayer.SMPlayer
    preferences-system-parental-controls
    preferences-desktop-default-applications
    baobab
    preferences-desktop-keyboard
    preferences-desktop-keyboard-shortcuts
    system-log-out
    system-suspend
    io.mpv.Mpv
    builder
    org.raspberrypi.rpi-imager
    mkvtoolnix-gui
    org.kde.ktouch
    kwin
    org.jellyfin.JellyfinDesktop
    org.kde.konsole
    org.kde.kwrite
    preferences-ubuntu-panel
    preferences-desktop-screensaver
    preferences-color
    cheese
    org.videolan.VLC
    eog
    org.telegram.desktop
    preferences-system-sharing
    org.eclipse.Java
    io.github.shiftey.Desktop
    system-software-install
    system-software-installer
    org.xfce.terminal
    preferences-system-privacy
    com.transmissionbt.Transmission
    preferences-desktop-remote-desktop
    rhythmbox
    system-users
    com.tencent.WeChat
    org.kde.falkon
    system-file-manager
    eu.betterbird.Betterbird
    net.waterfox.waterfox
    preferences-system-search
    preferences-desktop-wallpaper
    preferences-system-notifications
    preferences-desktop-display
    display
    system-help
    preferences-system-power
    org.tenacityaudio.Tenacity
    preferences-system-network
    preferences-system-time
    com.mastermindzh.tidal-hifi
    preferences-system-network-proxy
    kget
    com.sweethome3d.Sweethome3d
    preferences-system-windows
    steam_icon_1086940
    steam_icon_1096530
    steam_icon_1105670
    steam_icon_1145360-alt
    steam_icon_1145360
    steam_icon_1184370
    steam_icon_1262560
    steam_icon_1270580
    steam_icon_1313140
    steam_icon_1336490
    steam_icon_1575940
    steam_icon_1581770
    steam_icon_1590910
    steam_icon_1604030
    steam_icon_1669000
    steam_icon_1882240
    steam_icon_1882280
    steam_icon_1934680
    steam_icon_200510
    steam_icon_203160
    steam_icon_2071280
    steam_icon_2118810
    steam_icon_2186680
    steam_icon_2325290
    steam_icon_2344520
    steam_icon_2478970
    steam_icon_2525380
    steam_icon_2623190
    steam_icon_268500
    steam_icon_2694490
    steam_icon_2807150
    steam_icon_2816950
    steam_icon_281990
    steam_icon_2820820
    steam_icon_2842040
    steam_icon_3017860
    steam_icon_368260
    steam_icon_379720
    steam_icon_391220
    steam_icon_424370
    steam_icon_455910
    steam_icon_489830
    steam_icon_7000
    steam_icon_750130
    steam_icon_750920
    steam_icon_782330
    steam_icon_8000
    steam_icon_8140
    steam_icon_990080
    dev.fredol.open-tv
    com.jeffser.Alpaca
    org.kde.iconexplorer
    io.github.ilya_zlobintsev.LACT
    io.github.TheWisker.Cavasik
    io.github.nokse22.high-tide
    net.nokyan.Resources
    eu.fortysixandtwo.chessclock
    gg.minion.Minion
    org.pgadmin.pgadmin4
    org.kde.ktrip
    org.rncbc.qpwgraph
    org.kde.telly-skout
    dev.geopjr.Tuba
    xyz.safeworlds.hiit
    io.gitlab.theevilskeleton.Upscaler
    io.github.wivrn.wivrn
    io.github.diegoivan.pdf_metadata_editor
    io.github.totoshko88.RustConn
    io.github.nokse22.inspector
    me.iepure.devtoolbox
    org.mozilla.vpn
    io.github.shiiion.primehack
    io.github.mrvladus.List
    com.pokemmo.PokeMMO
    dev.edfloreshz.Tasks
    io.github.amit9838.mousam
    org.squidowl.halloy
    io.gitlab.news_flash.NewsFlash
    io.github.fizzyizzy05.binary
    dev.bragefuglseth.Fretboard
    org.siril.Siril
    page.kramo.Sly
    io.gitlab.adhami3310.Impression
    org.kde.audex
    io.github.wartybix.Constrict
    io.github.finefindus.Hieroglyphic
    org.gnome.Manuals
    io.gitlab.elescoute.spacelaunch
    io.github.wiiznokes.fan-control
    io.gitlab.liferooter.TextPieces
    org.vinegarhq.Sober
    dev.eden_emu.eden
    studio.planetpeanut.Bobby
    io.github.revisto.drum-machine
    org.waywallen.waywallen
    dev.goats.xivlauncher
    org.zdoom.UZDoom
    jp.nonbili.noutube
    io.github.giantpinkrobots.flatsweep
    com.bambulab.BambuStudio
    io.github.CyberTimon.RapidRAW
    io.gitlab.adhami3310.Converter
    io.github.fastrizwaan.WineZGUI
    com.modrinth.ModrinthApp
    com.pojtinger.felicitas.Sessions
    org.kde.plasmatube
    org.azahar_emu.Azahar
    com.ktechpit.ultimate-media-downloader
    com.usebruno.Bruno
    ca.vlacroix.Tally
    io.github.idevecore.Valuta
    org.fkoehler.KTailctl
    com.onepassword.OnePassword
    re.sonny.Workbench
    io.github.flattool.Ignition
    org.kde.kcharselect
    io.itch.itch
    io.github.tobagin.karere
    de.haeckerfelix.gradio
    se.sjoerd.Graphs
    io.github.diegopvlk.Cine
    io.github.hakandundar34coding.system-monitoring-center
    de.schmidhuberj.DieBahn
    org.deskflow.deskflow
    io.github.prateekmedia.appimagepool
    io.github.zarestia_dev.rclone-manager
    net.codelogistics.clicker
    io.github.streetpea.Chiaki4deck
    de.haeckerfelix.AudioSharing
    hu.irl.cameractrls
    io.github.aandrew_me.ytdn
    network.loki.Session
    io.github.ryubing.Ryujinx
    io.gdevelop.ide
    io.github.nozwock.Packet
    com.vixalien.sticky
    rocks.shy.VacuumTube
    com.ranfdev.DistroShelf
    io.github.chnapy.pkvault
    dev.lizardbyte.app.Sunshine
    io.github.benjamimgois.goverlay
    io.github.idescriptor.iDescriptor
    com.surfshark.Surfshark
    org.cubocore.CoreKeyboard
    io.github.tanaybhomia.Whisp
    com.opera.opera-gx
    org.gnome.gitlab.wwarner.Solitaire
    org.angryip.ipscan
    dev.deedles.Trayscale
    net.mkiol.SpeechNote
    io.github.alper_han.crossmacro
    io.github.seinedkoda.kisel
    dev.edfloreshz.CosmicTweaks
    com.markopejic.downloader
    com.wps.Office
    org.equicord.equibop
    com.mikrotik.WinBox
    io.github.cosmic_utils.camera
    com.rustdesk.RustDesk
    nl.emphisia.icon
    io.github.chidiwilliams.Buzz
    nl.andreasknoben.Laser
    page.codeberg.M23Snezhok.Vinyl
    dev.skynomads.Seabird
    io.github.mfat.sshpilot
    io.github.fastrizwaan.WineCharm
    io.gitlab.secu_design.usb-imager
    org.kde.dragonplayer
    com.supermodel3.Supermodel
    com.thincast.client
    no.bragefuglseth.Keypunch
    com.qq.QQ
    org.luanti.luanti
    org.libreoffice.LibreOffice
    io.github.debasish_patra_1987.linuxthemestore
    com.orcaslicer.OrcaSlicer
    moe.launcher.an-anime-game-launcher
    io.github.hkdb.Aerion
    io.github.linx_systems.ClamUI
    com.nuclearplayer.Nuclear
    com.sublimehq.SublimeText
    io.github.astralvixen.geforce-infinity
    space.bigrat.mocktail
    io.github.unknownskl.greenlight
    io.github.radiolamp.mangojuice
    io.github.dzheremi2.lrcmake-gtk
    page.codeberg.impromptux.ytdl-gui
    com.warlordsoftwares.media-downloader
    xyz.ketok.Speedtest
    me.proton.Mail
    com.tomjwatson.Emote
    org.dupot.easyflatpak
    com.super_productivity.SuperProductivity
    com.stremio.Service
    io.github.giantpinkrobots.bootqt
    top.akizip.akizip
    com.warlordsoftwares.wallpaper-app-4kwall
    com.mardojai.ForgeSparks
    my-weather-indicator
    org.kde.kweather
    plasma-browser-integration
    tools-report-bug
    kitty-alt
    repoman
    preferences-wireless
    org.gnome.lollypop
    ytdlp-gui
    preferences-workspaces
    windsurf
    org.kde.krfb
    dolphin.old
    the-honkers-railway-launcher
    furmark
    firedragon
    handbrake
    krecorder
    faugus-launcher
    luanti
    floorp
    wayland
    boxes
    grayjay
    org.ladybird.Ladybird
    equibop
    olive
    simplescan
    identity
    inspector
    moonplayer
    bottles
    dolphin
    planify
    byte
    NoMachine
    halloy
    foliate
    secrets
    ferdi
    zen
    fractal
    loupe
    recordbox
    vice
    curseforge
    anytype
    protontricks
    org.cutwire.Drift
    com.bilelmoussaoui.Authenticator
    sound
    start-here
    org.kde.konqueror
    ibus-hangul
    kew
    krita-alt
    lutris-alt
    7zip
    Blender
    CMakeSetup
    Cider
    DV_Resolve
    Geogebra
    Gitter
    Nextcloud
    NoMachine-icon
    OpenRGB
    PCSX2
    PrusaSlicer
    Studio-3T
    Thunar
    app.zen_browser.zen
    appimagekit-1password
    appimagekit-bitwarden
    appimagekit-com.github.coslyk.MoonPlayer
    appimagekit-cura-icon
    appimagekit-deltachat-desktop
    appimagekit-draw.io
    appimagekit-github-desktop
    appimagekit-heroic
    appimagekit-nuclear
    appimagekit-obsidian
    appimagekit-turbowarp-desktop
    appimagekit-tutanota-desktop
    appimagekit-unityhub
    ardour8
    arduino-icon-small
    arduino-ide
    assistant
    brave-browser
    brave-browser-nightly
    brave-desktop
    breeze-settings
    ca.edestcroix.Recordbox
    calc
    cc.arduino.arduinoide
    ch.tlaun.TL
    chat.delta.desktop
    clamtk
    com.abisource.AbiWord
    com.alacritty.Alacritty
    com.alientrap.nexuiz-classic
    com.anydesk.Anydesk
    com.bitwarden.desktop
    com.bitwig.BitwigStudio
    com.brave.Browser
    com.discordapp.Discord
    com.discordapp.DiscordCanary
    com.getmailspring.Mailspring
    com.getpostman.Postman
    com.github.IsmaelMartinez.teams_for_linux
    com.github.PintaProject.Pinta
    com.github.alainm23.byte
    com.github.coslyk.MoonPlayer
    com.github.dail8859.NotepadNext
    com.github.geigi.cozy
    com.github.hluk.copyq
    com.github.iwalton3.jellyfin-media-player
    com.github.iwalton3.jellyfin-mpv-shim
    com.github.johnfactotum.Foliate
    com.github.wwmm.easyeffects
    com.github.wwmm.pulseeffects
    com.github.xournalpp.xournalpp
    com.gitlab.davem.ClamTk
    com.google.AndroidStudio
    com.google.EarthPro
    com.heroicgameslauncher.hgl
    com.jetbrains.CLion
    com.jetbrains.DataGrip
    com.jetbrains.GoLand
    com.jetbrains.IntelliJ-IDEA-Community
    com.jetbrains.IntelliJ-IDEA-Ultimate
    com.jetbrains.PhpStorm
    com.jetbrains.PyCharm-Community
    com.jetbrains.PyCharm-Professional
    com.jetbrains.Rider
    com.jetbrains.RubyMine
    com.jetbrains.RustRover
    com.jetbrains.WebStorm
    com.jetbrains.dataspell
    com.jgraph.drawio.desktop
    com.logseq.Logseq
    com.mattermost.Desktop
    com.microsoft.Edge
    com.nextcloud.desktopclient.nextcloud
    com.notepadqq.Notepadqq
    com.obsproject.Studio
    com.opera.Opera
    com.protonvpn.www
    com.prusa3d.PrusaSlicer
    com.simplenote.Simplenote
    com.slack.Slack
    com.spotify.Client
    com.stremio.Stremio
    com.sublimemerge.App
    com.sublimetext.three
    com.teamspeak.TeamSpeak
    com.teamspeak.TeamSpeak3
    com.tutanota.Tutanota
    com.ultimaker.cura
    com.unity.UnityHub
    com.usebottles.bottles
    com.valvesoftware.Steam
    com.viber.Viber
    com.visualstudio.code
    com.visualstudio.code-oss
    com.visualstudio.code.oss
    com.vivaldi.Vivaldi
    com.vscodium.codium
    com.vscodium.codium-insiders
    com.xnview.XnConvert
    com.xnview.XnViewMP
    com.ylsoftware.qmmp.Qmmp
    conky-logomark-violet
    davinci-resolve
    dbeaver-ee
    deltachat-desktop
    designer
    dev.vencord.Vesktop
    discord-bin
    discord-canary
    discord-ptb
    display-im6.Q16
    display-im6.q16
    dog.unix.cantata.Cantata
    draw.io
    duckstation-qt
    duckstation-sdl
    electron34
    electron35
    electron37
    fr.handbrake.ghb
    fr.natron.Natron
    freetube-bin
    fs-uae-launcher
    galculator
    gdlauncher-bin
    gedit
    gedit-icon
    gedit-logo
    geogebra-classic
    gnome-gnumeric
    gnome-info
    goa-account-google
    goa-account-owncloud
    goa-panel
    godot-mono
    google-chrome
    google-earth
    google-earth-pro
    gtk3-icon-browser
    hardinfo
    hb-icon
    ibus-bopomofo
    ibus-pinyin
    idea-community
    idea-ultimate
    im.gitter.Gitter
    im.pidgin.Pidgin
    in.cinny.Cinny
    info.mumble.Mumble
    intellij-idea-ce
    intellij-idea-community
    intellij-idea-ue-bundled-jre
    intellij-idea-ultimate
    intellij-idea-ultimate-edition
    intellij_idea
    io.atom.Atom
    io.dbeaver.DBeaverCommunity
    io.freetubeapp.FreeTube
    io.gdevs.GDLauncher
    io.github.NhekoReborn.Nheko
    io.github.Qalculate.qalculate-qt
    io.github.ec_.Quake3e.OpenArena
    io.github.gtkwave.GTKWave
    io.github.maurycyliebner.enve
    io.github.purplehorrorrus.Meridius
    io.github.sharkwouter.Minigalaxy
    io.github.stella_emu.Stella
    io.github.webcamoid.Webcamoid
    io.github.zen_browser.zen
    io.wavebox.Wavebox
    jetbrains-dataspell
    jetbrains-rustrover
    jupyterlab-desktop
    kid3-qt
    klassy-settings
    kompare
    linguist
    liteinfo
    localsend
    lxqt-archiver
    masterpdfeditor4
    masterpdfeditor5
    mattermost-desktop
    mattermost-desktop-bin
    md.obsidian.Obsidian
    meld
    mixxx-icon
    mixxx_icon
    net.ankiweb.Anki
    net.codeindustry.MasterPDFEditor
    net.fsuae.FS-UAE
    net.lutris.Lutris
    net.mediaarea.MediaInfo
    net.pcsx2.PCSX2
    net.worldofpadman.WoP
    nl.hjdskes.gcolor3
    nl.openoffice.bluefish
    notepadqq
    nz.mega.MEGAsync
    openarena128
    org.DolphinEmu.dolphin-emu
    org.alienarena.alienarena
    org.ardour.Ardour
    org.atheme.audacious
    org.audacityteam.Audacity
    org.bleachbit.BleachBit
    org.blender.Blender
    org.bunkus.mkvtoolnix-gui
    org.chromium.Chromium
    org.claws_mail.Claws-Mail
    org.clementine_player.Clementine
    org.darktable.Darktable
    org.denemo.Denemo
    org.duckstation.DuckStation
    org.dust3d.dust3d
    org.ferdium.Ferdium
    org.filezillaproject.Filezilla
    org.flameshot.Flameshot
    org.freecad.FreeCAD
    org.freecadweb.FreeCAD
    org.gabmus.giara
    org.geogebra.GeoGebra
    org.gimp.GIMP
    org.gna.Warmux
    org.gnome.ArchiveManager
    org.gnome.Brasero
    org.gnome.DejaDup
    org.gnome.EasyTAG
    org.gnome.Evince
    org.gnome.Fractal
    org.gnome.Gnote
    org.gnome.Rhythmbox3
    org.gnome.Shell.Extensions.GSConnect
    org.gnome.gThumb
    org.gnome.gitlab.YaLTeR.Identity
    org.gnome.meld
    org.gnumeric.Gnumeric
    org.godotengine.Godot
    org.godotengine.Godot3
    org.jamovi.jamovi
    org.jaspstats.JASP
    org.jellyfin.JellyfinServer
    org.js.nuclear.Nuclear
    org.jupyter.JupyterLab
    org.kde.akregator
    org.kde.ark
    org.kde.digikam
    org.kde.dolphin
    org.kde.elisa
    org.kde.filelight
    org.kde.gwenview
    org.kde.haruna
    org.kde.kalzium
    org.kde.kate
    org.kde.kcachegrind
    org.kde.kdenlive
    org.kde.kdiamond
    org.kde.kid3
    org.kde.knights
    org.kde.kpat
    org.kde.krecorder
    org.kde.krita
    org.kde.kteatime
    org.kde.ktorrent
    org.kde.okteta
    org.kde.okular
    org.kde.skanlite
    org.kde.tokodon
    org.kicad.KiCad
    org.libreoffice.LibreOffice.base
    org.libreoffice.LibreOffice.calc
    org.libreoffice.LibreOffice.draw
    org.libreoffice.LibreOffice.impress
    org.libreoffice.LibreOffice.math
    org.libreoffice.LibreOffice.startcenter
    org.libreoffice.LibreOffice.writer
    org.mixxx.Mixxx
    org.mozilla.Thunderbird
    org.mozilla.firefox
    org.nicotine_plus.Nicotine
    org.onlyoffice.desktopeditors
    org.openmw.OpenMW
    org.openmw.OpenMW.OpenCS
    org.openrgb.OpenRGB
    org.pitivi.Pitivi
    org.ppsspp.PPSSPP
    org.pulseaudio.pavucontrol
    org.qbittorrent.qBittorrent
    org.remmina.Remmina
    org.signal.Signal
    org.stellarium.Stellarium
    org.strawberrymusicplayer.strawberry
    org.torproject.torbrowser-launcher
    org.turbowarp.TurboWarp
    org.tuxfamily.hatari
    org.upscayl.Upscayl
    org.x.Warpinator
    org.xfce.settings.color
    org.xfce.settings.default-applications
    org.xfce.settings.editor
    org.xfce.settings.keyboard
    org.xfce.settings.manager
    org.xfce.xfwm4-tweaks
    p7zip
    peazip
    plex-media-player
    plexhometheater
    plexmediaplayer
    proton-mail
    proton-pass
    proton-vpn-logo
    pycharm-community
    pycharm-education
    pycharm-professional
    qdbusviewer
    qvidcap
    sh.cider.Cider
    signal-desktop-beta
    skanpage
    smartcode-stremio
    smb4k
    solstice-discord-discord
    solstice-microsoft-365-teams
    sublime-text-2
    sublime-text-3
    supertux2
    teams-for-linux
    tor-browser
    tor-browser-alpha
    tor-browser-nightly
    torbrowser
    turbowarp-desktop
    tv.plex.PlexDesktop
    us.zoom.Zoom
    viewnior
    visual-studio-code
    vivaldi-stable
    vmware-workstation
    vscode-insiders
    vscodium-insiders
    vuescan
    webcamoid
    wine-uninstaller
    winetricks
    ws.openarena.OpenArena
    xarchiver
    xnviewmp
    xterm
    xterm-color
    xviewer
    zed
    zoom-desktop
    zoom-icon
    com.warlordsoftwares.youtube-downloader-4ktube
    dev.edfloreshz.Calculator
    fm.helio.Workstation
    io.github.Faugus.faugus-launcher
    io.github.alainm23.planify
    moe.launcher.the-honkers-railway-launcher
    one.ablaze.floorp
    org.freeorion.FreeOrion
    org.godotengine.GodotSharp
    org.kde.amarok
    Superposition
    Superposition-alt
    antconc
    application-sweethome3d
    appointment-soon
    arch-update-blue
    arch-update_updates-available-blue
    audacious-alt
    ca.desrt.dconf-editor.Devel
    calf_plugin
    classicube
    com.microsoft.Teams
    deadbeef-alt
    dev.warp.Warp
    diagnostics
    dialog-cancel
    dialog-information
    document-new
    emblem-music-symbolic
    fedy
    firefox.alt
    garden.jamie.Morphosis
    gcr-viewer
    gnome-disks-state-standby
    goa-account-exchange
    goa-account-fedora
    goa-account-ms365
    graphics-viewer-document
    gs_icon
    help-about
    help-contents
    ibus-m17n
    ibus-setup-m17n
    icon-task-list
    island2localsend
    kate-alt
    nm-device-wired
    nm-no-connection
    korgac
    system-run
    tools-check-spelling
    tools
    map-globe
    org.fedoraproject.AnacondaInstaller
    xfce4_xicon1
    kdump
    rygel-full
    org.freedesktop.Passim
    libreoffice-basic
    scrcpy
    satty
    rofi
    koi
    pacseek-alt-1
    pacseek-alt-2
    pacseek-alt-3
    org.gnome.Settings-about
    org.gnome.Settings-applications
    org.gnome.Settings-bluetooth
    org.gnome.Settings-file-history
    org.gnome.Settings-location
    org.gnome.Settings-microphone
    org.gnome.Settings-moblie-network
    org.gnome.Settings-multitasking
    org.gnome.Settings-printers
    org.gnome.Settings-screen-lock
    org.gnome.Settings-thunderbolt
    org.gnome.Settings-wacom
    preferences-desktop-apps
    preferences-desktop-appearance
    preferences-desktop-sharing
    preferences-system-details
    preferences-system-devices
    preferences-region-and-language
    preferences-power-and-battery
    preferences-wired
    preferences-appearance
    preferences-time-and-language
    preferences-displays
    preferences-date-and-time
    preferences-mouse
    page.kramo.Cartridges
    zuno
    org.gnome.Settings-removable-media
    preferences-touchpad
    scanner-small
    preferences-vpn
    zorin-appearance
    notifications-applet
    supertuxkart-old
    mendeley-reference-manager
    snapper-tools
    luanti-alt
    top_bar
    piavpn
    xppentablet
    org.gtk.Shaper
    org.gtk.Shaper.Devel
    separator
    media-eq
    occt
    org.freedesktop.Xwayland
    preferences-dock
    preferences-input-devices
    preferences-panel
    spacer
    start-here-backup
    system-tray
    task-list
    zorin-os-upgrader
)

if [[ "$need_sweep" == "1" ]]; then
    jobs_file="$(mktemp)" || {
        echo "grad_icon: cannot create temporary jobs file" >&2
        exit 1
    }
    for icon in "${duotone_icons[@]}"; do
        src="$sources_dir/$icon.svg"
        [[ -f "$src" ]] || continue
        # Per-icon ramp tweaks (mostly tone floors / inverse ramps decided by eye),
        # written in --jobs flag syntax (whitespace-separated per source line).
        case "$icon" in
            com.mattjakeman.ExtensionManager) flags="piecewise 0.04:0.02,0.43:0.95,1.0:0.95";;
            io.github.SakibShahariar.CoprHub) flags="piecewise 0.03:0.62,0.05:0.5,0.09:0.3,0.16:0.03,0.75:0.68";;
            org.gnome.Maps) flags="piecewise 0.0:0.95,0.3:0.85,0.45:0.55,0.6:0.30,1.0:0.05";;
            org.gnome.Papers) flags="linear";;
            vlc) flags="linear";;
            gparted) flags="linear";;
            libreoffice-impress) flags="min-t 0 max-t 0.7";;
            libreoffice-calc) flags="min-t 0 max-t 0.7";;
            org.gnome.TextEditor) flags="piecewise 0.23:0.95,0.36:0.95,0.48:0.95,0.6:0.89,0.7:0.59,0.81:0.26,0.89:0.02,0.98:0.29,1.0:0.35";;
            libreoffice-writer) flags="linear";;
            org.gnome.tweaks) flags="piecewise 0.48:0.92,0.68:0.54,0.89:0.08,1.0:0.32";;
            org.gnome.Boxes) flags="min-t 0.05 max-t 0.85";;
            org.gnome.Settings) flags="piecewise 0.6:0.7,0.65:0.55,0.75:0.4,0.86:0.25,1.0:0.05";;
            bloomee) flags="piecewise 0.31:0.52,0.51:0.08,0.88:0.89";;
            org.gnome.Screenshot) flags="linear";;
            qbittorrent) flags="linear";;
            gnome-control-center) flags="min-t 0.05 max-t 0.85";;
            io.bassi.Amberol) flags="linear min-t 0 max-t 0.65";;
            org.gnome.Meld) flags="piecewise 0.48:0.85,0.65:0.08,1.0:0.02";;
            brave-origin-nightly) flags="linear";;
            org.gnome.font-viewer) flags="linear";;
            org.gnome.Connections) flags="piecewise 0.25:0.08,0.36:0.32,0.52:0.67,0.62:0.89,1.0:0.92";;
org.gnome.Logs) flags="piecewise 0.31:0.95,0.43:0.95,0.51:0.95,0.69:0.62,0.89:0.02,0.98:0.29,1.0:0.35";;
org.gnome.Characters) flags="piecewise 0.25:0.92,0.39:0.92,0.52:0.89,0.53:0.87,0.74:0.41,0.89:0.08,1.0:0.32";;
            libreoffice-base) flags="linear";;
            libreoffice-draw) flags="piecewise 0.65:0.19,0.7:0.08,0.92:0.56,0.98:0.7,1.0:0.74";;
            libreoffice-startcenter) flags="piecewise 0.0:0.95,0.3:0.85,0.45:0.55,0.6:0.30,1.0:0.05";;
            qemu) flags="piecewise 0.31:0.03,0.53:0.74,1.0:0.95";;
            preferences-system) flags="min-t 0.05 max-t 0.85";;
            ca.desrt.dconf-editor) flags="piecewise 0.47:0.92,0.48:0.92,0.8:0.28,0.89:0.08,1.0:0.32";;
            helium) flags="linear";;
            com.github.rafostar.Clapper) flags="min-t 0.05 max-t 0.85";;
            org.gnome.Yelp) flags="min-t 0.05 max-t 0.85";;
            com.google.Chrome) flags="piecewise 0.42:0.05,0.49:0.3,0.5:0.08,0.81:0.65,1.0:0.95";;
            firefox) flags="piecewise 0.39:0.55,0.58:0.1,0.85:0.3";;
            firefox-nightly) flags="piecewise 0.32:0.92,0.43:0.37,0.5:0.02,0.61:0.57,0.78:0.97,1.0:0.97";;
            ibus-setup-hangul) flags="linear";;
            org.gnome.DiskUtility) flags="piecewise 0.0:0.95,0.3:0.85,0.45:0.55,0.6:0.30,1.0:0.05";;
            ABDownloadManager) flags="piecewise 0.25:0.10,0.45:0.75,0.51:0.80,1.0:0.95";;
            actions-for-nautilus-configurator) flags="linear";;
            chatgpt) flags="piecewise 0.0:0.95,0.3:0.85,0.45:0.55,0.6:0.30,1.0:0.05";;
            gnome-color-manager) flags="piecewise 0.0:0.92,0.2:0.92,0.21:0.92,0.25:0.92,0.27:0.92,0.33:0.92,0.36:0.92,0.37:0.92,0.45:0.92,0.51:0.92,0.54:0.92,0.55:0.92,0.6:0.89,0.63:0.83,0.65:0.78,0.71:0.65,0.79:0.48,0.81:0.43,0.89:0.26,0.93:0.17,0.98:0.1,1.0:0.15";;
            ibus) flags="min-t 0.05 max-t 0.85";;
            ibus-anthy) flags="min-t 0.05 max-t 0.85";;
            ibus-setup) flags="min-t 0.05 max-t 0.85";;
            ibus-typing-booster) flags="piecewise 0.26:0.55,0.29:0.55,0.34:0.55,0.37:0.54,0.41:0.48,0.42:0.47,0.44:0.44,0.52:0.33,0.57:0.26,0.65:0.15,0.66:0.13,0.69:0.09,0.74:0.02,0.77:0.06,0.84:0.16,0.87:0.2,0.96:0.33";;
            material-screensaver) flags="min-t 0.05 max-t 0.85";;
            orca) flags="min-t 0.05 max-t 0.85";;
            org.freedesktop.IBus.Chewing.Setup) flags="min-t 0.05 max-t 0.85";;
            org.freedesktop.MalcontentControl) flags="piecewise 0.0:0.95,0.3:0.85,0.45:0.55,0.6:0.30,1.0:0.05";;
            org.gnome.BrowserConnector) flags="min-t 0.08 max-t 0.65";;
            org.gnome.Evolution-alarm-notify) flags="piecewise 0.0:0.95,0.3:0.85,0.45:0.55,0.6:0.30,1.0:0.05";;
            org.gnome.Tecla) flags="linear";;
            rygel) flags="min-t 0.05 max-t 0.85";;
            gimp) flags="piecewise 0.25:0.9,0.36:0.38,0.54:0.45,0.65:0.4,1.0:0.05";;
            darktable) flags="piecewise 0.2:0.02,0.24:0.14,0.33:0.41,0.43:0.71,0.5:0.92,0.52:0.95,0.73:0.95,1.0:0.95";;
            gcolor3) flags="linear";;
            krita) flags="piecewise 0.0:0.95,0.3:0.85,0.45:0.55,0.6:0.30,1.0:0.05";;
            transmission) flags="min-t 0.18 max-t 0.95";;
            freetube) flags="piecewise 0.0:0.95,0.3:0.85,0.45:0.55,0.6:0.30,1.0:0.05";;
            qalculate) flags="linear";;
            obsidian) flags="linear";;
            audacity) flags="min-t 0.08 max-t 0.65";;
            android-studio) flags="piecewise 0.16:0.83,0.23:0.67,0.5:0.08,0.71:0.54,1.0:0.92";;
            vscode) flags="piecewise 0.37:0.65,0.46:0.38,0.58:0.02,1.0:0.95";;
            arduino) flags="piecewise 0.0:0.95,0.3:0.85,0.45:0.55,0.6:0.30,1.0:0.05";;
            blender) flags="piecewise 0.52:0.54,0.73:0.08,1.0:0.67";;
            slack) flags="piecewise 0.3:0.95,0.58:0.95,0.67:0.68,0.71:0.56,0.89:0.02,1.0:0.35";;
            opera) flags="piecewise 0.24:0.39,0.38:0.08,1.0:0.92";;
            discord) flags="linear";;
            flameshot) flags="piecewise 0.3:0.08,0.35:0.75,0.55:0.6,0.75:0.45,1.0:0.15";;
            inkscape) flags="linear";;
            eclipse) flags="linear";;
            pycharm) flags="min-t 0.05 max-t 0.85";;
            virtualbox) flags="piecewise 0.32:0.08,0.74:0.92,1.0:0.92";;
            digikam) flags="piecewise 0.31:0.08,0.46:0.41,0.67:0.87,1.0:0.92";;
            thunderbird) flags="linear";;
            tenacity) flags="piecewise 0.05:0.9,0.3:0.7,0.5:0.5,0.7:0.32,0.9:0.15,1.0:0.08";;
            rawtherapee) flags="linear";;
            monero) flags="min-t 0.18 max-t 0.95";;
            freecad) flags="min-t 0.05 max-t 0.85";;
            jadx) flags="linear";;
            wesnoth) flags="piecewise 0.25:0.75,0.31:0.08,0.73:0.55,1.0:0.92";;
            warzone2100) flags="linear";;
            burpsuite) flags="piecewise 0.0:0.63,0.25:0.08,0.51:0.65,0.99:0.92,1.0:0.92";;
            kakoune) flags="linear";;
            min) flags="linear";;
            qutebrowser) flags="piecewise 0.15:0.85,0.3:0.65,0.45:0.45,0.6:0.3,0.8:0.15,1.0:0.07";;
            ristretto) flags="linear";;
            apktool) flags="linear";;
            aircrack-ng) flags="linear";;
            intellij-idea) flags="piecewise 0.25:0.02,0.45:0.82,0.47:0.9,0.62:0.95,1.0:0.95";;
            helix) flags="piecewise 0.0:0.67,0.27:0.08,0.45:0.48,0.53:0.65,0.69:0.92,0.8:0.92,1.0:0.92";;
            deluge) flags="linear";;
            code-oss) flags="linear";;
            metasploit) flags="linear";;
            nmap) flags="piecewise 0.39:0.08,0.87:0.92,1.0:0.92";;
            keepassxc) flags="linear";;
            scummvm) flags="linear";;
            sweethome3d) flags="piecewise 0.52:0.62,0.68:0.32,1.0:0.08";;
            godot) flags="piecewise 0.0:0.92,0.21:0.67,0.48:0.08,1.0:0.92";;
            it.mijorus.gearlever) flags="piecewise 0.0:0.92,0.2:0.92,0.26:0.92,0.27:0.92,0.32:0.85,0.36:0.76,0.41:0.65,0.43:0.61,0.45:0.56,0.47:0.52,0.48:0.5,0.51:0.43,0.55:0.34,0.58:0.28,0.6:0.23,0.62:0.19,0.63:0.17,0.65:0.12,0.66:0.1,0.68:0.1,0.7:0.15,0.72:0.19,0.74:0.23,0.76:0.28,0.77:0.3,0.79:0.34,0.81:0.39,0.83:0.43,0.87:0.52,0.89:0.56,0.94:0.67,1.0:0.81";;
            com.belmoussaoui.Obfuscate) flags="piecewise 0.13:0.92,0.4:0.92,0.6:0.48,0.78:0.08,0.94:0.43,1.0:0.56";;
            org.gnome.baobab) flags="piecewise 0.43:0.92,0.51:0.92,0.55:0.92,0.67:0.65,0.93:0.08,1.0:0.23";;
            libreoffice-math) flags="piecewise 0.0:0.92,0.32:0.3,0.42:0.08,0.73:0.76,0.86:0.92,1.0:0.92";;
            utilities-terminal) flags="linear";;
            org.kde.optiimage) flags="piecewise 0.2:0.1,0.36:0.65,0.51:0.85,0.54:0.1,0.55:0.55,0.58:0.95,0.92:0.15";;
            nekobox) flags="piecewise 0.125:0.9,0.23:0.85,0.38:0.6,0.44:0.55,0.56:0.3,0.62:0.38,0.66:0.35,0.69:0.33,0.72:0.3,0.78:0.25,0.85:0.18,0.91:0.08";;
            dialog-password) flags="linear";;
            org.gnome.Calculator) flags="piecewise 0.0:0.95,0.3:0.85,0.45:0.55,0.6:0.30,1.0:0.05";;
            spotify-client)      flags="piecewise 0.25:0.95,0.66:0.02,1.0:0.95";;
            zen-browser)         flags="linear";;
            io.github.giantpinkrobots.varia) flags="piecewise 0.31:0.92,0.5:0.92,0.56:0.78,0.63:0.63,0.75:0.37,0.88:0.08,0.94:0.21";;
            org.gnome.Software)  flags="piecewise 0.41:0.92,0.48:0.92,0.56:0.81,0.61:0.7,0.8:0.28,0.89:0.08,1.0:0.32";;
            org.gnome.Loupe)     flags="piecewise 0.0:0.95,0.3:0.85,0.45:0.55,0.6:0.30,1.0:0.05";;
            org.gnome.Calendar)  flags="piecewise 0.0:0.95,0.3:0.85,0.45:0.55,0.6:0.30,1.0:0.05";;
            org.gnome.clocks)    flags="piecewise 0.0:0.95,0.3:0.85,0.45:0.55,0.6:0.30,1.0:0.05";;
            org.gtk.Demo4)       flags="piecewise 0.0:0.95,0.3:0.85,0.45:0.55,0.6:0.30,1.0:0.05";;
            balena-etcher)       flags="piecewise 0.5:0.58,0.65:0.43,0.88:0.03,1.0:0.12";;
            com.github.tchx84.Flatseal) flags="piecewise 0.0:0.95,0.3:0.85,0.45:0.55,0.6:0.30,1.0:0.05";;
            kwalletmanager)      flags="piecewise 0.0:0.95,0.3:0.85,0.45:0.55,0.6:0.30,1.0:0.05";;
            org.localsend.localsend_app) flags="piecewise 0.23:0.63,0.48:0.08,0.69:0.54";;
            be.alexandervanhee.gradia) flags="piecewise 0.0:0.92,0.36:0.92,0.4:0.92,0.42:0.92,0.48:0.92,0.52:0.92,0.61:0.92,0.75:0.63,0.87:0.37,1.0:0.08";;
            chrome-mcbgimfmfocbgcgpmaldlkfnabhlgbop-Default) flags="piecewise 0.0:0.95,0.3:0.85,0.45:0.55,0.6:0.30,1.0:0.05";;
            com.pocoguy.Muse)    flags="piecewise 0.0:0.95,0.25:0.72,0.5:0.50,0.75:0.28,1.0:0.05";;
            fresh)               flags="piecewise 0.11:0.05,0.55:0.85,0.64:0.85";;
            gtk3-demo)           flags="piecewise 0:0.9,0.59:0.7,0.8:0.4,1.0:0.05";;
            gtk3-widget-factory) flags="piecewise 0:0.95,0.27:0.88,0.4:0.68,0.54:0.6,0.73:0.5,0.93:0.38,1.0:0.05";;
            io.github.nolight132.sonora) flags="piecewise 0:0.95,1.0:0.08";;
            org.gnome.Builder)   flags="piecewise 0.0:0.95,0.25:0.72,0.5:0.50,0.75:0.28,1.0:0.05";;
            org.gnome.Shell.CaptivePortal) flags="piecewise 0.34:0.92,0.36:0.92,0.38:0.92,0.39:0.92,0.42:0.92,0.46:0.92,0.47:0.92,0.52:0.92,0.67:0.72,0.69:0.67,0.71:0.63,0.76:0.52,0.78:0.48,0.79:0.45,0.96:0.08";;
            org.gtk.PrintEditor4) flags="piecewise 0:0.95,0.25:0.9,0.38:0.8,0.54:0.65,0.75:0.45,0.87:0.32,1.0:0.05";;
            org.gtk.WidgetFactory4) flags="piecewise 0:0.95,0.34:0.78,0.47:0.62,0.72:0.5,0.74:0.42,0.87:0.32,1.0:0.08";;
            org.gtk.gtk4.NodeEditor) flags="piecewise 0:0.92,0.2:0.85,0.3:0.78,0.45:0.62,0.55:0.5,0.74:0.3,0.85:0.18,1.0:0.05";;
            wechat)              flags="piecewise 0.41:0.95,0.55:0.85,0.67:0.08,0.89:0.15,1.0:0.35";;
            io.github.SakibShahariar.MediaGrab)flags="piecewise 0.14:0.08,0.26:0.08,0.42:0.1,0.51:0.35,1.0:0.85";;
            io.gitlab.ilshat_apps.manuscript)flags="piecewise 0.2:0.5,0.34:0.55,0.47:0.6,0.59:0.85,0.6:0.85,0.83:0.9,0.87:0.92,0.9:0.95,0.92:0.3,0.93:0.15,0.96:0.05,1.0:0.08";;
            btop)                flags="piecewise 0.08:0.05,0.17:0.7,0.21:0.6,0.25:0.5,0.29:0.4,0.35:0.3";;
            ca.andyholmes.Valent)flags="linear";;
            org.gnome.Nautilus)  flags="linear";;
            io.github.sakibshahariar.RpmDrop)flags="piecewise 0.27:0.34,0.48:0.12,0.62:0.36,0.78:0.63,0.79:0.65,0.83:0.72,0.86:0.75,0.89:0.77,0.97:0.78,1.0:0.78";;
            org.gnome.SimpleScan) flags="linear";;
            org.fedoraproject.MediaWriter) flags="linear";;
            lutris)              flags="linear";;
            dev.boxxy.BoxxyTerminal) flags="linear";;
            abiword)             flags="linear";;
            ai.jan.Jan)          flags="piecewise 0:0.05,0.5:0.14,1.0:0.22";;
            ai.lmstudio.lm-studio) flags="piecewise 0:0.88,0.5:0.5,1.0:0.1";;
            ai.opencode.opencode) flags="piecewise 0.07:0.05,0.6:0.9,1.0:0.95";;
            amarok)              flags="piecewise 0.23:0.08,0.65:0.92";;
            anki)                flags="piecewise 0.31:0.97,0.44:0.97,0.63:0.02";;
            anydesk)             flags="piecewise 0.31:0.62,0.43:0.02,0.51:0.42,0.63:0.97";;
            app.comaps.comaps)   flags="piecewise 0.85:0.45,0.99:0.05";;
            app.drey.Biblioteca) flags="piecewise 0.07:0.95,0.41:0.9,0.54:0.55,0.66:0.55,0.71:0.3,1.0:0.05";;
            app.drey.EarTag)     flags="piecewise 0.0:0.3,0.5:0.18,1.0:0.22";;
            app.drey.Elastic)    flags="piecewise 0.41:0.53,0.9:0.03,1.0:0.03";;
            app.organicmaps.desktop) flags="piecewise 0.48:0.45,0.78:0.25,1.0:0.1";;
            app.polychromatic.controller) flags="piecewise 0:0.92,0.78:0.12,1.0:0.08";;
            app.twintaillauncher.ttl) flags="piecewise 0:0.5,0.78:0.18,1.0:0.12";;
            app.xemu.xemu)       flags="piecewise 0.19:0.05,0.68:0.85,0.79:0.85";;
            app.xmcl.voxelum)    flags="piecewise 0.07:0.9,0.33:0.7,1.0:0.02";;
            app.ytmdesktop.ytmdesktop) flags="piecewise 0.34:0.05,1.0:0.85";;
            ardour)              flags="piecewise 0.57:0.08,0.61:0.17";;
            at.vintagestory.VintageStory) flags="piecewise 0:0.55,0.35:0.32,0.7:0.15,1.0:0.05";;
            cc.arduino.IDE2)     flags="piecewise 0.47:0.08,1.0:0.75";;
            ch.openboard.OpenBoard) flags="piecewise 0:0.55,0.5:0.35,1.0:0.08";;
            chat.simplex.simplex) flags="piecewise 0.21:0.83,0.6:0.05";;
            chromium)            flags="linear";;
            cinny)               flags="linear";;
            clementine)          flags="piecewise 0.38:0.97,0.52:0.62,0.63:0.07,0.65:0.07";;
            clion)               flags="linear";;
            com.adamcake.Bolt)   flags="piecewise 0.08:0.05,0.78:0.85";;
            com.adobe.Reader)    flags="piecewise 0.33:0.05,1.0:0.85";;
            com.atlauncher.ATLauncher) flags="piecewise 0:0.92,0.155:0.12,0.5:0.55,0.68:0.12,1.0:0.1";;
            com.bilingify.readest) flags="piecewise 0.0:0.2,0.5:0.13,1.0:0.15";;
            com.calibre_ebook.calibre) flags="piecewise 0.15:0.95,0.25:0.85,0.5:0.5,0.62:0.35,0.65:0.1,0.78:0.15";;
            com.cassidyjames.clairvoyant) flags="piecewise 0.1:0.05,1.0:0.85";;
            com.collaboraoffice.Office) flags="piecewise 0.131:0.9,0.229:0.45,0.784:0.08";;
            com.dosbox_x.DOSBox-X) flags="piecewise 0.08:0.05,0.78:0.85";;
            com.feaneron.Boatswain) flags="piecewise 0.2:0.05,0.25:0.15,0.36:0.37,0.47:0.59,0.63:0.85,1.0:0.85";;
            com.fightcade.Fightcade) flags="piecewise 0.1:0.9,0.55:0.3,1.0:0.03";;
            com.freerdp.FreeRDP) flags="piecewise 0:0.8,0.5:0.2,1.0:0.05";;
            com.geeks3d.furmark) flags="piecewise 0.22:0.85,0.78:0.05";;
            com.github.KRTirtho.Spotube) flags="piecewise 0.065:0.54,1.0:0.05";;
            com.github.Matoking.protontricks) flags="piecewise 0.28:0.31,0.41:0.05,1.0:0.85";;
            com.github.Rosalie241.RMG) flags="piecewise 0:0.85,0.3:0.6,0.6:0.35,1.0:0.08";;
            com.github.d4nj1.tlpui) flags="piecewise 0:0.72,0.25:0.58,0.5:0.44,0.8:0.28,1.0:0.05";;
            com.github.hugolabe.Wike) flags="piecewise 0.45:0.6,0.55:0.35,0.62:0.25,0.95:0.08,1.0:0.05";;
            com.github.huluti.Curtail) flags="piecewise 0.52:0.5,0.55:0.45,0.62:0.12,0.8:0.3,0.91:0.06,1.0:0.05";;
            com.github.jeromerobert.pdfarranger) flags="piecewise 0.26:0.75,0.4:0.47,0.47:0.33,0.61:0.05,1.0:0.83";;
            com.github.jkotra.eovpn) flags="piecewise 0.25:0.85,0.65:0.55,1.0:0.08";;
            com.github.k4zmu2a.spacecadetpinball) flags="piecewise 0.28:0.75,0.57:0.25,0.85:0.08,1.0:0.04";;
            com.github.marhkb.Pods) flags="piecewise 0.16:0.85,0.23:0.83,0.25:0.79,0.47:0.35,0.51:0.27,0.59:0.11,0.62:0.05,0.95:0.71";;
            com.github.marktext.marktext) flags="piecewise 0.06:0.08,0.78:0.7";;
            com.github.mtkennerly.ludusavi) flags="piecewise 0:0.88,0.67:0.12,0.78:0.12,1.0:0.12";;
            com.github.qarmin.czkawka) flags="piecewise 0.45:0.65,0.62:0.45,0.85:0.2,1.0:0.08";;
            com.github.tenderowl.frog) flags="piecewise 0.45:0.1,0.78:0.65,1.0:0.3";;
            com.github.zocker_160.SyncThingy) flags="piecewise 0.34:0.25,0.44:0.05,0.78:0.73";;
            com.google.ChromeDev) flags="piecewise 0.23:0.85,0.4:0.65,0.55:0.35,0.75:0.15,1.0:0.05";;
            com.indomitusgroup.indipdf) flags="piecewise 0.41:0.05,0.78:0.79,0.87:0.85,0.91:0.85,1.0:0.85";;
            com.keepsolid.VpnUnlimited) flags="piecewise 0.5:0.65,0.78:0.15,1.0:0.05";;
            datagrip)            flags="linear";;
            dino)                flags="piecewise 0.32:0.02,0.53:0.65,0.65:0.95,0.73:0.95";;
            dolphin-emu)         flags="piecewise 0.31:0.62,0.51:0.02,0.69:0.56";;
            dosbox)              flags="linear";;
            duckstation)         flags="piecewise 0.23:0.95,0.38:0.53,0.47:0.26,0.55:0.02,0.59:0.14,0.65:0.32,0.7:0.47,0.71:0.5,0.73:0.56";;
            elisa)               flags="piecewise 0.31:0.29,0.4:0.02,0.48:0.26,0.5:0.32,0.62:0.68,0.63:0.71";;
            etcher)              flags="piecewise 0.03:0.55,0.16:0.55,0.65:0.02,0.74:0.15";;
            falkon)              flags="piecewise 0.35:0.77,0.45:0.47,0.54:0.2,0.6:0.02";;
            filezilla)           flags="piecewise 0.29:0.41,0.42:0.02,0.69:0.83";;
            geany)               flags="piecewise 0.31:0.62,0.51:0.02,0.54:0.11,0.61:0.32";;
            gnumeric)            flags="piecewise 0.31:0.5,0.47:0.02,0.68:0.65,0.69:0.68";;
            goland)              flags="piecewise 0.03:0.47,0.18:0.02,0.39:0.65,0.52:0.95,0.71:0.95,0.74:0.95";;
            gthumb)              flags="piecewise 0.37:0.55,0.42:0.82,0.46:0.7,0.57:0.2,0.6:0.1,0.61:0.1";;
            gufw)                flags="linear";;
            gwenview)            flags="linear";;
            heroic)              flags="piecewise 0.12:0.95,0.28:0.89,0.57:0.02,0.71:0.44";;
            insomnia)            flags="piecewise 0.31:0.44,0.45:0.02,0.63:0.56";;
            jellyfin)            flags="linear";;
            kcachegrind)         flags="piecewise 0.31:0.47,0.47:0.24,0.56:0.12,0.63:0.02";;
            kdeconnect)          flags="piecewise 0.31:0.35,0.42:0.02,0.47:0.17,0.62:0.62,0.63:0.65";;
            kicad)               flags="linear";;
            konversation)        flags="linear";;
            librewolf)           flags="linear";;
            mattermost)          flags="linear";;
            microsoft-edge)      flags="linear";;
            minigalaxy)          flags="piecewise 0.35:0.68,0.44:0.41,0.57:0.02,0.63:0.2";;
            mullvad-vpn)         flags="linear";;
            musescore)           flags="linear";;
            nextcloud)           flags="piecewise 0.46:0.02,0.71:0.77";;
            nheko)               flags="piecewise 0.27:0.02,0.42:0.47,0.53:0.8,0.69:0.95";;
            nvim)                flags="piecewise 0.03:0.95,0.23:0.95,0.31:0.95,0.47:0.77,0.62:0.32,0.72:0.02,0.74:0.08";;
            obs)                 flags="linear";;
            org.gnome.Console)   flags="linear";;
            org.gnome.Epiphany)  flags="piecewise 0.0:0.95,0.25:0.72,0.5:0.50,0.75:0.28,1.0:0.05";;
            org.gnome.Music)     flags="linear";;
            org.gnome.SoundRecorder) flags="linear";;
            org.gnome.Totem)     flags="piecewise 0.0:0.95,0.25:0.72,0.5:0.50,0.75:0.28,1.0:0.05";;
            phpstorm)            flags="linear";;
            pidgin)              flags="linear";;
            pitivi)              flags="piecewise 0.38:0.44,0.51:0.05,0.52:0.02,0.62:0.32,0.65:0.41";;
            plex)                flags="linear";;
            postman)             flags="piecewise 0.31:0.38,0.43:0.02,0.69:0.8";;
            protonmail)          flags="piecewise 0.12:0.56,0.3:0.02,0.58:0.86,0.71:0.95";;
            revolt)              flags="linear";;
            rstudio)             flags="piecewise 0.03:0.95,0.4:0.02,0.74:0.95";;
            signal-desktop)      flags="linear";;
            spotify)             flags="piecewise 0.12:0.95,0.21:0.95,0.57:0.02,0.71:0.44";;
            strawberry)          flags="piecewise 0.38:0.44,0.39:0.41,0.52:0.02,0.65:0.41";;
            stremio)             flags="linear";;
            sublime-text)        flags="linear";;
            supertuxkart)        flags="piecewise 0.38:0.26,0.48:0.03,0.53:0.05,0.65:0.54";;
            synaptic)            flags="linear";;
            teams)               flags="piecewise 0.31:0.47,0.46:0.02,0.71:0.77";;
            telegram-desktop)    flags="linear";;
            timeshift)           flags="piecewise 0.34:0.02,0.65:0.95,0.78:0.95";;
            vesktop)             flags="piecewise 0.35:0.7,0.43:0.6,0.57:0.22,0.59:0.2,0.65:0.1,0.69:0.04,0.71:0.04,0.74:0.08";;
            vim)                 flags="piecewise 0.53:0.05,0.65:0.65";;
            waterfox)            flags="linear";;
            webstorm)            flags="linear";;
            youtube-music)       flags="linear";;
            dbeaver)             flags="piecewise 0.31:0.9,0.47:0.49,0.63:0.08";;
            evince)              flags="piecewise 0.31:0.89,0.6:0.02";;
            jupyter)             flags="piecewise 0.35:0.75,0.55:0.4,1.0:0.05";;
            kleopatra)           flags="piecewise 0.31:0.95,0.63:0.02";;
            kopete)              flags="piecewise 0.31:0.95,0.42:0.65,0.53:0.32,0.63:0.02";;
            octave)              flags="piecewise 0.31:0.77,0.41:0.47,0.56:0.02,0.57:0.05";;
            okular)              flags="piecewise 0.24:0.97,0.51:0.07,0.73:0.97";;
            org.gnome.Cheese)    flags="piecewise 0.03:0.8,0.05:0.74,0.29:0.02,0.65:0.95,0.74:0.95";;
            org.gnome.Evolution) flags="piecewise 0.31:0.89,0.34:0.8,0.36:0.74,0.45:0.47,0.56:0.14,0.6:0.02";;
            org.gnome.Lollypop)  flags="piecewise 0.27:0.95,0.6:0.02";;
            org.gnome.gedit)     flags="piecewise 0.31:0.97,0.4:0.72,0.48:0.32,0.54:0.02,0.57:0.17";;
            pcsx2)               flags="piecewise 0.12:0.95,0.21:0.95,0.35:0.95,0.41:0.83,0.5:0.56,0.68:0.02,0.71:0.11";;
            zotero)              flags="piecewise 0.27:0.8,0.32:0.65,0.37:0.5,0.42:0.35,0.51:0.08,0.52:0.05,0.53:0.02,0.56:0.11,0.57:0.14,0.65:0.38";;
            org.gnome.eog)       flags="piecewise 0.37:0.02,0.54:0.53,0.63:0.8";;
            org.gnome.Snapshot)  flags="piecewise 0.31:0.34,0.43:0.08,0.52:0.28,0.7:0.67,0.78:0.85,0.89:0.92,0.93:0.92,1.0:0.92";;
            gitkraken)           flags="piecewise 0.31:0.08,0.6:0.72,1.0:0.92";;
            xonotic)             flags="piecewise 0.31:0.08,0.46:0.41,0.7:0.92,1.0:0.92";;
            gnome-chess)         flags="piecewise 0.35:0.02,0.43:0.13,0.8:0.55,0.89:0.55,1.0:0.55";;
            kdenlive) flags="piecewise 0.31:0.1,0.42:0.27,0.45:0.31,0.51:0.4,0.7:0.69,1:0.88";;
            devilutionx) flags="piecewise 0.19:0.1,0.32:0.29,0.47:0.52,0.7:0.86,1:0.88";;
            dsda-doom) flags="piecewise 0.17:0.53,0.45:0.11,0.57:0.27,0.9:0.77,1:0.88";;
            otter-browser) flags="piecewise 0.53:0.11,1:0.8";;
            supertux) flags="piecewise 0.19:0.28,0.31:0.1,0.42:0.27,1:0.88";;
            easytag) flags="piecewise 0.25:0.88,0.59:0.71,0.78:0.43,1:0.1";;
            masterpdfeditor) flags="piecewise 0.37:0.1,1:0.88";;
            com.github.neithern.g4music) flags="piecewise 0.58:0.45,0.72:0.08,1:0.81";;
            kmymoney) flags="piecewise 0.71:0.09,0.89:0.45,0.94:0.55,1:0.67";;
            conky) flags="piecewise 0.32:0.1,0.41:0.23,0.76:0.76,1:0.88";;
            hwloc) flags="piecewise 0.42:0.1,0.72:0.55,0.82:0.7,1:0.88";;
            qmmp) flags="piecewise 0.31:0.88,0.8:0.24,0.89:0.11,1:0.26";;
            turbowarp) flags="piecewise 0.45:0.1,1:0.88";;
            dconf-editor) flags="piecewise 0.47:0.85,0.8:0.35,0.89:0.12,1.0:0.55";;
            org.prismlauncher.PrismLauncher) flags="piecewise 0.27:0.22,0.35:0.1,0.46:0.26,0.68:0.59,0.75:0.7,0.83:0.82,0.87:0.88,1:0.88";;
            partitionmanager) flags="piecewise 0.31:0.8,0.49:0.44,0.57:0.28,0.67:0.08,0.8:0.34,0.89:0.52";;
            vscodium) flags="piecewise 0.49:0.71,0.89:0.11,1:0.26";;
            jasp) flags="piecewise 0.61:0.1,1:0.68";;
            fish) flags="piecewise 0.31:0.1,0.41:0.25,0.63:0.58,0.89:0.88,1:0.88";;
            openmw-cs) flags="piecewise 0.46:0.33,0.62:0.11,1:0.68";;
            hwinfo) flags="piecewise 0.56:0.11,1:0.75";;
            worldofpadman) flags="piecewise 0.25:0.88,0.49:0.54,0.78:0.1,1:0.43";;
            mumble) flags="piecewise 0.33:0.41,0.54:0.1,1:0.79";;
            atom) flags="piecewise 0.54:0.1,1:0.79";;
            de.haeckerfelix.Shortwave) flags="piecewise 0.23:0.74,0.29:0.65,0.6:0.19,0.66:0.1,1:0.61";;
            com.frac_tion.teleport) flags="piecewise 0:0.88,0.25:0.88,0.31:0.88,0.44:0.74,0.87:0.11,1:0.3";;
            hotspot) flags="piecewise 0.36:0.67,0.57:0.36,0.74:0.1,1:0.49";;
            com.github.phase1geo.minder) flags="piecewise 0.25:0.88,0.28:0.88,0.49:0.71,0.61:0.53,0.89:0.11,1:0.26";;
            kalzium) flags="piecewise 0.25:0.39,0.45:0.11,0.71:0.5,1:0.88";;
            geogebra) flags="piecewise 0.24:0.39,0.43:0.1,1:0.88";;
            warmux) flags="piecewise 0.31:0.1,0.8:0.84,0.84:0.88,1:0.88";;
            audacious) flags="piecewise 0.31:0.1,1:0.88";;
            openmw) flags="piecewise 0.62:0.11,1:0.68";;
            resolve) flags="piecewise 0.27:0.1,0.44:0.36,0.66:0.69,0.94:0.88,1:0.88";;
            freeorion) flags="piecewise 0.21:0.31,0.33:0.09,0.46:0.35,1:0.92";;
            gdlauncher) flags="piecewise 0.31:0.1,1:0.88";;
            nitrogen) flags="piecewise 0.37:0.09,0.55:0.56,1:0.92";;
            xnview) flags="piecewise 0.48:0.29,0.61:0.1,1:0.69";;
            software-properties) flags="piecewise 0.41:0.08,0.53:0.32,1:0.92";;
            filelight) flags="piecewise 0.31:0.3,0.44:0.11,0.59:0.32,1:0.88";;
            plank) flags="piecewise 0:0.9,0.31:0.65,0.53:0.08,1.0:0.92";;
            nexuiz) flags="piecewise 0.31:0.1,0.72:0.72,1:0.88";;
            xnconvert) flags="piecewise 0.49:0.7,0.61:0.08,1.0:0.92";;
            btrfs-assistant) flags="piecewise 0.31:0.75,0.55:0.08,1.0:0.08";;
            tidal-hifi) flags="piecewise 0.25:0.11,1:0.88";;
            com.github.sdv43.whaler) flags="piecewise 0.26:0.45,0.35:0.3,0.5:0.15,1.0:0.2";;
            deltachat) flags="piecewise 0.35:0.11,1:0.88";;
            io.github.jeffshee.Hidamari) flags="piecewise 0.28:0.92,0.41:0.7,0.49:0.54,0.69:0.14,0.74:0.12,0.86:0.36,1:0.64";;
            converseen) flags="piecewise 0.31:0.1,0.6:0.54,0.72:0.72,1:0.88";;
            kdiamond) flags="piecewise 0.43:0.8,0.58:0.57,0.64:0.48,0.89:0.11,1:0.26";;
            stardew-valley) flags="piecewise 0.25:0.87,0.38:0.68,0.66:0.26,0.76:0.11,1:0.45";;
            org.olivevideoeditor.Olive) flags="piecewise 0.57:0.11,0.89:0.57,1:0.74";;
            bitwig-studio) flags="piecewise 0.47:0.11,1:0.88";;
            teamspeak3) flags="piecewise 0.14:0.28,0.26:0.1,1:0.88";;
            mpc-qt) flags="piecewise 0.31:0.1,0.83:0.88,1:0.88";;
            deadbeef) flags="piecewise 0.31:0.1,0.69:0.67,1:0.88";;
            polychromatic) flags="piecewise 0.25:0.11,0.78:0.88,1:0.88";;
            org.gnome.Tour) flags="piecewise 0.33:0.1,0.46:0.3,0.55:0.43,0.6:0.5,0.75:0.73,1:0.88";;
            unityhub) flags="piecewise 0.19:0.88,0.25:0.88,0.34:0.88,0.89:0.11,1:0.26";;
            org.fooyin.fooyin) flags="piecewise 0.31:0.1,1:0.88";;
            org.nickvision.tubeconverter) flags="piecewise 0.37:0.11,1:0.88";;
            jdownloader) flags="piecewise 0.27:0.1,0.52:0.48,0.69:0.73,0.82:0.88,1:0.88";;
            mixxx) flags="piecewise 0.17:0.31,0.27:0.16,0.31:0.1,0.57:0.49,1:0.88";;
            pragha) flags="piecewise 0.41:0.1,1:0.88";;
            kid3) flags="piecewise 0.49:0.65,0.86:0.1,1:0.31";;
            ckb-next) flags="piecewise 0.25:0.11,0.29:0.17,0.33:0.23,0.41:0.35,0.46:0.42,0.52:0.51,0.59:0.62,0.68:0.75,0.76:0.87,0.89:0.88,1:0.88";;
            java) flags="piecewise 0.42:0.1,1:0.88";;
            stoken-gui) flags="piecewise 0:0.54,0.29:0.11,0.57:0.51,0.78:0.83,0.99:0.88";;
            clamav) flags="piecewise 0.17:0.4,0.37:0.1,1:0.88";;
            skanlite) flags="piecewise 0.31:0.88,0.4:0.84,0.89:0.11,1:0.26";;
            onboard) flags="piecewise 0.25:0.88,0.46:0.75,0.77:0.29,0.89:0.11,1:0.26";;
            viber) flags="piecewise 0.31:0.22,0.39:0.1,1:0.88";;
            rkward) flags="piecewise 0.31:0.1,0.44:0.3,1:0.88";;
            cinnamon-virtual-keyboard) flags="piecewise 0.54:0.51,0.81:0.1,1:0.38";;
            umbrello) flags="piecewise 0.21:0.88,0.89:0.11,0.96:0.2,1:0.26";;
            okteta) flags="piecewise 0.31:0.1,0.4:0.24,1:0.88";;
            pinta) flags="piecewise 0:0.68,0.25:0.3,0.38:0.11,0.46:0.21,0.62:0.45,0.73:0.62,0.76:0.66,0.92:0.88,1:0.88";;
            pacseek) flags="piecewise 0.25:0.1,0.89:0.88,1:0.88";;
            denemo) flags="piecewise 0.54:0.1,0.7:0.34,1:0.79";;
            com.rafaelmardojai.Blanket) flags="piecewise 0.34:0.1,0.4:0.19,0.48:0.31,0.74:0.7,0.82:0.82,1:0.88";;
            com.github.maoschanz.drawing) flags="piecewise 0.23:0.88,0.29:0.88,0.32:0.88,0.45:0.77,0.89:0.11,1:0.26";;
            cisco-anyconnect) flags="piecewise 0.49:0.71,0.67:0.44,0.89:0.11,1:0.26";;
            de.haeckerfelix.Fragments) flags="piecewise 0.27:0.1,0.32:0.17,0.4:0.29,0.48:0.41,0.52:0.47,0.55:0.52,0.62:0.62,0.66:0.68,0.74:0.8,1:0.88";;
            freeoffice-presentations) flags="piecewise 0.56:0.1,1:0.76";;
            menulibre) flags="piecewise 0.49:0.71,0.54:0.63,0.89:0.11,1:0.26";;
            kmenuedit) flags="piecewise 0.54:0.63,0.61:0.53,0.89:0.11,1:0.26";;
            4kyoutubetomp3) flags="piecewise 0.55:0.1,1:0.77";;
            tor) flags="piecewise 0.23:0.1,1:0.88";;
            jockey) flags="piecewise 0:0.92,0.31:0.49,0.51:0.09,0.72:0.49,0.78:0.61,1:0.92";;
            tokodon) flags="piecewise 0.31:0.64,0.67:0.1,0.89:0.43,1:0.6";;
            redeclipse) flags="piecewise 0.31:0.1,0.4:0.24,1:0.88";;
            hardinfo2) flags="piecewise 0.15:0.55,0.4:0.17,0.45:0.1,0.55:0.25,0.64:0.39,0.89:0.76,1:0.88";;
            mailspring) flags="piecewise 0.72:0.08,1:0.64";;
            pulseeffects) flags="piecewise 0.56:0.11,0.86:0.54,1:0.75";;
            warpinator) flags="piecewise 0.3:0.1,1:0.88";;
            copyq) flags="piecewise 0.71:0.1,0.85:0.31,0.89:0.37,1:0.54";;
            librecad) flags="piecewise 0.31:0.88,0.68:0.58,1:0.1";;
            betterbird) flags="piecewise 0.48:0.56,0.79:0.11,1:0.42";;
            compton) flags="piecewise 0.67:0.11,1:0.6";;
            dust3d) flags="piecewise 0.31:0.1,1:0.88";;
            chrome-agimnkijcaahngcdmfeangaknmldooml-Default) flags="piecewise 0.32:0.08,1:0.9";;
            kpat) flags="piecewise 0.42:0.9,0.89:0.09,1:0.28";;
            xyz.z3ntu.razergenie) flags="piecewise 0.31:0.08,0.78:0.9,1:0.9";;
            io.github.thetumultuousunicornofdarkness.cpu-x) flags="piecewise 0.4:0.09,0.63:0.53,0.7:0.66,0.83:0.9,0.96:0.9,1:0.9";;
            org.musicbrainz.Picard) flags="piecewise 0.27:0.09,0.51:0.54,0.58:0.68,1:0.9";;
            endeavouros) flags="piecewise 0.34:0.09,0.53:0.45,0.6:0.58,1:0.9";;
            org.gnome.Mahjongg) flags="piecewise 0.56:0.7,0.88:0.09,0.94:0.19,1:0.3";;
            com.vysp3r.ProtonPlus) flags="piecewise 0.28:0.9,0.32:0.9,0.89:0.09,1:0.28";;
            claws-mail) flags="piecewise 0.52:0.58,0.64:0.35,0.75:0.14,0.8:0.11,0.92:0.34,1:0.49";;
            com.github.flxzt.rnote) flags="piecewise 0.19:0.9,0.25:0.9,0.45:0.9,0.8:0.26,0.89:0.09,1:0.28";;
            org.gnome.SoundJuicer) flags="piecewise 0.52:0.79,0.67:0.51,0.89:0.09,1:0.28";;
            org.xfce.mousepad) flags="piecewise 0.31:0.9,0.54:0.75,0.65:0.54,0.71:0.43,0.78:0.3,0.89:0.09,1:0.28";;
            psensor) flags="piecewise 0.5:0.65,0.56:0.49,0.72:0.09,1:0.81";;
            org.octave.Octave) flags="piecewise 0.41:0.9,0.64:0.56,0.89:0.09,1:0.28";;
            qtoctave) flags="piecewise 0.41:0.9,0.64:0.56,0.89:0.09,1:0.28";;
            drawio) flags="piecewise 0.25:0.72,0.59:0.09,1:0.87";;
            app.drey.Dialect) flags="piecewise 0.39:0.6,0.66:0.09,0.89:0.51,1:0.72";;
            org.xfce.webbrowser) flags="piecewise 0.35:0.08,0.57:0.5,1:0.9";;
            org.buddiesofbudgie.Settings) flags="piecewise 0.65:0.55,0.8:0.26,0.89:0.09,1:0.28";;
            googleearth) flags="piecewise 0.36:0.33,0.5:0.09,0.73:0.53,0.87:0.79,0.96:0.9,1:0.9";;
            com.tracktion.Waveform) flags="piecewise 0.26:0.09,0.41:0.37,0.85:0.9,1:0.9";;
            NotepadNext) flags="piecewise 0.62:0.6,0.7:0.45,0.89:0.09,0.98:0.24";;
            mediainfo) flags="piecewise 0.28:0.9,0.33:0.9,0.38:0.9,0.44:0.9,0.89:0.09,1:0.28";;
            ubuntu-cleaner) flags="piecewise 0.32:0.9,0.82:0.09,1:0.42";;
            bleachbit) flags="piecewise 0.32:0.9,0.82:0.09,1:0.42";;
            org.kde.kclock) flags="piecewise 0:0.9,0.31:0.9,0.43:0.9,0.64:0.76,1:0.08";;
            org.scummvm.ScummVM) flags="piecewise 0.31:0.09,0.68:0.79,1:0.9";;
            org.xfce.about) flags="piecewise 0.34:0.08,0.98:0.9";;
            xreader) flags="piecewise 0.34:0.9,0.52:0.79,0.89:0.09,1:0.28";;
            io.podman_desktop.PodmanDesktop) flags="piecewise 0.25:0.09,0.33:0.25,0.42:0.42,0.57:0.7,0.77:0.9,1:0.9";;
            alacarte) flags="piecewise 0.54:0.75,0.61:0.62,0.89:0.09,1:0.28";;
            com.belmoussaoui.Authenticator) flags="piecewise 0.31:0.68,0.49:0.34,0.63:0.08,0.89:0.58,1:0.79";;
            net.redeclipse.RedEclipse) flags="piecewise 0.31:0.08,0.4:0.25,1:0.9";;
            me.timschneeberger.jdsp4linux) flags="piecewise 0:0.9,0.36:0.9,0.55:0.9,1:0.08";;
            org.xfce.xfdesktop) flags="piecewise 0.21:0.58,0.47:0.08,1:0.9";;
            org.xfce.xfwm4) flags="piecewise 0.41:0.9,0.52:0.79,0.63:0.58,0.89:0.09,1:0.28";;
            soundconverter) flags="piecewise 0.44:0.62,0.73:0.09,1:0.6";;
            nm-device-wireless) flags="piecewise 0.31:0.92,0.47:0.55,0.89:0.08,1.0:0.3";;
            org.librecad.librecad) flags="piecewise 0.31:0.9,0.68:0.69,1:0.08";;
            net.supertuxkart.SuperTuxKart) flags="piecewise 0.19:0.3,0.31:0.08,0.4:0.25,1:0.9";;
            ktnef) flags="piecewise 0.52:0.77,0.64:0.45,0.75:0.17,0.8:0.12,0.92:0.43,1:0.64";;
            protonvpn-logo) flags="piecewise 0.45:0.09,0.54:0.26,0.81:0.77,1:0.9";;
            webapp-manager) flags="piecewise 0.36:0.08,0.42:0.19,0.57:0.48,0.74:0.8,1:0.9";;
            SysMonTask) flags="piecewise 0:0.9,0.48:0.09,0.64:0.38,1:0.9";;
            org.libretro.RetroArch) flags="piecewise 0.25:0.09,1:0.9";;
            org.xfce.parole) flags="piecewise 0.25:0.09,0.39:0.35,0.49:0.54,0.89:0.9,1:0.9";;
            studio-3t) flags="piecewise 0.59:0.08,1:0.86";;
            qpdfview) flags="piecewise 0.53:0.77,0.89:0.09,1:0.28";;
            smplayer) flags="piecewise 0.31:0.9,0.89:0.09,1:0.28";;
            org.gnome.World.PikaBackup) flags="piecewise 0:0.9,0.44:0.08,0.64:0.46,0.85:0.86,0.89:0.9,1:0.9";;
            org.inkscape.Inkscape) flags="piecewise 0.31:0.08,1:0.9";;
            org.gaphor.Gaphor) flags="piecewise 0.39:0.6,0.52:0.35,0.6:0.2,0.66:0.09,0.84:0.41,0.89:0.51,1:0.72";;
            org.linux_hardware.hw-probe) flags="piecewise 0.26:0.9,0.59:0.66,0.76:0.33,0.89:0.09,1:0.28";;
            androidstudio) flags="piecewise 0.16:0.72,0.23:0.58,0.5:0.09,0.71:0.49,1:0.9";;
            distributor-logo-endeavouros) flags="piecewise 0.34:0.09,0.53:0.45,0.6:0.58,1:0.9";;
            endeavouros-icon) flags="piecewise 0.34:0.09,0.53:0.45,0.6:0.58,1:0.9";;
            featherpad) flags="piecewise 0.26:0.9,0.44:0.9,0.66:0.53,0.89:0.09,1:0.28";;
            qv4l2) flags="piecewise 0.24:0.9,0.55:0.5,0.69:0.23,0.77:0.08,1:0.52";;
            upscayl) flags="piecewise 0.24:0.85,0.31:0.55,0.52:0.15,0.71:0.45,0.77:0.08,1.0:0.3";;
            lollypop) flags="piecewise 0.46:0.9,1:0.08";;
            com.github.Bleuzen.FFaudioConverter) flags="piecewise 0:0.48,0.21:0.08,0.46:0.56,1:0.9";;
            mpd) flags="piecewise 0.25:0.42,0.31:0.38,0.36:0.3,0.57:0.12,1.0:0.6";;
            kde) flags="piecewise 0.54:0.09,1:0.9";;
            nvidia-settings) flags="piecewise 0.25:0.09,0.61:0.77,1:0.9";;
            kdiff3) flags="piecewise 0.3:0.9,0.89:0.09,1:0.28";;
            losslesscut) flags="piecewise 0.16:0.9,0.64:0.08,0.75:0.29,1:0.76";;
            org.kde.neochat) flags="piecewise 0.4:0.72,0.74:0.08,1:0.58";;
            pdfstudio) flags="piecewise 0.27:0.08,0.46:0.44,1:0.9";;
            org.keepassxc.KeePassXC) flags="piecewise 0.56:0.09,1:0.9";;
            rustrover) flags="piecewise 0:0.55,0.25:0.09,0.45:0.47,0.67:0.89,0.78:0.9,1:0.9";;
            mega) flags="piecewise 0.29:0.09,1:0.9";;
            org.xonotic.Xonotic) flags="piecewise 0.31:0.09,0.46:0.48,0.7:0.92,1:0.92";;
            stacer) flags="piecewise 0.18:0.36,0.33:0.09,0.77:0.9,0.95:0.9,1:0.9";;
            io.mgba.mGBA) flags="piecewise 0.2:0.9,0.31:0.9,0.46:0.9,0.61:0.62,0.89:0.09,1:0.28";;
            com.rtosta.zapzap) flags="piecewise 0.54:0.08,0.89:0.74,1:0.9";;
            org.xfce.notification) flags="piecewise 0.31:0.08,0.61:0.65,1:0.9";;
            org.gnome.Photos) flags="piecewise 0.23:0.37,0.38:0.09,0.48:0.26,0.63:0.55,0.66:0.6,0.81:0.89,1:0.9";;
            vmware-player) flags="piecewise 0.46:0.08,0.88:0.87,1:0.9";;
            freedownloadmanager) flags="piecewise 0.27:0.77,0.63:0.09,1:0.78";;
            easyeffects) flags="piecewise 0.56:0.09,0.86:0.64,1:0.9";;
            org.gnome.Sysprof) flags="piecewise 0:0.85,0.3:0.7,0.4:0.55,0.45:0.85,0.67:0.4,1.0:0.12";;
            alienarena) flags="piecewise 0.22:0.77,0.45:0.33,0.58:0.09,1:0.87";;
            grub-customizer) flags="piecewise 0.6:0.08,0.9:0.65,1:0.84";;
            obconf-qt) flags="piecewise 0.45:0.9,0.51:0.81,0.89:0.09,1:0.28";;
            systemsettings) flags="piecewise 0.4:0.08,0.89:0.9,1:0.9";;
            bluemail) flags="piecewise 0.29:0.26,0.33:0.18,0.38:0.09,0.45:0.21,1:0.9";;
            com.github.finefindus.eyedropper) flags="piecewise 0.25:0.55,0.5:0.09,0.89:0.83,1:0.9";;
            xorg) flags="piecewise 0:0.66,0.31:0.09,1:0.9";;
            firewall-config) flags="piecewise 0.31:0.41,0.48:0.08,1:0.9";;
            kcolorchooser) flags="piecewise 0.48:0.4,0.65:0.08,0.76:0.29,0.89:0.54,1:0.75";;
            lightdm-settings) flags="piecewise 0.31:0.08,0.46:0.37,0.59:0.61,1:0.9";;
            openrgb) flags="piecewise 0.31:0.08,0.39:0.23,0.5:0.44,0.62:0.67,0.7:0.82,0.76:0.9,0.84:0.9,1:0.9";;
            gmic_qt) flags="piecewise 0.21:0.53,0.45:0.08,1:0.9";;
            codelite) flags="piecewise 0.48:0.76,0.69:0.36,0.84:0.09,1:0.39";;
            vmware-netcfg) flags="piecewise 0.25:0.48,0.46:0.08,0.59:0.32,0.88:0.87,1:0.9";;
            org.openshot.OpenShot) flags="piecewise 0.24:0.35,0.38:0.09,0.89:0.9,1:0.9";;
            yad) flags="piecewise 0.53:0.77,0.89:0.09,1:0.28";;
            plasmadiscover) flags="piecewise 0.59:0.08,1:0.86";;
            osmo) flags="piecewise 0.43:0.9,0.89:0.09,1:0.28";;
            com.github.unrud.VideoDownloader) flags="piecewise 0.47:0.08,1:0.9";;
            onlyoffice-desktopeditors) flags="piecewise 0.52:0.12,0.55:0.1,0.76:0.5,1:0.9";;
            kteatime) flags="piecewise 0.58:0.08,0.74:0.39,1:0.88";;
            knights) flags="piecewise 0.89:0.09,1:0.28";;
            octopi) flags="piecewise 0.29:0.75,0.64:0.09,0.94:0.64,1:0.75";;
            org.gnome.gitlab.somas.Apostrophe) flags="piecewise 0.23:0.9,0.36:0.9,0.46:0.9,0.54:0.75,0.68:0.49,0.89:0.09,1:0.28";;
            fr.free.Homebank) flags="piecewise 0.25:0.9,0.64:0.76,1:0.08";;
            kfontview) flags="piecewise 0.31:0.74,0.65:0.09,1:0.74";;
            bluefish) flags="piecewise 0.46:0.08,1:0.9";;
            org.coolercontrol.CoolerControl) flags="piecewise 0.32:0.08,0.46:0.35,0.51:0.44,1:0.9";;
            fs-uae) flags="piecewise 0:0.51,0.23:0.09,0.58:0.75,0.79:0.9,1:0.9";;
            org.virt_manager.virt-manager) flags="piecewise 0.27:0.9,0.31:0.9,0.57:0.7,0.89:0.09,1:0.28";;
            virt-manager) flags="piecewise 0.27:0.9,0.31:0.9,0.57:0.7,0.89:0.09,1:0.28";;
            7z) flags="piecewise 0.29:0.63,0.56:0.11,1:0.88";;
            freeoffice-planmaker) flags="piecewise 0.52:0.08,1:0.9";;
            enve) flags="piecewise 0.64:0.09,1:0.75";;
            dupeguru) flags="piecewise 0.23:0.9,0.44:0.9,0.89:0.09,1:0.28";;
            org.xfce.workspaces) flags="piecewise 0.25:0.9,0.92:0.08,1:0.23";;
            org.xfce.screenshooter) flags="piecewise 0.46:0.08,1:0.9";;
            screengrab) flags="piecewise 0.46:0.08,1:0.9";;
            ksnapshot) flags="piecewise 0.46:0.08,1:0.9";;
            calibre-gui) flags="piecewise 0.46:0.09,0.85:0.83,1:0.9";;
            spectacle) flags="piecewise 0.46:0.08,1:0.9";;
            org.gnome.seahorse.Application) flags="piecewise 0.25:0.73,0.59:0.08,0.89:0.65,1:0.86";;
            xournal) flags="piecewise 0.23:0.9,0.46:0.9,0.55:0.74,0.77:0.32,0.81:0.24,0.89:0.09,1:0.28";;
            lightworks) flags="piecewise 0.25:0.38,0.31:0.27,0.41:0.08,0.52:0.29,0.98:0.9";;
            org.freedesktop.Bustle) flags="piecewise 0.36:0.81,0.55:0.45,0.59:0.37,0.74:0.09,0.87:0.32,1:0.57";;
            nicotine-plus) flags="piecewise 0.7:0.08,1:0.65";;
            qtdesigner) flags="piecewise 0.55:0.38,0.7:0.09,1:0.64";;
            pix) flags="piecewise 0.34:0.52,0.56:0.1,0.99:0.87";;
            qtdbusviewer) flags="piecewise 0.55:0.09,0.7:0.37,1:0.9";;
            4kvideodownloader) flags="piecewise 0.64:0.08,1:0.76";;
            pasystray) flags="piecewise 0.31:0.18,0.37:0.09,0.75:0.81,1:0.9";;
            ferdium) flags="piecewise 0.4:0.09,1:0.9";;
            step) flags="piecewise 0.25:0.7,0.31:0.58,0.58:0.09,0.89:0.68,1:0.89";;
            org.xfce.settings.accessibility) flags="piecewise 0.33:0.09,1:0.9";;
            org.xfce.mailreader) flags="piecewise 0.52:0.58,0.64:0.35,0.75:0.14,0.8:0.11,0.92:0.34,1:0.49";;
            gzdoom) flags="piecewise 0:0.74,0.34:0.09,0.62:0.6,1:0.9";;
            rider) flags="piecewise 0:0.55,0.25:0.09,0.3:0.18,0.39:0.36,0.62:0.79,1:0.9";;
            krfb) flags="piecewise 0:0.9,0.56:0.09,1:0.9";;
            stock_xfburn) flags="piecewise 0.47:0.89,0.52:0.79,0.89:0.09,1:0.28";;
            brasero) flags="piecewise 0.47:0.89,0.52:0.79,0.89:0.09,1:0.28";;
            k3b) flags="piecewise 0.47:0.89,0.52:0.79,0.89:0.09,1:0.28";;
            asunder) flags="piecewise 0.31:0.79,0.69:0.09,0.98:0.64";;
            gvim) flags="piecewise 0.45:0.9,0.89:0.09,1:0.28";;
            toolbox) flags="piecewise 0.36:0.09,0.5:0.35,0.81:0.9,1:0.9";;
            gnucash-icon) flags="piecewise 0.56:0.53,0.8:0.09,1:0.47";;
            stella) flags="piecewise 0.69:0.09,1:0.66";;
            qtassistant) flags="piecewise 0.55:0.37,0.7:0.09,1:0.64";;
            kphotoalbum) flags="piecewise 0.18:0.32,0.31:0.09,0.55:0.54,0.85:0.9,1:0.9";;
            showfoto) flags="piecewise 0.18:0.32,0.31:0.09,0.55:0.54,0.85:0.9,1:0.9";;
            com.notesnook.Notesnook) flags="piecewise 0.27:0.09,0.93:0.9,1:0.9";;
            cozy) flags="piecewise 0.5:0.09,0.98:0.9";;
            sublime-merge) flags="piecewise 0.31:0.08,0.62:0.67,0.81:0.9,1:0.9";;
            Notesnook) flags="piecewise 0.27:0.09,0.93:0.9,1:0.9";;
            remmina) flags="piecewise 0.49:0.9,0.54:0.9,1:0.08";;
            htop) flags="piecewise 0.31:0.08,0.47:0.39,0.64:0.71,0.68:0.78,0.83:0.9,1:0.9";;
            korganizer) flags="piecewise 0.46:0.9,0.55:0.73,0.89:0.09,1:0.28";;
            kmix) flags="piecewise 0.31:0.18,0.37:0.09,0.75:0.81,1:0.9";;
            kamoso) flags="piecewise 0.31:0.54,0.55:0.09,0.85:0.64,1:0.9";;
            cura-icon) flags="piecewise 0.55:0.08,1:0.9";;
            a7800) flags="piecewise 0.28:0.79,0.39:0.58,0.65:0.08,1:0.74";;
            idea) flags="piecewise 0.25:0.48,0.45:0.1,0.62:0.38,1:0.9";;
            org.kde.kwalletmanager5) flags="piecewise 0.31:0.9,0.49:0.85,0.55:0.74,0.89:0.09,1:0.28";;
            1password) flags="piecewise 0.25:0.9,0.39:0.9,0.89:0.09,1:0.28";;
            stellarium) flags="piecewise 0.52:0.6,0.62:0.41,0.71:0.24,0.8:0.09,1:0.47";;
            thingy) flags="piecewise 0.35:0.08,1:0.9";;
            session-properties) flags="piecewise 0.6:0.08,1:0.84";;
            org.xfce.session) flags="piecewise 0.4:0.9,0.57:0.7,0.85:0.16,0.89:0.09,1:0.28";;
            xscreensaver) flags="piecewise 0.34:0.08,1:0.9";;
            org.xfce.ScreenSaver) flags="piecewise 0.34:0.08,1:0.9";;
            org.xfce.PanelProfiles) flags="piecewise 0.3:0.28,0.4:0.09,1:0.9";;
            gnome-pie) flags="piecewise 0.57:0.54,0.66:0.37,0.81:0.08,1:0.44";;
            pycharmedu) flags="piecewise 0.25:0.09,0.64:0.83,0.67:0.89,0.78:0.9,1:0.9";;
            feh) flags="piecewise 0.31:0.08,0.4:0.85,1.0:0.92";;
            org.xfce.panel) flags="piecewise 0.21:0.58,0.47:0.08,1:0.9";;
            qtlinguist) flags="piecewise 0.55:0.38,0.7:0.09,1:0.64";;
            gnome-online-accounts-gtk) flags="piecewise 0.71:0.08,1:0.63";;
            lximage-qt) flags="piecewise 0.38:0.49,0.46:0.34,0.6:0.08,0.85:0.56,1:0.84";;
            kvantum) flags="piecewise 0.25:0.63,0.31:0.51,0.35:0.44,0.39:0.36,0.54:0.08,0.71:0.41,1:0.9";;
            cider) flags="piecewise 0.13:0.75,0.23:0.08,1.0:0.92";;
            org.freac.freac) flags="piecewise 0.36:0.57,0.62:0.09,1:0.81";;
            tutanota-desktop) flags="piecewise 0.11:0.09,1:0.9";;
            org.gnome.FileRoller) flags="piecewise 0.29:0.63,0.56:0.11,1:0.88";;
            sublime_text) flags="piecewise 0.31:0.08,0.71:0.84,1:0.9";;
            libreoffice-chart) flags="piecewise 0.31:0.08,0.37:0.2,0.48:0.4,0.51:0.46,0.65:0.73,0.69:0.8,0.93:0.9,1:0.9";;
            engrampa) flags="piecewise 0.29:0.63,0.56:0.11,1:0.88";;
            org.gnome.Rhythmbox) flags="piecewise 0.25:0.9,0.75:0.35,0.89:0.09,1:0.28";;
            blueman) flags="piecewise 0.26:0.09,1:0.9";;
            org.xfce.settings.appearance) flags="piecewise 0.21:0.58,0.47:0.08,1:0.9";;
            grsync) flags="piecewise 0.4:0.09,0.74:0.73,1:0.9";;
            logseq) flags="piecewise 0.17:0.09,0.73:0.9,1:0.9";;
            org.gnome.Firmware) flags="piecewise 0.25:0.7,0.4:0.41,0.57:0.09,0.6:0.13,0.82:0.55,1:0.89";;
            vmware) flags="piecewise 0.46:0.08,0.88:0.87,1:0.9";;
            haruna) flags="piecewise 0.32:0.08,0.8:0.9,1:0.9";;
            org.flycast.Flycast) flags="piecewise 0.31:0.9,0.89:0.09,1:0.28";;
            mugshot) flags="piecewise 0.49:0.85,0.89:0.09,1:0.28";;
            printer) flags="piecewise 0.31:0.9,0.81:0.24,0.89:0.09,1:0.28";;
            qps) flags="piecewise 0:0.64,0.31:0.11,0.66:0.78,1:0.9";;
            ppsspp) flags="piecewise 0.56:0.09,1:0.9";;
            ibus-engine) flags="piecewise 0.51:0.09,1:0.9";;
            co.anysphere.cursor) flags="piecewise 0.25:0.09,0.33:0.24,0.43:0.43,0.51:0.58,0.82:0.9,1:0.9";;
            net.davidotek.pupgui2) flags="piecewise 0.57:0.7,0.61:0.62,0.89:0.09,1:0.28";;
            bashtop) flags="piecewise 0.17:0.9,0.21:0.08,0.27:0.55,0.31:0.75,1.0:0.92";;
            org.gnome.design.Emblem) flags="piecewise 0.23:0.9,0.36:0.9,0.39:0.9,0.56:0.72,0.69:0.47,0.89:0.09,1:0.28";;
            kwrite) flags="piecewise 0.4:0.9,0.89:0.09,1:0.28";;
            micro) flags="piecewise 0.29:0.09,1:0.9";;
            nuclear) flags="piecewise 0.41:0.3,0.53:0.09,1:0.9";;
            natron) flags="piecewise 0.31:0.08,1:0.9";;
            jetbrains-toolbox) flags="piecewise 0.25:0.47,0.45:0.09,0.62:0.39,1:0.9";;
            net.sf.VICE) flags="piecewise 0.17:0.9,0.36:0.9,0.89:0.09,1:0.28";;
            kalarm) flags="piecewise 0.31:0.9,0.43:0.9,1:0.08";;
            QMPlay2) flags="piecewise 0.31:0.08,0.67:0.77,1:0.9";;
            simplenote) flags="piecewise 0.37:0.9,0.89:0.09,1:0.28";;
            io.github.celluloid_player.Celluloid) flags="piecewise 0.38:0.08,1:0.9";;
            calf) flags="piecewise 0.31:0.08,0.54:0.52,0.89:0.9,1:0.9";;
            ru.linux_gaming.PortProton) flags="piecewise 0:0.9,0.59:0.09,0.82:0.51,1:0.85";;
            org.gnome.Showtime) flags="piecewise 0.4:0.49,0.49:0.32,0.62:0.09,0.74:0.32,1:0.81";;
            com.github.robertsanseries.ciano) flags="piecewise 0.52:0.08,0.88:0.76,1:0.9";;
            showtime) flags="piecewise 0.33:0.08,1:0.9";;
            hypnotix) flags="piecewise 0.57:0.9,1:0.08";;
            openarena) flags="piecewise 0.23:0.08,0.61:0.8,1:0.9";;
            kasts) flags="piecewise 0:0.77,0.37:0.09,0.5:0.34,0.54:0.42,0.6:0.53,0.66:0.64,0.74:0.8,0.84:0.9,0.91:0.9,1:0.9";;
            com.leinardi.gwe) flags="piecewise 0.25:0.9,0.71:0.08,1:0.63";;
            mullvad-browser) flags="piecewise 0.21:0.09,0.81:0.9,1:0.9";;
            com.dec05eba.gpu_screen_recorder) flags="piecewise 0.25:0.9,0.43:0.7,0.74:0.11,0.89:0.33,1:0.54";;
            org.srb2.SRB2) flags="piecewise 0:0.92,0.25:0.85,0.31:0.6,0.37:0.55,0.72:0.3,0.78:0.25,1.0:0.08";;
            distributor-logo-manjaro) flags="piecewise 0.5:0.09,1:0.9";;
            manjaro) flags="piecewise 0.5:0.09,1:0.9";;
            org.wireshark.Wireshark) flags="piecewise 0.2:0.71,0.53:0.09,1:0.9";;
            fm.reaper.Reaper) flags="piecewise 0.31:0.39,0.47:0.08,0.5:0.14,0.64:0.4,1:0.9";;
            org.kde.kget) flags="piecewise 0.56:0.09,1:0.9";;
            sweeper) flags="piecewise 0:0.67,0.31:0.08,1:0.9";;
            kazam) flags="piecewise 0.25:0.38,0.41:0.08,0.56:0.37,1:0.9";;
            kfind) flags="piecewise 0.47:0.08,1:0.9";;
            utilities-log-viewer) flags="piecewise 0:0.9,0.31:0.9,0.36:0.9,0.41:0.82,0.47:0.7,0.55:0.55,0.59:0.48,0.8:0.08,1:0.46";;
            cups) flags="piecewise 0.31:0.9,0.81:0.24,0.89:0.09,1:0.28";;
            net.xm1math.Texmaker) flags="piecewise 0.49:0.08,1:0.9";;
            org.xfce.appfinder) flags="piecewise 0.47:0.08,1:0.9";;
            org.xfce.catfish) flags="piecewise 0.2:0.9,0.25:0.86,0.28:0.81,0.34:0.69,0.46:0.46,0.66:0.08,0.87:0.48,1:0.72";;
            texmaker) flags="piecewise 0.49:0.08,1:0.9";;
            re.sonny.Commit) flags="piecewise 0.25:0.9,0.35:0.9,0.43:0.9,0.47:0.85,0.55:0.69,0.6:0.6,0.77:0.28,0.86:0.1,1:0.32";;
            bulky) flags="piecewise 0.36:0.08,1:0.9";;
            gtkwave) flags="piecewise 0:0.55,0.25:0.09,0.62:0.79,0.82:0.9,1:0.9";;
            SuperSlicer) flags="piecewise 0.21:0.9,0.49:0.85,0.89:0.09,1:0.28";;
            ktip) flags="piecewise 0.56:0.09,1:0.9";;
            com.github.bajoja.indicator-kdeconnect) flags="piecewise 0.2:0.16,0.25:0.09,0.3:0.19,0.89:0.9,1:0.9";;
            hatari) flags="piecewise 0.41:0.09,1:0.9";;
            net.scribus.Scribus) flags="piecewise 0.56:0.09,1:0.9";;
            freeoffice-textmaker) flags="piecewise 0.3:0.09,1:0.9";;
            com.poweriso.PowerISO) flags="piecewise 0.51:0.81,0.81:0.24,0.89:0.09,1:0.28";;
            io.github.OpenToonz) flags="piecewise 0.53:0.09,0.77:0.54,1:0.9";;
            scribus) flags="piecewise 0.56:0.09,1:0.9";;
            sticky) flags="piecewise 0.5:0.09,0.89:0.81,0.92:0.87,0.97:0.9,1:0.9";;
            gnote) flags="piecewise 0.36:0.9,0.71:0.63,1:0.08";;
            org.gnome.Decibels) flags="piecewise 0:0.9,0.48:0.87,0.89:0.09,1:0.28";;
            com.system76.Popsicle) flags="piecewise 0.57:0.59,0.73:0.08,0.8:0.31,1:0.92";;
            ventoy) flags="piecewise 0.35:0.08,1:0.9";;
            org.kde.isoimagewriter) flags="piecewise 0.31:0.08,0.66:0.74,0.72:0.86,1:0.9";;
            kup) flags="piecewise 0.31:0.9,0.89:0.09,1:0.28";;
            xiphos) flags="piecewise 0.21:0.09,1:0.9";;
            bottles_winetricks) flags="piecewise 0:0.92,0.26:0.25,0.67:0.6,1.0:0.08";;
            wavebox) flags="piecewise 0.56:0.09,1:0.9";;
            bottles_wine-winecfg) flags="piecewise 0:0.92,0.26:0.25,0.59:0.6,1.0:0.08";;
            winecfg) flags="piecewise 0:0.92,0.26:0.25,0.59:0.6,1.0:0.08";;
            org.winehq.Wine) flags="piecewise 0.26:0.08,1:0.9";;
            bottles_wine-uninstaller) flags="piecewise 0.26:0.08,0.35:0.25,1:0.9";;
            bottles_wine) flags="piecewise 0.26:0.08,1:0.9";;
            wine) flags="piecewise 0.26:0.08,1:0.9";;
            org.xfce.settings.display) flags="piecewise 0.2:0.08,0.35:0.36,0.56:0.76,1:0.9";;
            kontact) flags="piecewise 0.25:0.9,0.73:0.08,1:0.59";;
            kaddressbook) flags="piecewise 0.39:0.09,1:0.9";;
            gnome-tweak-tool) flags="piecewise 0.48:0.87,0.68:0.49,0.89:0.09,1:0.28";;
            utilities-tweak-tool) flags="piecewise 0.4:0.08,0.89:0.9,1:0.9";;
            unity-tweak-tool) flags="piecewise 0.34:0.08,0.56:0.5,1:0.9";;
            io.github.seadve.Mousai) flags="piecewise 0.44:0.13,0.48:0.11,0.55:0.24,0.67:0.47,1:0.9";;
            Alacritty) flags="piecewise 0.13:0.09,0.41:0.62,0.54:0.86,0.58:0.9,1:0.9";;
            com.makemkv.MakeMKV) flags="piecewise 0:0.92,0.52:0.92,0.68:0.64,0.89:0.09,1:0.35";;
            doublecmd) flags="piecewise 0.39:0.09,1:0.9";;
            prusa-slicer) flags="piecewise 0.21:0.9,0.51:0.81,0.89:0.09,1:0.28";;
            org.xfce.settings.mouse) flags="piecewise 0.31:0.12,0.89:0.9,1:0.9";;
            org.gnome.Podcasts) flags="piecewise 0.25:0.9,0.36:0.9,0.58:0.8,0.96:0.08,1:0.15";;
            org.shotcut.Shotcut) flags="piecewise 0.31:0.09,0.89:0.9,1:0.9";;
            info.cemu.Cemu) flags="piecewise 0.52:0.08,1:0.9";;
            jamovi) flags="piecewise 0:0.83,0.39:0.09,1:0.9";;
            org.xfce.volman) flags="piecewise 0.31:0.08,0.72:0.86,1:0.9";;
            cmake) flags="piecewise 0.37:0.32,0.49:0.09,1:0.9";;
            org.freedesktop.Piper) flags="piecewise 0:0.9,0.45:0.08,0.64:0.44,0.72:0.6,0.76:0.67,0.92:0.9,1:0.9";;
            dev.mufeed.Wordbook) flags="piecewise 0:0.9,0.28:0.49,0.49:0.1,0.87:0.79,1:0.9";;
            info.febvre.Komikku) flags="piecewise 0.32:0.9,0.45:0.9,0.64:0.56,0.74:0.37,0.82:0.22,0.89:0.09,0.98:0.24";;
            com.belmoussaoui.Decoder) flags="piecewise 0.23:0.09,0.31:0.24,0.84:0.9,0.89:0.9,1:0.9";;
            com.mitchellh.ghostty) flags="piecewise 0:0.9,0.45:0.9,1:0.08";;
            Zoom) flags="piecewise 0.54:0.08,1:0.9";;
            gitter) flags="piecewise 0.29:0.09,1:0.9";;
            org.gnome.design.Lorem) flags="piecewise 0.36:0.9,0.48:0.87,0.69:0.47,0.89:0.09,1:0.28";;
            net.shadps4.shadPS4) flags="piecewise 0:0.72,0.33:0.09,0.53:0.45,1:0.9";;
            ibus-keyboard) flags="piecewise 0.51:0.09,1:0.9";;
            multimedia-photo-viewer) flags="piecewise 0.38:0.49,0.46:0.34,0.6:0.08,0.85:0.56,1:0.84";;
            openbox) flags="piecewise 0.51:0.81,0.89:0.09,1:0.28";;
            org.xfce.powermanager) flags="piecewise 0.25:0.9,0.8:0.08,1:0.46";;
            org.gnome.gitlab.YaLTeR.VideoTrimmer) flags="piecewise 0.34:0.33,0.47:0.08,0.62:0.36,0.8:0.7,1:0.9";;
            com.lunarclient.LunarClient) flags="piecewise 0.25:0.09,1:0.9";;
            org.kde.audiotube) flags="piecewise 0.42:0.08,0.89:0.9,1:0.9";;
            accessories-dictionary) flags="piecewise 0.32:0.9,0.89:0.24,1:0.44";;
            org.fcitx.Fcitx5) flags="piecewise 0.31:0.08,0.89:0.9,1:0.9";;
            app.drey.Warp) flags="piecewise 0.2:0.85,0.22:0.12,0.23:0.6,0.25:0.3,1.0:0.9";;
            insync) flags="piecewise 0.66:0.08,1:0.72";;
            sh.ppy.osu) flags="piecewise 0.54:0.09,1:0.9";;
            accessories-character-map) flags="piecewise 0.25:0.9,0.31:0.9,0.89:0.09,1:0.28";;
            gnome-characters) flags="piecewise 0.25:0.9,0.39:0.9,0.52:0.79,0.74:0.37,0.89:0.09,1:0.28";;
            applets-screenshooter) flags="piecewise 0.46:0.08,1:0.9";;
            org.freedesktop.fwupd) flags="piecewise 0.31:0.08,0.43:0.31,0.56:0.56,1:0.9";;
            org.avidemux.Avidemux) flags="piecewise 0.31:0.08,0.73:0.88,1:0.9";;
            io.github.realmazharhussain.GdmSettings) flags="piecewise 0.36:0.09,0.4:0.15,0.6:0.53,0.75:0.81,1:0.9";;
            io.github.hmlendea.geforcenow-electron) flags="piecewise 0.62:0.09,1:0.81";;
            utilities-system-monitor) flags="piecewise 0:0.64,0.31:0.11,0.66:0.78,1:0.9";;
            io.missioncenter.MissionCenter) flags="piecewise 0:0.78,0.31:0.2,0.37:0.08,0.5:0.33,0.61:0.53,0.64:0.59,1:0.9";;
            org.xfce.taskmanager) flags="piecewise 0:0.64,0.31:0.11,0.66:0.78,1:0.9";;
            akregator) flags="piecewise 0.63:0.09,1:0.78";;
            org.ghidra_sre.Ghidra) flags="piecewise 0.31:0.5,0.4:0.08,0.58:0.8,0.66:0.92,1.0:0.92";;
            org.gnome.dspy) flags="piecewise 0.25:0.46,0.3:0.37,0.38:0.22,0.44:0.1,0.54:0.25,0.87:0.87,1:0.9";;
            org.gnome.World.Citations) flags="piecewise 0.41:0.9,0.49:0.85,0.89:0.09,0.98:0.24";;
            snap.telegram-desktop.) flags="piecewise 0.56:0.09,0.95:0.83,1:0.9";;
            org.kde.kcalc) flags="piecewise 0.35:0.6,0.4:0.5,0.55:0.22,0.62:0.08,0.65:0.13,1:0.8";;
            accessories-calculator) flags="piecewise 0.35:0.6,0.4:0.5,0.55:0.22,0.62:0.08,0.65:0.13,1:0.8";;
            gnome-calculator) flags="piecewise 0.31:0.9,0.52:0.79,0.55:0.73,0.89:0.09,1:0.28";;
            org.gnome.World.Secrets) flags="piecewise 0.25:0.45,0.44:0.09,0.56:0.3,0.89:0.9,1:0.9";;
            cantata) flags="piecewise 0.31:0.08,0.4:0.25,1:0.9";;
            muondiscover) flags="piecewise 0.63:0.92,0.89:0.05,1.0:0.08";;
            pop-shop) flags="piecewise 0.29:0.92,0.5:0.76,0.63:0.43,0.76:0.09,0.85:0.31,0.93:0.51,1:0.7";;
            dev.aunetx.deezer) flags="piecewise 0.25:0.09,0.45:0.61,1:0.92";;
            org.gnome.Solanum) flags="piecewise 0.29:0.3,0.4:0.09,0.49:0.24,0.59:0.43,1:0.9";;
            io.github.pwr_solaar.solaar) flags="piecewise 0.46:0.08,1:0.9";;
            ua.org.brezblock.q4wine) flags="piecewise 0.48:0.09,1:0.9";;
            quassel) flags="piecewise 0.43:0.08,1:0.9";;
            mini.xterm) flags="piecewise 0.31:0.08,0.43:0.31,0.62:0.67,0.71:0.84,1:0.9";;
            org.xfce.terminalemulator) flags="piecewise 0.31:0.08,0.64:0.71,0.71:0.84,1:0.9";;
            com.raggesilver.BlackBox) flags="piecewise 0.31:0.08,1:0.9";;
            tilda) flags="piecewise 0.31:0.08,0.64:0.71,0.71:0.84,1:0.9";;
            org.xfce.terminal-settings) flags="piecewise 0.31:0.08,0.48:0.4,0.64:0.71,1:0.9";;
            org.gnome.Polari) flags="piecewise 0.66:0.09,0.87:0.47,1:0.72";;
            gnome-contacts) flags="piecewise 0.5:0.08,0.61:0.29,0.75:0.56,1:0.9";;
            org.gnome.Contacts) flags="piecewise 0.5:0.08,0.61:0.29,0.75:0.56,1:0.9";;
            io.github.Soundux) flags="piecewise 0.58:0.09,1:0.88";;
            io.github.TransmissionRemoteGtk) flags="piecewise 0.29:0.32,0.39:0.13,0.53:0.29,0.62:0.47,0.75:0.71,0.89:0.9,1:0.9";;
            transmission-gtk) flags="piecewise 0.29:0.9,0.39:0.9,0.53:0.9,0.62:0.8,0.75:0.55,0.89:0.29,1:0.08";;
            transmission-qt) flags="piecewise 0.29:0.9,0.39:0.9,0.53:0.9,0.62:0.8,0.75:0.55,0.89:0.29,1:0.08";;
            transmission-remote-gtk) flags="piecewise 0.29:0.32,0.39:0.13,0.53:0.29,0.62:0.47,0.75:0.71,0.89:0.9,1:0.9";;
            org.kde.krdc) flags="piecewise 0.21:0.58,0.47:0.08,0.65:0.42,0.77:0.65,1:0.9";;
            ark) flags="piecewise 0.29:0.63,0.56:0.11,1:0.88";;
            file-roller) flags="piecewise 0.29:0.63,0.56:0.11,1:0.88";;
            archivemanager) flags="piecewise 0.29:0.63,0.56:0.11,1:0.88";;
            com.playonlinux.PlayOnLinux4) flags="piecewise 0.42:0.8,0.56:0.54,0.71:0.25,0.8:0.08,1:0.46";;
            user-admin) flags="piecewise 0.46:0.08,1:0.9";;
            config-users) flags="piecewise 0.46:0.09,1:0.9";;
            org.kde.kolourpaint) flags="piecewise 0.29:0.9,0.5:0.83,0.73:0.39,0.89:0.09,1:0.28";;
            shotwell) flags="piecewise 0.34:0.52,0.56:0.1,0.99:0.87";;
            multimedia-photo-manager) flags="piecewise 0.34:0.52,0.56:0.1,0.99:0.87";;
            net.blockbench.Blockbench) flags="piecewise 0.5:0.09,1:0.9";;
            klipper) flags="piecewise 0:0.9,0.83:0.45,0.89:0.1,1.0:0.3";;
            com.play0ad.zeroad) flags="piecewise 0.43:0.9,1:0.08";;
            office-calendar) flags="piecewise 0.43:0.9,0.89:0.09,1:0.28";;
            accessories-screenshot) flags="piecewise 0.46:0.08,1:0.9";;
            gnome-screenshot) flags="piecewise 0.46:0.08,1:0.9";;
            akonadi) flags="piecewise 0.45:0.08,0.65:0.46,0.86:0.86,1:0.9";;
            org.kde.drawy) flags="piecewise 0.52:0.08,1:0.9";;
            net.cozic.joplin_desktop) flags="piecewise 0.39:0.08,1:0.9";;
            com.snes9x.Snes9x) flags="piecewise 0.42:0.09,0.54:0.31,1:0.9";;
            sparkleshare) flags="piecewise 0.53:0.25,0.62:0.08,0.89:0.59,1:0.8";;
            pcmanfm-qt) flags="piecewise 0.55:0.09,0.77:0.49,0.81:0.56,0.93:0.79,1:0.9";;
            org.xfce.filemanager) flags="piecewise 0.55:0.09,0.77:0.49,0.81:0.56,0.93:0.79,1:0.9";;
            org.xfce.thunar) flags="piecewise 0.55:0.09,0.77:0.49,0.81:0.56,0.93:0.79,1:0.9";;
            plasma) flags="piecewise 0.31:0.6,0.34:0.54,0.47:0.29,0.58:0.09,1:0.87";;
            application-default-icon) flags="piecewise 0.34:0.08,1:0.9";;
            io.github.dvlv.boxbuddyrs) flags="piecewise 0.3:0.86,0.42:0.47,0.48:0.28,0.54:0.09,0.68:0.52,0.98:0.92";;
            org.cryptomator.Cryptomator) flags="piecewise 0.22:0.76,0.36:0.49,0.58:0.09,0.78:0.47,0.89:0.68,1:0.89";;
            org.mamedev.MAME) flags="piecewise 0.61:0.09,1:0.81";;
            io.gitlab.librewolf-community) flags="piecewise 0.58:0.09,1:0.87";;
            user-info) flags="piecewise 0.46:0.09,1:0.9";;
            fifteenpuzzle) flags="piecewise 0.45:0.9,0.74:0.37,0.89:0.09,0.95:0.18,1:0.28";;
            time-admin) flags="piecewise 0.25:0.65,0.37:0.42,0.4:0.36,0.55:0.08,0.77:0.5,0.92:0.79";;
            com.rafaelmardojai.WebfontKitGenerator) flags="piecewise 0.25:0.38,0.28:0.32,0.41:0.09,0.67:0.58,0.79:0.81,1:0.9";;
            im.riot.Riot) flags="piecewise 0.58:0.08,1:0.88";;
            help-faq) flags="piecewise 0.31:0.08,0.61:0.65,1:0.9";;
            password-manager) flags="piecewise 0.57:0.09,0.98:0.85";;
            com.valvesoftware.SteamLink) flags="piecewise 0.31:0.09,1:0.9";;
            com.rafaelmardojai.SharePreview) flags="piecewise 0.27:0.34,0.31:0.26,0.36:0.17,0.41:0.09,0.48:0.22,0.62:0.48,0.71:0.66,0.83:0.88,0.87:0.9,1:0.9";;
            com.moonlight_stream.Moonlight) flags="piecewise 0.36:0.09,1:0.9";;
            libreoffice-main) flags="piecewise 0.31:0.9,0.37:0.9,0.67:0.57,0.93:0.08,1:0.21";;
            com.github.ADBeveridge.Raider) flags="piecewise 0.23:0.33,0.36:0.09,0.7:0.72,0.89:0.9,0.98:0.9";;
            org.jeffvli.feishin) flags="piecewise 0.2:0.9,0.89:0.09,1:0.28";;
            org.mozilla.thunderbird_esr) flags="piecewise 0.3:0.44,0.39:0.26,0.49:0.09,0.84:0.75,0.89:0.85,1:0.9";;
            org.kde.gcompris) flags="piecewise 0.16:0.9,0.33:0.78,0.45:0.55,0.7:0.08,1:0.65";;
            chromium-browser) flags="piecewise 0.41:0.6,0.51:0.85,0.58:0.3,0.75:0.08,1.0:0.8";;
            cs-backgrounds) flags="piecewise 0.31:0.53,0.55:0.09,0.65:0.28,0.8:0.56,0.94:0.83,1:0.9";;
            io.github.jonmagon.kdiskmark) flags="piecewise 0.68:0.09,1:0.68";;
            tauonmb) flags="piecewise 0.31:0.44,0.5:0.08,0.69:0.44,1:0.9";;
            com.github.taiko2k.tauonmb) flags="piecewise 0.31:0.44,0.5:0.08,0.69:0.44,1:0.9";;
            workspace-switcher) flags="piecewise 0.25:0.9,0.92:0.08,1:0.23";;
            io.lmms.LMMS) flags="piecewise 0.61:0.09,1:0.82";;
            org.thonny.Thonny) flags="piecewise 0.31:0.08,1:0.9";;
            io.github.peazip.PeaZip) flags="piecewise 0.76:0.12,1.0:0.9";;
            org.gnome.Shotwell) flags="piecewise 0.34:0.52,0.56:0.1,0.99:0.87";;
            knotes) flags="piecewise 0.76:0.08,0.87:0.65,1.0:0.9";;
            org.gnome.World.Iotas) flags="piecewise 0.49:0.14,0.52:0.09,0.89:0.78,1:0.9";;
            plasmavault) flags="piecewise 0.25:0.19,0.31:0.08,0.76:0.9,0.86:0.9,1:0.9";;
            net.rpcs3.RPCS3) flags="piecewise 0:0.7,0.32:0.09,1:0.9";;
            io.github.arunsivaramanneo.GPUViewer) flags="piecewise 0.31:0.08,0.56:0.56,1:0.9";;
            deja-dup) flags="piecewise 0:0.88,0.27:0.36,0.31:0.29,0.42:0.08,0.56:0.35,0.7:0.61,0.74:0.69,0.85:0.9,0.93:0.9,1:0.9";;
            io.mrarm.mcpelauncher) flags="piecewise 0.2:0.9,0.24:0.89,0.28:0.81,0.33:0.72,0.48:0.43,0.55:0.3,0.67:0.09,1:0.72";;
            corectrl) flags="piecewise 0.31:0.08,0.5:0.44,0.56:0.56,0.69:0.8,1:0.9";;
            page.tesk.Refine) flags="piecewise 0.4:0.9,0.46:0.9,0.61:0.62,0.64:0.56,0.74:0.37,0.77:0.32,0.89:0.09,1:0.28";;
            yakuake) flags="piecewise 0.31:0.09,0.38:0.31,0.53:0.79,0.68:0.92,1:0.92";;
            setroubleshoot_icon) flags="piecewise 0.31:0.08,0.7:0.82,1:0.9";;
            web-browser) flags="piecewise 0.35:0.08,0.57:0.5,1:0.9";;
            internet-web-browser) flags="piecewise 0.35:0.08,0.57:0.5,1:0.9";;
            help-browser) flags="piecewise 0.38:0.08,1:0.9";;
            org.freedownloadmanager.Manager) flags="piecewise 0.27:0.77,0.63:0.09,1:0.78";;
            io.github.ungoogled_software.ungoogled_chromium) flags="piecewise 0.41:0.6,0.51:0.85,0.58:0.3,0.75:0.08,1.0:0.8";;
            kruler) flags="piecewise 0:0.9,0.79:0.1,1.0:0.2";;
            org.kde.yakuake) flags="piecewise 0.31:0.09,0.38:0.31,0.53:0.79,0.68:0.92,1:0.92";;
            net.retrodeck.retrodeck) flags="piecewise 0.25:0.1,0.43:0.67,1:0.92";;
            internet-mail) flags="piecewise 0.52:0.92,0.64:0.54,0.75:0.19,0.8:0.13,0.92:0.52,1:0.77";;
            dev.vlinkz.NixSoftwareCenter) flags="piecewise 0.44:0.9,0.67:0.51,0.89:0.09,1:0.28";;
            dev.geopjr.Collision) flags="piecewise 0.56:0.88,0.64:0.62,0.81:0.08,1:0.69";;
            net.epson.epsonscan2) flags="piecewise 0.3:0.09,0.71:0.87,1:0.9";;
            net.kuribo64.melonDS) flags="piecewise 0.25:0.59,0.3:0.5,0.49:0.14,0.52:0.08,0.91:0.82,1:0.9";;
            re.sonny.Junction) flags="piecewise 0:0.9,0.25:0.9,0.8:0.08,1:0.46";;
            multimedia-video-player) flags="piecewise 0.29:0.08,0.6:0.67,0.89:0.9,0.99:0.9";;
            text-editor) flags="piecewise 0.4:0.9,0.89:0.09,1:0.28";;
            accessories-text-editor) flags="piecewise 0.4:0.9,0.89:0.09,1:0.28";;
            multimedia-audio-player) flags="piecewise 0.46:0.08,0.64:0.43,1:0.9";;
            dropbox) flags="piecewise 0.44:0.44,0.63:0.08,1:0.78";;
            com.dropbox.Client) flags="piecewise 0.44:0.44,0.63:0.08,1:0.78";;
            org.qgis.qgis) flags="piecewise 0.53:0.25,0.62:0.09,0.87:0.56,1:0.81";;
            com.parsecgaming.parsec) flags="piecewise 0.36:0.08,0.58:0.5,1:0.9";;
            net.mullvad.MullvadBrowser) flags="piecewise 0.21:0.09,0.81:0.9,1:0.9";;
            fusion-icon) flags="piecewise 0.31:0.08,0.52:0.76,1:0.92";;
            kmail) flags="piecewise 0.52:0.92,0.64:0.54,0.75:0.19,0.8:0.13,0.92:0.52,1:0.77";;
            io.ente.auth) flags="piecewise 0:0.86,0.41:0.08,0.93:0.9,1:0.9";;
            io.github.seadve.Kooha) flags="piecewise 0.38:0.08,0.69:0.67,1:0.9";;
            org.gnome.PowerStats) flags="piecewise 0.25:0.65,0.61:0.85,0.8:0.08,1.0:0.08";;
            gnome-power-manager) flags="piecewise 0.25:0.9,0.8:0.08,1:0.46";;
            ktorrent) flags="piecewise 0.35:0.09,0.53:0.41,1:0.9";;
            gnome-software) flags="piecewise 0.63:0.92,0.89:0.05,1.0:0.08";;
            com.github.taiko2k.avvie) flags="piecewise 0.35:0.09,0.87:0.9,1:0.9";;
            TeamViewer) flags="piecewise 0.47:0.08,1:0.9";;
            rs.ruffle.Ruffle) flags="piecewise 0.32:0.12,0.41:0.45,0.71:0.75,1.0:0.08";;
            kgpg) flags="piecewise 0:0.92,0.73:0.18,0.82:0.45,0.85:0.28,1.0:0.12";;
            com.steamgriddb.SGDBoop) flags="piecewise 0.33:0.49,0.46:0.08,0.65:0.69,1:0.92";;
            io.github.antimicrox.antimicrox) flags="piecewise 0.52:0.7,0.71:0.1,1:0.92";;
            multimedia-volume-control) flags="piecewise 0.25:0.19,0.31:0.08,0.75:0.9,1:0.9";;
            net.agalwood.Motrix) flags="piecewise 0.31:0.5,0.53:0.08,0.63:0.27,0.86:0.71,0.91:0.8,1:0.9";;
            org.gnome.Aisleriot) flags="piecewise 0.42:0.65,0.89:0.08,1.0:0.12";;
            io.github.flattool.Warehouse) flags="piecewise 0.38:0.92,0.54:0.52,0.6:0.33,0.68:0.09,0.77:0.38,0.84:0.6,1:0.92";;
            net.nymtech.NymVPN) flags="piecewise 0.2:0.9,0.73:0.08,1:0.59";;
            com.mojang.Minecraft) flags="piecewise 0.25:0.62,0.35:0.43,0.42:0.29,0.5:0.14,0.54:0.09,0.61:0.23,0.73:0.45,1:0.9";;
            org.gnome.NetworkDisplays) flags="piecewise 0.44:0.09,0.65:0.47,0.89:0.9,1:0.9";;
            ru.yandex.Browser) flags="piecewise 0.36:0.9,0.89:0.09,1:0.28";;
            org.vinegarhq.Vinegar) flags="piecewise 0.36:0.52,0.59:0.08,0.83:0.54,1:0.86";;
            com.ktechpit.whatsie) flags="piecewise 0.57:0.08,0.89:0.68,1:0.89";;
            xyz.xclicker.xclicker) flags="piecewise 0.31:0.08,0.75:0.9,1:0.9";;
            edu.mit.Scratch) flags="piecewise 0:0.92,0.25:0.92,0.31:0.88,0.57:0.65,0.83:0.12,1.0:0.05";;
            tv.plex.PlexHTPC) flags="piecewise 0.25:0.09,0.38:0.33,0.74:0.9,1:0.9";;
            me.proton.Pass) flags="piecewise 0.38:0.08,0.61:0.51,1:0.9";;
            org.apache.netbeans) flags="piecewise 0.21:0.9,0.36:0.9,0.41:0.9,0.51:0.73,0.62:0.52,0.75:0.27,0.85:0.08,0.88:0.14,1:0.36";;
            org.polymc.PolyMC) flags="piecewise 0.27:0.67,0.35:0.52,0.52:0.2,0.55:0.14,0.61:0.13,0.65:0.21,1:0.87";;
            tv.kodi.Kodi) flags="piecewise 0.6:0.09,1:0.85";;
            re.sonny.Tangram) flags="piecewise 0.25:0.39,0.41:0.08,0.53:0.31,0.72:0.67,0.81:0.84,0.93:0.9,0.98:0.9";;
            krusader_user) flags="piecewise 0.21:0.72,0.41:0.08,0.75:0.92,1:0.92";;
            rnote) flags="piecewise 0.19:0.9,0.25:0.9,0.45:0.9,0.8:0.26,0.89:0.09,1:0.28";;
            preferences-desktop) flags="piecewise 0.48:0.87,0.89:0.09,1:0.28";;
            system-shutdown) flags="piecewise 0.41:0.09,1:0.9";;
            preferences-desktop-emoticons) flags="piecewise 0.25:0.9,0.8:0.08,1:0.46";;
            org.musescore.MuseScore) flags="piecewise 0.29:0.08,0.71:0.88,1:0.9";;
            Musescore) flags="piecewise 0.29:0.08,0.71:0.88,1:0.9";;
            org.perezdecastro.Revolt) flags="piecewise 0.31:0.09,0.56:0.56,0.72:0.87,1:0.9";;
            preferences-desktop-locale) flags="piecewise 0.34:0.38,0.43:0.21,0.5:0.09,0.89:0.83,1:0.9";;
            rest.insomnia.Insomnia) flags="piecewise 0.37:0.08,0.89:0.9,1:0.9";;
            org.kde.kleopatra) flags="piecewise 0.19:0.9,0.65:0.09,1:0.74";;
            org.zotero.Zotero) flags="piecewise 0.51:0.81,0.61:0.62,0.65:0.54,0.7:0.45,0.87:0.12,0.94:0.17,1:0.28";;
            evolution) flags="piecewise 0.25:0.9,0.35:0.9,0.41:0.9,0.52:0.9,0.58:0.88,0.72:0.61,0.87:0.33,1:0.08";;
            system-config-samba) flags="piecewise 0.62:0.08,1:0.8";;
            preferences-sound) flags="piecewise 0.25:0.19,0.31:0.08,0.75:0.9,1:0.9";;
            system-switch-user) flags="piecewise 0.33:0.08,1:0.9";;
            org.jdownloader.JDownloader) flags="piecewise 0.27:0.08,0.52:0.56,0.69:0.88,0.82:0.9,1:0.9";;
            org.xfce.ristretto) flags="piecewise 0.22:0.4,0.39:0.08,0.47:0.23,0.5:0.29,0.69:0.65,1:0.9";;
            system-reboot) flags="piecewise 0.64:0.08,1:0.76";;
            no.mifi.losslesscut) flags="piecewise 0.16:0.9,0.64:0.08,0.75:0.29,1:0.76";;
            system-software-update) flags="piecewise 0:0.55,0.25:0.09,0.66:0.87,0.76:0.9,1:0.9";;
            system-lock-screen) flags="piecewise 0.47:0.09,1:0.9";;
            info.smplayer.SMPlayer) flags="piecewise 0.31:0.9,0.89:0.09,1:0.28";;
            preferences-system-parental-controls) flags="piecewise 0.2:0.9,0.8:0.08,1:0.46";;
            preferences-desktop-default-applications) flags="piecewise 0.58:0.08,1:0.88";;
            baobab) flags="piecewise 0.43:0.9,0.51:0.87,0.55:0.79,0.67:0.56,0.93:0.09,1:0.22";;
            preferences-desktop-keyboard) flags="piecewise 0.31:0.08,0.89:0.9,1:0.9";;
            preferences-desktop-keyboard-shortcuts) flags="piecewise 0.31:0.08,0.61:0.65,0.89:0.9,1:0.9";;
            system-log-out) flags="piecewise 0.58:0.09,1:0.88";;
            system-suspend) flags="piecewise 0.59:0.08,1:0.86";;
            io.mpv.Mpv) flags="piecewise 0.2:0.27,0.3:0.08,1:0.9";;
            builder) flags="piecewise 0.31:0.9,0.71:0.18,0.76:0.09,1:0.53";;
            org.raspberrypi.rpi-imager) flags="piecewise 0.22:0.92,0.25:0.1,0.58:0.55,1.0:0.08";;
            mkvtoolnix-gui) flags="piecewise 0.28:0.9,0.33:0.9,0.38:0.9,0.89:0.09,1:0.28";;
            org.kde.ktouch) flags="piecewise 0.31:0.08,0.89:0.9,1:0.9";;
            kwin) flags="piecewise 0:0.9,0.24:0.9,0.37:0.9,0.47:0.9,0.6:0.83,0.66:0.71,0.8:0.45,0.89:0.28,0.94:0.18,1:0.09";;
            org.jellyfin.JellyfinDesktop) flags="piecewise 0.25:0.1,0.39:0.54,0.5:0.9,1:0.92";;
            org.kde.konsole) flags="piecewise 0.31:0.08,0.64:0.71,0.71:0.84,1:0.9";;
            org.kde.kwrite) flags="piecewise 0.4:0.9,0.89:0.09,1:0.28";;
            preferences-ubuntu-panel) flags="piecewise 0.29:0.09,1:0.9";;
            preferences-desktop-screensaver) flags="piecewise 0.34:0.08,1:0.9";;
            preferences-color) flags="piecewise 0.39:0.08,0.46:0.21,0.5:0.29,0.55:0.38,0.73:0.72,0.76:0.78,1:0.9";;
            cheese) flags="piecewise 0.25:0.43,0.43:0.08,0.63:0.46,0.89:0.9,0.98:0.9";;
            org.videolan.VLC) flags="piecewise 0.59:0.09,1:0.85";;
            eog) flags="piecewise 0.33:0.9,0.37:0.9,0.69:0.47,0.89:0.09,1:0.28";;
            org.telegram.desktop) flags="piecewise 0.56:0.09,0.95:0.83,1:0.9";;
            preferences-system-sharing) flags="piecewise 0:0.9,0.56:0.09,1:0.9";;
            org.eclipse.Java) flags="piecewise 0.27:0.08,0.4:0.33,0.63:0.77,1:0.9";;
            io.github.shiftey.Desktop) flags="piecewise 0.3:0.08,1:0.9";;
            system-software-install) flags="piecewise 0.41:0.9,0.55:0.74,0.62:0.6,0.89:0.09,1:0.28";;
            system-software-installer) flags="piecewise 0.41:0.9,0.55:0.74,0.62:0.6,0.89:0.09,1:0.28";;
            org.xfce.terminal) flags="piecewise 0.31:0.08,0.64:0.71,0.71:0.84,1:0.9";;
            preferences-system-privacy) flags="piecewise 0.34:0.41,0.51:0.09,1:0.9";;
            com.transmissionbt.Transmission) flags="piecewise 0.29:0.9,0.39:0.9,0.53:0.9,0.62:0.8,0.75:0.55,0.89:0.29,1:0.08";;
            preferences-desktop-remote-desktop) flags="piecewise 0.25:0.52,0.48:0.08,0.56:0.23,0.64:0.38,1:0.9";;
            rhythmbox) flags="piecewise 0.25:0.92,0.75:0.54,0.89:0.09,1.0:0.42";;
            system-users) flags="piecewise 0.46:0.09,1:0.9";;
            com.tencent.WeChat) flags="piecewise 0.41:0.92,0.55:0.92,0.67:0.5,0.89:0.08,1.0:0.05";;
            org.kde.falkon) flags="piecewise 0.25:0.9,0.46:0.9,0.72:0.61,1:0.08";;
            system-file-manager) flags="piecewise 0.55:0.09,0.77:0.49,0.81:0.56,0.93:0.79,1:0.9";;
            eu.betterbird.Betterbird) flags="piecewise 0.48:0.92,0.79:0.1,1:0.77";;
            net.waterfox.waterfox) flags="piecewise 0.46:0.65,0.53:0.52,0.76:0.08,1:0.53";;
            preferences-system-search) flags="piecewise 0.47:0.08,1:0.9";;
            preferences-desktop-wallpaper) flags="piecewise 0.31:0.53,0.55:0.09,0.65:0.28,0.8:0.56,0.94:0.83,1:0.9";;
            preferences-system-notifications) flags="piecewise 0.31:0.08,0.61:0.65,1:0.9";;
            preferences-desktop-display) flags="piecewise 0.2:0.08,0.35:0.36,0.56:0.76,1:0.9";;
            display) flags="piecewise 0.2:0.08,0.35:0.36,0.56:0.76,1:0.9";;
            system-help) flags="piecewise 0.42:0.08,0.89:0.9,1:0.9";;
            preferences-system-power) flags="piecewise 0.25:0.9,0.8:0.08,1:0.46";;
            org.tenacityaudio.Tenacity) flags="piecewise 0.31:0.09,1:0.9";;
            preferences-system-network) flags="piecewise 0:0.92,0.69:0.15,1.0:0.08";;
            preferences-system-time) flags="piecewise 0:0.9,0.31:0.9,0.43:0.9,0.64:0.76,1:0.08";;
            com.mastermindzh.tidal-hifi) flags="piecewise 0.25:0.09,1:0.9";;
            preferences-system-network-proxy) flags="piecewise 0.33:0.08,0.51:0.42,0.69:0.76,1:0.9";;
            kget) flags="piecewise 0.56:0.09,1:0.9";;
            com.sweethome3d.Sweethome3d) flags="piecewise 0.078:0.92,0.383:0.18,0.675:0.45,1.0:0.06";;
            preferences-system-windows) flags="piecewise 0.38:0.65,0.42:0.7,0.83:0.3,0.89:0.08,1.0:0.85";;
            steam_icon_1086940) flags="piecewise 0.95:0.08";;
            steam_icon_1096530) flags="piecewise 0.95:0.08";;
            steam_icon_1105670) flags="piecewise 0.95:0.08";;
            steam_icon_1145360-alt) flags="piecewise 0.95:0.08";;
            steam_icon_1145360) flags="piecewise 0.95:0.08";;
            steam_icon_1184370) flags="piecewise 0.95:0.08";;
            steam_icon_1262560) flags="piecewise 0.95:0.08";;
            steam_icon_1270580) flags="piecewise 0.95:0.08";;
            steam_icon_1313140) flags="piecewise 0.95:0.08";;
            steam_icon_1336490) flags="piecewise 0.95:0.08";;
            steam_icon_1575940) flags="piecewise 0.95:0.08";;
            steam_icon_1581770) flags="piecewise 0.95:0.08";;
            steam_icon_1590910) flags="piecewise 0.95:0.08";;
            steam_icon_1604030) flags="piecewise 0.95:0.08";;
            steam_icon_1669000) flags="piecewise 0.95:0.08";;
            steam_icon_1882240) flags="piecewise 0.95:0.08";;
            steam_icon_1882280) flags="piecewise 0.95:0.08";;
            steam_icon_1934680) flags="piecewise 0.95:0.08";;
            steam_icon_200510) flags="piecewise 0.95:0.08";;
            steam_icon_203160) flags="piecewise 0.31:0.08,1:0.9";;
            steam_icon_2071280) flags="piecewise 0.95:0.08";;
            steam_icon_2118810) flags="piecewise 0.95:0.08";;
            steam_icon_2186680) flags="piecewise 0.95:0.08";;
            steam_icon_2325290) flags="piecewise 0.95:0.08";;
            steam_icon_2344520) flags="piecewise 0.95:0.08";;
            steam_icon_2478970) flags="piecewise 0.95:0.08";;
            steam_icon_2525380) flags="piecewise 0.95:0.08";;
            steam_icon_2623190) flags="piecewise 0.95:0.08";;
            steam_icon_268500) flags="piecewise 0.95:0.08";;
            steam_icon_2694490) flags="piecewise 0.95:0.08";;
            steam_icon_2807150) flags="piecewise 0.95:0.08";;
            steam_icon_2816950) flags="piecewise 0:0.08,0.95:0.92";;
            steam_icon_281990) flags="piecewise 0.95:0.08";;
            steam_icon_2820820) flags="piecewise 0.95:0.08";;
            steam_icon_2842040) flags="piecewise 0:0.08,0.95:0.92";;
            steam_icon_3017860) flags="piecewise 0.95:0.08";;
            steam_icon_368260) flags="piecewise 0.95:0.08";;
            steam_icon_379720) flags="piecewise 0.95:0.08";;
            steam_icon_391220) flags="piecewise 0.95:0.08";;
            steam_icon_424370) flags="piecewise 0.95:0.08";;
            steam_icon_455910) flags="piecewise 0.95:0.08";;
            steam_icon_489830) flags="piecewise 0.95:0.08";;
            steam_icon_7000) flags="piecewise 0.95:0.08";;
            steam_icon_750130) flags="piecewise 0.95:0.08";;
            steam_icon_750920) flags="piecewise 0.95:0.08";;
            steam_icon_782330) flags="piecewise 0.95:0.08";;
            steam_icon_8000) flags="piecewise 0.95:0.08";;
            steam_icon_8140) flags="piecewise 0.95:0.08";;
            steam_icon_990080) flags="piecewise 0:0.08,0.95:0.92";;
            dev.fredol.open-tv) flags="piecewise 0.05:0.08,0.35:0.65,0.65:0.9,0.95:0.9";;
            com.jeffser.Alpaca) flags="piecewise 0.35:0.9,0.65:0.65,0.95:0.08";;
            org.kde.iconexplorer) flags="piecewise 0.3:0.9,0.5:0.75,0.72:0.45,0.95:0.2";;
            io.github.ilya_zlobintsev.LACT) flags="piecewise 0.05:0.65,0.35:0.08,0.65:0.65";;
            io.github.TheWisker.Cavasik) flags="piecewise 0.05:0.08,0.35:0.65,0.65:0.9,0.95:0.9";;
            io.github.nokse22.high-tide) flags="piecewise 0.05:0.9,0.35:0.65,0.65:0.08,0.95:0.65";;
            net.nokyan.Resources) flags="piecewise 0.05:0.65,0.35:0.08,0.65:0.65,0.95:0.9";;
            eu.fortysixandtwo.chessclock) flags="piecewise 0.05:0.9,0.35:0.9,0.65:0.65,0.95:0.08";;
            gg.minion.Minion) flags="piecewise 0.08:0.92,0.3:0.55,0.5:0.28,0.72:0.15,0.95:0.08";;
            org.pgadmin.pgadmin4) flags="piecewise 0.35:0.08,0.65:0.65,0.95:0.9";;
            org.kde.ktrip) flags="piecewise 0.05:0.9,0.35:0.65,0.65:0.08,0.95:0.65";;
            org.rncbc.qpwgraph) flags="piecewise 0.05:0.9,0.35:0.9,0.65:0.65,0.95:0.08";;
            org.kde.telly-skout) flags="piecewise 0.05:0.65,0.35:0.08,0.65:0.65";;
            dev.geopjr.Tuba) flags="piecewise 0.08:0.95,0.3:0.7,0.5:0.3,0.72:0.08,0.95:0.95";;
            xyz.safeworlds.hiit) flags="piecewise 0.35:0.65,0.65:0.08,0.95:0.65";;
            io.gitlab.theevilskeleton.Upscaler) flags="piecewise 0.16:0.45,0.33:0.95,0.55:0.9,0.58:0.2,0.7:0.35,0.78:0.55,0.9:0.12,0.98:0.08";;
            io.github.wivrn.wivrn) flags="piecewise 0.08:0.95,0.3:0.7,0.5:0.35,0.72:0.18,0.95:0.08";;
            io.github.diegoivan.pdf_metadata_editor) flags="piecewise 0.08:0.9,0.3:0.7,0.5:0.85,0.72:0.3,0.95:0.08";;
            io.github.totoshko88.RustConn) flags="piecewise 0.05:0.65,0.35:0.08";;
            io.github.nokse22.inspector) flags="piecewise 0.3:0.92,0.5:0.92,0.72:0.72,0.95:0.08";;
            me.iepure.devtoolbox) flags="piecewise 0.17:0.45,0.21:0.92,0.23:0.95,0.25:0.95,0.33:0.25,0.34:0.25,0.47:0.2,0.48:0.2,0.52:0.18,0.58:0.15,0.59:0.15,0.6:0.12,0.75:0.08,1:0.05";;
            org.mozilla.vpn) flags="piecewise 0.05:0.08,0.35:0.65,0.65:0.9,0.95:0.9";;
            io.github.shiiion.primehack) flags="piecewise 0.05:0.08,0.35:0.65,0.65:0.9,0.95:0.9";;
            io.github.mrvladus.List) flags="piecewise 0.35:0.9,0.65:0.65,0.95:0.08";;
            com.pokemmo.PokeMMO) flags="piecewise 0.08:0.95,0.3:0.55,0.5:0.35,0.72:0.05,0.95:0.05";;
            dev.edfloreshz.Tasks) flags="piecewise 0.35:0.9,0.65:0.65,0.95:0.08";;
            io.github.amit9838.mousam) flags="piecewise 0.31:0.4,0.34:0.38,0.4:0.35,0.59:0.3,0.61:0.3,0.76:0.85,0.79:0.25,0.81:0.85,0.83:0.08,0.87:0.85,0.93:0.08,0.95:0.85,1:0.08";;
            org.squidowl.halloy) flags="piecewise 0.08:0.95,0.3:0.9,0.5:0.65,0.72:0.4,0.95:0.1";;
            io.gitlab.news_flash.NewsFlash) flags="piecewise 0.65:0.65,0.95:0.08";;
            io.github.fizzyizzy05.binary) flags="piecewise 0.05:0.08,0.35:0.65,0.65:0.9";;
            dev.bragefuglseth.Fretboard) flags="piecewise 0.35:0.65,0.65:0.08,0.95:0.65";;
            org.siril.Siril) flags="piecewise 0.35:0.08,0.65:0.65,0.95:0.9";;
            page.kramo.Sly) flags="piecewise 0.3:0.46,0.5:0.08,0.72:0.5,0.95:0.9";;
            io.gitlab.adhami3310.Impression) flags="piecewise 0.35:0.9,0.65:0.65,0.95:0.08";;
            org.kde.audex) flags="piecewise 0.47:0.89,0.52:0.79,0.89:0.09,1:0.28";;
            io.github.wartybix.Constrict) flags="piecewise 0.05:0.65,0.35:0.08,0.65:0.65,0.95:0.9";;
            io.github.finefindus.Hieroglyphic) flags="piecewise 0.35:0.9,0.65:0.65,0.95:0.08";;
            org.gnome.Manuals) flags="piecewise 0.35:0.9,0.65:0.65,0.95:0.08";;
            io.gitlab.elescoute.spacelaunch) flags="piecewise 0.35:0.9,0.65:0.65,0.95:0.08";;
            io.github.wiiznokes.fan-control) flags="piecewise 0.05:0.08";;
            io.gitlab.liferooter.TextPieces) flags="piecewise 0.45:0.09,0.62:0.4,0.8:0.74,0.96:0.9,1:0.9";;
            org.vinegarhq.Sober) flags="piecewise 0.65:0.08,0.95:0.65";;
            dev.eden_emu.eden) flags="piecewise 0.35:0.65,0.65:0.08";;
            studio.planetpeanut.Bobby) flags="piecewise 0.65:0.65,0.95:0.08";;
            io.github.revisto.drum-machine) flags="piecewise 0.35:0.65,0.65:0.08,0.95:0.65";;
            org.waywallen.waywallen) flags="piecewise 0.05:0.08,0.35:0.65,0.65:0.9";;
            dev.goats.xivlauncher) flags="piecewise 0.35:0.08";;
            org.zdoom.UZDoom) flags="piecewise 0.35:0.08,0.65:0.65,0.95:0.9";;
            jp.nonbili.noutube) flags="piecewise 0.08:0.95,0.3:0.75,0.5:0.45,0.72:0.2,0.95:0.08";;
            io.github.giantpinkrobots.flatsweep) flags="piecewise 0.35:0.65,0.65:0.08,0.95:0.65";;
            com.bambulab.BambuStudio) flags="piecewise 0.65:0.08,0.95:0.65";;
            io.github.CyberTimon.RapidRAW) flags="piecewise 0.05:0.08,0.65:0.9,0.95:0.9";;
            io.gitlab.adhami3310.Converter) flags="piecewise 0.03:0.9,0.22:0.85,0.4:0.7,0.47:0.65,0.6:0.55,0.62:0.55,0.74:0.35,0.91:0.3,0.96:0.1,1:0.08";;
            io.github.fastrizwaan.WineZGUI) flags="piecewise 0.05:0.9,0.35:0.65,0.65:0.08,0.95:0.65";;
            com.modrinth.ModrinthApp) flags="piecewise 0.05:0.08,0.35:0.65,0.65:0.9";;
            com.pojtinger.felicitas.Sessions) flags="piecewise 0.05:0.9,0.35:0.9,0.65:0.65,0.95:0.08";;
            org.kde.plasmatube) flags="piecewise 0.05:0.65,0.35:0.08,0.65:0.65,0.95:0.9";;
            org.azahar_emu.Azahar) flags="piecewise 0.05:0.9,0.35:0.9,0.65:0.65,0.95:0.08";;
            com.ktechpit.ultimate-media-downloader) flags="piecewise 0.08:0.95,0.3:0.92,0.5:0.7,0.72:0.08,0.95:0.75";;
            com.usebruno.Bruno) flags="piecewise 0.05:0.9,0.35:0.65,0.65:0.08,0.95:0.65";;
            ca.vlacroix.Tally) flags="piecewise 0.05:0.9,0.35:0.9,0.65:0.65,0.95:0.08";;
            io.github.idevecore.Valuta) flags="piecewise 0.44:0.75,0.45:0.75,0.52:0.7,0.57:0.5,0.65:0.45,0.68:0.42,0.74:0.38,0.75:0.35,0.76:0.18,0.85:0.2,0.94:0.92,1:0.08";;
            org.fkoehler.KTailctl) flags="piecewise 0.35:0.08,0.65:0.65,0.95:0.9";;
            com.onepassword.OnePassword) flags="piecewise 0.08:0.9,0.3:0.9,0.5:0.9,0.72:0.52,0.95:0.08";;
            re.sonny.Workbench) flags="piecewise 0.3:0.46,0.5:0.08,0.72:0.5,0.95:0.9";;
            io.github.flattool.Ignition) flags="piecewise 0.08:0.85,0.3:0.92,0.5:0.55,0.72:0.12,0.95:0.35";;
            org.kde.kcharselect) flags="piecewise 0.05:0.08,0.95:0.9";;
            io.itch.itch) flags="piecewise 0.49:0.08,1:0.9";;
            io.github.tobagin.karere) flags="piecewise 0.35:0.9,0.65:0.65,0.95:0.08";;
            de.haeckerfelix.gradio) flags="piecewise 0.05:0.9,0.35:0.65,0.65:0.08,0.95:0.65";;
            se.sjoerd.Graphs) flags="piecewise 0.65:0.65,0.95:0.08";;
            io.github.diegopvlk.Cine) flags="piecewise 0.05:0.08,0.35:0.65,0.65:0.9,0.95:0.9";;
            io.github.hakandundar34coding.system-monitoring-center) flags="piecewise 0.65:0.08";;
            de.schmidhuberj.DieBahn) flags="piecewise 0.05:0.9,0.35:0.9,0.65:0.65,0.95:0.08";;
            org.deskflow.deskflow) flags="piecewise 0.35:0.65,0.65:0.08";;
            io.github.prateekmedia.appimagepool) flags="piecewise 0.35:0.9,0.65:0.65,0.95:0.08";;
            io.github.zarestia_dev.rclone-manager) flags="piecewise 0.3:0.9,0.5:0.7,0.75:0.55,0.97:0.08";;
            net.codelogistics.clicker) flags="piecewise 0.05:0.9,0.35:0.65,0.65:0.08,0.95:0.65";;
            io.github.streetpea.Chiaki4deck) flags="piecewise 0.08:0.85,0.3:0.65,0.5:0.45,0.72:0.25,0.95:0.92";;
            de.haeckerfelix.AudioSharing) flags="piecewise 0.35:0.08,0.65:0.65";;
            hu.irl.cameractrls) flags="piecewise 0:0.65,0.18:0.55,0.21:0.75,0.23:0.45,0.46:0.12,0.6:0.1,0.82:0.08,1:0.08";;
            io.github.aandrew_me.ytdn) flags="piecewise 0.5:0.08,0.72:0.5";;
            network.loki.Session) flags="piecewise 0.3:0.15,0.5:0.3,0.72:0.9";;
            io.github.ryubing.Ryujinx) flags="piecewise 0.44:0.08,0.55:0.29,1:0.9";;
            io.gdevelop.ide) flags="piecewise 0.05:0.65,0.35:0.08,0.65:0.65,0.95:0.9";;
            io.github.nozwock.Packet) flags="piecewise 0.35:0.9,0.65:0.65,0.95:0.08";;
            com.vixalien.sticky) flags="piecewise 0.35:0.9,0.65:0.65,0.95:0.08";;
            rocks.shy.VacuumTube) flags="piecewise 0.05:0.65,0.35:0.08,0.65:0.65,0.95:0.9";;
            com.ranfdev.DistroShelf) flags="piecewise 0.35:0.65,0.65:0.08";;
            io.github.chnapy.pkvault) flags="piecewise 0.35:0.65,0.65:0.08,0.95:0.65";;
            dev.lizardbyte.app.Sunshine) flags="piecewise 0.5:0.5,0.72:0.08,0.95:0.52";;
            io.github.benjamimgois.goverlay) flags="piecewise 0.05:0.65,0.35:0.08,0.65:0.65,0.95:0.9";;
            io.github.idescriptor.iDescriptor) flags="piecewise 0.05:0.9,0.35:0.9,0.65:0.65,0.95:0.08";;
            com.surfshark.Surfshark) flags="piecewise 0.61:0.09,1:0.81";;
            org.cubocore.CoreKeyboard) flags="piecewise 0.35:0.9,0.65:0.65,0.95:0.08";;
            io.github.tanaybhomia.Whisp) flags="piecewise 0.35:0.9,0.65:0.65,0.95:0.08";;
            com.opera.opera-gx) flags="piecewise 0.35:0.08";;
            org.gnome.gitlab.wwarner.Solitaire) flags="piecewise 0.35:0.9,0.95:0.08";;
            org.angryip.ipscan) flags="piecewise 0.47:0.77,0.58:0.56,0.83:0.08,1:0.4";;
            dev.deedles.Trayscale) flags="piecewise 0.05:0.9,0.95:0.08";;
            net.mkiol.SpeechNote) flags="piecewise 0.05:0.9,0.35:0.9,0.65:0.65,0.95:0.08";;
            io.github.alper_han.crossmacro) flags="piecewise 0.35:0.9,0.65:0.65,0.95:0.08";;
            io.github.seinedkoda.kisel) flags="piecewise 0.2:0.92,0.32:0.75,0.36:0.7,0.44:0.35,0.56:0.55,0.61:0.2,0.62:0.3,0.72:0.15,0.78:0.12,0.86:0.08";;
            dev.edfloreshz.CosmicTweaks) flags="piecewise 0.08:0.95,0.3:0.55,0.5:0.45,0.72:0.3,0.95:0.08";;
            com.markopejic.downloader) flags="piecewise 0.35:0.08,0.65:0.65,0.95:0.9";;
            com.wps.Office) flags="piecewise 0:0.9,0.54:0.08,1:0.9";;
            org.equicord.equibop) flags="piecewise 0.35:0.08";;
            com.mikrotik.WinBox) flags="piecewise 0.49:0.08,1:0.9";;
            io.github.cosmic_utils.camera) flags="piecewise 0.08:0.92,0.3:0.92,0.5:0.92,0.72:0.72,0.95:0.08";;
            com.rustdesk.RustDesk) flags="piecewise 0.35:0.9,0.65:0.65,0.95:0.08";;
            nl.emphisia.icon) flags="piecewise 0.1:0.95,0.2:0.92,0.23:0.9,0.3:0.85,0.46:0.55,0.52:0.55,0.55:0.88,0.6:0.18,0.65:0.9,0.68:0.75,0.74:0.2,0.75:0.45,0.77:0.15,0.81:0.15,0.82:0.15,0.84:0.3,0.87:0.45,0.96:0.45,1:0.45";;
            io.github.chidiwilliams.Buzz) flags="piecewise 0.05:0.08,0.95:0.9";;
            nl.andreasknoben.Laser) flags="piecewise 0.13:0.7,0.22:0.65,0.25:0.95,0.27:0.95,0.3:0.6,0.34:0.55,0.36:0.5,0.6:0.25,0.68:0.15,0.75:0.12";;
            page.codeberg.M23Snezhok.Vinyl) flags="piecewise 0.05:0.9,0.35:0.9,0.65:0.65,0.95:0.08";;
            dev.skynomads.Seabird) flags="piecewise 0.3:0.46,0.5:0.08,0.72:0.5,0.95:0.9";;
            io.github.mfat.sshpilot) flags="piecewise 0.08:0.08,0.3:0.5,0.5:0.88,0.72:0.9,0.95:0.9";;
            io.github.fastrizwaan.WineCharm) flags="piecewise 0.3:0.95,0.5:0.45,0.72:0.45,0.95:0.12";;
            io.gitlab.secu_design.usb-imager) flags="piecewise 0.08:0.5,0.3:0.08,0.5:0.46,0.72:0.88,0.95:0.9";;
            org.kde.dragonplayer) flags="piecewise 0.2:0.85,0.25:0.75,0.34:0.65,0.43:0.3,0.66:0.1,1:0.05";;
            com.supermodel3.Supermodel) flags="piecewise 0.08:0.12,0.3:0.85,0.5:0.6,0.72:0.15,0.95:0.1";;
            com.thincast.client) flags="piecewise 0.65:0.08,0.95:0.65";;
            no.bragefuglseth.Keypunch) flags="piecewise 0.35:0.9,0.65:0.65,0.95:0.08";;
            com.qq.QQ) flags="piecewise 0.05:0.08,0.35:0.65,0.65:0.9,0.95:0.9";;
            org.luanti.luanti) flags="piecewise 0.3:0.88,0.5:0.5,0.72:0.08,0.95:0.52";;
            org.libreoffice.LibreOffice) flags="piecewise 0.35:0.9,0.65:0.65,0.95:0.08";;
            io.github.debasish_patra_1987.linuxthemestore) flags="piecewise 0.3:0.92,0.5:0.85,0.65:0.92,0.8:0.92,0.95:0.08";;
            com.orcaslicer.OrcaSlicer) flags="piecewise 0.05:0.9,0.35:0.9,0.65:0.65,0.95:0.08";;
            moe.launcher.an-anime-game-launcher) flags="piecewise 0.08:0.95,0.3:0.8,0.5:0.5,0.72:0.25,0.95:0.08";;
            io.github.hkdb.Aerion) flags="piecewise 0.05:0.08,0.35:0.65,0.65:0.9";;
            io.github.linx_systems.ClamUI) flags="piecewise 0.23:0.55,0.45:0.95,0.53:0.25,1:0.08";;
            com.nuclearplayer.Nuclear) flags="piecewise 0.41:0.3,0.53:0.09,1:0.9";;
            com.sublimehq.SublimeText) flags="piecewise 0.35:0.08,0.65:0.65";;
            io.github.astralvixen.geforce-infinity) flags="piecewise 0.35:0.08,0.65:0.65,0.95:0.9";;
            space.bigrat.mocktail) flags="piecewise 0.35:0.08,0.65:0.65";;
            io.github.unknownskl.greenlight) flags="piecewise 0.05:0.08,0.35:0.65";;
            io.github.radiolamp.mangojuice) flags="piecewise 0.3:0.9,0.45:0.55,0.72:0.8,0.9:0.15,0.97:0.08";;
            io.github.dzheremi2.lrcmake-gtk) flags="piecewise 0.08:0.9,0.3:0.9,0.5:0.9,0.72:0.52,0.95:0.08";;
            page.codeberg.impromptux.ytdl-gui) flags="piecewise 0.35:0.08,0.65:0.65,0.95:0.9";;
            com.warlordsoftwares.media-downloader) flags="piecewise 0.35:0.08,0.95:0.9";;
            xyz.ketok.Speedtest) flags="piecewise 0.08:0.5,0.3:0.08,0.5:0.46,0.95:0.9";;
            me.proton.Mail) flags="piecewise 0.08:0.9,0.3:0.85,0.5:0.95,0.72:0.95,0.95:0.08";;
            com.tomjwatson.Emote) flags="piecewise 0.55:0.95,0.8:0.35,0.95:0.05";;
            org.dupot.easyflatpak) flags="piecewise 0.05:0.9,0.35:0.9,0.65:0.65,0.95:0.08";;
            com.super_productivity.SuperProductivity) flags="piecewise 0.35:0.08,0.65:0.65,0.95:0.9";;
            com.stremio.Service) flags="piecewise 0.35:0.08,0.65:0.65,0.95:0.9";;
            io.github.giantpinkrobots.bootqt) flags="piecewise 0.3:0.88,0.5:0.5,0.72:0.08,0.95:0.52";;
            top.akizip.akizip) flags="piecewise 0.08:0.9,0.3:0.4,0.5:0.4,0.72:0.95,0.95:0.08";;
            com.warlordsoftwares.wallpaper-app-4kwall) flags="piecewise 0.65:0.08,0.95:0.65";;
            com.mardojai.ForgeSparks) flags="piecewise 0.3:0.46,0.5:0.08,0.72:0.5,0.95:0.9";;
            my-weather-indicator) flags="piecewise 0.6:0.41,0.77:0.08";;
            org.kde.kweather) flags="piecewise 0.6:0.41,0.77:0.08";;
            plasma-browser-integration) flags="piecewise 0.35:0.08";;
            tools-report-bug) flags="piecewise 0.08:0.5,0.3:0.08,0.5:0.46,0.72:0.88,0.95:0.9";;
            kitty-alt) flags="piecewise 0.08:0.9,0.3:0.9,0.5:0.9,0.72:0.52,0.95:0.08";;
            repoman) flags="piecewise 0.95:0.08";;
            preferences-wireless) flags="piecewise 0.65:0.65,0.95:0.08";;
            org.gnome.lollypop) flags="piecewise 0.46:0.9,1:0.08";;
            ytdlp-gui) flags="piecewise 0.35:0.08,0.65:0.65,0.95:0.9";;
            preferences-workspaces) flags="piecewise 0.65:0.08,0.95:0.65";;
            windsurf) flags="piecewise 0.05:0.08,0.35:0.65,0.65:0.9,0.95:0.9";;
            org.kde.krfb) flags="piecewise 0.05:0.9,0.35:0.65,0.65:0.08,0.95:0.65";;
            dolphin.old) flags="piecewise 0.08:0.08,0.3:0.5,0.72:0.9,0.95:0.9";;
            the-honkers-railway-launcher) flags="piecewise 0.08:0.92,0.3:0.8,0.5:0.55,0.72:0.3,0.95:0.08";;
            furmark) flags="piecewise 0.08:0.88,0.3:0.46,0.5:0.08,0.72:0.5,0.95:0.9";;
            firedragon) flags="piecewise 0.08:0.88,0.3:0.46,0.5:0.08";;
            handbrake) flags="piecewise 0.08:0.92,0.3:0.8,0.5:0.55,0.72:0.25,0.95:0.08";;
            krecorder) flags="piecewise 0.43:0.08,1:0.9";;
            faugus-launcher) flags="piecewise 0.05:0.9,0.35:0.9,0.95:0.08";;
            luanti) flags="piecewise 0.3:0.88,0.5:0.5,0.72:0.08,0.95:0.52";;
            floorp) flags="piecewise 0.05:0.08,0.35:0.65,0.65:0.9,0.95:0.9";;
            wayland) flags="piecewise 0.05:0.08,0.65:0.9";;
            boxes) flags="piecewise 0.95:0.08";;
            grayjay) flags="piecewise 0:0.65,0.43:0.45,0.67:0.25,1:0.08";;
            org.ladybird.Ladybird) flags="piecewise 0.05:0.08,0.95:0.9";;
            equibop) flags="piecewise 0.35:0.08";;
            olive) flags="piecewise 0.57:0.09,0.89:0.68,1:0.89";;
            simplescan) flags="piecewise 0.55:0.08,0.69:0.35,0.8:0.55,0.89:0.73,1:0.9";;
            identity) flags="piecewise 0.5:0.6,0.63:0.55,0.79:0.15,0.89:0.08,1:0.08";;
            inspector) flags="piecewise 0.3:0.9,0.5:0.9,0.72:0.52,0.95:0.08";;
            moonplayer) flags="piecewise 0:0.95,0.32:0.08,0.9:0.45,1:0.08";;
            bottles) flags="piecewise 0.35:0.9,0.65:0.65,0.95:0.08";;
            dolphin) flags="piecewise 0.35:0.65,0.65:0.08,0.95:0.65";;
            planify) flags="piecewise 0.35:0.9,0.65:0.65,0.95:0.08";;
            byte) flags="piecewise 0.35:0.08,0.65:0.65,0.95:0.9";;
            NoMachine) flags="piecewise 0.32:0.08,1:0.9";;
            halloy) flags="piecewise 0.08:0.95,0.3:0.92,0.5:0.8,0.72:0.55,0.95:0.05";;
            foliate) flags="piecewise 0.6:0.56,0.63:0.5,0.89:0.15,1:0.36";;
            secrets) flags="piecewise 0.25:0.45,0.44:0.09,0.56:0.3,0.89:0.9,1:0.9";;
            ferdi) flags="piecewise 0.5:0.08,0.72:0.5,0.95:0.9";;
            zen) flags="piecewise 0.05:0.08,0.65:0.9,0.95:0.9";;
            fractal) flags="piecewise 0.35:0.9,0.65:0.65,0.95:0.08";;
            loupe) flags="piecewise 0.05:0.9,0.35:0.9,0.65:0.65,0.95:0.08";;
            recordbox) flags="piecewise 0.05:0.9,0.35:0.65,0.65:0.08";;
            vice) flags="piecewise 0.05:0.08,0.35:0.65";;
            curseforge) flags="piecewise 0.05:0.08,0.65:0.9,0.95:0.9";;
            anytype) flags="piecewise 0.05:0.08,0.35:0.65,0.65:0.9,0.95:0.9";;
            protontricks) flags="piecewise 0.35:0.08,0.65:0.65,0.95:0.9";;
            org.cutwire.Drift) flags="piecewise 0.08:0.5,0.3:0.08,0.5:0.46,0.72:0.88,0.95:0.9";;
            com.bilelmoussaoui.Authenticator) flags="piecewise 0.05:0.9,0.35:0.9,0.65:0.65,0.95:0.08";;
            sound) flags="piecewise 0.05:0.9,0.35:0.9,0.65:0.65,0.95:0.08";;
            start-here) flags="piecewise 0.35:0.9,0.65:0.65,0.95:0.08";;
            org.kde.konqueror) flags="piecewise 0.46:0.77,0.79:0.14,1:0.42";;
            ibus-hangul) flags="piecewise 0:0.9,0.03:0.88,0.25:0.8,0.29:0.55,0.52:0.4,0.83:0.12,0.92:0.08";;
            kew) flags="piecewise 0.08:0.08,0.3:0.7,0.5:0.92";;
            krita-alt) flags="piecewise 0.08:0.92,0.3:0.92,0.5:0.7,0.72:0.09,0.95:0.72";;
            lutris-alt) flags="piecewise 0.3:0.88,0.5:0.5,0.72:0.08,0.95:0.52";;
            7zip) flags="piecewise 0.29:0.66,0.46:0.34,0.58:0.13,1.0:0.92";;
            Blender) flags="piecewise 0.52:0.51,0.73:0.13,0.76:0.18,0.78:0.22,1.0:0.64";;
            CMakeSetup) flags="piecewise 0.37:0.12,0.49:0.35,0.5:0.37,1.0:0.92";;
            Cider) flags="piecewise 0.13:0.58,0.23:0.08";;
            DV_Resolve) flags="piecewise 0.27:0.13,0.34:0.26,0.44:0.45,0.66:0.87,0.94:0.92";;
            Geogebra) flags="piecewise 0.24:0.48,0.25:0.46,0.43:0.12,0.44:0.14";;
            Gitter) flags="piecewise 0.29:0.13,0.36:0.26,0.43:0.39,1.0:0.92";;
            Nextcloud) flags="piecewise 0.46:0.13,1.0:0.92";;
            NoMachine-icon) flags="piecewise 0.26:0.24,0.29:0.18,0.32:0.12,0.39:0.25,0.46:0.38,1.0:0.92";;
            OpenRGB) flags="piecewise 0.31:0.12,0.33:0.16,0.39:0.27,0.5:0.48,0.62:0.71,0.7:0.86,0.76:0.92,0.84:0.92";;
            PCSX2) flags="piecewise 0.24:0.92,0.38:0.92,0.44:0.92,0.55:0.77,0.83:0.24,0.87:0.17,0.89:0.13,0.91:0.15";;
            PrusaSlicer) flags="piecewise 0.21:0.92,0.51:0.85,0.89:0.13,0.91:0.15";;
            Studio-3T) flags="piecewise 0.59:0.12,0.63:0.2,0.67:0.27,1.0:0.9";;
            Thunar) flags="piecewise 0.49:0.25,0.55:0.13,0.56:0.13,0.63:0.26,0.69:0.37,0.76:0.51,0.77:0.52,0.79:0.56,0.81:0.6,0.83:0.64,0.93:0.83";;
            app.zen_browser.zen) flags="piecewise 0.54:0.77,0.88:0.12,0.89:0.14,0.9:0.16";;
            appimagekit-1password) flags="piecewise 0.25:0.92,0.39:0.92,0.71:0.47,0.89:0.13,0.91:0.15";;
            appimagekit-bitwarden) flags="piecewise 0.29:0.22,0.31:0.18,0.34:0.12,0.41:0.25,0.94:0.92";;
            appimagekit-com.github.coslyk.MoonPlayer) flags="piecewise 0.32:0.12,0.73:0.9,0.9:0.92";;
            appimagekit-cura-icon) flags="piecewise 0.55:0.12,0.6:0.22,0.64:0.29,1.0:0.92";;
            appimagekit-deltachat-desktop) flags="piecewise 0.35:0.13,1.0:0.92";;
            appimagekit-draw.io) flags="piecewise 0.25:0.76,0.59:0.13,0.63:0.2,0.67:0.28,1.0:0.91";;
            appimagekit-github-desktop) flags="piecewise 0.3:0.12,1.0:0.92";;
            appimagekit-heroic) flags="piecewise 0.31:0.92,0.67:0.13";;
            appimagekit-nuclear) flags="piecewise 0.41:0.34,0.53:0.13,1.0:0.92";;
            appimagekit-obsidian) flags="piecewise 0.28:0.46,0.4:0.08,0.45:0.24,0.62:0.78";;
            appimagekit-turbowarp-desktop) flags="piecewise 0.45:0.13,0.51:0.24,0.56:0.33,1.0:0.92";;
            appimagekit-tutanota-desktop) flags="piecewise 0.11:0.13,0.16:0.21,0.2:0.28,1.0:0.92";;
            appimagekit-unityhub) flags="piecewise 0.19:0.92,0.25:0.92,0.34:0.92,0.81:0.28,0.89:0.13,0.91:0.15";;
            ardour8) flags="piecewise 0.32:0.12,0.33:0.13,0.39:0.25,0.44:0.34";;
            arduino-icon-small) flags="piecewise 0.37:0.92,0.49:0.89,0.81:0.28,0.89:0.13,0.91:0.15";;
            arduino-ide) flags="piecewise 0.37:0.92,0.49:0.89,0.81:0.28,0.89:0.13,0.91:0.15";;
            assistant) flags="piecewise 0.55:0.41,0.7:0.13,0.74:0.19,0.76:0.23,1.0:0.68";;
            brave-browser) flags="piecewise 0.44:0.12,0.49:0.22,1.0:0.92";;
            brave-browser-nightly) flags="piecewise 0.39:0.13,1.0:0.92";;
            brave-desktop) flags="piecewise 0.44:0.12,0.49:0.22,1.0:0.92";;
            breeze-settings) flags="piecewise 0.34:0.08,0.5:0.59,0.53:0.69";;
            ca.edestcroix.Recordbox) flags="piecewise 0.13:0.78,0.23:0.59,0.38:0.31,0.41:0.25,0.48:0.12,0.58:0.31";;
            calc) flags="piecewise 0.35:0.64,0.4:0.55,0.47:0.41,0.55:0.26,0.62:0.13,0.65:0.17,1.0:0.83";;
            cc.arduino.arduinoide) flags="piecewise 0.37:0.92,0.49:0.89,0.81:0.28,0.89:0.13,0.91:0.15";;
            ch.tlaun.TL) flags="piecewise 0.25:0.31,0.33:0.16,0.35:0.12,0.36:0.14,0.39:0.19,0.42:0.25,0.44:0.29,0.5:0.4,0.54:0.48,0.55:0.5,0.61:0.61,0.73:0.84";;
            chat.delta.desktop) flags="piecewise 0.35:0.13,1.0:0.92";;
            clamtk) flags="piecewise 0.37:0.12,1.0:0.92";;
            com.abisource.AbiWord) flags="piecewise 0.49:0.12,1.0:0.92";;
            com.alacritty.Alacritty) flags="piecewise 0.1:0.17,0.11:0.15,0.13:0.13,0.41:0.66,0.52:0.87,0.53:0.89,0.54:0.9,0.55:0.92,0.58:0.92,0.63:0.92,0.67:0.92";;
            com.alientrap.nexuiz-classic) flags="piecewise 0.31:0.12,0.38:0.25,0.72:0.9";;
            com.anydesk.Anydesk) flags="piecewise 0.34:0.13,0.52:0.47,0.56:0.55,0.62:0.66,1.0:0.92";;
            com.bitwarden.desktop) flags="piecewise 0.29:0.22,0.31:0.18,0.34:0.12,0.41:0.25,0.94:0.92";;
            com.bitwig.BitwigStudio) flags="piecewise 0.47:0.13,1.0:0.92";;
            com.brave.Browser) flags="piecewise 0.44:0.12,0.49:0.22,1.0:0.92";;
            com.discordapp.Discord) flags="piecewise 0.43:0.13,1.0:0.92";;
            com.discordapp.DiscordCanary) flags="piecewise 0.72:0.12,1.0:0.85";;
            com.getmailspring.Mailspring) flags="piecewise 0.59:0.5,0.7:0.14,0.72:0.08,1:0.92";;
            com.getpostman.Postman) flags="piecewise 0.53:0.12,1.0:0.92";;
            com.github.IsmaelMartinez.teams_for_linux) flags="piecewise 0.37:0.13,0.4:0.17,0.43:0.23,0.54:0.44,1.0:0.92";;
            com.github.PintaProject.Pinta) flags="piecewise 0.25:0.38,0.38:0.13,0.44:0.23,0.46:0.26,0.62:0.57,0.73:0.78,0.76:0.83,0.92:0.92,1.0:0.92";;
            com.github.alainm23.byte) flags="piecewise 0.37:0.12,1.0:0.92";;
            com.github.coslyk.MoonPlayer) flags="piecewise 0.32:0.12,0.73:0.9,0.9:0.92";;
            com.github.dail8859.NotepadNext) flags="piecewise 0.62:0.64,0.7:0.49,0.8:0.3,0.89:0.13,0.98:0.28,1.0:0.32";;
            com.github.geigi.cozy) flags="piecewise 0.45:0.21,0.5:0.12,0.52:0.16,0.54:0.2,0.55:0.22,0.58:0.27,0.59:0.29,0.6:0.31,0.62:0.35,1.0:0.92";;
            com.github.hluk.copyq) flags="piecewise 0.71:0.12,0.85:0.39,0.89:0.47";;
            com.github.iwalton3.jellyfin-media-player) flags="piecewise 0.25:0.13,0.39:0.39,0.5:0.6";;
            com.github.iwalton3.jellyfin-mpv-shim) flags="piecewise 0.25:0.13,0.39:0.39,0.5:0.6";;
            com.github.johnfactotum.Foliate) flags="piecewise 0.48:0.82,0.5:0.79,0.51:0.77,0.54:0.71,0.6:0.6,0.63:0.54,0.68:0.44,0.71:0.39,0.76:0.29,0.8:0.22,0.85:0.12,0.89:0.19";;
            com.github.wwmm.easyeffects) flags="piecewise 0.45:0.34,0.56:0.13,0.86:0.68,1.0:0.92";;
            com.github.wwmm.pulseeffects) flags="piecewise 0.45:0.34,0.56:0.13,0.86:0.68,1.0:0.92";;
            com.github.xournalpp.xournalpp) flags="piecewise 0.23:0.92,0.55:0.77,0.77:0.36,0.81:0.28,0.89:0.13,0.91:0.15";;
            com.gitlab.davem.ClamTk) flags="piecewise 0.37:0.12,1.0:0.92";;
            com.google.AndroidStudio) flags="piecewise 0.23:0.63,0.28:0.53,0.45:0.21,0.5:0.13,0.71:0.52";;
            com.google.EarthPro) flags="piecewise 0.36:0.38,0.5:0.13,0.73:0.56,0.87:0.83,0.96:0.92";;
            com.heroicgameslauncher.hgl) flags="piecewise 0.31:0.92,0.67:0.13";;
            com.jetbrains.CLion) flags="piecewise 0.25:0.13,0.43:0.47,0.47:0.54,0.67:0.92,1.0:0.92";;
            com.jetbrains.DataGrip) flags="piecewise 0.25:0.13,0.39:0.39,0.43:0.47,0.47:0.54,0.67:0.92,1.0:0.92";;
            com.jetbrains.GoLand) flags="piecewise 0.25:0.13,0.39:0.39,0.47:0.54,0.67:0.92,1.0:0.92";;
            com.jetbrains.IntelliJ-IDEA-Community) flags="piecewise 0.25:0.13,0.35:0.32,0.36:0.33,0.45:0.51,0.47:0.54,0.51:0.62,0.56:0.71,1.0:0.92";;
            com.jetbrains.IntelliJ-IDEA-Ultimate) flags="piecewise 0.25:0.13,0.35:0.32,0.36:0.33,0.45:0.51,0.47:0.54,0.62:0.83,1.0:0.92";;
            com.jetbrains.PhpStorm) flags="piecewise 0.25:0.13,0.39:0.39,0.43:0.47,1.0:0.92";;
            com.jetbrains.PyCharm-Community) flags="piecewise 0.25:0.13,0.44:0.49,0.51:0.62,0.64:0.87,0.78:0.92,0.8:0.92,0.82:0.92,1.0:0.92";;
            com.jetbrains.PyCharm-Professional) flags="piecewise 0.25:0.13,0.44:0.49,0.51:0.62,0.64:0.87,0.67:0.92,0.78:0.92,1.0:0.92";;
            com.jetbrains.Rider) flags="piecewise 0.25:0.13,0.3:0.22,0.39:0.39,0.62:0.83,1.0:0.92";;
            com.jetbrains.RubyMine) flags="piecewise 0.25:0.13,0.3:0.22,0.39:0.39,0.45:0.51,0.62:0.83,1.0:0.92";;
            com.jetbrains.RustRover) flags="piecewise 0.25:0.13,0.45:0.51,0.67:0.92,0.78:0.92,0.8:0.92,1.0:0.92";;
            com.jetbrains.WebStorm) flags="piecewise 0.25:0.13,0.47:0.54,0.69:0.92,0.78:0.92,1.0:0.92";;
            com.jetbrains.dataspell) flags="piecewise 0.25:0.13,0.47:0.54,0.55:0.7,0.67:0.92,0.78:0.92,1.0:0.92";;
            com.jgraph.drawio.desktop) flags="piecewise 0.25:0.76,0.59:0.13,0.63:0.2,0.67:0.28,1.0:0.91";;
            com.logseq.Logseq) flags="piecewise 0.17:0.13,0.22:0.21,0.26:0.28,0.73:0.92";;
            com.mattermost.Desktop) flags="piecewise 0.49:0.12,1.0:0.92";;
            com.microsoft.Edge) flags="piecewise 0.29:0.88,0.45:0.58,0.69:0.12";;
            com.nextcloud.desktopclient.nextcloud) flags="piecewise 0.46:0.13,1.0:0.92";;
            com.notepadqq.Notepadqq) flags="piecewise 0.31:0.44,0.38:0.31,0.4:0.27,0.43:0.21,0.48:0.12,0.51:0.18,0.53:0.22,0.61:0.37,0.65:0.45,0.69:0.52,0.78:0.69,1.0:0.92";;
            com.obsproject.Studio) flags="piecewise 0.31:0.12,0.38:0.25,1.0:0.92";;
            com.opera.Opera) flags="piecewise 0.24:0.48,0.38:0.12";;
            com.protonvpn.www) flags="piecewise 0.45:0.13,0.54:0.3,0.63:0.47,0.81:0.81";;
            com.prusa3d.PrusaSlicer) flags="piecewise 0.21:0.92,0.51:0.85,0.89:0.13,0.91:0.15";;
            com.simplenote.Simplenote) flags="piecewise 0.37:0.92,0.89:0.13,0.9:0.13,0.91:0.15";;
            com.slack.Slack) flags="piecewise 0.3:0.92,0.58:0.72,0.67:0.55,0.71:0.47,0.89:0.13,0.91:0.15";;
            com.spotify.Client) flags="piecewise 0.25:0.89,0.66:0.13,0.72:0.24";;
            com.stremio.Stremio) flags="piecewise 0.23:0.23,0.26:0.17,0.29:0.12,0.38:0.29,0.42:0.37,1.0:0.92";;
            com.sublimemerge.App) flags="piecewise 0.31:0.12,0.35:0.2,0.38:0.25,0.62:0.71,0.81:0.92";;
            com.sublimetext.three) flags="piecewise 0.31:0.12,0.35:0.2,0.38:0.25,0.71:0.88";;
            com.teamspeak.TeamSpeak) flags="piecewise 0.26:0.13,1.0:0.92";;
            com.teamspeak.TeamSpeak3) flags="piecewise 0.26:0.13,1.0:0.92";;
            com.tutanota.Tutanota) flags="piecewise 0.11:0.13,0.16:0.21,0.2:0.28,1.0:0.92";;
            com.ultimaker.cura) flags="piecewise 0.55:0.12,0.6:0.22,0.64:0.29,1.0:0.92";;
            com.unity.UnityHub) flags="piecewise 0.19:0.92,0.25:0.92,0.34:0.92,0.81:0.28,0.89:0.13,0.91:0.15";;
            com.usebottles.bottles) flags="piecewise 0.38:0.65,0.47:0.48,0.55:0.33,0.66:0.12,0.79:0.37,0.87:0.52,1.0:0.77";;
            com.valvesoftware.Steam) flags="piecewise 0.31:0.13,1.0:0.92";;
            com.viber.Viber) flags="piecewise 0.31:0.27,0.39:0.12,0.45:0.23,1.0:0.92";;
            com.visualstudio.code) flags="piecewise 0.37:0.51,0.46:0.34,0.57:0.13,0.58:0.12";;
            com.visualstudio.code-oss) flags="piecewise 0.33:0.28,0.34:0.26,0.41:0.13,0.65:0.57,0.69:0.64,1.0:0.92";;
            com.visualstudio.code.oss) flags="piecewise 0.33:0.28,0.34:0.26,0.41:0.13,0.65:0.57,0.69:0.64,1.0:0.92";;
            com.vivaldi.Vivaldi) flags="piecewise 0.29:0.28,0.38:0.13,1.0:0.92";;
            com.vscodium.codium) flags="piecewise 0.49:0.89,0.89:0.13,0.91:0.15";;
            com.vscodium.codium-insiders) flags="piecewise 0.58:0.72,0.89:0.13,0.91:0.15";;
            com.xnview.XnConvert) flags="piecewise 0.49:0.49,0.61:0.08";;
            com.xnview.XnViewMP) flags="piecewise 0.48:0.37,0.61:0.12,1.0:0.86";;
            com.ylsoftware.qmmp.Qmmp) flags="piecewise 0.31:0.92,0.51:0.85,0.8:0.3,0.89:0.13,0.91:0.15";;
            conky-logomark-violet) flags="piecewise 0.32:0.12,0.34:0.16,0.35:0.18,0.39:0.26,0.62:0.69,0.76:0.92";;
            davinci-resolve) flags="piecewise 0.27:0.13,0.34:0.26,0.44:0.45,0.66:0.87,0.94:0.92";;
            dbeaver-ee) flags="piecewise 0.17:0.85,0.32:0.56,0.55:0.12,0.89:0.76,0.91:0.8,1.0:0.92";;
            deltachat-desktop) flags="piecewise 0.35:0.13,1.0:0.92";;
            designer) flags="piecewise 0.55:0.13,0.7:0.41,0.74:0.49,0.76:0.53,1.0:0.92";;
            dev.vencord.Vesktop) flags="piecewise 0.33:0.13,0.44:0.32,0.46:0.36,0.54:0.51,0.55:0.53,0.56:0.55,0.64:0.7,0.75:0.91,0.81:0.92,1.0:0.92";;
            discord-bin) flags="piecewise 0.43:0.13,1.0:0.92";;
            discord-canary) flags="piecewise 0.72:0.12,1.0:0.85";;
            discord-ptb) flags="piecewise 0.43:0.13,1.0:0.92";;
            display-im6.Q16) flags="piecewise 0.33:0.13,0.77:0.92";;
            display-im6.q16) flags="piecewise 0.33:0.13,0.77:0.92";;
            dog.unix.cantata.Cantata) flags="piecewise 0.31:0.92,0.4:0.92,1.0:0.12";;
            draw.io) flags="piecewise 0.25:0.76,0.59:0.13,0.63:0.2,0.67:0.28,1.0:0.91";;
            duckstation-qt) flags="piecewise 0.25:0.6,0.28:0.54,0.4:0.31,0.5:0.12,0.55:0.21,0.63:0.36,0.66:0.42,0.76:0.61,0.79:0.67";;
            duckstation-sdl) flags="piecewise 0.25:0.6,0.28:0.54,0.4:0.31,0.5:0.12,0.55:0.21,0.63:0.36,0.66:0.42,0.76:0.61,0.79:0.67";;
            electron34) flags="piecewise 0.3:0.12,0.94:0.92";;
            electron35) flags="piecewise 0.3:0.12,0.94:0.92";;
            electron37) flags="piecewise 0.3:0.12,0.94:0.92";;
            fr.handbrake.ghb) flags="piecewise 0.24:0.75,0.33:0.15,0.46:0.3,0.47:0.3,0.59:0.4,0.89:0.55,0.91:0.55,0.92:0.55";;
            fr.natron.Natron) flags="piecewise 0.31:0.12,0.35:0.2,0.38:0.25,1.0:0.92";;
            freetube-bin) flags="piecewise 0.4:0.92,0.54:0.79,0.63:0.62,0.89:0.13,0.91:0.15";;
            fs-uae-launcher) flags="piecewise 0.23:0.13,0.27:0.2,0.3:0.26,0.58:0.79,0.79:0.92,1.0:0.92";;
            galculator) flags="piecewise 0.37:0.29,0.39:0.25,0.46:0.12,0.51:0.22,0.71:0.6,1.0:0.92";;
            gdlauncher-bin) flags="piecewise 0.28:0.18,0.31:0.12,1.0:0.92";;
            gedit) flags="piecewise 0.75:0.56,0.84:0.25,0.89:0.08,0.91:0.15,0.98:0.39";;
            gedit-icon) flags="piecewise 0.75:0.56,0.84:0.25,0.89:0.08,0.91:0.15,0.98:0.39";;
            gedit-logo) flags="piecewise 0.75:0.56,0.84:0.25,0.89:0.08,0.91:0.15,0.98:0.39";;
            geogebra-classic) flags="piecewise 0.24:0.48,0.25:0.46,0.43:0.12,0.44:0.14";;
            gnome-gnumeric) flags="piecewise 0.46:0.33,0.51:0.24,0.57:0.13,0.59:0.15,0.62:0.21,0.74:0.44,0.97:0.87";;
            gnome-info) flags="piecewise 0.56:0.13,0.61:0.21,0.65:0.29,0.78:0.53,1.0:0.92";;
            goa-account-google) flags="piecewise 0.4:0.92,0.45:0.92,0.5:0.87,0.7:0.49,0.89:0.13,0.91:0.15";;
            goa-account-owncloud) flags="piecewise 0.46:0.13,1.0:0.92";;
            goa-panel) flags="piecewise 0.45:0.92,0.89:0.3,0.91:0.38";;
            godot-mono) flags="piecewise 0.21:0.64,0.39:0.3,0.48:0.13,0.71:0.55,0.73:0.59,1.0:0.92";;
            google-chrome) flags="piecewise 0.42:0.86,0.49:0.73,0.5:0.71,0.81:0.12,1.0:0.48";;
            google-earth) flags="piecewise 0.36:0.38,0.5:0.13,0.73:0.56,0.87:0.83,0.96:0.92";;
            google-earth-pro) flags="piecewise 0.36:0.38,0.5:0.13,0.73:0.56,0.87:0.83,0.96:0.92";;
            gtk3-icon-browser) flags="piecewise 0.38:0.29,0.42:0.22,0.47:0.12,0.5:0.17,0.52:0.21,1.0:0.92";;
            hardinfo) flags="piecewise 0.31:0.51,0.51:0.13,0.56:0.21,0.61:0.3,0.72:0.51,0.78:0.63";;
            hb-icon) flags="piecewise 0.24:0.75,0.33:0.15,0.46:0.3,0.47:0.3,0.59:0.4,0.89:0.55,0.91:0.55,0.92:0.55";;
            ibus-bopomofo) flags="piecewise 0.51:0.13,0.54:0.17,0.56:0.21,1.0:0.92";;
            ibus-pinyin) flags="piecewise 0.41:0.32,0.51:0.13,0.54:0.17,0.56:0.21,1.0:0.92";;
            idea-community) flags="piecewise 0.25:0.13,0.35:0.32,0.36:0.33,0.45:0.51,0.47:0.54,0.51:0.62,0.56:0.71,1.0:0.92";;
            idea-ultimate) flags="piecewise 0.25:0.13,0.35:0.32,0.36:0.33,0.45:0.51,0.47:0.54,0.62:0.83,1.0:0.92";;
            im.gitter.Gitter) flags="piecewise 0.29:0.13,0.36:0.26,0.43:0.39,1.0:0.92";;
            im.pidgin.Pidgin) flags="piecewise 0.3:0.39,0.39:0.08,0.45:0.28";;
            in.cinny.Cinny) flags="piecewise 0.25:0.13,1.0:0.92";;
            info.mumble.Mumble) flags="piecewise 0.3:0.57,0.33:0.51,0.49:0.21,0.54:0.12,0.63:0.3";;
            intellij-idea-ce) flags="piecewise 0.25:0.13,0.35:0.32,0.36:0.33,0.45:0.51,0.47:0.54,0.51:0.62,0.56:0.71,1.0:0.92";;
            intellij-idea-community) flags="piecewise 0.25:0.13,0.35:0.32,0.36:0.33,0.45:0.51,0.47:0.54,0.51:0.62,0.56:0.71,1.0:0.92";;
            intellij-idea-ue-bundled-jre) flags="piecewise 0.25:0.13,0.35:0.32,0.36:0.33,0.45:0.51,0.47:0.54,0.62:0.83,1.0:0.92";;
            intellij-idea-ultimate) flags="piecewise 0.25:0.13,0.35:0.32,0.36:0.33,0.45:0.51,0.47:0.54,0.62:0.83,1.0:0.92";;
            intellij-idea-ultimate-edition) flags="piecewise 0.25:0.13,0.35:0.32,0.36:0.33,0.45:0.51,0.47:0.54,0.62:0.83,1.0:0.92";;
            intellij_idea) flags="piecewise 0.25:0.13,0.35:0.32,0.36:0.33,0.45:0.51,0.47:0.54,0.62:0.83,1.0:0.92";;
            io.atom.Atom) flags="piecewise 0.54:0.12,1.0:0.92";;
            io.dbeaver.DBeaverCommunity) flags="piecewise 0.17:0.85,0.32:0.56,0.55:0.12,0.89:0.76,0.91:0.8,1.0:0.92";;
            io.freetubeapp.FreeTube) flags="piecewise 0.4:0.92,0.54:0.79,0.63:0.62,0.89:0.13,0.91:0.15";;
            io.gdevs.GDLauncher) flags="piecewise 0.28:0.18,0.31:0.12,1.0:0.92";;
            io.github.NhekoReborn.Nheko) flags="piecewise 0.25:0.23,0.31:0.12,0.38:0.25,0.5:0.48,0.65:0.77,1.0:0.92";;
            io.github.Qalculate.qalculate-qt) flags="piecewise 0.31:0.24,0.37:0.13,0.38:0.13,1.0:0.92";;
            io.github.ec_.Quake3e.OpenArena) flags="piecewise 0.23:0.12,0.27:0.19,0.31:0.27,0.61:0.84";;
            io.github.gtkwave.GTKWave) flags="piecewise 0.25:0.13,0.32:0.26,0.82:0.92";;
            io.github.maurycyliebner.enve) flags="piecewise 0.64:0.13,1.0:0.92";;
            io.github.purplehorrorrus.Meridius) flags="piecewise 0.25:0.13,0.61:0.81,1.0:0.92";;
            io.github.sharkwouter.Minigalaxy) flags="piecewise 0.3:0.92,0.72:0.45,0.89:0.13,0.91:0.15,1.0:0.32";;
            io.github.stella_emu.Stella) flags="piecewise 0.69:0.08,0.72:0.18";;
            io.github.webcamoid.Webcamoid) flags="piecewise 0.43:0.92,0.55:0.77,0.65:0.58,0.89:0.13,0.91:0.15";;
            io.github.zen_browser.zen) flags="piecewise 0.54:0.77,0.88:0.12,0.89:0.14,0.9:0.16";;
            io.wavebox.Wavebox) flags="piecewise 0.56:0.13,1.0:0.92";;
            jetbrains-dataspell) flags="piecewise 0.25:0.13,0.47:0.54,0.55:0.7,0.67:0.92,0.78:0.92,1.0:0.92";;
            jetbrains-rustrover) flags="piecewise 0.25:0.13,0.45:0.51,0.67:0.92,0.78:0.92,0.8:0.92,1.0:0.92";;
            jupyterlab-desktop) flags="piecewise 0.46:0.92,0.55:0.77,0.59:0.7,0.89:0.13,0.91:0.15";;
            kid3-qt) flags="piecewise 0.49:0.82,0.6:0.61,0.86:0.12";;
            klassy-settings) flags="piecewise 0.18:0.67,0.21:0.62,0.38:0.29,0.4:0.26,0.47:0.12,0.52:0.21,1.0:0.92";;
            kompare) flags="piecewise 0.3:0.54,0.52:0.12,0.61:0.29,0.63:0.33,0.65:0.37,1.0:0.92";;
            linguist) flags="piecewise 0.55:0.41,0.7:0.13,0.74:0.19,0.76:0.23,1.0:0.68";;
            liteinfo) flags="piecewise 0.56:0.13,0.61:0.21,0.65:0.29,0.78:0.53,1.0:0.92";;
            localsend) flags="piecewise 0.4:0.92,0.89:0.13,0.91:0.15";;
            lxqt-archiver) flags="piecewise 0.29:0.66,0.46:0.34,0.58:0.13,1.0:0.92";;
            masterpdfeditor4) flags="piecewise 0.37:0.12,0.44:0.26,0.49:0.35,1.0:0.92";;
            masterpdfeditor5) flags="piecewise 0.37:0.12,0.44:0.26,0.49:0.35,1.0:0.92";;
            mattermost-desktop) flags="piecewise 0.49:0.12,1.0:0.92";;
            mattermost-desktop-bin) flags="piecewise 0.49:0.12,1.0:0.92";;
            md.obsidian.Obsidian) flags="piecewise 0.28:0.35,0.4:0.12,0.45:0.21,0.62:0.54";;
            meld) flags="piecewise 0.48:0.56,0.65:0.13";;
            mixxx-icon) flags="piecewise 0:0.95,0.1:0.92,0.17:0.12,0.2:0.9,0.21:0.12,0.24:0.88,0.27:0.85,0.3:0.8,0.4:0.5,0.41:0.5,0.42:0.5,0.47:0.45,0.54:0.4,0.6:0.35,0.72:0.18,0.74:0.18,0.8:0.15,0.87:0.12,0.93:0.1,0.95:0.08,1:0.08";;
            mixxx_icon) flags="piecewise 0:0.95,0.1:0.92,0.17:0.12,0.2:0.9,0.21:0.12,0.24:0.88,0.27:0.85,0.3:0.8,0.4:0.5,0.41:0.5,0.42:0.5,0.47:0.45,0.54:0.4,0.6:0.35,0.72:0.18,0.74:0.18,0.8:0.15,0.87:0.12,0.93:0.1,0.95:0.08,1:0.08";;
            net.ankiweb.Anki) flags="piecewise 0.44:0.92,0.89:0.13,0.9:0.13,0.91:0.15";;
            net.codeindustry.MasterPDFEditor) flags="piecewise 0.37:0.12,0.44:0.26,0.49:0.35,1.0:0.92";;
            net.fsuae.FS-UAE) flags="piecewise 0.23:0.13,0.27:0.2,0.3:0.26,0.58:0.79,0.79:0.92,1.0:0.92";;
            net.lutris.Lutris) flags="piecewise 0.44:0.12,0.64:0.5,0.8:0.8";;
            net.mediaarea.MediaInfo) flags="piecewise 0.28:0.92,0.33:0.92,0.39:0.92,0.44:0.92,0.72:0.45,0.89:0.13,0.9:0.13,1.0:0.32";;
            net.pcsx2.PCSX2) flags="piecewise 0.24:0.92,0.38:0.92,0.44:0.92,0.55:0.77,0.83:0.24,0.87:0.17,0.89:0.13,0.91:0.15";;
            net.worldofpadman.WoP) flags="piecewise 0.25:0.92,0.49:0.67,0.78:0.12";;
            nl.hjdskes.gcolor3) flags="piecewise 0.25:0.69,0.36:0.48,0.39:0.42,0.48:0.25,0.55:0.12,0.66:0.33,0.81:0.62,1.0:0.92";;
            nl.openoffice.bluefish) flags="piecewise 0.46:0.08,1.0:0.92";;
            notepadqq) flags="piecewise 0.31:0.44,0.38:0.31,0.4:0.27,0.43:0.21,0.48:0.12,0.51:0.18,0.53:0.22,0.61:0.37,0.65:0.45,0.69:0.52,0.78:0.69,1.0:0.92";;
            nz.mega.MEGAsync) flags="piecewise 0.29:0.13,1.0:0.92";;
            openarena128) flags="piecewise 0.23:0.12,0.27:0.19,0.31:0.27,0.61:0.84";;
            org.DolphinEmu.dolphin-emu) flags="piecewise 0.49:0.89,0.89:0.13,0.91:0.15";;
            org.alienarena.alienarena) flags="piecewise 0.22:0.81,0.45:0.37,0.58:0.13";;
            org.ardour.Ardour) flags="piecewise 0.32:0.08,0.33:0.11,0.39:0.32,0.44:0.49";;
            org.atheme.audacious) flags="piecewise 0.31:0.12,0.38:0.25,1.0:0.92";;
            org.audacityteam.Audacity) flags="piecewise 0.33:0.12,0.38:0.21,0.52:0.48,0.76:0.92";;
            org.bleachbit.BleachBit) flags="piecewise 0.32:0.92,0.82:0.13";;
            org.blender.Blender) flags="piecewise 0.52:0.85,0.73:0.12,0.76:0.15,0.78:0.18,1:0.3";;
            org.bunkus.mkvtoolnix-gui) flags="piecewise 0.28:0.92,0.33:0.92,0.38:0.92,0.39:0.92,0.81:0.28,0.89:0.13,0.91:0.15";;
            org.chromium.Chromium) flags="piecewise 0.41:0.9,0.51:0.55,0.58:0.4,0.75:0.15,1:0.08";;
            org.claws_mail.Claws-Mail) flags="piecewise 0.52:0.88,0.64:0.65,0.74:0.46,0.75:0.45,0.8:0.35,0.92:0.12";;
            org.clementine_player.Clementine) flags="piecewise 0.54:0.56,0.77:0.12,1.0:0.55";;
            org.darktable.Darktable) flags="piecewise 0.2:0.13,0.24:0.19,0.33:0.36,0.43:0.55,0.5:0.68,0.52:0.72,0.73:0.92";;
            org.denemo.Denemo) flags="piecewise 0:0.95,0.32:0.5,0.49:0.35,0.54:0.08,0.7:0.45,1:0.85";;
            org.duckstation.DuckStation) flags="piecewise 0.25:0.6,0.28:0.54,0.4:0.31,0.5:0.12,0.55:0.21,0.63:0.36,0.66:0.42,0.76:0.61,0.79:0.67";;
            org.dust3d.dust3d) flags="piecewise 0.31:0.12,0.38:0.25,1.0:0.92";;
            org.ferdium.Ferdium) flags="piecewise 0.4:0.13,1.0:0.92";;
            org.filezillaproject.Filezilla) flags="piecewise 0.29:0.27,0.37:0.13,0.4:0.18,0.43:0.24,1.0:0.92";;
            org.flameshot.Flameshot) flags="piecewise 0.3:0.08,0.32:0.85,0.59:0.5,0.86:0.25,1:0.08";;
            org.freecad.FreeCAD) flags="piecewise 0.41:0.13,0.47:0.24,0.52:0.34,0.63:0.55,0.67:0.62,0.89:0.92";;
            org.freecadweb.FreeCAD) flags="piecewise 0.41:0.13,0.47:0.24,0.52:0.34,0.63:0.55,0.67:0.62,0.89:0.92";;
            org.gabmus.giara) flags="piecewise 0.56:0.12,1.0:0.92";;
            org.geogebra.GeoGebra) flags="piecewise 0.24:0.6,0.43:0.32,0.44:0.25,1:0.08";;
            org.gimp.GIMP) flags="piecewise 0.25:0.85,0.36:0.15,0.54:0.12,0.65:0.5,1:0.08";;
            org.gna.Warmux) flags="piecewise 0.31:0.12,0.38:0.25,0.8:0.92,0.84:0.92";;
            org.gnome.ArchiveManager) flags="piecewise 0.29:0.66,0.46:0.34,0.58:0.13,1.0:0.92";;
            org.gnome.Brasero) flags="piecewise 0.47:0.92,0.52:0.83,0.89:0.13,0.91:0.15,1.0:0.32";;
            org.gnome.DejaDup) flags="piecewise 0.31:0.34,0.35:0.26,0.36:0.24,0.38:0.2,0.39:0.18,0.42:0.13,0.5:0.27,0.56:0.38,0.68:0.61,0.7:0.65,0.74:0.72,0.85:0.92";;
            org.gnome.EasyTAG) flags="piecewise 0.25:0.92,0.59:0.9,0.78:0.54,1.0:0.12";;
            org.gnome.Evince) flags="piecewise 0.44:0.92,0.54:0.79,0.71:0.47,0.8:0.3,0.81:0.28,0.89:0.13,0.91:0.15";;
            org.gnome.Fractal) flags="piecewise 0.41:0.9,0.46:0.8,0.82:0.12";;
            org.gnome.Gnote) flags="piecewise 0.29:0.92,0.32:0.92,0.33:0.92,0.36:0.92,0.66:0.77,0.71:0.67,0.85:0.4,1.0:0.12";;
            org.gnome.Rhythmbox3) flags="piecewise 0.25:0.92,0.75:0.39,0.89:0.13,0.9:0.13,0.91:0.15";;
            org.gnome.Shell.Extensions.GSConnect) flags="piecewise 0.2:0.21,0.22:0.17,0.25:0.13,0.3:0.22,0.89:0.92,0.91:0.92,1.0:0.92";;
            org.gnome.gThumb) flags="piecewise 0.47:0.6,0.57:0.45,0.74:0.12,0.84:0.1,0.89:0.12,0.99:0.08,1:0.08";;
            org.gnome.gitlab.YaLTeR.Identity) flags="piecewise 0.5:0.95,0.63:0.45,0.79:0.08,0.89:0.1,1:0.08";;
            org.gnome.meld) flags="piecewise 0.48:0.6,0.65:0.12,1:0.08";;
            org.gnumeric.Gnumeric) flags="piecewise 0.46:0.33,0.51:0.24,0.57:0.13,0.59:0.15,0.62:0.21,0.74:0.44,0.97:0.87";;
            org.godotengine.Godot) flags="piecewise 0.21:0.64,0.39:0.3,0.48:0.13,0.71:0.55,0.73:0.59,1.0:0.92";;
            org.godotengine.Godot3) flags="piecewise 0.21:0.64,0.39:0.3,0.48:0.13,0.71:0.55,0.73:0.59,1.0:0.92";;
            org.jamovi.jamovi) flags="piecewise 0.39:0.13,1.0:0.92";;
            org.jaspstats.JASP) flags="piecewise 0.61:0.12,1.0:0.92";;
            org.jellyfin.JellyfinServer) flags="piecewise 0.25:0.08,0.39:0.56,0.5:0.92";;
            org.js.nuclear.Nuclear) flags="piecewise 0.41:0.34,0.53:0.13,1.0:0.92";;
            org.jupyter.JupyterLab) flags="piecewise 0.46:0.92,0.55:0.77,0.59:0.7,0.89:0.13,0.91:0.15";;
            org.kde.akregator) flags="piecewise 0.63:0.12,1.0:0.92";;
            org.kde.ark) flags="piecewise 0.29:0.66,0.46:0.34,0.58:0.13,1.0:0.92";;
            org.kde.digikam) flags="piecewise 0.18:0.37,0.31:0.12,0.38:0.25,0.46:0.41,0.67:0.8";;
            org.kde.dolphin) flags="piecewise 0.35:0.26,0.36:0.24,0.41:0.14,0.42:0.12,0.91:0.92,1.0:0.92";;
            org.kde.elisa) flags="piecewise 0.2:0.21,0.22:0.17,0.25:0.13,0.28:0.18,0.29:0.2,0.31:0.24,0.32:0.26,0.42:0.45,0.59:0.77,0.63:0.85,0.67:0.92,0.8:0.92";;
            org.kde.filelight) flags="piecewise 0.31:0.37,0.44:0.12,0.59:0.4,1.0:0.92";;
            org.kde.gwenview) flags="piecewise 0.45:0.12,0.71:0.62,0.89:0.92";;
            org.kde.haruna) flags="piecewise 0.26:0.23,0.28:0.2,0.32:0.12,0.35:0.18,0.39:0.25,0.8:0.92";;
            org.kde.kalzium) flags="piecewise 0.25:0.9,0.41:0.5,0.45:0.35,0.55:0.45,0.56:0.45,0.71:0.08,1:0.08";;
            org.kde.kate) flags="piecewise 0.46:0.92,0.6:0.68,0.64:0.6,0.89:0.13,0.91:0.15";;
            org.kde.kcachegrind) flags="piecewise 0.25:0.92,0.35:0.88,0.36:0.86,0.37:0.84,0.44:0.71,0.47:0.65,0.6:0.41,0.75:0.12,1.0:0.59";;
            org.kde.kdenlive) flags="piecewise 0.25:0.23,0.31:0.12,0.35:0.2,0.38:0.25,0.42:0.33,0.45:0.39,0.47:0.42,0.51:0.5,0.7:0.86,0.71:0.88,0.73:0.92";;
            org.kde.kdiamond) flags="piecewise 0.43:0.92,0.58:0.72,0.59:0.7,0.64:0.6,0.89:0.13,0.91:0.15";;
            org.kde.kid3) flags="piecewise 0.49:0.82,0.6:0.61,0.86:0.12";;
            org.kde.knights) flags="piecewise 0.89:0.12,1:0.75";;
            org.kde.kpat) flags="piecewise 0.42:0.92,0.89:0.13,0.91:0.15";;
            org.kde.krecorder) flags="piecewise 0.43:0.12,1.0:0.92";;
            org.kde.krita) flags="piecewise 0.25:0.92,0.31:0.92,0.44:0.82,0.5:0.7,0.61:0.5,0.81:0.12,0.94:0.37";;
            org.kde.kteatime) flags="piecewise 0.58:0.13,0.74:0.43,1.0:0.92";;
            org.kde.ktorrent) flags="piecewise 0.35:0.13,0.53:0.58";;
            org.kde.okteta) flags="piecewise 0.31:0.12,0.35:0.2,0.38:0.25,0.4:0.29,0.48:0.44,0.65:0.77,1.0:0.92";;
            org.kde.okular) flags="piecewise 0.49:0.89,0.76:0.37,0.81:0.28,0.85:0.2,0.89:0.13,0.91:0.15";;
            org.kde.skanlite) flags="piecewise 0.25:0.92,0.28:0.92,0.31:0.92,0.35:0.92,0.38:0.92,0.4:0.92,0.6:0.68,0.64:0.6,0.89:0.13";;
            org.kde.tokodon) flags="piecewise 0.31:0.8,0.67:0.13,0.89:0.54";;
            org.kicad.KiCad) flags="piecewise 0.33:0.12,0.37:0.19,0.4:0.25,0.55:0.54,1.0:0.92";;
            org.libreoffice.LibreOffice.base) flags="piecewise 0.27:0.25,0.34:0.13,0.48:0.39,0.59:0.6,0.65:0.71,0.87:0.92";;
            org.libreoffice.LibreOffice.calc) flags="piecewise 0.43:0.32,0.47:0.24,0.48:0.22,0.53:0.13,0.61:0.27,0.83:0.68,0.94:0.89";;
            org.libreoffice.LibreOffice.draw) flags="piecewise 0.56:0.38,0.62:0.27,0.65:0.21,0.7:0.13,0.92:0.54,0.98:0.66";;
            org.libreoffice.LibreOffice.impress) flags="piecewise 0.38:0.31,0.41:0.25,0.43:0.21,0.48:0.12,0.79:0.71,1.0:0.92";;
            org.libreoffice.LibreOffice.math) flags="piecewise 0.32:0.3,0.33:0.28,0.37:0.21,0.42:0.13,0.73:0.72,0.86:0.92";;
            org.libreoffice.LibreOffice.startcenter) flags="piecewise 0.31:0.92,0.37:0.92,0.6:0.75,0.67:0.61,0.93:0.12";;
            org.libreoffice.LibreOffice.writer) flags="piecewise 0.36:0.29,0.4:0.21,0.45:0.12,0.55:0.31,0.76:0.71,1.0:0.92";;
            org.mixxx.Mixxx) flags="piecewise 0.31:0.12,0.38:0.25,0.57:0.61,0.78:0.92";;
            org.mozilla.Thunderbird) flags="piecewise 0.3:0.48,0.39:0.31,0.49:0.12,0.84:0.79,0.89:0.88";;
            org.mozilla.firefox) flags="piecewise 0.41:0.12,0.45:0.15,0.54:0.5,0.58:0.55,0.75:0.3,0.85:0.35,1:0.7";;
            org.nicotine_plus.Nicotine) flags="piecewise 0.59:0.45,0.7:0.08,0.75:0.25,0.76:0.28";;
            org.onlyoffice.desktopeditors) flags="piecewise 0.52:0.18,0.55:0.12,0.76:0.52";;
            org.openmw.OpenMW) flags="piecewise 0.46:0.62,0.47:0.59,0.62:0.08";;
            org.openmw.OpenMW.OpenCS) flags="piecewise 0.46:0.62,0.62:0.08";;
            org.openrgb.OpenRGB) flags="piecewise 0.31:0.12,0.33:0.16,0.39:0.27,0.5:0.48,0.62:0.71,0.7:0.86,0.76:0.92,0.84:0.92";;
            org.pitivi.Pitivi) flags="piecewise 0.17:0.29,0.21:0.25,0.24:0.21,0.26:0.19,0.27:0.19,0.75:0.63,0.89:0.63,0.96:0.63,1:0.63";;
            org.ppsspp.PPSSPP) flags="piecewise 0.56:0.08,0.65:0.6";;
            org.pulseaudio.pavucontrol) flags="piecewise 0.31:0.23,0.37:0.12,0.75:0.84";;
            org.qbittorrent.qBittorrent) flags="piecewise 0.38:0.12,0.75:0.82,1.0:0.92";;
            org.remmina.Remmina) flags="piecewise 0.49:0.92,0.54:0.92,1.0:0.12";;
            org.signal.Signal) flags="piecewise 0.45:0.92,0.73:0.63,1.0:0.12";;
            org.stellarium.Stellarium) flags="piecewise 0.52:0.65,0.62:0.46,0.71:0.28,0.8:0.13";;
            org.strawberrymusicplayer.strawberry) flags="piecewise 0.27:0.85,0.36:0.1,0.6:0.55";;
            org.torproject.torbrowser-launcher) flags="piecewise 0.23:0.13,1.0:0.92";;
            org.turbowarp.TurboWarp) flags="piecewise 0.45:0.13,0.51:0.24,0.56:0.33,1.0:0.92";;
            org.tuxfamily.hatari) flags="piecewise 0.37:0.22,0.41:0.08,0.44:0.18,0.46:0.25";;
            org.upscayl.Upscayl) flags="piecewise 0.24:0.88,0.31:0.7,0.52:0.1,0.71:0.32,0.77:0.4,1.0:0.05";;
            org.x.Warpinator) flags="piecewise 0.3:0.12,1.0:0.92";;
            org.xfce.settings.color) flags="piecewise 0.39:0.25,0.4:0.23,0.46:0.12,0.55:0.29,0.58:0.35,0.76:0.69";;
            org.xfce.settings.default-applications) flags="piecewise 0.58:0.13,0.62:0.2,0.66:0.28,1.0:0.92";;
            org.xfce.settings.editor) flags="piecewise 0.37:0.12,0.6:0.56,1.0:0.92";;
            org.xfce.settings.keyboard) flags="piecewise 0.25:0.23,0.28:0.18,0.31:0.12,0.35:0.2,0.38:0.25,0.89:0.92";;
            org.xfce.settings.manager) flags="piecewise 0.4:0.12,0.54:0.39,0.89:0.92,1.0:0.92";;
            org.xfce.xfwm4-tweaks) flags="piecewise 0.48:0.91,0.68:0.53,0.81:0.28,0.89:0.13,0.91:0.15,1.0:0.32";;
            p7zip) flags="piecewise 0.29:0.66,0.46:0.34,0.58:0.13,1.0:0.92";;
            peazip) flags="piecewise 0.3:0.9,0.42:0.5,0.76:0.08,0.77:0.08,1.0:0.03";;
            plex-media-player) flags="piecewise 0.25:0.13,0.29:0.2,0.32:0.26,0.74:0.92";;
            plexhometheater) flags="piecewise 0.25:0.13,0.29:0.2,0.32:0.26,0.74:0.92";;
            plexmediaplayer) flags="piecewise 0.25:0.13,0.29:0.2,0.32:0.26,0.74:0.92";;
            proton-mail) flags="piecewise 0.33:0.13,0.68:0.92";;
            proton-pass) flags="piecewise 0.38:0.12,0.61:0.71";;
            proton-vpn-logo) flags="piecewise 0.45:0.13,0.54:0.3,0.63:0.47,0.81:0.81";;
            pycharm-community) flags="piecewise 0.25:0.13,0.44:0.49,0.51:0.62,0.64:0.87,0.78:0.92,0.8:0.92,0.82:0.92,1.0:0.92";;
            pycharm-education) flags="piecewise 0.25:0.13,0.44:0.49,0.51:0.62,0.64:0.87,0.67:0.92,0.78:0.92,1.0:0.92";;
            pycharm-professional) flags="piecewise 0.25:0.13,0.44:0.49,0.51:0.62,0.64:0.87,0.67:0.92,0.78:0.92,1.0:0.92";;
            qdbusviewer) flags="piecewise 0.55:0.13,0.7:0.41,0.74:0.49,0.76:0.53,1.0:0.92";;
            qvidcap) flags="piecewise 0.25:0.54,0.38:0.29,0.4:0.25,0.47:0.12,0.52:0.21,0.61:0.39,0.66:0.48,0.81:0.77,0.85:0.84";;
            sh.cider.Cider) flags="piecewise 0.13:0.78,0.23:0.08";;
            signal-desktop-beta) flags="piecewise 0.45:0.92,0.73:0.63,1.0:0.12";;
            skanpage) flags="piecewise 0.31:0.12,0.35:0.2,0.38:0.25,0.48:0.44,0.56:0.6,0.63:0.73,0.78:0.92,0.86:0.92,1.0:0.92";;
            smartcode-stremio) flags="piecewise 0.23:0.23,0.26:0.17,0.29:0.12,0.38:0.29,0.42:0.37,1.0:0.92";;
            smb4k) flags="piecewise 0.62:0.12,1.0:0.92";;
            solstice-discord-discord) flags="piecewise 0.43:0.13,1.0:0.92";;
            solstice-microsoft-365-teams) flags="piecewise 0.37:0.13,0.4:0.17,0.43:0.23,0.54:0.44,1.0:0.92";;
            sublime-text-2) flags="piecewise 0.31:0.12,0.35:0.2,0.38:0.25,0.71:0.88";;
            sublime-text-3) flags="piecewise 0.31:0.12,0.35:0.2,0.38:0.25,0.71:0.88";;
            supertux2) flags="piecewise 0.31:0.12,0.38:0.25,0.42:0.33,1.0:0.92";;
            teams-for-linux) flags="piecewise 0.37:0.13,0.4:0.17,0.43:0.23,0.54:0.44,1.0:0.92";;
            tor-browser) flags="piecewise 0.23:0.13,1.0:0.92";;
            tor-browser-alpha) flags="piecewise 0.25:0.92,0.73:0.13";;
            tor-browser-nightly) flags="piecewise 0.25:0.62,0.44:0.13";;
            torbrowser) flags="piecewise 0.23:0.13,1.0:0.92";;
            turbowarp-desktop) flags="piecewise 0.45:0.13,0.51:0.24,0.56:0.33,1.0:0.92";;
            tv.plex.PlexDesktop) flags="piecewise 0.25:0.13,0.29:0.2,0.32:0.26,0.74:0.92";;
            us.zoom.Zoom) flags="piecewise 0.54:0.13,1.0:0.92";;
            viewnior) flags="piecewise 0.38:0.53,0.46:0.38,0.6:0.12,0.67:0.26,0.68:0.28,0.85:0.6,1.0:0.88";;
            visual-studio-code) flags="piecewise 0.37:0.79,0.46:0.49,0.57:0.11,0.58:0.08";;
            vivaldi-stable) flags="piecewise 0.29:0.28,0.38:0.13,1.0:0.92";;
            vmware-workstation) flags="piecewise 0.37:0.29,0.41:0.22,0.46:0.12,0.49:0.17,0.52:0.23,0.59:0.36,0.88:0.91";;
            vscode-insiders) flags="piecewise 0.38:0.56,0.5:0.33,0.61:0.12";;
            vscodium-insiders) flags="piecewise 0.58:0.72,0.89:0.13,0.91:0.15";;
            vuescan) flags="piecewise 0.25:0.92,0.28:0.92,0.31:0.92,0.35:0.92,0.38:0.92,0.4:0.92,0.6:0.68,0.64:0.6,0.89:0.13";;
            webcamoid) flags="piecewise 0.43:0.92,0.55:0.77,0.65:0.58,0.89:0.13,0.91:0.15";;
            wine-uninstaller) flags="piecewise 0.26:0.12,0.35:0.29,1.0:0.92";;
            winetricks) flags="piecewise 0.26:0.12,0.67:0.38,1.0:0.92";;
            ws.openarena.OpenArena) flags="piecewise 0.23:0.12,0.27:0.19,0.31:0.27,0.61:0.84";;
            xarchiver) flags="piecewise 0.29:0.66,0.46:0.34,0.58:0.13,1.0:0.92";;
            xnviewmp) flags="piecewise 0.48:0.37,0.61:0.12,1.0:0.86";;
            xterm) flags="piecewise 0.26:0.25,0.31:0.08,0.38:0.32,0.43:0.49,0.62:0.92";;
            xterm-color) flags="piecewise 0.26:0.25,0.31:0.08,0.38:0.32,0.43:0.49,0.62:0.92";;
            xviewer) flags="piecewise 0.38:0.53,0.46:0.38,0.6:0.12,0.67:0.26,0.68:0.28,0.85:0.6,1.0:0.88";;
            zed) flags="piecewise 0.25:0.23,0.28:0.18,0.31:0.12,0.38:0.25,0.45:0.39,0.89:0.92";;
            zoom-desktop) flags="piecewise 0.54:0.13,1.0:0.92";;
            zoom-icon) flags="piecewise 0.54:0.13,1.0:0.92";;
            com.warlordsoftwares.youtube-downloader-4ktube) flags="piecewise 0.31:0.08,0.41:0.3,0.69:0.7,0.99:0.9";;
            dev.edfloreshz.Calculator) flags="piecewise 0.16:0.88,0.42:0.65,0.66:0.45,0.89:0.08";;
            fm.helio.Workstation) flags="piecewise 0.24:0.08,0.47:0.3,0.69:0.62,0.88:0.9";;
            io.github.Faugus.faugus-launcher) flags="piecewise 0.24:0.88,0.42:0.65,0.67:0.45,0.91:0.08";;
            io.github.alainm23.planify) flags="piecewise 0.25:0.88,0.5:0.65,0.68:0.45,0.97:0.08";;
            moe.launcher.the-honkers-railway-launcher) flags="piecewise 0.18:0.75,0.38:0.08,0.62:0.45,0.91:0.62";;
            one.ablaze.floorp) flags="piecewise 0.14:0.08,0.4:0.3,0.64:0.65,0.9:0.9";;
            org.freeorion.FreeOrion) flags="piecewise 0.24:0.08,0.42:0.3,0.68:0.45,0.87:0.45";;
            org.godotengine.GodotSharp) flags="piecewise 0.25:0.9,0.51:0.08,0.68:0.35,0.97:0.6";;
            org.kde.amarok) flags="piecewise 0.28:0.08,0.47:0.3,0.71:0.55,0.86:0.85";;
            Superposition) flags="piecewise 0.765:0.08";;
            Superposition-alt) flags="piecewise 0.765:0.08";;
            antconc) flags="piecewise 0.765:0.08";;
            application-sweethome3d) flags="piecewise 0.765:0.08";;
            appointment-soon) flags="piecewise 0.141:0.88,0.373:0.62,0.612:0.4,0.922:0.08";;
            arch-update-blue) flags="piecewise 0.765:0.08";;
            arch-update_updates-available-blue) flags="piecewise 0.765:0.08";;
            audacious-alt) flags="piecewise 0.765:0.08";;
            ca.desrt.dconf-editor.Devel) flags="piecewise 0.48:0.91,0.52:0.83,0.61:0.66,0.71:0.47,0.8:0.3,0.89:0.13,0.99:0.3";;
            calf_plugin) flags="piecewise 0.765:0.08";;
            classicube) flags="piecewise 0.765:0.08";;
            com.microsoft.Teams) flags="piecewise 0.353:0.08,0.533:0.4,0.627:0.62,0.949:0.88";;
            deadbeef-alt) flags="piecewise 0.765:0.08";;
            dev.warp.Warp) flags="piecewise 0.765:0.08";;
            diagnostics) flags="piecewise 0.765:0.08";;
            dialog-cancel) flags="piecewise 0.765:0.08";;
            dialog-information) flags="piecewise 0.765:0.08";;
            document-new) flags="piecewise 0.765:0.08";;
            emblem-music-symbolic) flags="piecewise 0.765:0.08";;
            fedy) flags="piecewise 0.765:0.08";;
            firefox.alt) flags="piecewise 0.765:0.08";;
            garden.jamie.Morphosis) flags="piecewise 0.133:0.88,0.388:0.62,0.667:0.4,0.933:0.08";;
            gcr-viewer) flags="piecewise 0.765:0.08";;
            gnome-disks-state-standby) flags="piecewise 0.765:0.08";;
            goa-account-exchange) flags="piecewise 0.36:0.27,0.44:0.12,0.53:0.29,0.6:0.43,0.64:0.5,0.78:0.77,0.8:0.81,0.99:0.92";;
            goa-account-fedora) flags="piecewise 0.57:0.91,0.66:0.74,0.68:0.71,0.87:0.34,0.99:0.12";;
            goa-account-ms365) flags="piecewise 0.37:0.92,0.46:0.92,0.48:0.92,0.49:0.92,0.5:0.92,0.52:0.92,0.54:0.92,0.56:0.92,0.58:0.9,0.64:0.78,0.71:0.65,0.99:0.12";;
            graphics-viewer-document) flags="piecewise 0.05:0.92,0.3:0.92,0.46:0.92,0.47:0.92,0.54:0.92,0.61:0.84,0.71:0.65,0.77:0.53,0.8:0.48,0.89:0.31,0.99:0.12";;
            gs_icon) flags="piecewise 0.765:0.08";;
            help-about) flags="piecewise 0.14:0.08";;
            help-contents) flags="piecewise 0.765:0.08";;
            ibus-m17n) flags="piecewise 0.32:0.9,0.53:0.5,0.54:0.49,0.56:0.45,0.65:0.28,0.67:0.24,0.7:0.18,0.72:0.14,0.73:0.12,0.79:0.23,0.83:0.31";;
            ibus-setup-m17n) flags="piecewise 0.765:0.08";;
            icon-task-list) flags="piecewise 0.765:0.08";;
            island2localsend) flags="piecewise 0.478:0.08,0.651:0.4,0.796:0.62,0.976:0.88";;
            kate-alt) flags="piecewise 0.765:0.08";;
            nm-device-wired) flags="piecewise 0.14:0.08";;
            nm-no-connection) flags="piecewise 0.14:0.08";;
            korgac) flags="piecewise 0.24:0.92,0.31:0.92,0.34:0.92,0.44:0.92,0.52:0.83,0.53:0.81,0.57:0.74,0.78:0.34,0.89:0.13,0.9:0.13,0.97:0.26,0.99:0.3";;
            system-run) flags="piecewise 0.4:0.92,0.58:0.9,0.61:0.84,0.62:0.82,0.67:0.72,0.8:0.48,0.81:0.46,0.87:0.34,0.89:0.31,0.99:0.12";;
            tools-check-spelling) flags="piecewise 0.14:0.08";;
            tools) flags="piecewise 0.14:0.08";;
            map-globe) flags="piecewise 0.14:0.08";;
            org.fedoraproject.AnacondaInstaller) flags="piecewise 0.48:0.92,0.57:0.91,0.71:0.65,0.8:0.48,0.89:0.31,0.99:0.12";;
            xfce4_xicon1) flags="piecewise 0.57:0.09";;
            kdump) flags="piecewise 0.71:0.09";;
            rygel-full) flags="piecewise 0.15:0.44,0.26:0.09";;
            org.freedesktop.Passim) flags="piecewise 0.52:0.92,0.61:0.92,0.71:0.71,0.8:0.4,0.89:0.09,0.99:0.41";;
            libreoffice-basic) flags="piecewise 0.24:0.92,0.33:0.92,0.42:0.92,0.52:0.83,0.53:0.81,0.6:0.68,0.61:0.66,0.89:0.13,0.99:0.3";;
            scrcpy) flags="piecewise 0.34:0.13,0.43:0.28,0.61:0.63,0.73:0.85,0.75:0.89,0.8:0.92,0.89:0.92,0.99:0.92";;
            satty) flags="piecewise 0.5:0.26,0.55:0.09";;
            rofi) flags="piecewise 0.05:0.92,0.14:0.92,0.24:0.92,0.33:0.92,0.51:0.92,0.67:0.72,0.71:0.65,0.76:0.55,0.79:0.5,0.8:0.48,0.89:0.31,0.99:0.12";;
            koi) flags="piecewise 0.05:0.13,0.14:0.3,0.24:0.49,0.41:0.81,0.43:0.85,0.5:0.92,0.57:0.92,0.58:0.92,0.6:0.92";;
            pacseek-alt-1) flags="piecewise 0.24:0.13,0.33:0.3,0.89:0.92,0.99:0.92";;
            pacseek-alt-2) flags="piecewise 0.24:0.13,0.33:0.3,0.89:0.92,0.99:0.92";;
            pacseek-alt-3) flags="piecewise 0.24:0.13,0.33:0.3,0.89:0.92,0.99:0.92";;
            org.gnome.Settings-about) flags="piecewise 0.14:0.08";;
            org.gnome.Settings-applications) flags="piecewise 0.22:0.1";;
            org.gnome.Settings-bluetooth) flags="piecewise 0.22:0.1";;
            org.gnome.Settings-file-history) flags="piecewise 0.14:0.08";;
            org.gnome.Settings-location) flags="piecewise 0.14:0.08";;
            org.gnome.Settings-microphone) flags="piecewise 0.14:0.08";;
            org.gnome.Settings-moblie-network) flags="piecewise 0.22:0.1";;
            org.gnome.Settings-multitasking) flags="piecewise 0.14:0.08";;
            org.gnome.Settings-printers) flags="piecewise 0.14:0.08";;
            org.gnome.Settings-screen-lock) flags="piecewise 0.14:0.08";;
            org.gnome.Settings-thunderbolt) flags="piecewise 0.14:0.08";;
            org.gnome.Settings-wacom) flags="piecewise 0.22:0.1";;
            preferences-desktop-apps) flags="piecewise 0.22:0.1";;
            preferences-desktop-appearance) flags="piecewise 0.22:0.1";;
            preferences-desktop-sharing) flags="piecewise 0.14:0.08";;
            preferences-system-details) flags="piecewise 0.24:0.1";;
            preferences-system-devices) flags="piecewise 0.24:0.1";;
            preferences-region-and-language) flags="piecewise 0.14:0.08";;
            preferences-power-and-battery) flags="piecewise 0.22:0.1";;
            preferences-wired) flags="piecewise 0.14:0.08";;
            preferences-appearance) flags="piecewise 0.14:0.08";;
            preferences-time-and-language) flags="piecewise 0.14:0.08";;
            preferences-displays) flags="piecewise 0.22:0.1";;
            preferences-date-and-time) flags="piecewise 0.14:0.08";;
            preferences-mouse) flags="piecewise 0.14:0.08";;
            page.kramo.Cartridges) flags="piecewise 0.039:0.88,0.302:0.4,0.498:0.08,0.733:0.62";;
            zuno) flags="piecewise 0.004:0.88,0.373:0.62,0.663:0.4,0.980:0.08";;
            org.gnome.Settings-removable-media) flags="piecewise 0.22:0.1";;
            preferences-touchpad) flags="piecewise 0.22:0.1";;
            scanner-small) flags="piecewise 0.22:0.1";;
            preferences-vpn) flags="piecewise 0.14:0.08";;
            zorin-appearance) flags="piecewise 0.52:0.08";;
            notifications-applet) flags="piecewise 0.14:0.08";;
            supertuxkart-old) flags="piecewise 0.180:0.08,0.353:0.4,0.624:0.62,0.843:0.88";;
            mendeley-reference-manager) flags="piecewise 0.204:0.08,0.741:0.62,0.976:0.88";;
            snapper-tools) flags="piecewise 0.46:0.82,0.55:0.52,0.56:0.48,0.58:0.42,0.65:0.18,0.67:0.11,0.68:0.08";;
            luanti-alt) flags="piecewise 0.22:0.92,0.24:0.92,0.29:0.92,0.36:0.81,0.51:0.53,0.52:0.51,0.59:0.38,0.61:0.34,0.67:0.23,0.73:0.13,0.87:0.39";;
            top_bar) flags="piecewise 0.133:0.88,0.267:0.61,0.404:0.35,0.765:0.08";;
            piavpn) flags="piecewise 0.44:0.37,0.5:0.16,0.52:0.1,0.6:0.34";;
            xppentablet) flags="piecewise 0.051:0.08";;
            org.gtk.Shaper) flags="piecewise 0.24:0.92,0.34:0.92,0.39:0.92,0.48:0.92,0.61:0.84,0.71:0.65,0.8:0.48,0.89:0.31,0.99:0.12";;
            org.gtk.Shaper.Devel) flags="piecewise 0.05:0.92,0.14:0.92,0.24:0.92,0.34:0.92,0.39:0.92,0.48:0.92,0.79:0.5,0.86:0.36,0.88:0.33,0.89:0.31,0.99:0.12";;
            separator) flags="piecewise 0.42:0.09";;
            media-eq) flags="piecewise 0.173:0.4,0.310:0.62,0.502:0.88,0.667:0.08";;
            occt) flags="piecewise 0.106:0.4,0.345:0.62,0.494:0.88,0.678:0.08";;
            org.freedesktop.Xwayland) flags="piecewise 0.165:0.62,0.267:0.4,0.506:0.88,0.671:0.08";;
            preferences-dock) flags="piecewise 0.157:0.88,0.290:0.4,0.506:0.62,0.671:0.08";;
            preferences-input-devices) flags="piecewise 0.118:0.62,0.322:0.4,0.506:0.88,0.678:0.08";;
            preferences-panel) flags="piecewise 0.129:0.62,0.271:0.4,0.502:0.88,0.659:0.08";;
            spacer) flags="piecewise 0.102:0.62,0.314:0.4,0.514:0.88,0.647:0.08";;
            start-here-backup) flags="piecewise 0.090:0.4,0.310:0.62,0.486:0.88,0.659:0.08";;
            system-tray) flags="piecewise 0.125:0.4,0.333:0.62,0.478:0.88,0.690:0.08";;
            task-list) flags="piecewise 0.149:0.4,0.341:0.62,0.490:0.88,0.694:0.08";;
            zorin-os-upgrader) flags="piecewise 0.090:0.62,0.310:0.4,0.490:0.88,0.690:0.08";;
            *)                               flags="";;
        esac
        printf '%s\t%s\n' "$src" "$flags" >> "$jobs_file"
    done
    if ! python3 "$generator" --dark "$target_hex" --light "$on_primary_hex" --radius 0.5 \
        --min-t 0.05 --force --autoscale --outdir "$target_apps" --jobs "$jobs_file"; then
        rm -f -- "$target_apps/"*.mono.svg
        echo "grad_icon: duotone icon generation failed; state was not updated" >&2
        exit 1
    fi
    rm -f -- "$jobs_file"
    jobs_file=""
    # mono-icons.py outputs <name>.mono.svg — rename to the canonical icon name.
    for src in "$target_apps/"*.mono.svg; do
        [[ -f "$src" ]] || continue
        if ! mv -f -- "$src" "${src%.mono.svg}.svg"; then
            echo "grad_icon: failed to install generated icon $src" >&2
            exit 1
        fi
    done
fi

# ── 7. Rebuild icon cache, then atomically record successful state ───────────
if ! gtk-update-icon-cache -f -t "$mono_theme"; then
    echo "grad_icon: failed to rebuild icon cache; state was not updated" >&2
    exit 1
fi
mkdir -p -- "$(dirname -- "$state")" || {
    echo "grad_icon: cannot create state directory" >&2
    exit 1
}
state_tmp=$(mktemp "${state}.tmp.XXXXXX") || {
    echo "grad_icon: cannot create temporary state file" >&2
    exit 1
}
if ! printf '%s\n%s\n' "$target_hex" "$on_primary_hex" > "$state_tmp"; then
    echo "grad_icon: cannot write temporary state file" >&2
    exit 1
fi
if ! mv -f -- "$state_tmp" "$state"; then
    echo "grad_icon: cannot commit state file" >&2
    exit 1
fi
state_tmp=""
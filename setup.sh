#!/usr/bin/env bash
# Turns a fresh Arch system into a Paper desktop on niri. `./run.sh setup` runs it; safe to run again.
#   setup.sh KEYBOARD [GROUP...]   e.g. setup.sh us,eg everyday office
# Groups: everyday office chat help printing developer gaming
# Needs Mantle, and the multilib and Chaotic-AUR repositories. Settings a person already has stay as they are.
set -euo pipefail
here=$(dirname "$(readlink -f "$0")")
die() { echo "$*" >&2; exit 1; }

core=(
    niri xwayland-satellite xdg-desktop-portal-gnome xdg-desktop-portal-gtk xdg-terminal-exec xdg-user-dirs xdg-utils
    gnome-keyring libsecret polkit upower power-profiles-daemon wl-clipboard wl-clip-persist libnotify dconf fwupd
    slurp gpu-screen-recorder gammastep brightnessctl playerctl sound-theme-freedesktop pacman-contrib yay
    nautilus sshfs alacritty fish
    papirus-icon-theme adw-gtk-theme breeze qt6ct-kde bibata-cursor-theme
    noto-fonts noto-fonts-emoji noto-fonts-extra ttf-liberation ttf-scheherazade-new ttf-cascadia-code-nerd
)
declare -A groups=(
    [everyday]="google-chrome loupe papers gnome-calculator gnome-text-editor file-roller 7zip unrar mpv mpv-mpris
        ffmpegthumbnailer gnome-disk-utility mission-center gvfs-mtp gvfs-smb"
    [office]="wordcraft gridcraft deckcraft ttf-ms-fonts"
    [chat]="telegram-desktop zoom thunderbird"
    [help]="rustdesk"
    [printing]="cups cups-pk-helper system-config-printer nss-mdns simple-scan sane-airscan ipp-usb
        gutenprint foomatic-db-engine foomatic-db"
    [developer]="neovim github-cli git-lfs ripgrep fd fzf jq bat eza zoxide starship just clang
        podman podman-compose podman-docker rustup uv pnpm fnm zed"
    [gaming]="steam gamemode lib32-gamemode mangohud heroic-games-launcher-bin"
)

[ "$(id -u)" = 0 ] || die "run it as root"
user=${SUDO_USER:?run it through sudo, as the person who will use the desktop}
home=$(getent passwd "$user" | cut -d: -f6)
keyboard=${1:-}
[[ "$keyboard" =~ ^[a-z]+(,[a-z]+)*$ ]] || { sed -n '2,5s/^# \?//p' "$0"; exit 2; }
shift
packages=("${core[@]}")
for group in "$@"; do
    [[ -v groups[$group] ]] || die "No group called '$group'. There are: ${!groups[*]}"
    read -rd '' -a more <<<"${groups[$group]}" || true
    packages+=("${more[@]}")
done
picked() { [[ " $picks " == *" $1 "* ]]; }
picks=$*
mantle=$(command -v mantle) || die "Install Mantle first (mantle-bin in the AUR)."

if picked gaming; then
    # Steam takes any 32-bit Vulkan driver, and pacman's first pick can be another card's.
    for gpu in intel radeon; do
        ! pacman -Qq "vulkan-$gpu" &>/dev/null || packages+=("lib32-vulkan-$gpu")
    done
    [[ "${packages[*]}" == *lib32-vulkan-* ]] || pacman -T lib32-vulkan-driver >/dev/null || packages+=(lib32-vulkan-nouveau)
fi
pacman -S --needed --noconfirm "${packages[@]}"

# Only `enable`: the installer runs this in a chroot, where nothing can start.
systemctl enable power-profiles-daemon
if picked printing; then
    systemctl enable cups.socket avahi-daemon
    # Finds network printers by their .local names.
    grep -q mdns /etc/nsswitch.conf || sed -i '/^hosts:/s/ resolve/ mdns_minimal [NOTFOUND=return] resolve/' /etc/nsswitch.conf
fi
if picked everyday; then
    [ -e /etc/xdg/mimeapps.list ] || {
        echo '[Default Applications]'
        printf '%s=google-chrome.desktop\n' text/html x-scheme-handler/http x-scheme-handler/https
        printf 'image/%s=org.gnome.Loupe.desktop\n' png jpeg gif webp avif heic bmp tiff svg+xml
        printf 'video/%s=mpv.desktop\n' mp4 x-matroska webm quicktime x-msvideo mpeg
        printf '%s=org.gnome.Papers.desktop\n' application/pdf
        printf '%s=org.gnome.TextEditor.desktop\n' text/plain
    } >/etc/xdg/mimeapps.list
fi
if picked help; then
    systemctl enable rustdesk
fi

# Changing the login password must change the keyring's too, or it asks for the old one at every login.
grep -q pam_gnome_keyring /etc/pam.d/passwd || echo 'password	optional	pam_gnome_keyring.so' >>/etc/pam.d/passwd

# Defaults a person can still change. No minimise button: niri has nowhere to minimise to, and Chrome's
# then swallows clicks.
install -Dm644 /dev/stdin /etc/dconf/db/local.d/00-paper <<'CONF'
[org/gnome/desktop/interface]
cursor-theme='Bibata-Modern-Classic'
icon-theme='Papirus'
gtk-theme='adw-gtk3'

[org/gnome/desktop/wm/preferences]
button-layout='appmenu:close'
CONF
[ -e /etc/dconf/profile/user ] || install -Dm644 /dev/stdin /etc/dconf/profile/user <<<$'user-db:user\nsystem-db:local'
dconf update

pins='"org.gnome.Nautilus"'
! picked office || pins+=', "ai.storyteller.wordcraft", "ai.storyteller.gridcraft"'
! picked chat || pins+=', "org.telegram.desktop"'
! picked everyday || pins="\"google-chrome\", $pins"

runuser -u "$user" -- env HOME="$home" XDG_CONFIG_HOME="$home/.config" bash -s -- "$here" "$keyboard" "$pins" "$picks" <<'USER'
set -euo pipefail
state=$HOME/.local/state/paper-shell/state.json
if [ ! -e "$state" ]; then
    # What someone new should not have to find: Paper itself keeps these off, silent or hourly.
    seed() { install -Dm600 /dev/stdin "$(dirname "$state")/$1.json" <<<"$2"; }
    seed state "{\"pinned\": [$3], \"menu_pinned\": [$3]}"
    seed state-lock '{"idle": {"v": 2, "enabled": true, "battery": {"lock_sec": 300, "dpms_sec": 300}}}'
    seed state-nightlight '{"enabled": true, "schedule": "times"}'
    seed state-settings '{"notification_sounds": {"normal": "message", "critical": "dialog-warning"}}'
    seed state-updates '{"interval": 86400}'
    seed state-welcome '{"explain_night": true, "explain_lock": true}'
fi
config=$HOME/.config
mkdir -p "$config/niri" "$HOME/Pictures/Wallpapers" "$HOME/Pictures/Screenshots"
xdg-user-dirs-update
grep -qs QT_QPA_PLATFORMTHEME "$HOME/.profile" || echo 'export QT_QPA_PLATFORMTHEME=qt6ct' >>"$HOME/.profile"
# Chromium only looks for the keyring on desktops it knows, and niri is not one.
for app in chrome electron; do
    grep -qs password-store "$config/$app-flags.conf" || echo '--password-store=gnome-libsecret' >>"$config/$app-flags.conf"
done
[ -e "$config/niri/config.kdl" ] || {
    echo '// Paper keeps its shortcuts and window rules in this file and updates them.'
    echo "include \"$1/niri.kdl\""
    echo
    echo '// Your own settings go below. The same shortcut or setting here wins over Paper'"'"'s.'
    echo 'input {'
    echo '    keyboard {'
    echo '        xkb {'
    echo "            layout \"$2\""
    [[ "$2" != *,* ]] || echo '            options "grp:alt_shift_toggle"'
    echo '        }'
    echo '    }'
    echo '}'
} >"$config/niri/config.kdl"
if [[ " $4 " == *" help "* ]]; then
    # They accept each session with a click; reading the screen directly skips the portal's own question. The
    # service follows this file, not root's, and resets one that lacks any of the first four keys.
    rustdesk=$config/rustdesk/RustDesk2.toml
    [ -e "$rustdesk" ] || install -Dm600 /dev/stdin "$rustdesk" <<'CONF'
rendezvous_server = ''
nat_type = 0
serial = 0
unlock_pin = ''

[options]
CONF
    grep -q approve-mode "$rustdesk" || sed -i "/^\[options\]/a approve-mode = 'click'\nallow-drm-capture = 'Y'" "$rustdesk"
fi
"$1/run.sh" autoupdate
USER

# Last, so it sees every service enabled above.
"$here/login/setup.sh" install "$mantle"

#!/usr/bin/env bash
# Makes this the login screen from the next boot, through greetd, and removes Ly. `../run.sh login` runs it.
# Everything it installs is a root-owned copy: whoever can edit it can run commands as anyone who logs in.
#   setup.sh install   set it up; run again to copy a newer version, as the desktop's note does through pkexec
#   setup.sh off       log in on the text console from the next boot
set -euo pipefail
here=$(dirname "$(readlink -f "$0")")
[ "$(id -u)" = 0 ] || { echo "run it as root" >&2; exit 1; }
root=/usr/local/lib/paper-login

# Replaces one file in one step: a power cut or a full disk leaves the old one.
put() {
    install -m644 "$1" "$2.new"
    sync -f "$2.new"
    mv -f "$2.new" "$2"
}

# `current` links to one of the folders `a` and `b`, each a whole login screen with its own Mantle. A new one is built and
# checked in the other folder, then the link moves in one step, so whatever stops this leaves the old screen working.
install_files() {
    local owner built new=a
    owner=${SUDO_USER:-$(id -nu "${PKEXEC_UID:?run it through sudo, as the person whose wallpaper it follows}")}
    built=$(dirname "$(readlink -f /usr/bin/mantle)")
    grep -q 'not starting as a greeter' "$built/mantle" || { echo "The login screen needs Mantle 0.20.0 or newer." >&2; exit 1; }
    command -v niri >/dev/null || command -v Hyprland >/dev/null || { echo "The login screen needs niri or Hyprland." >&2; exit 1; }
    pacman -Q greetd >/dev/null 2>&1 || pacman -S --noconfirm greetd

    install -d -m755 "$root"
    exec 9<"$root"
    flock -n 9 || { echo "It is already being updated." >&2; exit 1; }
    [ "$(readlink "$root/current")" != a ] || new=b
    new=$root/$new
    rm -rf "$new"
    install -Dm755 -t "$new/engine" "$built/mantle" "$built/mantle-renderer"
    # The two must match, and pacman replaces them one by one.
    [ ! -e /var/lib/pacman/db.lck ] || { echo "Another update is running. Try again when it ends." >&2; exit 1; }
    mkdir "$new/mantle"
    cp -RL "$here"/{shell.lua,synced.lua,theme.lua,version.lua,fonts.conf,fonts,img,components,lib,modules,shaders} "$new/mantle"
    cp "$here"/system/{niri.kdl,hyprland.lua} "$new"
    install -m755 "$here/system/start" "$new/start"
    chown -R root:root "$new"
    chmod -R u=rwX,go=rX "$new"

    install -d -m755 /var/lib/greeter
    install -d -o greeter -g greeter /var/lib/greeter/state
    [ "$(getent passwd greeter | cut -d: -f6)" = /var/lib/greeter ] || usermod -d /var/lib/greeter greeter
    # What this machine starts in everyone's session, such as a dictation service, only fails in this one.
    local masks=/var/lib/greeter/.config/systemd/user unit
    rm -rf "$masks"
    install -d -m755 "$masks"
    for unit in xdg-desktop-portal.service /etc/systemd/user/*.target.wants/*.service; do
        [ "${unit##*/}" = "*.service" ] || ln -sf /dev/null "$masks/${unit##*/}"
    done
    install -d -m755 -o "$owner" -g "$(id -gn "$owner")" /var/lib/paper-login
    runuser -u greeter -- env -i HOME=/var/lib/greeter PATH=/usr/bin GREETD_SOCK=none \
        FONTCONFIG_FILE="$new/mantle/fonts.conf" "$new/engine/mantle" check -c "$new/mantle"
    # With a config it refuses, niri starts its own default one: no login screen.
    ! command -v niri >/dev/null || niri validate -c "$new/niri.kdl"

    put "$here/system/pam" /etc/pam.d/greetd
    sync -f "$new"
    ln -sfn "${new##*/}" "$root/current.new"
    mv -T "$root/current.new" "$root/current"
    sync -f "$root"
    # Last: from here greetd starts the link. The folders an older Paper used stay, for a greetd still running on them.
    put "$here/system/config.toml" /etc/greetd/config.toml
}

switch_over() {
    # greetd first: another display manager makes this fail, and then Ly stays. Neither step touches what
    # runs now, so the open desktop stays up; stopping Ly would close it.
    systemctl enable greetd
    if pacman -Q ly >/dev/null 2>&1; then
        local unit
        for unit in /etc/systemd/system/*.wants/ly@*.service /etc/systemd/system/*.wants/ly.service; do
            [ ! -L "$unit" ] || systemctl disable "${unit##*/}"
        done
        pacman -Rns --noconfirm ly
        rm -rf /etc/ly # the last login, which Ly wrote itself
    fi
}

case ${1:-} in
    install)
        install_files
        switch_over
        echo "Done. Reboot to use it. Do not just log out: the old login screen can no longer log anyone in."
        echo "If it does not: Ctrl+Alt+F3, log in, then run '$(dirname "$here")/run.sh login off' and reboot."
        ;;
    off) systemctl disable greetd ;;
    *) sed -n '2,5s/^# \?//p' "$0"; exit 2 ;;
esac

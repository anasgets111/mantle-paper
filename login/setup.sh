#!/usr/bin/env bash
# Makes this the login screen from the next boot, through greetd, and removes Ly. `../run.sh login` runs it.
# Everything it installs is a root-owned copy: whoever can edit it can run commands as anyone who logs in.
#   setup.sh install MANTLE   set it up; run again to copy a newer version
#   setup.sh off              log in on the text console from the next boot
set -euo pipefail
here=$(dirname "$(readlink -f "$0")")
[ "$(id -u)" = 0 ] || { echo "run it as root" >&2; exit 1; }
engine=/usr/local/lib/mantle-greeter
etc=/etc/greetd

install_files() {
    local owner built
    owner=${SUDO_USER:?run it through sudo, as the person whose wallpaper it follows}
    built=$(dirname "$(readlink -f "${1:?the path of the mantle binary to install}")")
    grep -q 'not starting as a greeter' "$built/mantle" || { echo "The login screen needs Mantle 0.20.0 or newer." >&2; exit 1; }
    command -v niri >/dev/null || command -v Hyprland >/dev/null || { echo "The login screen needs niri or Hyprland." >&2; exit 1; }
    pacman -S --needed --noconfirm greetd
    install -Dm755 -t "$engine.new" "$built/mantle" "$built/mantle-renderer"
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

    # Checked beside the old one, then swapped, so a broken edit never replaces a working screen.
    local new=$etc/mantle.new
    rm -rf "$new"
    mkdir "$new"
    cp -rL "$here"/{shell.lua,synced.lua,theme.lua,fonts.conf,fonts,img,components,lib,modules,shaders} "$new"
    chown -R root:root "$new"
    chmod -R u=rwX,go=rX "$new"
    runuser -u greeter -- env -i HOME=/var/lib/greeter PATH=/usr/bin GREETD_SOCK=none \
        FONTCONFIG_FILE="$new/fonts.conf" "$engine.new/mantle" check -c "$new"
    install -d -m755 "$engine"
    mv -f "$engine.new"/* "$engine"
    rmdir "$engine.new"
    rm -rf "$etc/mantle"
    mv "$new" "$etc/mantle"
    install -m644 -t "$etc" "$here"/system/{niri.kdl,hyprland.lua,config.toml}
    install -m755 "$here/system/start" "$etc/start"
    install -m644 "$here/system/pam" /etc/pam.d/greetd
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
        install_files "${2:-}"
        switch_over
        echo "Done. Reboot to use it. Do not just log out: the old login screen can no longer log anyone in."
        echo "If it does not: Ctrl+Alt+F3, log in, then run '$(dirname "$here")/run.sh login off' and reboot."
        ;;
    off) systemctl disable greetd ;;
    *) sed -n '2,5s/^# \?//p' "$0"; exit 2 ;;
esac

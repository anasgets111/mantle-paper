#!/bin/sh
# Start the paper shell with the bundled fonts visible to fontconfig.
# Usage: ./run.sh [check|update|autoupdate|login|setup]   PAPER_OUTPUT=<connector> pins every panel to one output.
here=$(cd "$(dirname "$0")" && pwd)
export FONTCONFIG_FILE="$here/fonts.conf"
# Mantle opens terminal apps (Neovim) only when this is set.
export TERMINAL="${TERMINAL:-xdg-terminal-exec}"
case "$1" in
check)
    ! command -v niri >/dev/null || niri validate -c "$here/niri.kdl" 2>/dev/null || { echo "niri.kdl is broken" >&2; exit 1; }
    exec mantle -c "$here" check
    ;;
setup)
    shift
    exec sudo "$here/setup.sh" "$@"
    ;;
login)
    sudo "$here/login/setup.sh" "${2:-install}" "$(command -v mantle)" || exit
    # A running shell reloads, which copies its wallpaper to the login screen.
    touch "$here/lib/login_picture.lua"
    exit
    ;;
update)
    # Check the new version in a copy first: one that needs a newer Mantle would not start at the next login.
    set -e
    [ "$(df --output=avail -k "$HOME" | tail -n 1)" -gt 5242880 ] ||
        notify-send -u critical "The disk is almost full" "Delete files you don't need, or updates will stop." || true
    # yay never removes old downloads and built packages.
    find "${XDG_CACHE_HOME:-$HOME/.cache}/yay/mantle-bin" -maxdepth 1 -type f -name 'mantle-*.tar.*' -mtime +14 -delete 2>/dev/null || true
    skipped() { notify-send "Paper was not updated" "$1" || true; exit 1; }
    # Right after waking there is no network yet, and a failed run is not repeated until the next day.
    until git -C "$here" fetch -q; do sleep 60; done
    new=$(mktemp -d)
    trap 'git -C "$here" worktree remove --force "$new"' EXIT
    git -C "$here" worktree add -q --detach "$new" '@{upstream}'
    "$new/run.sh" check >/dev/null || skipped "The new version needs a newer Mantle or niri. Update the system first."
    git -C "$here" merge --ff-only '@{upstream}' || skipped "Its files were changed on this computer."
    exit
    ;;
autoupdate)
    set -e
    units="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
    mkdir -p "$units"
    cat >"$units/paper-update.service" <<EOF
[Unit]
Description=Update the paper shell

[Service]
Type=oneshot
ExecStart="$here/run.sh" update
EOF
    cat >"$units/paper-update.timer" <<EOF
[Unit]
Description=Update the paper shell daily

[Timer]
OnCalendar=daily
RandomizedDelaySec=10min
Persistent=true

[Install]
WantedBy=timers.target
EOF
    # Under the installer there is no session to talk to: it starts at the first login.
    export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    if [ ! -S "$XDG_RUNTIME_DIR/systemd/private" ]; then
        export SYSTEMD_OFFLINE=1
        exec systemctl --user enable paper-update.timer
    fi
    systemctl --user daemon-reload
    exec systemctl --user enable --now paper-update.timer
    ;;
esac
exec mantle -c "$here" -d "$@"

#!/bin/sh
# Start the paper shell with the bundled fonts visible to fontconfig.
# Usage: ./run.sh [check|update|autoupdate|login]   PAPER_OUTPUT=<connector> pins every panel to one output.
here=$(cd "$(dirname "$0")" && pwd)
export FONTCONFIG_FILE="$here/fonts.conf"
case "$1" in
check) exec mantle -c "$here" check ;;
login)
    sudo "$here/login/setup.sh" "${2:-install}" "$(command -v mantle)" || exit
    # A running shell reloads, which copies its wallpaper to the login screen.
    touch "$here/lib/login_picture.lua"
    exit
    ;;
update)
    # Check the new version in a copy first: one that needs a newer Mantle would not start at the next login.
    set -e
    git -C "$here" fetch -q
    new=$(mktemp -d)
    trap 'git -C "$here" worktree remove --force "$new"' EXIT
    git -C "$here" worktree add -q --detach "$new" '@{upstream}'
    "$new/run.sh" check >/dev/null
    git -C "$here" merge --ff-only '@{upstream}'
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
    systemctl --user daemon-reload
    exec systemctl --user enable --now paper-update.timer
    ;;
esac
exec mantle -c "$here" -d "$@"

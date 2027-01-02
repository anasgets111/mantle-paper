
https://github.com/user-attachments/assets/bb4985d2-692a-4e51-83a1-6b8452a59ca2


# Paper shell

A hand-drawn paper desktop shell for [Mantle](https://github.com/anasgets111/mantle) on Hyprland:
card stock, tape, torn edges, Caveat lettering and pencil doodles, laid out like GNOME with Dash to
Panel and ArcMenu. No blur and no translucency.

It covers a taskbar (pinned and running apps with previews, tray, workspaces, keyboard layout,
privacy and keep-awake stickers, updates), a start menu, quick settings, notifications with a
calendar, on-screen displays, a lock screen, a polkit prompt, a settings notebook, screen recording,
night light and a wallpaper picker.

## Run

Needs Mantle 0.18.0 or newer: the shell reads every keyboard layout's name from
`mantle.keyboard.layouts`, takes its icons from Papirus through `icon_theme`, draws password letters
with `mask_slots` and changes screens through `mantle.outputs`. It runs on Hyprland and niri.

    ./run.sh check                    # mantle check with the bundled fonts
    ./run.sh                          # start detached on every output
    PAPER_OUTPUT=DP-1 ./run.sh        # one output only
    ./run.sh update                   # pull the latest version if it passes the check
    ./run.sh autoupdate               # do that daily with a systemd user timer
    ./run.sh login                    # one time: use the paper login screen, and remove Ly
    ./run.sh setup us,eg everyday     # one time, on a fresh Arch: the whole desktop, see below
    mantle stop --pid <pid>

`run.sh` points fontconfig at `fonts.conf`, which adds the bundled fonts. Start the shell from your
login session (Hyprland `exec-once`), so `$XDG_SESSION_ID` is set and the polkit agent can register.

The running shell reloads after an update. An update that needs a newer Mantle or niri is skipped,
with a notification, until you upgrade it. To stop daily updates: `systemctl --user disable --now paper-update.timer`.

## A whole desktop

`./run.sh setup KEYBOARD [GROUP...]` turns a fresh Arch system with Mantle, multilib and Chaotic-AUR into a Paper
desktop on niri: packages, app defaults, daily updates and the login screen. Clone this repository to
`~/.config/mantle` first. `KEYBOARD` is a list of layouts such as `us,eg`; Alt+Shift switches between them.

| Group | Adds |
| --- | --- |
| `everyday` | Chrome, photos, PDF, video, calculator, text editor, archives, phone files |
| `office` | Wordcraft, Gridcraft, Deckcraft and the Microsoft fonts |
| `chat` | Telegram, Zoom, Thunderbird |
| `help` | RustDesk; each session needs a click on this computer |
| `printing` | Printers and scanners, including ones on the network |
| `developer` | Zed, Neovim, Podman, Rust, Node and Python tools |
| `gaming` | Steam, Heroic, GameMode, MangoHud |

Shortcuts and window rules live in `niri.kdl`, which updates with Paper. `~/.config/niri/config.kdl` includes it and is
yours: anything set there wins. Setup never overwrites that file.

On a first setup it also turns on night light from 8 PM to 7 AM, locking after 5 minutes away (on battery the laptop
then sleeps after 15), a sound for messages and a daily update check. Paper alone leaves these off, silent and hourly.

A three-page welcome handbook shows first steps, where things are, and switches for night light and locking. It stays
away once finished or switched off; Settings, under About, has it.

## Login screen

`./run.sh login` asks for sudo and sets up a login screen drawn like the lock screen. It runs through
greetd, on niri or Hyprland, whichever is installed (niri first), and lists every installed desktop.
It needs Arch and Mantle 0.20.0 or newer.

It installs `greetd`, puts root-owned copies of `login/` and the packaged Mantle (`/usr/bin/mantle`) in
`/usr/local/lib/paper-login`, checks them, and turns greetd on from the next boot. Then it turns
Ly off and removes the `ly` package with its settings, if installed. Disable any other display manager first.
Your open desktop stays up. Reboot to finish, since logging out goes back to a Ly that can no longer log you in.

- **Updates:** the copies do not follow `./run.sh update`. When an update brings a login screen with a higher number
  (`login/version.lua`), a note offers it: one button, one password, and it starts at the next restart. "Not now" lasts
  until the next login. `./run.sh login` does the same by hand. If anything fails, the old login screen stays.
- **Picture:** the login screen shows the first screen's wallpaper, copied to `/var/lib/paper-login`.
- **If it does not start:** press Ctrl+Alt+F3, log in, run `./run.sh login off` and reboot. You then log in
  on the text console. `journalctl -b -t greeter` says what went wrong.

## Optional tools

| Feature | Needs |
| --- | --- |
| Night light | `gammastep`, or `hyprsunset` on Hyprland |
| Screen recording | `gpu-screen-recorder`, `slurp` for a region |
| Default terminal | `xdg-terminal-exec` |
| App icons | Papirus icon theme |
| Updates | `pacman` with `pacman-contrib`, optionally `yay` for the AUR |

The wallpaper picker lists `~/Pictures/Wallpapers`, or the folder `$PAPER_WALLPAPERS` names, until you choose
another one under Settings > Appearance > Background.

## Files

`login/` is the login screen, `setup.sh` the desktop setup and `niri.kdl` its niri config. `shell.lua` wires the modules under `modules/`; shared drawing lives in `lib/paper.lua` and
`components/`. Design rules: `DESIGN.md` and `AGENTS.md`. `python3 -I tools/make_assets.py`
regenerates the grain and the cover placeholder in `img/`, `tools/make_wallpapers.py` the wallpapers. The shell keeps its
state in `~/.local/state/paper-shell/` (`$XDG_STATE_HOME`).

## License

MIT, see `LICENSE`. Fonts: Caveat and Kalam, SIL Open Font License (licences in `fonts/`).

Film music: "Daily Beetle" by Kevin MacLeod (incompetech.com), edited,
[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).

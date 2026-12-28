-- Paper shell: a notebook of torn paper, pencil, marker, highlighter and washi tape, laid out like
-- GNOME with Dash to Panel and ArcMenu. Run with ./run.sh so fontconfig sees the bundled fonts.
--
-- lib/        node-free logic and the paper kit (lib/paper.lua)
-- components/ stateless paper widgets (controls, menu, modal)
-- modules/    surfaces: desktop, taskbar, startmenu, settings, notifications, osd, quick, lock, updates,
--             recorder, nightlight, phone, displays, welcome
--
-- Bind every `require` to a local: in a table constructor it expands its second return value.
-- Read once at startup: a change here needs a shell restart. `k.body` names Kalam itself.
fonts { "Kalam", "Noto Sans", "Noto Naskh Arabic UI", "Noto Color Emoji" }
-- App art from Papirus whatever the desktop's theme: its flat, outlined shapes take the comic ink well.
icon_theme("Papirus")

require("lib.login_picture")
local desktop = require("modules.desktop")
local taskbar = require("modules.taskbar")
local modal_host = require("modules.modal_host")
local notifications = require("modules.notifications")
local osd = require("modules.osd")
local lock = require("modules.lock")
local quick = require("modules.quick")
-- Also a modal_host entry; listed here for its right-click popups.
local startmenu = require("modules.startmenu")
-- Also a modal_host entry; listed here for its tooltip popup.
local settings = require("modules.settings")
-- Its widget lives in the taskbar; listed here for its popups.
local updates = require("modules.updates")
-- Wi-Fi keys, VPN secrets and Bluetooth pairing, asked wherever you are.
local prompts = require("modules.prompts")
-- Its page is drawn with the desktop cards; listed here for the note over the bar.
local welcome = require("modules.welcome")
-- A note when a screen is plugged in.
local plugged = require("modules.displays.plugged")
-- A note when a push brought a newer login screen than this computer has.
local login_update = require("modules.login_update")

local surfaces = { desktop.wallpaper, desktop.overview_wallpaper, desktop.cards, modal_host, plugged, login_update }
for _, group in ipairs({ desktop, taskbar, notifications, osd, quick, lock, startmenu, settings, updates, prompts, welcome }) do
    table.move(group.surfaces, 1, #group.surfaces, #surfaces + 1, surfaces)
end

return surfaces

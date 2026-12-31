-- Right-click menus on the taskbar: an app's windows and pin actions, a tray item's DBusMenu, and
-- the status icons' settings pages. One sticky-note menu serves all, so only one is ever open.
local apps = require("lib.apps")
local menu_component = require("components.menu")
local settings = require("modules.settings")
local tasks = require("modules.taskbar.tasks")
local util = require("lib.util")

local M = {}

local menu = menu_component.new { id = "paper-taskbar-menu", parent = "paper-taskbar" }
M.surfaces = menu.surfaces
M.is_open = menu.is_open

local opened_for = nil

local function open(key, rect_, list, opts)
    opened_for = key
    menu.open(rect_, list, opts)
end

function M.app_items(item)
    local list = {}
    for _, win in ipairs(tasks.windows_of(item.wins)) do
        list[#list + 1] = {
            label = win.title ~= "" and win.title or item.name,
            icon = win.focused and "go-next-symbolic" or nil,
            on_click = function() mantle.windows:focus(win.id) end,
        }
    end
    if #list > 0 then list[#list + 1] = { separator = true } end
    if item.id then
        list[#list + 1] = {
            label = #item.wins > 0 and "New window" or "Open",
            icon = "list-add-symbolic",
            on_click = function() apps.launch(item.id) end,
        }
        for _, a in ipairs(apps.action_items(item.id)) do list[#list + 1] = a end
        local pinned = apps.is_pinned(item.pinned and item.key or item.id)
        list[#list + 1] = {
            label = pinned and "Unpin from taskbar" or "Pin to taskbar",
            icon = "view-pin-symbolic",
            on_click = function()
                if pinned then apps.unpin(item.pinned and item.key or item.id) else apps.pin(item.id) end
            end,
        }
    end
    if #item.wins > 0 then
        list[#list + 1] = {
            label = #item.wins > 1 and "Close all windows" or "Close window",
            icon = "window-close-symbolic",
            on_click = function()
                for _, id in ipairs(item.wins) do mantle.windows:close(id) end
            end,
        }
    end
    return list
end

function M.open_app(item, rect_)
    open("app:" .. item.key, rect_, M.app_items(item), { title = item.name })
end

-- DBusMenu marks a mnemonic with `_` and escapes a real one as `__`; the note takes no keyboard.
local function strip_mnemonics(label)
    return ((label or ""):gsub("__", "\0"):gsub("_", ""):gsub("%z", "_"))
end

-- `told` holds the submenus already announced: each announcement makes the engine read the menu again.
local function tray_items(tray_id, entries, told)
    local list = {}
    for _, e in ipairs(entries or {}) do
        if e.menu_type == "separator" then
            list[#list + 1] = { separator = true }
        else
            local children = #(e.children or {}) > 0 and tray_items(tray_id, e.children, told) or nil
            local icon_name = e.icon_name
            if icon_name == "" then icon_name = nil end
            local checked
            if e.toggle_type ~= nil then checked = e.toggle_state == 1 end
            list[#list + 1] = {
                id = e.id,
                label = strip_mnemonics(e.label),
                icon = icon_name,
                checked = checked,
                disabled = not e.enabled,
                children = children,
                on_click = function() mantle.tray:activate_menu_item(tray_id, e.id) end,
            }
            if children and not told[e.id] then
                told[e.id] = true
                -- Apps that fill submenus lazily answer this before the submenu shows.
                mantle.tray:menu_will_show(tray_id, e.id)
            end
        end
    end
    return list
end

-- SNI `Title` is often a widget id (`vesktop_status_icon_1`); drop that suffix.
function M.tray_label(item)
    local base = (item.name or ""):gsub("[_%-]?status[_%-]?icon[_%-]?%d*$", "")
    local entry = apps.entry(mantle.applications:get(), base)
    return (entry and entry.name) or (base ~= "" and base) or "Tray item"
end

-- What a tray menu shows, as a key.
local function menu_key(entries, parts)
    parts = parts or {}
    for _, e in ipairs(entries or {}) do
        parts[#parts + 1] = table.concat({ e.id, e.label or "", e.menu_type or "", tostring(e.enabled),
            tostring(e.toggle_state), e.icon_name or "" }, "\t")
        parts[#parts + 1] = "("
        menu_key(e.children, parts)
        parts[#parts + 1] = ")"
    end
    return table.concat(parts, "\n")
end

local told, drawn = {}, ""

-- ponytail: components/menu.lua draws one submenu level, so a deeper tray menu can't be reached. Upgrade: popups
-- nested per level.
function M.open_tray(item, rect_)
    mantle.tray:menu_will_show(item.id, 0)
    told, drawn = {}, menu_key(item.menu)
    open("tray:" .. item.id, rect_, tray_items(item.id, item.menu, told), { title = M.tray_label(item) })
end

-- An app that fills its menu only once asked sends the rest after it opened. One that quits takes its menu along.
mantle.tray:on_change(function(tray)
    local id = menu.is_open:get() and (opened_for or ""):match("^tray:(.*)$")
    if not id then return end
    local item = util.find(tray and tray.items or {}, function(item) return item.id == id end)
    if not item then return menu.close() end
    local key = menu_key(item.menu)
    if key == drawn then return end
    drawn = key
    menu.update(tray_items(id, item.menu, told))
end)

-- The status icons' settings pages, opened in the settings notebook.
function M.open_settings(rect_)
    local function page(label, icon_name, key)
        return { label = label, icon = icon_name, on_click = function() settings.open(key) end }
    end
    local list = {
        page("Wi-Fi settings", "network-wireless-symbolic", "wifi"),
        page("Bluetooth settings", "bluetooth-active-symbolic", "bluetooth"),
        page("Sound settings", "audio-volume-high-symbolic", "sound"),
    }
    local bat = mantle.battery:get()
    if bat and bat.present then list[#list + 1] = page("Power settings", "battery-good-symbolic", "power") end
    open("status", rect_, list, { title = "Settings" })
end

-- The keyboard layouts by name, the active one ticked, then the Keyboard settings page.
function M.open_layouts(rect_, layouts)
    local list = {}
    for i, l in ipairs(layouts) do
        list[i] = {
            label = l.name,
            checked = l.active,
            on_click = function() mantle.keyboard:switch_layout(i - 1) end,
        }
    end
    if #list > 0 then list[#list + 1] = { separator = true } end
    list[#list + 1] = {
        label = "Keyboard settings",
        icon = "input-keyboard-symbolic",
        on_click = function() settings.open("keyboard") end,
    }
    open("layouts", rect_, list, { title = "Keyboard layout" })
end

return M

-- Quick settings' Wi-Fi and Bluetooth lines, on their detail pages: networks in range (a click
-- joins; a key is asked on modules/prompts.lua's note) and paired devices (a click connects or
-- disconnects).
local theme = require("theme")
local k = require("lib.paper")
local icons = require("components.icons")
local devices = require("modules.quick.devices")

local M = {}

local net, bt = mantle.network, mantle.bluetooth

local function named_networks(n)
    local dev = n and n.wifi_enabled and n.wifi_devices[1]
    local list = {}
    for _, ap in ipairs(dev and dev.available_networks or {}) do
        if ap.ssid ~= "" then list[#list + 1] = ap end
    end
    return list
end

--- Why a join failed, in plain words. A key of the wrong length comes back as a raw D-Bus error.
function M.join_error(e)
    return e.message:find("wireless-security.psk", 1, true) and "a Wi-Fi password has 8 to 63 characters" or e.message
end

-- A failed join, or nil; a rejected key is asked again on the prompt's note instead.
local function failed_join(n) return n and not n.password_ssid and n.connect_error or nil end

net:on_change(function(n, was)
    local e = failed_join(n)
    if was and e and not failed_join(was) then
        process.detach("notify-send", { "-a", "Wi-Fi", "-i", "network-wireless", "Couldn't join " .. e.ssid, M.join_error(e) })
    end
end)

local function bt_name(d) return d.name ~= "" and d.name or d.mac end

--- Bluetooth on or off. BlueZ refuses to power a radio that airplane mode blocks, so on lifts that first.
function M.set_bluetooth(on)
    if on then mantle.radio:set_blocked("bluetooth", false) end
    bt:set_enabled(on)
end

-- A failed connect only ends `busy`, so the device is still in the unconnected list, idle.
bt:on_change(function(b, was)
    local trying = {}
    for _, d in ipairs(was and was.paired_devices or {}) do trying[d.mac] = d.busy == "connecting" end
    for _, d in ipairs(b.enabled and b.paired_devices or {}) do
        if trying[d.mac] and not d.busy then
            process.detach("notify-send", { "-a", "Bluetooth", "-i", "bluetooth", "Couldn't connect " .. bt_name(d),
                "Check that it is on, nearby and not in use by another device." })
        end
    end
end)

-- Paired devices, connected first, then by name. The capability splits them: `paired_devices` holds
-- only the ones not connected, so connected ones are copied in with `connected` set.
local function paired(b)
    local list = {}
    if not (b and b.enabled) then return list end
    for _, d in ipairs(b.connected_devices) do
        local copy = { connected = true }
        for key, value in pairs(d) do copy[key] = value end
        list[#list + 1] = copy
    end
    for _, d in ipairs(b.paired_devices) do list[#list + 1] = d end
    table.sort(list, function(x, y)
        if x.connected ~= y.connected then return x.connected end
        return bt_name(x):lower() < bt_name(y):lower()
    end)
    return list
end

--- What a page shows, as a key: the page is rebuilt when it changes, not on every push.
function M.key(kind, n, b)
    local parts = { kind }
    if kind == "wifi" then
        for _, ap in ipairs(named_networks(n)) do
            parts[#parts + 1] = ap.ssid .. (ap.active and "*" or "") .. (ap.secure and "!" or "")
                .. icons.wifi_name(ap.strength)
        end
        parts[#parts + 1] = n and n.connecting_ssid or ""
    else
        for _, d in ipairs(paired(b)) do
            parts[#parts + 1] = d.mac .. bt_name(d) .. (d.connected and "*" or "") .. (d.busy or "") .. (d.battery or "")
        end
    end
    return table.concat(parts, "\n")
end

local function caption(text)
    return k.body(text, theme.font.caption, { foreground = theme.INK_SOFT, align_v = "center" })
end

-- "joining…" while it joins, a lock when it needs a key, then its signal.
local function wifi_trail(ap, joining)
    local list = {}
    if joining then list[#list + 1] = caption("joining…") end
    if ap.secure then list[#list + 1] = icons.doodle("lock", theme.icon.sm, theme.INK_SOFT) end
    list[#list + 1] = icons.doodle(icons.wifi_name(ap.strength), theme.icon.md, theme.INK)
    return list
end

--- Networks in range, `width` wide; `close` shuts the sheet before a key prompt covers it.
function M.wifi_lines(width, tips, close)
    local n = net:get()
    local lines = {}
    for i, ap in ipairs(named_networks(n)) do
        local joining = n ~= nil and n.connecting_ssid == ap.ssid
        lines[i] = devices.line {
            slot = "quick.net.wifi." .. ap.ssid, label = ap.ssid, width = width, index = i, tips = tips,
            ticked = ap.active,
            trail = row { spacing = theme.spacing.xs, children = wifi_trail(ap, joining) },
            on_click = function()
                if ap.active or joining then return end
                -- A key prompt opens over the screen, and the sheet would sit under it.
                if ap.secure and not ap.saved then close() end
                net:connect(ap.ssid, false)
            end,
        }
    end
    return lines
end

local BUSY = { pairing = "pairing…", connecting = "connecting…", disconnecting = "disconnecting…" }

function M.bluetooth_lines(width, tips)
    local lines = {}
    for i, d in ipairs(paired(bt:get())) do
        lines[i] = devices.line {
            slot = "quick.net.bt." .. d.mac, label = bt_name(d), width = width, index = i, tips = tips,
            ticked = d.connected,
            trail = d.busy and caption(BUSY[d.busy] or d.busy) or d.battery and caption(d.battery .. "%") or nil,
            on_click = function()
                if d.busy or d.blocked then return end
                if d.connected then bt:disconnect(d.mac) else bt:connect(d.mac) end
            end,
        }
    end
    return lines
end

return M

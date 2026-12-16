-- Quick settings' Wi-Fi and Bluetooth lists, opened by the chevron on their tiles: networks in
-- range (a click joins; a key is asked on modules/prompts.lua's note) and paired devices (a click
-- connects or disconnects). The last line opens that settings page for the rest.
local theme = require("theme")
local k = require("lib.paper")
local icons = require("components.icons")
local devices = require("modules.quick.devices")
local settings = require("modules.settings")

local M = {}

local net, bt = mantle.network, mantle.bluetooth
local PAD = theme.quick.device_pad
-- Past this many the list would push the tiles off a short screen; the rest are a click away.
local MAX_LINES = 6

local chooser = state("quick.chooser", "")
chooser:on_change(function(kind) if kind == "wifi" then net:scan() end end)

local function named_networks(n)
    local dev = n and n.wifi_enabled and n.wifi_devices[1]
    local list = {}
    for _, ap in ipairs(dev and dev.available_networks or {}) do
        if ap.ssid ~= "" and #list < MAX_LINES then list[#list + 1] = ap end
    end
    return list
end

local function bt_name(d) return d.name ~= "" and d.name or d.mac end

-- Paired devices, connected first, then by name.
local function paired(b)
    local list = {}
    if not (b and b.enabled) then return list end
    for _, d in ipairs(b.paired_devices) do list[#list + 1] = d end
    table.sort(list, function(x, y)
        if x.connected ~= y.connected then return x.connected end
        return bt_name(x):lower() < bt_name(y):lower()
    end)
    for i = #list, MAX_LINES + 1, -1 do list[i] = nil end
    return list
end

--- What the open list shows, as a key: the sheet is rebuilt when it changes, not on every push.
function M.key(kind, n, b)
    local parts = { kind }
    if kind == "wifi" then
        for _, ap in ipairs(named_networks(n)) do
            parts[#parts + 1] = ap.ssid .. (ap.active and "*" or "") .. (ap.secure and "!" or "")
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

local function settings_line(key, label, width, index, tips, close)
    return devices.line {
        slot = "quick.net.settings." .. key, label = label, width = width, index = index, tips = tips,
        on_click = function()
            close()
            settings.open(key)
        end,
    }
end

-- "joining…" while it joins, a lock when it needs a key, then its signal.
local function wifi_trail(ap, joining)
    local list = {}
    if joining then list[#list + 1] = caption("joining…") end
    if ap.secure then list[#list + 1] = icons.doodle("lock", theme.icon.sm, theme.INK_SOFT) end
    list[#list + 1] = icons.doodle("wifi-" .. math.max(0, math.min(4, math.floor((ap.strength + 12) / 25))), theme.icon.md, theme.INK)
    return list
end

local function wifi_lines(width, tips, close)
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
    if #lines == 0 then lines[1] = devices.line {
        slot = "quick.net.wifi.none", label = "No networks in range", width = width, index = 1, tips = tips,
        on_click = function() net:scan() end,
    } end
    lines[#lines + 1] = settings_line("wifi", "All networks…", width, #lines + 1, tips, close)
    return lines
end

local BUSY = { pairing = "pairing…", connecting = "connecting…", disconnecting = "disconnecting…" }

local function bluetooth_lines(width, tips, close)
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
    lines[#lines + 1] = settings_line("bluetooth", #lines == 0 and "Pair a device…" or "Pair another device…",
        width, #lines + 1, tips, close)
    return lines
end

--- The sheet for `kind` ("wifi" or "bluetooth"), `width` wide, and its height.
function M.build(kind, width, tips, close)
    local inner = width - PAD * 2
    local lines = kind == "wifi" and wifi_lines(inner, tips, close) or bluetooth_lines(inner, tips, close)
    return devices.sheet(lines, width, kind == "wifi" and 941 or 947), devices.height(#lines)
end

return M

-- Quick-settings toggle tiles: card-stock scraps with a paper disc, a Caveat name and a status
-- line. On, a tile turns to blue stock and is hatched in pencil, so state never rests on colour.
local theme = require("theme")
local k = require("lib.paper")
local util = require("lib.util")
local controls = require("components.controls")
local G = require("modules.quick.glyphs")
local icons = require("components.icons")
local idle = require("modules.lock.idle")
local scheme = require("lib.scheme")
local nightlight = require("modules.nightlight")
local networks = require("modules.quick.networks")
local pages = require("modules.quick.pages")
local phone = require("modules.quick.phone")
local recording = require("modules.recorder.service").recording

local TW, TH = theme.quick.tile_w, theme.quick.tile_h
local TOGGLE_W = theme.quick.tile_toggle_w
local page = pages.page
-- The radio a click just asked for, as "wifi=1": its tile reads "Turning on…" until the radio
-- catches up.
local turning = state("quick.turning", "")

local function focus_loop(keyed, w, seed)
    return rect {
        opacity = util.choose(keyed, 1, 0),
        -- It covers the tile; clicks pass through to the zones under it.
        hittable = false,
        translate = { x = -4, y = -4 },
        children = { controls.pencil_loop(w + theme.quick.tile_loop_inset, TH + theme.quick.tile_loop_inset, seed) },
    }
end

-- o = { id, label, seed, tilt, icon, on, status, visible?, on_click?, details? }. With both
-- `on_click` and `details` the tile splits: the icon toggles, the rest opens the `details` page,
-- so a stray click on the label never turns a radio off. With one of them, the whole tile does it.
local function tile(o)
    local hovered = hover("quick.tile." .. o.id)
    local keyed = focus_visible("quick.tile." .. o.id)
    local on = o.on
    local ink = util.choose(on, theme.DEEP_BLUE, theme.INK)
    -- An off tile shows its name alone: the plain stock already says off.
    local status = o.status:map(function(v) return v ~= "Off" and v or "" end)
    local open = o.details and function() page:set(o.details) end
    local split = open and o.on_click
    local icon = icons.doodle(o.icon, theme.icon.badge, ink)
    local text = {
        column {
            width = "fill",
            align_v = "center",
            spacing = -theme.spacing.hairline,
            children = {
                -- 150 px of text, 110 on a split tile: "Do not disturb" and "Bluetooth" fit only a size
                -- down. Titles are ours, so a length rule keeps every built-in one whole.
                k.hand(o.label, (#o.label > 12 or split) and theme.font.control or theme.font.button,
                    { font_weight = theme.BOLD, foreground = ink, elide = "end", width = "fill" }),
                k.body(status, theme.font.caption,
                    { foreground = ink, elide = "end", width = "fill", visible = status:map(function(v) return v ~= "" end) }),
            },
        },
    }
    if open then text[2] = icons.doodle("chevron-right", theme.icon.md, ink) end
    local face
    if split then
        local toggle_keyed = focus_visible("quick.tile." .. o.id .. ".toggle")
        face = row {
            width = "fill",
            height = "fill",
            children = {
                rect {
                    width = TOGGLE_W,
                    height = "fill",
                    cursor = "pointer",
                    focus_visible = toggle_keyed,
                    focus_ring = false,
                    accessible_name = o.label .. " on or off",
                    on_click = o.on_click,
                    children = { rect { align_h = "center", align_v = "center", children = { icon } }, focus_loop(toggle_keyed, TOGGLE_W, o.seed + 1) },
                },
                rect { height = "fill", padding = { top = theme.spacing.md, bottom = theme.spacing.md },
                    children = { controls.divider(TH - 2 * theme.spacing.md, true, o.seed) } },
                row {
                    width = "fill",
                    height = "fill",
                    spacing = theme.spacing.inset,
                    padding = { left = theme.spacing.snug, right = theme.spacing.snug },
                    cursor = "pointer",
                    focus_visible = keyed,
                    focus_ring = false,
                    accessible_name = o.label .. " details",
                    on_click = open,
                    children = text,
                },
            },
        }
    else
        table.insert(text, 1, icon)
        face = row {
            width = "fill",
            height = "fill",
            spacing = theme.spacing.inset,
            padding = { left = theme.spacing.roomy, right = theme.spacing.snug },
            children = text,
        }
    end
    return rect {
        width = TW,
        height = TH,
        visible = o.visible,
        hover = hovered,
        focus_visible = not split and keyed or nil,
        focus_ring = false,
        accessible_name = o.label,
        cursor = "pointer",
        on_click = not split and (o.on_click or open) or nil,
        rotate = hovered:map(function(v) return v and -1.5 or o.tilt end),
        translate = hovered:map(function(v) return { y = v and -3 or 0 } end),
        animate = {
            rotate = { spring = { stiffness = 300, damping = 16 } },
            translate = { duration = 140, easing = "out_cubic" },
        },
        children = {
            rect {
                width = "fill",
                height = "fill",
                shape = k.torn(TW, TH, o.seed, theme.paper.control_tear),
                background = on:map(function(v) return v and theme.STOCK.primary[1] or theme.STOCK.plain[1] end),
                shadows = k.lift(hovered),
                animate = { shadows = { duration = 160, easing = "out_cubic" }, background = { duration = 140 } },
                effect = on:map(function(v)
                    return k.paper_fx { rim = 0, hatch = v and 1 or 0, hatch_color = theme.HATCH_FAINT, hatch_spacing = theme.paper.hatch_broad }
                end),
            },
            face,
            -- Keyboard focus: a blue pencil loop instead of the engine's ring. A split tile rings each zone.
            not split and focus_loop(keyed, TW, o.seed) or nil,
        },
    }
end

-- `status` until the radio reaches the state a click asked for.
local function pending(id, on, status)
    return computed({ turning, on, status }, function(t, v, text)
        local want = t:match("^" .. id .. "=(%d)$")
        if want and (want == "1") ~= v then return want == "1" and "Turning on…" or "Turning off…" end
        return text
    end, "")
end

local function ask(id, v) turning:set(id .. "=" .. (v and "1" or "0")) end

local network = mantle.network
-- NetworkManager keeps `wifi_enabled` (its own switch) true under a hardware kill switch, which only
-- rfkill reports, so the tile reads both.
local wifi_switched_off = mantle.radio:map(function(r)
    for _, radio in ipairs(r.radios) do
        if radio.kind == "wlan" then return radio.hard_blocked end
    end
    return false
end, false)
local wifi_on = computed({ network, wifi_switched_off }, function(n, hard)
    return n ~= nil and n.wifi_enabled and n.wifi_present and not hard
end, false)
-- The flat `ssid` reads "Ethernet" with a cable in.
local function wifi_ssid(n) return n.wifi_devices[1] and n.wifi_devices[1].ssid end
local bt_on = mantle.bluetooth:map(function(b) return b.enabled end, false)
-- A radio that moved is no longer waiting for the click.
for _, on in ipairs({ wifi_on, bt_on }) do on:on_change(function() turning:set("") end) end
local dnd_on = mantle.notifications:map(function(n) return n.dnd end, false)
local airplane_on = mantle.radio:map(function(r)
    if #r.radios == 0 then return false end
    for _, radio in ipairs(r.radios) do
        if not (radio.soft_blocked or radio.hard_blocked) then return false end
    end
    return true
end, false)
local dark_on = scheme.current:map(function(v) return v == "dark" end)
local profile = mantle.power:map(function(p) return p.active_profile or "" end, "")


-- Which of the others show. Each has a default, so `count` never waits for a capability this
-- computer lacks: `mantle.radio` stays nil without a radio.
local has_wifi = network:map(function(n) return n.wifi_present end, false)
local has_bluetooth = mantle.bluetooth:map(function(b) return b.available end, false)
local has_profiles = mantle.power:map(function(p) return p.profiles ~= nil and #p.profiles > 1 end, false)
local has_radio = mantle.radio:map(function(r) return #r.radios > 0 end, false)
local count = computed({ has_wifi, has_bluetooth, has_profiles, has_radio, nightlight.supported, phone.available }, function(...)
    local c = 4 -- Do not disturb, Keep awake, Dark style and Record always show.
    for _, shown in ipairs({ ... }) do c = c + (shown and 1 or 0) end
    return c
end)

return {
    HEIGHT = TH,
    -- How many tiles show, so the sheet can be cut to fit.
    count = count,
    -- Cleared when the sheet closes.
    turning = turning,
    -- `record` opens the recorder's card from its tile.
    build = function(tips, record)
        local tiles = {
            tile {
                id = "wifi", label = "Wi-Fi", seed = 41, tilt = -0.6, details = "wifi",
                icon = wifi_on:map(function(v) return v and G.wifi or G.wifi_off end),
                on = wifi_on,
                status = pending("wifi", wifi_on, computed({ network, wifi_switched_off }, function(n, hard)
                    if hard then return "Blocked by switch" end
                    if not (n and n.wifi_enabled) then return "" end
                    return networks.joining(n) or networks.no_internet(n) and "No internet" or wifi_ssid(n) or "No network"
                end, "")),
                visible = has_wifi,
                on_click = function()
                    local n = network:get()
                    if not n then return end
                    ask("wifi", not n.wifi_enabled)
                    network:set_wifi_enabled(not n.wifi_enabled)
                end,
            },
            tile {
                id = "bluetooth", label = "Bluetooth", seed = 43, tilt = 0.6, details = "bluetooth",
                icon = bt_on:map(function(v) return v and G.bluetooth or G.bluetooth_off end),
                on = bt_on,
                status = pending("bluetooth", bt_on, mantle.bluetooth:map(function(b)
                    if not b.enabled then return "" end
                    local n = #b.connected_devices
                    local name = n == 1 and b.connected_devices[1].name or ""
                    if n == 1 then return name ~= "" and name or "1 device" end
                    return n > 0 and n .. " devices" or "On"
                end, "")),
                visible = has_bluetooth,
                on_click = function()
                    local b = mantle.bluetooth:get()
                    if not b then return end
                    ask("bluetooth", not b.enabled)
                    networks.set_bluetooth(not b.enabled)
                end,
            },
            tile {
                id = "phone", label = "Phone", seed = 45, tilt = -0.4, details = "phone",
                icon = phone.ICON,
                on = phone.on,
                status = phone.status,
                visible = phone.available,
            },
            tile {
                id = "dnd", label = "Do not disturb", seed = 47, tilt = 0,
                icon = G.dnd,
                on = dnd_on,
                status = dnd_on:map(function(v) return v and "Sounds muted" or "" end),
                on_click = function() mantle.notifications:set_dnd(not dnd_on:get()) end,
            },
            tile {
                id = "profile", label = "Power mode", seed = 53, tilt = -0.6,
                icon = profile:map(function(p) return G.profile[p] or G.profile.balanced end),
                -- "Balanced" is the resting mode; the other two are a choice someone made.
                on = profile:map(function(p) return p ~= "" and p ~= "balanced" end),
                status = profile:map(function(p) return pages.PROFILE_NAMES[p] or p end),
                visible = has_profiles,
                details = "profile",
            },
            tile {
                id = "airplane", label = "Airplane", seed = 59, tilt = 0.6,
                icon = G.airplane,
                on = airplane_on,
                status = airplane_on:map(function(v) return v and "Radios off" or "Off" end),
                visible = has_radio,
                on_click = function() mantle.radio:set_all_blocked(not airplane_on:get()) end,
            },
            tile {
                id = "awake", label = "Keep awake", seed = 61, tilt = -0.4,
                icon = G.awake,
                on = idle.manual,
                -- Another holder leaves the switch off (a click can't release it) but is named.
                status = computed({ idle.manual, idle.others }, function(manual, others)
                    if manual then return "Screen stays on" end
                    return #others > 0 and "Held by " .. table.concat(others, ", ") or "Off"
                end),
                on_click = function() idle.set_manual(not idle.manual:get()) end,
            },
            tile {
                id = "dark", label = "Dark style", seed = 67, tilt = 0.4,
                icon = G.dark,
                on = dark_on,
                status = dark_on:map(function(v) return v and "Apps are dark" or "Off" end),
                on_click = function() scheme.set(dark_on:get() and "light" or "dark") end,
            },
            tile {
                id = "night", label = "Night light", seed = 71, tilt = -0.5,
                icon = G.night,
                -- Switched on but with no tool to run, nothing is warm: the tile shows off.
                on = computed({ nightlight.store.enabled, nightlight.installed }, function(v, installed)
                    return v == true and installed ~= false
                end, false),
                status = nightlight.status,
                visible = nightlight.supported,
                -- Without the tool the status says so; a click looks again, in case it was just installed.
                on_click = function()
                    if not nightlight.installed:get() then return nightlight.recheck() end
                    nightlight.set_enabled(not nightlight.store.enabled:get())
                end,
            },
            tile {
                id = "record", label = "Record screen", seed = 73, tilt = 0.5,
                icon = "video",
                on = recording,
                status = recording:map(function(v) return v and "Recording" or "" end),
                on_click = record,
            },
        }
        -- The network name can be cut short on the tile.
        tiles[1] = tips.wrap(tiles[1], "quick.tile.wifi", function()
            local n = network:get()
            if not (n and n.wifi_enabled) then return "Wi-Fi is off" end
            local ssid = wifi_ssid(n)
            return networks.joining(n) or ssid and "Connected to " .. ssid .. (networks.no_internet(n) and ", no internet" or "")
                or "Wi-Fi is on, no network joined"
        end)
        return tiles
    end,
}

-- Quick settings' detail pages: a list in place of the sheet's body, under a back arrow, so the
-- sheet keeps its size and nothing moves under the pointer. `page` names the open one ("" for the
-- main body): wifi, bluetooth, phone, sinks, sources, profile or power.
local theme = require("theme")
local k = require("lib.paper")
local icons = require("components.icons")
local controls = require("components.controls")
local devices = require("modules.quick.devices")
local networks = require("modules.quick.networks")
local settings = require("modules.settings")
local power = require("modules.startmenu.power")
local phone = require("modules.quick.phone")
local phone_service = require("modules.phone.service")

local M = {}

local net, bt, audio = mantle.network, mantle.bluetooth, mantle.audio
local LPAD, GAP = theme.quick.device_pad, theme.quick.gap
local HEAD_H, NOTE_H, FOOT_H = theme.quick.page_head_h, theme.quick.page_note_h, theme.quick.page_foot_h
-- Log out, restart and shut down run when this countdown ends, or at once on a second click, as
-- in the start menu. Closing the sheet or clicking another line cancels; niri sends it no Escape.
local COUNTDOWN = 10

M.page = state("quick.page", "")
local armed = state("quick.power_pending", "")
local deadline = state("quick.power_at", 0)
local list_scroll = scroll("quick.page.list")
-- Cleared when the sheet closes.
M.reset = { M.page, armed, deadline, list_scroll }

networks.scan_while(M.page:map(function(p) return p == "wifi" end))
M.page:on_change(function(p)
    if p == "wifi" then net:scan() end
    -- Phones re-announce themselves, so one that just woke shows without waiting.
    if p == "phone" then phone_service.call("broadcast") end
    if armed:get() ~= "" then armed:set("") end
    list_scroll:scroll_to(0)
end)

local function wifi_device(n) return n and n.wifi_devices and n.wifi_devices[1] end

local function seconds_left()
    local left = deadline:get() - mantle.clock:now()
    return armed:get() ~= "" and left > 0 and math.ceil(left) or 0
end

-- The action ends the session, so the sheet is left as it is.
mantle.clock:on_change(function()
    local key = armed:get()
    if key ~= "" and mantle.clock:now() >= deadline:get() then
        armed:set("")
        power.ACTIONS[key].run()
    end
end)

local function power_line(a, i, width, tips, close)
    local left = armed:get() == a.key and seconds_left() or 0
    return devices.line {
        slot = "quick.power." .. a.key, width = width, index = i, tips = tips,
        label = left > 0 and string.format("%s in %d\u{2026} click away to stop", a.doing, left) or a.label,
        on_click = function()
            local current = armed:get()
            if a.confirm and current == "" then
                deadline:set(mantle.clock:now() + COUNTDOWN)
                armed:set(a.key)
                return
            end
            armed:set("")
            -- A click on another line while one is armed only cancels.
            if current ~= "" and current ~= a.key then return end
            close()
            a.run()
        end,
    }
end

local PAGES = {
    wifi = {
        title = "Wi-Fi", settings = "wifi", link = "Wi-Fi settings",
        on = net:map(function(n) return n.wifi_enabled end, false),
        set = function(v) net:set_wifi_enabled(v) end,
        lines = function(width, tips, close)
            local n = net:get()
            local lines = networks.wifi_lines(width, tips, close)
            if not (n and n.wifi_enabled) then return lines, "Wi-Fi is off" end
            local dev = wifi_device(n)
            if networks.no_internet(n) then return lines, "Connected, but no internet" end
            -- Said only while there is nothing to show: it comes with every scan and would push the lines down.
            return lines, #lines == 0 and (dev and dev.scanning and "Searching…" or "No networks in range") or nil
        end,
    },
    bluetooth = {
        title = "Bluetooth", settings = "bluetooth",
        link = function(n) return n == 0 and "Pair a device" or "Bluetooth settings" end,
        on = bt:map(function(b) return b.enabled end, false),
        set = networks.set_bluetooth,
        lines = function(width, tips)
            local b = bt:get()
            if not (b and b.enabled) then return {}, "Bluetooth is off" end
            local lines = networks.bluetooth_lines(width, tips)
            return lines, #lines == 0 and "No paired devices yet" or nil
        end,
    },
    -- Cards and notes rather than one-line choices, so the page draws its own body.
    phone = { title = "Phone", settings = "bluetooth", tab = 2, link = "Phone settings", body = phone.body },
    sinks = {
        title = "Output", settings = "sound", link = "Sound settings",
        lines = function(width, tips) return devices.audio_lines("sinks", audio:get(), width, tips) end,
    },
    sources = {
        title = "Input", settings = "sound", link = "Sound settings",
        lines = function(width, tips) return devices.audio_lines("sources", audio:get(), width, tips) end,
    },
    profile = {
        title = "Power mode", settings = "power", link = "Power settings",
        lines = function(width, tips)
            local p = mantle.power:get()
            local lines = {}
            if not p then return lines end
            for i, name in ipairs(p.profiles or {}) do
                lines[i] = devices.line {
                    slot = "quick.profile." .. name, width = width, index = i, tips = tips,
                    label = M.PROFILE_NAMES[name] or name,
                    ticked = name == p.active_profile,
                    on_click = function() mantle.power:set_profile(name) end,
                }
            end
            return lines
        end,
    },
    power = {
        title = "Power",
        lines = function(width, tips, close)
            local lines = {}
            for _, a in ipairs(power.ACTIONS) do
                -- Lock has its own disc in the header.
                if a.key ~= "lock" then lines[#lines + 1] = power_line(a, #lines + 1, width, tips, close) end
            end
            return lines
        end,
    },
}

M.PROFILE_NAMES = { ["power-saver"] = "Power saver", balanced = "Balanced", performance = "Performance" }

-- What the open page shows, as a key: it is rebuilt only when that changes.
local key = computed({ M.page, net, bt, audio, mantle.power, armed, mantle.clock, phone.key }, function(p, n, b, a, pw, _, _, ph)
    if p == "wifi" then
        local dev = wifi_device(n)
        return networks.key("wifi", n, b) .. tostring(n and n.wifi_enabled)
            .. tostring(dev and dev.scanning and #networks.named(dev) == 0) .. tostring(networks.no_internet(n))
    elseif p == "bluetooth" then
        return networks.key("bluetooth", n, b) .. tostring(b and b.enabled)
    elseif p == "phone" then
        return p .. ph
    elseif p == "sinks" or p == "sources" then
        local parts = { p }
        for _, d in ipairs(a and a[p] or {}) do parts[#parts + 1] = d.id .. "=" .. d.name .. (d.active and "*" or "") end
        return table.concat(parts, "\n")
    elseif p == "profile" then
        return p .. (pw and pw.active_profile or "") .. table.concat(pw and pw.profiles or {}, ",")
    elseif p == "power" then
        return p .. armed:get() .. seconds_left()
    end
    return p
end, "")

local function back(title)
    local hovered = hover("quick.page.back")
    return row {
        height = HEAD_H,
        spacing = theme.spacing.xs,
        hover = hovered,
        cursor = "pointer",
        accessible_name = "Back to quick settings",
        on_click = function() M.page:set("") end,
        translate = hovered:map(function(v) return { x = v and -3 or 0 } end),
        animate = { translate = { duration = 140, easing = "out_cubic" } },
        children = {
            icons.doodle("chevron-left", theme.icon.md, theme.DEEP_BLUE),
            k.hand(title, theme.font.title, { font_weight = theme.BOLD, foreground = theme.DEEP_BLUE, align_v = "center" }),
        },
    }
end

local function build(p, width, height, tips, close)
    local spec = PAGES[p]
    if not spec then return {} end
    local lines, note = {}, nil
    if spec.lines then lines, note = spec.lines(width - 2 * LPAD, tips, close) end
    local head = { back(spec.title), rect { width = "fill" } }
    if spec.on then
        head[3] = controls.toggle { id = "quick.page." .. p, value = spec.on, on_toggle = spec.set }
    end
    local list_h = height - HEAD_H - GAP - (note and NOTE_H + GAP or 0) - (spec.settings and FOOT_H + GAP or 0)
    local children = { row { width = "fill", height = HEAD_H, children = head } }
    if note then
        children[#children + 1] = k.body(note, theme.font.caption, { foreground = theme.INK_SOFT, height = NOTE_H })
    end
    if spec.body then
        children[#children + 1] = column {
            width = "fill", height = list_h, spacing = GAP, scroll = list_scroll, children = spec.body(width, tips),
        }
    else
        children[#children + 1] = column {
            width = "fill",
            height = list_h,
            scroll = devices.height(#lines) > list_h and list_scroll or nil,
            children = #lines > 0 and { devices.sheet(lines, width, 930 + #p) } or {},
        }
    end
    if spec.settings then
        children[#children + 1] = rect {
            height = FOOT_H,
            children = { controls.link {
                id = "quick.page.settings." .. p, size = theme.font.button,
                label = type(spec.link) == "function" and spec.link(#lines) or spec.link,
                on_click = function()
                    close()
                    settings.open(spec.settings, spec.tab)
                end,
            } },
        }
    end
    return { column { width = "fill", height = height, spacing = GAP, children = children } }
end

--- The open page, `width` by `height`; `tips` wraps elided names and `close` shuts the sheet.
function M.view(width, height, tips, close)
    return rect {
        width = width,
        height = height,
        children = key:map(function() return build(M.page:get(), width, height, tips, close) end),
    }
end

return M

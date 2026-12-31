-- Power page under three tabs: Power (profile, screen brightness when there is a backlight, the
-- battery and other batteries UPower knows), then Idle and Keep awake, the two halves of the idle
-- settings the lock builder owns (`modules/lock/idle_page.lua`).
local theme = require("theme")
local util = require("lib.util")
local battery_lib = require("lib.battery")
local osd = require("modules.osd.service")
local c = require("components.controls")
local rows = require("modules.settings.rows")
local icons = require("modules.settings.icons")
local idle_page = require("modules.lock.idle_page")
local store = require("lib.store")

local PROFILE_NAMES = { ["power-saver"] = "Power saver", balanced = "Balanced", performance = "Performance" }

local STATES = {
    charging = "charging",
    discharging = "on battery",
    empty = "empty",
    fully_charged = "full",
    pending_charge = "plugged in, not charging",
    pending_discharge = "waiting to discharge",
    unknown = "",
}

local function duration(seconds)
    local h, m = seconds // 3600, seconds % 3600 // 60
    return h > 0 and string.format("%d h %02d min", h, m) or string.format("%d min", m)
end

local function profile_rows()
    local profiles = mantle.power:map(function(p) return table.concat(p.profiles or {}, ",") end, "")
    return column {
        width = "fill",
        children = profiles:map(function(list)
            if list == "" then
                return { rows.note("This computer has no power modes to pick.") }
            end
            local options = {}
            for name in list:gmatch("[^,]+") do options[#options + 1] = { name, PROFILE_NAMES[name] or name } end
            -- Three profiles read best side by side; a daemon offering more gets a dropdown.
            local pick = {
                id = "power.profile",
                label = "Power mode",
                options = options,
                value = mantle.power:map(function(p) return p.active_profile end),
                on_select = function(name) mantle.power:set_profile(name) end,
            }
            if #options > 3 then return { rows.line({ rows.label("Mode") }, { rows.dropdown(pick) }) } end
            pick.id = "settings.power.profile"
            return { rows.line({ c.radio_group(pick) }) }
        end),
    }
end

local function set_brightness(percent)
    osd.brightness_by_hand()
    mantle.brightness:set(math.max(1, math.min(100, percent)))
end

-- `mantle.brightness` never pushes without a backlight, so the rows stay hidden on a desktop.
local function brightness_rows()
    return column {
        width = "fill",
        visible = mantle.brightness:map(function() return true end, false),
        children = {
            rows.heading("Screen"),
            rows.line({
                icons.glyph("brightness", theme.icon.control),
                c.slider {
                    id = "settings.power.brightness",
                    width = theme.settings.brightness_slider_w,
                    value = mantle.brightness:map(function(b) return b.percent / 100 end, 0),
                    on_change = function(v) set_brightness(v * 100) end,
                    on_wheel = util.by_hand(util.notches(function(n)
                        local b = mantle.brightness:get()
                        if b then set_brightness(b.percent + n * 5) end
                    end)),
                },
            }),
        },
    }
end

local function battery_text(b)
    if not b.present then return "No battery: this machine runs on mains." end
    local parts = { b.percent .. "%", STATES[b.state] or "" }
    if b.state == "discharging" and b.time_to_empty then parts[#parts + 1] = duration(b.time_to_empty) .. " left" end
    local to_full, stop = battery_lib.charge_left(b)
    if to_full then parts[#parts + 1] = (stop < 100 and stop .. "% in " or "full in ") .. duration(to_full) end
    if b.health then parts[#parts + 1] = "health " .. b.health .. "%" end
    return table.concat(parts, "  ·  ")
end

-- UPower's charge limit, shown only where the battery supports one.
local function threshold_rows()
    local threshold = mantle.battery:map(function(b) return b.charge_threshold end)
    return column {
        width = "fill",
        children = threshold:map(function(t) return t and t.supported or false end):map(function(supported)
            if not supported then return {} end
            return {
                rows.line({ icons.glyph("battery", theme.icon.md), rows.label("Limit charging") }, {
                    rows.caption(threshold:map(function(t)
                        return t and string.format("stops at %d%%, resumes below %d%%", t["end"], t.start) or ""
                    end)),
                    c.toggle {
                        id = "settings.power.charge_limit",
                        value = threshold:map(function(t) return t and t.enabled or false end),
                        on_toggle = function(on) mantle.battery:enable_charge_threshold(on) end,
                    },
                }),
            }
        end),
    }
end

local function battery_rows()
    local others = mantle.battery:map(function(b) return rows.key(b.peripherals, { "id", "name", "icon", "percent", "level" }) end, "")
    return {
        rows.heading("Battery", {
            rows.caption(mantle.power:map(function(p)
                return p.energy_rate and p.energy_rate > 0 and string.format("%.1f W", p.energy_rate) or ""
            end, "")),
        }),
        rows.line({
            icons.glyph("battery", theme.icon.md),
            rows.label(mantle.battery:map(battery_text, "Reading the battery…")),
        }),
        threshold_rows(),
        rows.line({ icons.glyph("battery", theme.icon.md), rows.label("Adjust brightness and power mode on battery") }, {
            c.toggle {
                id = "settings.power.source_adapt",
                value = store.power_source_adapt,
                on_toggle = function(on) store:set("power_source_adapt", on) end,
            },
        }),
        column {
            width = "fill",
            children = others:map(function()
                local list = {}
                for _, p in ipairs(mantle.battery:get() and mantle.battery:get().peripherals or {}) do
                    list[#list + 1] = rows.line({
                        icons.glyph(p.icon or "peripheral", theme.icon.md),
                        rows.label(p.name),
                    }, {
                        rows.caption(p.percent and (p.percent .. "%") or (p.level or "")),
                    })
                end
                return list
            end),
        },
    }
end

return {
    key = "power",
    title = "Power",
    build = function()
        local strip, tab = rows.tabs("power", { "Power", "Idle", "Keep awake" })
        local power = { rows.heading("Power mode"), profile_rows(), brightness_rows() }
        for _, node in ipairs(battery_rows()) do power[#power + 1] = node end
        return {
            strip,
            rows.pane(tab, 1, power),
            -- The idle rows sit on the ruled pitch themselves.
            rows.pane(tab, 2, { idle_page("idle") }),
            rows.pane(tab, 3, { idle_page("awake") }),
        }
    end,
}

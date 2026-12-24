-- Displays page: two or more screens drawn as paper rectangles arranged by position, then each screen's
-- resolution, refresh rate, scale and whether it is used, set through `mantle.outputs`. A change
-- waits on a taped note until kept, and goes back by itself otherwise. Without `mantle.outputs`
-- the screens are listed read only. Night light has its own tab.
local theme = require("theme")
local k = require("lib.paper")
local c = require("components.controls")
local rows = require("modules.settings.rows")
local tips = require("modules.settings.tips")
local nightlight_page = require("modules.nightlight.page")
local displays = require("modules.displays.pending")
local G = require("modules.lock.glyphs")

local outputs = mantle.outputs
local MAP_W, MAP_H = rows.WIDTH - theme.settings.display_map_inset, rows.PITCH * 6 - theme.settings.display_map_trim
local SCALE_MIN, SCALE_MAX, SCALE_STEP = 0.5, 3, 0.25

local function hz(s)
    return s.refresh > 0 and string.format("%.0f", s.refresh) or nil
end

-- Every screen scaled into one box; a screen is a sheet of card stock with its name pencilled on.
local function arrangement(screens)
    local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
    for _, s in ipairs(screens) do
        x0, y0 = math.min(x0, s.x), math.min(y0, s.y)
        x1, y1 = math.max(x1, s.x + s.width), math.max(y1, s.y + s.height)
    end
    local f = math.min((MAP_W - theme.settings.display_min_size) / (x1 - x0), (MAP_H - theme.settings.display_scale_inset) / (y1 - y0))
    local ox = (MAP_W - (x1 - x0) * f) / 2
    local oy = (MAP_H - (y1 - y0) * f) / 2
    local sheets = {}
    for i, s in ipairs(screens) do
        local w, h = math.floor(s.width * f), math.floor(s.height * f)
        sheets[i] = rect {
            padding = { left = math.floor(ox + (s.x - x0) * f), top = math.floor(oy + (s.y - y0) * f) },
            children = {
                rect {
                    rotate = (i % 2 == 0) and 0.8 or -0.6,
                    children = {
                        k.sheet {
                            width = w,
                            height = h,
                            seed = 300 + i,
                            depth = theme.paper.control_tear,
                            color = i % 2 == 1 and theme.CARD_BLUE or theme.CARD,
                            shadows = theme.SHADOW.rest,
                            child = column {
                                align_h = "center",
                                align_v = "center",
                                spacing = 0,
                                children = {
                                    k.hand(rows.clip(displays.label(s.name), 14), theme.font.title, { font_weight = theme.BOLD, foreground = theme.DEEP_BLUE, align_h = "center" }),
                                    k.body(s.width .. " × " .. s.height, theme.font.sm, { foreground = theme.INK, align_h = "center" }),
                                },
                            },
                        },
                        k.tape { width = theme.settings.display_tape_w, height = theme.control.check, rotate = i % 2 == 0 and -3 or 2.5, seed = 40 + i },
                    },
                },
            },
        }
    end
    return rect { width = MAP_W, height = MAP_H, padding = { top = theme.spacing.sm }, children = sheets }
end

-- Read only, from `mantle.screens`.
local function details(s)
    local scale = s.fractional_scale or s.scale
    local parts = { s.width .. " × " .. s.height }
    if hz(s) then parts[#parts + 1] = hz(s) .. " Hz" end
    parts[#parts + 1] = "scale " .. string.format("%g", scale)
    parts[#parts + 1] = "at " .. s.x .. ", " .. s.y
    if s.orientation ~= "normal" then parts[#parts + 1] = "turned " .. s.orientation end
    return table.concat(parts, "  ·  ")
end

local function read_only()
    return column {
        width = "fill",
        children = mantle.screens:map(function(screens)
            local list = {}
            for _, s in ipairs(screens) do
                list[#list + 1] = rows.heading(s.name, { rows.caption(s.model ~= "" and s.model or (s.description or "")) })
                list[#list + 1] = rows.line({ rows.label(details(s)) })
            end
            return list
        end),
    }
end

-- One change at a time: the cover stops the pointer until it is kept or undone, this the keyboard.
local function set(name, settings)
    if not displays.showing:get() then outputs:set(name, settings) end
end

-- "2560x1440@143.998" -> "2560x1440", 143.998
local function split(mode)
    local size, rate = mode:match("^(%d+x%d+)@?([%d.]*)$")
    return size, tonumber(rate)
end

local function area(size)
    local w, h = size:match("(%d+)x(%d+)")
    return tonumber(w) * tonumber(h)
end

local function sizes(o)
    local seen, list = {}, {}
    for _, m in ipairs(o.modes) do
        local size = split(m)
        if size and not seen[size] then
            seen[size] = true
            list[#list + 1] = size
        end
    end
    table.sort(list, function(a, b) return area(a) > area(b) end)
    local options = {}
    for i, size in ipairs(list) do options[i] = { size, (size:gsub("x", " × ")) } end
    return options
end

-- The modes of one size, fastest first; a rate that rounds like the one before keeps its decimals.
local function rates(o, size)
    local list = {}
    for _, m in ipairs(o.modes) do
        local s, rate = split(m)
        if s == size and rate then list[#list + 1] = { m, rate } end
    end
    table.sort(list, function(a, b) return a[2] > b[2] end)
    local options, last = {}, nil
    for i, m in ipairs(list) do
        local label = string.format("%.0f Hz", m[2])
        if label == last then label = string.format("%.2f Hz", m[2]) end
        last = label
        options[i] = { m[1], label }
    end
    return options
end

-- Paper discs step the scale by a quarter, from 0.5 to 3; a scale off the grid steps onto it.
local function scale_stepper(o)
    local now = o.scale or 1
    local function step(dir)
        local grid = dir > 0 and math.floor(now / SCALE_STEP + 1e-6) or math.ceil(now / SCALE_STEP - 1e-6)
        local to = math.max(SCALE_MIN, math.min(SCALE_MAX, (grid + dir) * SCALE_STEP))
        if math.abs(to - now) > 1e-3 then set(o.name, { scale = to }) end
    end
    local function disc(dir, icon, label)
        local id = "settings.displays.scale." .. (dir > 0 and "up." or "down.") .. o.name
        return tips.wrap(c.disc_button { id = id, icon = icon, size = theme.control.sm, seed = dir > 0 and 5 or 3, tooltip = label,
            on_click = function() step(dir) end }, "paper.disc." .. id, label)
    end
    return row {
        -- No wheel: scrolling the page past it would resize everything on screen.
        spacing = theme.spacing.xs,
        children = {
            disc(-1, G.less, "Smaller"),
            k.hand(string.format("%g×", math.floor(now * 1000 + 0.5) / 1000), theme.font.heading, {
                font_weight = theme.BOLD, width = theme.lock.duration_w, text_align = "center", align_v = "center", foreground = theme.DEEP_BLUE,
            }),
            disc(1, G.more, "Larger"),
        },
    }
end

local function screen_rows(o, lit)
    local list = { rows.heading(rows.clip(displays.label(o.name), 24), { rows.caption(o.name) }) }
    -- The last lit screen can't go off: nothing would be left to turn it back on from.
    local only = o.enabled and lit == 1
    if not only then
        list[#list + 1] = rows.line({ rows.label("Use this screen") }, {
            c.toggle {
                id = "settings.displays.on." .. o.name,
                value = o.enabled,
                on_toggle = function(on) set(o.name, { enabled = on }) end,
            },
        })
    end
    if not o.enabled then return list end
    local size = o.mode and split(o.mode)
    list[#list + 1] = rows.line({ rows.label("Resolution") }, {
        rows.dropdown { id = "displays.size." .. o.name, options = sizes(o), value = size, label = "Resolution",
            on_select = function(v) set(o.name, { mode = v }) end },
    })
    list[#list + 1] = rows.line({ rows.label("Refresh rate") }, {
        rows.dropdown { id = "displays.rate." .. o.name, options = size and rates(o, size) or {}, value = o.mode, label = "Refresh rate",
            on_select = function(v) set(o.name, { mode = v }) end },
    })
    list[#list + 1] = rows.line({ rows.label("Scale") }, { scale_stepper(o) })
    return list
end

-- Rebuilt only when a screen changes, not on each second of a countdown.
local shape = outputs:map(function(s)
    return s and rows.key(s.outputs, { "name", "enabled", "mode", "scale", "description" }) or ""
end, "")

local function controls()
    return column {
        width = "fill",
        children = shape:map(function(key)
            local s = outputs:get()
            if key == "" or not s then return { read_only() } end
            local list, lit = {}, displays.lit(s)
            for _, o in ipairs(s.outputs) do
                for _, node in ipairs(screen_rows(o, lit)) do list[#list + 1] = node end
            end
            return list
        end),
    }
end

return {
    key = "displays",
    title = "Displays",
    covered = displays.showing,
    cover = function() return displays.note("settings.displays", theme.settings.display_note_w) end,
    build = function()
        local strip, tab = rows.tabs("displays", { "Screens", "Night light" })
        local screens = {
            -- One screen has no arrangement, and its settings fit without scrolling.
            column {
                width = "fill",
                visible = mantle.screens:map(function(screens) return #screens > 1 end, false),
                children = {
                    rows.heading("Arrangement"),
                    rect {
                        width = "fill",
                        height = MAP_H + theme.settings.display_footer_h,
                        children = mantle.screens:map(function(screens)
                            return #screens > 1 and { arrangement(screens) } or {}
                        end),
                    },
                },
            },
            controls(),
        }
        return { strip, rows.pane(tab, 1, screens), rows.pane(tab, 2, { nightlight_page() }) }
    end,
}

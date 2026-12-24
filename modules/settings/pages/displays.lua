-- Displays page: with two or more screens, a sheet per screen to pick from, left to right as they
-- stand; under it the picked screen's resolution, refresh rate, scale and whether it is used, set
-- through `mantle.outputs`. One screen's settings at a time, so the page never scrolls. A change waits
-- on a taped note until kept, and goes back by itself otherwise. Without `mantle.outputs` the screens
-- are listed read only. Night light has its own tab.
local theme = require("theme")
local k = require("lib.paper")
local c = require("components.controls")
local rows = require("modules.settings.rows")
local tips = require("modules.settings.tips")
local nightlight_page = require("modules.nightlight.page")
local displays = require("modules.displays.pending")
local G = require("modules.lock.glyphs")

local outputs = mantle.outputs
local SCALE_MIN, SCALE_MAX, SCALE_STEP = 0.5, 3, 0.25

local function hz(s)
    return s.refresh > 0 and string.format("%.0f", s.refresh) or nil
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

-- Every connected screen, left to right as they stand; the ones turned off come last.
local function ordered()
    local x, list = {}, {}
    for _, s in ipairs(mantle.screens:get() or {}) do x[s.name] = s.x end
    for i, o in ipairs((outputs:get() or {}).outputs or {}) do list[i] = o end
    table.sort(list, function(a, b)
        local ax, bx = x[a.name] or math.huge, x[b.name] or math.huge
        if ax ~= bx then return ax < bx end
        return a.name < b.name
    end)
    return list
end

local function picked_of(list, name)
    for _, o in ipairs(list) do
        if o.name == name then return o end
    end
    return list[1]
end

-- One screen to pick: the picked one is blue, one turned off says so.
local function tile(o, i, n, on)
    local gap = theme.spacing.roomy
    local w = math.min(theme.settings.display_tile_w, math.floor((rows.WIDTH - theme.spacing.xl) / n) - gap)
    local over = hover("settings.displays.tile." .. o.name)
    local size = o.enabled and o.mode and split(o.mode)
    return rect {
        hover = over,
        cursor = "pointer",
        accessible_name = displays.label(o.name),
        on_click = function() displays.picked:set(o.name) end,
        children = {
            rect {
                rotate = i % 2 == 0 and 0.8 or -0.6,
                translate = over:map(function(v) return { x = 0, y = v and not on and -3 or 0 } end),
                animate = { translate = { duration = 140, easing = "out_cubic" } },
                children = {
                    k.sheet {
                        width = w,
                        height = theme.settings.display_tile_h,
                        seed = 300 + i,
                        depth = theme.paper.control_tear,
                        color = on and theme.CARD_BLUE or theme.CARD,
                        shadows = theme.SHADOW.rest,
                        child = column {
                            align_h = "center",
                            align_v = "center",
                            spacing = 0,
                            children = {
                                k.hand(rows.clip(displays.label(o.name), 14), theme.font.title, {
                                    font_weight = theme.BOLD, foreground = on and theme.DEEP_BLUE or theme.INK_SOFT, align_h = "center",
                                }),
                                k.body(size and (size:gsub("x", " × ")) or "off", theme.font.sm, { foreground = theme.INK_SOFT, align_h = "center" }),
                            },
                        },
                    },
                    k.tape { width = theme.settings.display_tape_w, height = theme.control.check, rotate = i % 2 == 0 and -3 or 2.5, seed = 40 + i },
                },
            },
        },
    }
end

local function controls()
    return column {
        width = "fill",
        children = computed({ shape, displays.picked, mantle.screens }, function(key, name)
            if key == "" then return { read_only() } end
            local list = ordered()
            local chosen = picked_of(list, name)
            local out = screen_rows(chosen, displays.lit(outputs:get()))
            if #list == 1 then return out end
            local tiles = {}
            for i, o in ipairs(list) do tiles[i] = tile(o, i, #list, o == chosen) end
            table.insert(out, 1, row {
                align_h = "center",
                height = rows.PITCH * 5,
                spacing = theme.spacing.roomy,
                padding = { top = rows.PITCH },
                children = tiles,
            })
            return out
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
        return { strip, rows.pane(tab, 1, { controls() }), rows.pane(tab, 2, { nightlight_page() }) }
    end,
}

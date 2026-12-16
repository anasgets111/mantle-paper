-- Quick settings' choosers: a card-stock list that opens under a row or the tiles, one line per
-- choice, the current one ticked in blue. The audio lists live here; modules/quick/networks.lua
-- builds Wi-Fi and Bluetooth ones from the same line and sheet.
local theme = require("theme")
local k = require("lib.paper")
local util = require("lib.util")
local controls = require("components.controls")
local icons = require("components.icons")

local ROW, PAD = theme.quick.device_row_h, theme.quick.device_pad

local M = {}

--- The list's height for `n` lines, so the sheet around it can be cut to fit.
function M.height(n)
    return n * ROW + PAD * 2
end

--- One line. o = { slot, label, width, index, tips, on_click, ticked? = bool signal, trail? = node }
function M.line(o)
    local hovered = hover(o.slot)
    local keyed = focus_visible(o.slot .. ".focus")
    local cut = elided(o.slot .. ".cut")
    local ticked = o.ticked or false
    local ink = util.choose(ticked, theme.DEEP_BLUE, theme.INK)
    return o.tips.wrap(rect {
        width = o.width,
        height = ROW,
        hover = hovered,
        focus_visible = keyed,
        focus_ring = false,
        accessible_name = o.label,
        cursor = "pointer",
        on_click = o.on_click,
        children = {
            -- Hover: a strip of blue stock under the line, opaque like every fill on the sheet.
            rect {
                width = "fill",
                height = ROW - theme.quick.device_highlight_inset,
                align_v = "center",
                shape = k.torn(o.width, ROW - theme.quick.device_highlight_inset, 120 + o.index, theme.paper.fine_tear),
                background = theme.STOCK.primary[1],
                opacity = util.choose(hovered, 1, 0),
                animate = { opacity = { duration = 120 } },
            },
            row {
                width = "fill",
                height = "fill",
                spacing = theme.spacing.snug,
                padding = { left = theme.spacing.snug, right = theme.spacing.snug },
                children = {
                    rect {
                        width = theme.quick.device_mark,
                        height = theme.quick.device_mark,
                        align_v = "center",
                        opacity = util.choose(ticked, 1, 0),
                        children = { icons.doodle("check", theme.icon.md, theme.DEEP_BLUE) },
                    },
                    k.body(o.label, theme.font.label, { width = "fill", elide = "end", elided = cut, align_v = "center", foreground = ink }),
                    o.trail,
                },
            },
            rect {
                opacity = util.choose(keyed, 1, 0),
                children = { controls.pencil_loop(o.width, ROW, 70 + o.index, theme.quick.device_loop_inset) },
            },
        },
    }, o.slot, function()
        return cut:get() and o.label or ""
    end)
end

--- The sheet under `lines`, `width` wide; `seed` tears its edge.
function M.sheet(lines, width, seed)
    return k.sheet {
        width = width,
        height = M.height(#lines),
        seed = seed,
        depth = theme.paper.light_tear,
        color = theme.CARD_LIGHT,
        shadows = theme.SHADOW.rest,
        fx = { rim = 0 },
        child = column { width = "fill", padding = PAD, children = lines },
    }
end

local SET_DEFAULT = { sinks = "set_default_sink", sources = "set_default_source" }

--- The list of `kind` ("sinks" or "sources") from `audio`, `width` wide. A click makes that device
--- the default. `tips` wraps the names, which elide.
function M.build(kind, audio, width, tips)
    local lines = {}
    for i, device in ipairs(audio and audio[kind] or {}) do
        lines[i] = M.line {
            slot = "quick.device." .. kind .. "." .. device.id,
            label = device.name,
            width = width - PAD * 2,
            index = i,
            tips = tips,
            ticked = mantle.audio:map(function(a)
                for _, d in ipairs(a[kind] or {}) do
                    if d.id == device.id then return d.active end
                end
                return false
            end, false),
            on_click = function() mantle.audio[SET_DEFAULT[kind]](mantle.audio, device.id) end,
        }
    end
    return M.sheet(lines, width, kind == "sinks" and 931 or 937)
end

return M

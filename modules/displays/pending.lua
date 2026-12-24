-- Screen changes through `mantle.outputs`, shared by the Displays page and the plug-in note: the taped
-- note a change waits on (countdown, Keep, Undo, the last error) and which screens are lit.
local theme = require("theme")
local k = require("lib.paper")
local controls = require("components.controls")

local outputs = mantle.outputs
local M = {}

--- How many screens are on in an `OutputsState`.
function M.lit(state)
    local n = 0
    for _, o in ipairs(state and state.outputs or {}) do
        if o.enabled then n = n + 1 end
    end
    return n
end

--- A laptop's own panel, by connector name.
function M.is_laptop(name)
    return name:match("^eDP") ~= nil or name:match("^LVDS") ~= nil or name:match("^DSI") ~= nil
end

--- Whether the note has something to say: a countdown or an error.
M.showing = outputs:map(function(s) return s ~= nil and (s.pending ~= nil or s.error ~= nil) end, false)

--- The note, `width` wide; `id` keeps each copy's control names apart, `on_keep` runs after Keep, and
--- `on_close`, when given, gets a close disc. Hidden with nothing to say.
function M.note(id, width, on_keep, on_close)
    local waiting = outputs:map(function(s) return s ~= nil and s.pending ~= nil end, false)
    return rect {
        visible = M.showing,
        children = {
            controls.sticky {
                width = width,
                seed = 53,
                rotate = 1,
                child = column {
                    width = "fill",
                    spacing = theme.spacing.xs,
                    padding = { left = theme.spacing.roomy, right = theme.spacing.roomy, top = theme.spacing.lg, bottom = theme.spacing.md },
                    children = {
                        row {
                            width = "fill",
                            children = {
                                k.hand(outputs:map(function(s)
                                    local p = s and s.pending
                                    return p and string.format("Keep this? Going back in %d s", p.seconds_left) or ""
                                end, ""), theme.font.title, { font_weight = theme.BOLD, width = "fill", visible = waiting }),
                                on_close and controls.disc_button {
                                    id = id .. ".close", icon = "close", size = theme.control.sm, tooltip = "Close", on_click = on_close,
                                } or nil,
                            },
                        },
                        k.body(outputs:map(function(s) return s and s.error or "" end, ""), theme.font.md, {
                            foreground = theme.DEEP_RED, width = "fill", wrap = "word",
                            visible = outputs:map(function(s) return s ~= nil and s.error ~= nil end, false),
                        }),
                        row {
                            align_h = "end",
                            spacing = theme.spacing.roomy,
                            visible = waiting,
                            children = {
                                controls.button { id = id .. ".undo", label = "Undo", on_click = function() outputs:revert() end },
                                controls.button { id = id .. ".keep", label = "Keep", kind = "primary", on_click = function()
                                    outputs:keep()
                                    if on_keep then on_keep() end
                                end },
                            },
                        },
                    },
                },
            },
        },
    }
end

return M

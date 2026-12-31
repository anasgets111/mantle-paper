-- Screen changes through `mantle.outputs`, shared by the Displays page and the plug-in note: the taped
-- note a change waits on (countdown, Keep, Undo, or the last error and OK) and which screens are lit.
local theme = require("theme")
local k = require("lib.paper")
local controls = require("components.controls")

local ui_state = require("lib.ui_state")

local outputs = mantle.outputs
local M = {}

-- The screen whose settings the Displays page shows; the first one until picked.
M.picked = state("settings.displays.picked", "")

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

--- What the user would call a screen: the laptop's own, else the monitor's model, else the compositor's
--- label, else the connector.
function M.label(name)
    if M.is_laptop(name) then return "Laptop screen" end
    for _, s in ipairs(mantle.screens:get() or {}) do
        if s.name == name and s.model ~= "" then return s.model end
    end
    for _, o in ipairs((outputs:get() or {}).outputs or {}) do
        if o.name == name and o.description ~= "" then return o.description end
    end
    return name
end

--- Whether the note has something to say: a countdown or an error.
M.showing = outputs:map(function(s) return s ~= nil and (s.pending ~= nil or s.error ~= nil) end, false)

--- The connector the plug-in note asks about; "" while it doesn't.
M.plugged = state("displays.plugged", "")

--- Whether the note over the desktop is up: a plug-in, or a change that still waits once its page in Settings is shut.
M.floating = computed({ outputs, M.plugged, ui_state.modal_showing("settings"), state("settings.page", "wifi") },
    function(s, name, open, page)
        return name ~= "" or s.pending ~= nil and not (open and page == "displays")
    end, false)

-- The engine's words for a person.
local function problem(text)
    if text:find("is the last lit screen", 1, true) then
        return "This is the only screen that is on, so it stays on."
    elseif text:find("have not changed yet", 1, true) then
        return "The screen is still changing. Try again in a moment."
    elseif text:find(": asked for ", 1, true) then
        return "The screen could not do that, so it went back."
    elseif text:find("was unplugged", 1, true) then
        return "A screen was unplugged, so nothing was changed."
    end
    return text:sub(1, 1):upper() .. text:sub(2) .. (text:find("%.$") and "" or ".")
end

--- The note, `width` wide; `id` keeps each copy's control names apart, and `on_keep` runs when Keep is
--- pressed, which the engine may still refuse through `error`. Hidden with nothing to say.
function M.note(id, width, on_keep)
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
                        k.hand(outputs:map(function(s)
                            local p = s and s.pending
                            return p and string.format("Keep this? Going back in %d s", p.seconds_left) or ""
                        end, ""), theme.font.title, { font_weight = theme.BOLD, width = "fill", visible = waiting }),
                        k.body(outputs:map(function(s) return s and s.error and problem(s.error) or "" end, ""), theme.font.md, {
                            foreground = theme.DEEP_RED, width = "fill", wrap = "word",
                            visible = outputs:map(function(s) return s ~= nil and s.error ~= nil end, false),
                        }),
                        rect {
                            align_h = "end",
                            visible = waiting:map(function(on) return not on end),
                            -- With nothing pending, `revert` only clears the error.
                            children = { controls.button { id = id .. ".ok", label = "OK", on_click = function() outputs:revert() end } },
                        },
                        row {
                            align_h = "end",
                            spacing = theme.spacing.roomy,
                            visible = waiting,
                            children = {
                                controls.button { id = id .. ".undo", label = "Undo", on_click = function() outputs:revert() end },
                                controls.button { id = id .. ".keep", label = "Keep", kind = "primary", on_click = function()
                                    if on_keep then on_keep() end
                                    outputs:keep()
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

-- A sticky note when a screen is plugged into a laptop while the shell runs: use both, only the new
-- one, only the laptop, or the Displays page. A choice waits on the shared Keep / Undo note. The note
-- sits at the top of the laptop panel, or of whichever screen is still on, and takes the keyboard
-- only while the pointer is on it, so Escape closes it without a plug-in stealing typing.
-- A screen that already has kept settings gets them from Mantle and no note.
local theme = require("theme")
local k = require("lib.paper")
local controls = require("components.controls")
local icons = require("components.icons")
local displays = require("modules.displays.pending")
local settings = require("modules.settings")
local rows = require("modules.settings.rows")

local outputs = mantle.outputs
local W = theme.prompt.width
-- The new screen's connector name; "" while closed.
local plugged = state("displays.plugged", "")
-- The pointer is on the note, on whichever screen holds it.
local pointed = state("displays.plugged.pointed", false)

local function find(s, name)
    for _, o in ipairs(s and s.outputs or {}) do
        if o.name == name then return o end
    end
end

local function laptop_of(s)
    for _, o in ipairs(s and s.outputs or {}) do
        if displays.is_laptop(o.name) then return o end
    end
end

--- The screen to ask about after a push, or nil: one connected since `before` (nil at start and
--- reload), with no kept settings, beside a laptop panel.
local function offer(now, before)
    if not before or not now or not laptop_of(now) then return nil end
    for _, o in ipairs(now.outputs) do
        if not find(before, o.name) and not displays.is_laptop(o.name) and o.saved == nil then return o.name end
    end
end

outputs:on_change(function(now, before)
    local name = offer(now, before)
    if name then
        plugged:set(name)
    elseif plugged:get() ~= "" and not find(now, plugged:get()) then
        plugged:set("")
    end
end)

-- The laptop panel while it is on, else the first screen that is.
local host = outputs:map(function(s)
    local laptop = laptop_of(s)
    if laptop and laptop.enabled then return laptop.name end
    for _, o in ipairs(s and s.outputs or {}) do
        if o.enabled then return o.name end
    end
    return ""
end, "")
-- The note left the pointer's screen, so its leave never comes.
host:on_change(function() pointed:set(false) end)

-- What the user would call it: the monitor's model, else the compositor's label, else the connector.
local function label(name)
    for _, sc in ipairs(mantle.screens:get() or {}) do
        if sc.name == name and sc.model ~= "" then return sc.model end
    end
    local o = find(outputs:get(), name)
    return o and o.description ~= "" and o.description or name
end

-- ponytail: projector makers' names in the EDID, so a monitor reads by its model instead.
local function is_projector(name)
    local o = find(outputs:get(), name)
    local text = (label(name) .. " " .. (o and o.description or "")):lower()
    return text:find("projector", 1, true) or text:find("epson", 1, true) or text:find("optoma", 1, true)
        or text:find("%f[%a]pj") ~= nil
end

local function close() plugged:set("") end

-- Turns each of `on` on, then `off` off, so the last-lit guard never refuses the change. Returns
-- whether anything changed.
local function use(on, off)
    local s, changed = outputs:get(), false
    for _, name in ipairs(on) do
        local o = find(s, name)
        if o and not o.enabled then
            outputs:set(name, { enabled = true })
            changed = true
        end
    end
    if off and off ~= "" then
        outputs:set(off, { enabled = false })
        changed = true
    end
    return changed
end

local function choices(name, output)
    local laptop = laptop_of(outputs:get())
    local lname = laptop and laptop.name or ""
    local bw = (W - theme.prompt.pad - theme.spacing.lg - theme.spacing.roomy) / 2
    local function button(id, text, kind, fn)
        return controls.button { id = "displays.plugged." .. id .. "." .. output, label = text, kind = kind, width = bw, on_click = fn }
    end
    local projector = is_projector(name)
    return {
        row {
            width = "fill",
            spacing = theme.spacing.sm,
            children = {
                icons.doodle("display", theme.icon.md),
                k.hand((projector and "Projector" or rows.clip(label(name), 20)) .. " plugged in", theme.font.title, {
                    font_weight = theme.BOLD, width = "fill", elide = "end",
                }),
                controls.disc_button { id = "displays.plugged.close." .. output, icon = "close", size = theme.control.sm, tooltip = "Close", on_click = close },
            },
        },
        row {
            spacing = theme.spacing.roomy,
            children = {
                button("both", "Use both", "primary", function()
                    -- Both on already: nothing to wait for, so keep at once and stop asking for this screen.
                    if not use({ lname, name }) then
                        outputs:set(name, { enabled = true })
                        outputs:keep()
                        close()
                    end
                end),
                button("new", (projector and "Projector" or rows.clip(label(name), 10)) .. " only", nil, function() use({ name }, lname) end),
            },
        },
        row {
            spacing = theme.spacing.roomy,
            children = {
                button("laptop", "Laptop only", nil, function() use({ lname }, name) end),
                controls.link { id = "displays.plugged.more." .. output, label = "More…", on_click = function()
                    close()
                    settings.open("displays", 1)
                end },
            },
        },
    }
end

local function note(output)
    return column {
        hover = hover("displays.plugged." .. output),
        on_hover = function(h) pointed:set(h) end,
        visible = host:map(function(h) return h == output end),
        spacing = theme.spacing.sm,
        children = {
            rect {
                visible = outputs:map(function(s) return s == nil or s.pending == nil end, true),
                children = {
                    controls.sticky {
                        width = W,
                        seed = 29,
                        rotate = -1,
                        child = column {
                            width = "fill",
                            spacing = theme.spacing.snug,
                            padding = { left = theme.prompt.pad, right = theme.spacing.lg, top = theme.spacing.tab, bottom = theme.spacing.lg },
                            children = plugged:map(function(name) return name ~= "" and choices(name, output) or {} end),
                        },
                    },
                },
            },
            displays.note("displays.plugged." .. output, W, close, close),
        },
    }
end

return panel {
    id = "paper-displays-plugged",
    namespace = "paper-displays-plugged",
    layer = "overlay",
    anchor = { top = true },
    margin = { top = theme.spacing.xl },
    visible = plugged:map(function(name) return name ~= "" end),
    -- A note closed under the pointer never hears it leave.
    reset_on_close = { pointed },
    keyboard_interactivity = pointed:map(function(h) return h and "on_demand" or "none" end),
    on_escape = close,
    child = function(output) return note(output) end,
}

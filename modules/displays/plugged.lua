-- A sticky note when a screen is plugged into a laptop while the shell runs: use both, only the new
-- one, only the laptop, or the Displays page. A choice waits on the shared Keep / Undo note. The note
-- sits at the top of the laptop panel, or of whichever screen is still on. It never takes the keyboard,
-- so a plug-in can't steal typing; its disc closes it. Every plug-in asks, kept settings or not: what
-- suits a lecture hall's projector doesn't suit the TV at home. A change made in Settings shows its Keep / Undo here
-- too once that page is shut.
local theme = require("theme")
local k = require("lib.paper")
local controls = require("components.controls")
local icons = require("components.icons")
local displays = require("modules.displays.pending")
local idle = require("modules.lock.idle")
local settings = require("modules.settings")
local rows = require("modules.settings.rows")

local outputs = mantle.outputs
local W = theme.prompt.width
local plugged = displays.plugged
-- Some monitors leave while the screens are off and come back with them: they are not news.
local waking = pulse(idle.blanked, 10000)
-- Keep was pressed: the note closes once the change is saved, and stays if the engine refuses.
local keeping = false
-- A choice's second half: { on = names to wait for, off = the screen to turn off once they are lit }.
-- Named, because lighting a screen reloads the config and a local would be lost.
---@type StateSignal<{ on: string[], off: string }|false>
local after = state("displays.plugged.after", false)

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
--- reload), beside a laptop panel.
local function offer(now, before)
    if not before or not now or not laptop_of(now) or idle.blanked:get() or waking:get() then return nil end
    for _, o in ipairs(now.outputs) do
        if not find(before, o.name) and not displays.is_laptop(o.name) then return o.name end
    end
end

-- Mantle turns a screen kept off dark again beside any other, so a laptop kept off for one projector
-- would go dark next to the next TV. Alone, it is lit: forget the "off" then.
local function lone_laptop(s)
    local laptop = laptop_of(s)
    return laptop and #s.outputs == 1 and laptop.enabled and not s.pending
        and laptop.saved and laptop.saved.enabled == false and laptop.name or nil
end

local forgetting = false
local function forget_off(s)
    if forgetting or not lone_laptop(s) then return end
    forgetting = true
    -- After the engine's own relighting has settled (5 s): it refuses to keep before that.
    timer(6000, function()
        forgetting = false
        local name = lone_laptop(outputs:get())
        if not name then return end
        outputs:set(name, { enabled = true })
        outputs:keep()
    end)
end

local function finish(now, before)
    if before and before.pending and not now.pending then after:set(false) end
    local rest = after:get()
    if rest then
        for _, name in ipairs(rest.on) do
            local o = find(now, name)
            if not o or not o.enabled then return end
        end
        after:set(false)
        outputs:set(rest.off, { enabled = false })
    end
end

outputs:on_change(function(now, before)
    if not now then return end
    local name = offer(now, before)
    if name then
        keeping = false
        after:set(false)
        plugged:set(name)
    elseif plugged:get() ~= "" and not find(now, plugged:get()) then
        keeping = false
        after:set(false)
        plugged:set("")
    end
    if now.error then
        keeping = false
    elseif keeping and not now.pending then
        keeping = false
        plugged:set("")
    end
    finish(now, before)
    forget_off(now)
end)
forget_off(outputs:get())

-- The laptop panel while it is on, else the first screen that is.
local host = outputs:map(function(s)
    local laptop = laptop_of(s)
    if laptop and laptop.enabled then return laptop.name end
    for _, o in ipairs(s and s.outputs or {}) do
        if o.enabled then return o.name end
    end
    return ""
end, "")

-- ponytail: projector makers' names in the EDID, so a monitor reads by its model instead.
local function is_projector(name)
    local o = find(outputs:get(), name)
    local text = (displays.label(name) .. " " .. (o and o.description or "")):lower()
    return text:find("projector", 1, true) or text:find("epson", 1, true) or text:find("optoma", 1, true)
        or text:find("%f[%a]pj") ~= nil
end

local function close() plugged:set("") end

-- Turns each of `on` on, then `off` off once they are lit: the engine refuses to turn off the last lit
-- screen. Returns whether anything changed.
local function use(on, off)
    local s, changed = outputs:get(), false
    for _, name in ipairs(on) do
        local o = find(s, name)
        if o and not o.enabled then
            outputs:set(name, { enabled = true })
            changed = true
        end
    end
    if not off or off == "" then return changed end
    if changed then
        after:set({ on = on, off = off })
    else
        outputs:set(off, { enabled = false })
    end
    return true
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
                k.hand((projector and "Projector" or rows.clip(displays.label(name), 20)) .. " plugged in", theme.font.title, {
                    font_weight = theme.BOLD, width = "fill", elide = "end",
                }),
                controls.disc_button { id = "displays.plugged.close." .. output, icon = "close", size = theme.control.sm, tooltip = "Close", on_click = close },
            },
        },
        row {
            spacing = theme.spacing.roomy,
            children = {
                button("both", "Use both", "primary", function()
                    if not use({ lname, name }) then close() end
                end),
                button("new", (projector and "Projector" or rows.clip(displays.label(name), 10)) .. " only", nil, function() use({ name }, lname) end),
            },
        },
        row {
            spacing = theme.spacing.roomy,
            children = {
                button("laptop", "Laptop only", nil, function() use({ lname }, name) end),
                controls.link { id = "displays.plugged.more." .. output, label = "More…", on_click = function()
                    displays.picked:set(name)
                    close()
                    settings.open("displays", 1)
                end },
            },
        },
    }
end

local function note(output)
    return column {
        visible = host:map(function(h) return h == output end),
        spacing = theme.spacing.sm,
        children = {
            rect {
                visible = computed({ outputs, plugged }, function(s, name) return name ~= "" and s.pending == nil end, false),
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
            displays.note("displays.plugged." .. output, W, function() keeping = true end),
        },
    }
end

return panel {
    id = "paper-displays-plugged",
    namespace = "paper-displays-plugged",
    layer = "overlay",
    anchor = { top = true },
    margin = { top = theme.spacing.xl },
    visible = displays.floating,
    child = function(output) return note(output) end,
}

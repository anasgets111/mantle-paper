-- The idle settings page body (timers, profiles, inhibit), shown by the settings builder on its
-- Power page. Call it to build the page's node; `.surface` is its tooltip popup. Ported from
-- ~/.config/mantle/modules/global/idle_settings.lua with paper controls.
local theme = require("theme")
local k = require("lib.paper")
local icons = require("components.icons")
local util = require("lib.util")
local controls = require("components.controls")
local idle = require("modules.lock.idle")
local G = require("modules.lock.glyphs")
local tooltip = require("components.tooltip")
local rows = require("modules.settings.rows")

-- The page body: the notebook's content width less its 12 px right padding.
local BODY_W = rows.WIDTH - theme.spacing.md

-- The page is drawn inside the settings modal, so its notes hang from that surface.
local tips = tooltip.new { id = "paper-idle-tip", parent = "paper-modal-host", side = "top" }
local PROFILES = { { "ac", "Plugged in" }, { "battery", "On battery" } }

local settings = idle.settings

local has_battery = mantle.battery:map(function(b) return b.present end, false)
-- The profile being edited: the live one until someone picks the other.
local picked = state("lock.idle.picked", "")
local shown_profile = computed({ picked, idle.active_profile, has_battery }, function(chosen, active, battery)
    if not battery then return "ac" end
    return chosen ~= "" and chosen or active
end)

-- A timeout picker: paper discs step through the stage's options, Never first.
local function stepper(stage)
    local on_key, sec_key = stage.key .. "_on", stage.key .. "_sec"
    local current = computed({ settings, shown_profile }, function(s, profile)
        local held = s[profile]
        return held[on_key] and held[sec_key] or 0
    end)
    local function step(dir)
        -- The stage's options plus whatever either profile stores, so a hand-set value is a stop too.
        local resolved = idle.settings:get()
        local seen, options = {}, {}
        for _, sec in ipairs({ 0, resolved.ac[sec_key], resolved.battery[sec_key], table.unpack(stage.options) }) do
            if not seen[sec] then
                seen[sec] = true
                options[#options + 1] = sec
            end
        end
        table.sort(options)
        local at = util.index_of(options, current:get()) or 1
        local sec = options[math.max(1, math.min(#options, at + dir))]
        local profile = shown_profile:get()
        local held = idle.read(idle.settings:get())[profile]
        -- Never keeps the stored seconds, so switching back on restores them.
        held[on_key] = sec > 0
        if sec > 0 then held[sec_key] = sec end
        idle.write({ [profile] = held })
    end
    return row {
        spacing = theme.spacing.xs,
        align_v = "center",
        on_wheel = function(_, steps) step(steps > 0 and 1 or -1) end,
        children = {
            tips.wrap(controls.disc_button { id = "lock.idle.less." .. stage.key, icon = G.less, size = theme.control.sm, seed = 3,
                tooltip = "Shorter", on_click = function() step(-1) end }, "paper.disc.lock.idle.less." .. stage.key, "Shorter"),
            k.hand(current:map(idle.format), theme.font.heading, {
                font_weight = theme.BOLD, width = theme.lock.duration_w, text_align = "center", align_v = "center",
                foreground = current:map(function(sec) return sec > 0 and theme.DEEP_BLUE or theme.INK_SOFT end),
            }),
            tips.wrap(controls.disc_button { id = "lock.idle.more." .. stage.key, icon = G.more, size = theme.control.sm, seed = 5,
                tooltip = "Longer", on_click = function() step(1) end }, "paper.disc.lock.idle.more." .. stage.key, "Longer"),
        },
    }
end

-- The actions in the order they run on the profile on screen, then the Never ones. Rows are keyed
-- by action, so a time change that passes another action slides its row there.
local order = computed({ settings, shown_profile }, function(s, profile)
    local keys, seen = {}, {}
    for _, entry in ipairs(idle.plan(s, profile).list) do
        if entry.key ~= "dim" then
            keys[#keys + 1] = entry.key
            seen[entry.key] = true
        end
    end
    local count = #keys
    for _, key in ipairs(idle.ACTIONS) do
        if not seen[key] then keys[#keys + 1] = key end
    end
    return { keys = keys, count = count }
end, { keys = idle.ACTIONS, count = 0 })

-- One action: its step number, what it does, then how long after the last input.
local function stage_row(item)
    local key = item.key
    local stage = assert(idle.stage(key))
    local step = order:map(function(o)
        local at = util.index_of(o.keys, key)
        return (at and at <= o.count) and tostring(at) or "–"
    end)
    local enabled = step:map(function(n) return n ~= "–" end)
    return rect {
        width = "fill",
        animate = { move = { duration = 260, easing = "out_cubic" } },
        children = {
            rows.line({
                k.hand(step, theme.font.title, {
                    font_weight = theme.BOLD, width = theme.icon.md, align_v = "center",
                    foreground = util.choose(enabled, theme.BLUE, theme.INK_SOFT),
                }),
                icons.doodle(stage.icon, theme.icon.md, theme.INK),
                k.body(stage.title .. " after", theme.font.control, { foreground = util.choose(enabled, theme.INK, theme.INK_SOFT) }),
            }, { stepper(stage) }),
        },
    }
end

local stages = list {
    width = "fill",
    items = order:map(function(o)
        local items = {}
        for i, key in ipairs(o.keys) do items[i] = { key = key } end
        return items
    end),
    key = function(item) return item.key end,
    each = stage_row,
}

-- A ruled row: the words on the left, the switch at the right edge.
local function switch_row(id, label, value, on_toggle)
    return rows.line({ rows.label(label) }, {
        controls.toggle { id = "lock.idle." .. id, value = value, on_toggle = on_toggle },
    })
end

-- A switch for `<key>_on` in the profile on screen.
local function setting_toggle_profile(key, label)
    return switch_row(key, label, computed({ settings, shown_profile }, function(s, profile)
        return s[profile][key .. "_on"]
    end, false), function(on)
        local profile = shown_profile:get()
        local held = idle.read(idle.settings:get())[profile]
        held[key .. "_on"] = on
        idle.write({ [profile] = held })
    end)
end

local function setting_toggle(id, label, field)
    return switch_row(id, label, settings:map(function(s) return s[field] end),
        function(on) idle.write({ [field] = on }) end)
end

local status = computed({ settings, idle.reasons }, function(s, reasons)
    if #reasons > 0 then return "Held awake by: " .. table.concat(reasons, ", ") end
    return s.enabled and "" or "Paused: nothing runs until Automatic actions is on"
end)

-- Called like a function by the settings page; `surface` is the tooltip popup for the shell's list.
-- `part` = "idle" or "awake" builds one section, for a page that shows them under separate tabs.
local function build(part)
    local list = {}
    local function add(node) list[#list + 1] = node end
    if part ~= "awake" then
        if not idle.ENABLED then
            -- A sticky note so nobody wonders why the timers do nothing yet. Two pitches tall, and
            -- inset so its tilt clears the card's clip.
            add(rect {
                width = "fill",
                height = rows.PITCH * 2,
                padding = { left = theme.spacing.sm, top = theme.spacing.hairline },
                children = {
                    controls.sticky {
                        width = BODY_W - theme.lock.disabled_note_inset,
                        seed = 13,
                        rotate = -0.6,
                        tape = false,
                        child = row {
                            width = "fill",
                            spacing = theme.spacing.snug,
                            padding = { left = theme.spacing.lg, right = theme.spacing.lg, top = theme.spacing.md, bottom = theme.spacing.md },
                            children = {
                                icons.doodle(G.info, theme.icon.md),
                                k.body("Idle actions are switched off in this build. Timers are saved for later.", theme.font.sm, {
                                    align_v = "center", width = "fill", elide = "end",
                                }),
                            },
                        },
                    },
                },
            })
        end
        add(rows.heading("When idle"))
        add(switch_row("enabled", "Automatic actions", settings:map(function(s) return s.enabled end),
            function(on) idle.write({ enabled = on }) end))
        add(rect {
            width = "fill",
            visible = status:map(function(text) return text ~= "" end),
            children = { rows.line({ rows.caption(status, { width = "fill", elide = "end" }) }) },
        })
        add(rect {
            width = "fill",
            visible = has_battery,
            children = {
                rows.line({
                    controls.radio_group {
                        id = "lock.idle.profile",
                        options = PROFILES,
                        value = shown_profile,
                        on_select = function(p) picked:set(p) end,
                    },
                }),
            },
        })
        add(stages)
        add(setting_toggle_profile("dim", "Dim 5 seconds before the screen turns off"))
        add(rows.note("Times count from your last input; the rows keep the order they run in."))
    end
    if part ~= "idle" then
        add(rows.heading("Keep awake"))
        add(switch_row("manual", "Keep awake now", idle.manual, idle.set_manual))
        add(setting_toggle("capture", "While the camera, microphone or screen is being captured", "privacy_auto_inhibit"))
        add(setting_toggle("sleep", "While an app is blocking sleep", "sleep_holds_keep_awake"))
    end
    return column { width = "fill", children = list }
end

return setmetatable({ surface = tips.surface }, { __call = function(_, part) return build(part) end })

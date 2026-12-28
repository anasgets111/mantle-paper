-- The welcome handbook: a ring-bound notebook at the top left of the first screen with three tabbed pages.
-- "Start" holds steps, the next one open, each ticked from what the person really does; "Get around" says
-- where things are; "Make it yours" has the background and the switches for what setup turned on.
-- It shows at every login until it is finished or switched off; "Not now" shuts it for this login.
-- Settings > About opens it again. The first warm evening and the first automatic lock each get one
-- notification, on laptops where setup turned them on.
--   node(output)  the page, for the cards panel (`modules/desktop.lua`)
--   open()        show it again from the start
--   surfaces      the note that points at the bar
local theme = require("theme")
local k = require("lib.paper")
local controls = require("components.controls")
local binding = require("components.binding")
local notebook_tab = require("components.notebook_tab")
local util = require("lib.util")
local ui_state = require("lib.ui_state")
local apps = require("lib.apps")
local store = require("lib.store")
local wallpaper = require("lib.wallpaper")
local settings = require("modules.settings")
local nightlight = require("modules.nightlight")
local idle = require("modules.lock.idle")
local prompting = require("modules.lock.layout")

local T = theme.welcome
local HELP_APP = "rustdesk"
local MS = 160

local M = {}

local saved = persistent_table {
    path = require("lib.paths").state("state-welcome.json"),
    -- `off`: finished or switched off. The rest: tried since the page was last opened.
    -- `around`: the second page was read. `explain_*`: set by `setup.sh`, cleared once explained.
    defaults = {
        off = false, menu = false, language = false, background = false, around = false,
        explain_night = false, explain_lock = false,
    },
}
-- For this login only.
local later = state("welcome.later", false)
local finished = state("welcome.finished", false)
local undo = state("welcome.undo", false)
-- The step the person opened by hand, else the first one left.
local chosen = state("welcome.chosen", "")
-- The page they turned to, else 0 for the first one with something left.
local turned = state("welcome.tab", 0)
-- They changed the typing language and have yet to change it back.
local away = state("welcome.away", false)
-- The bar button the yellow note points at: "menu", "language" or "".
local pointing = state("welcome.pointing", "")

local function point(target)
    return function() pointing:set(target) end
end

local function key_cap(label)
    return rect {
        padding = { left = theme.spacing.sm, right = theme.spacing.sm, top = theme.spacing.hairline, bottom = theme.spacing.hairline },
        radius = theme.radius.inset,
        background = theme.CARD_LIGHT,
        border_width = 1.3,
        border_color = theme.PENCIL,
        shadows = theme.SHADOW.rest,
        children = { k.body(label, T.key) },
    }
end

local function keys(first, second)
    return row {
        spacing = theme.spacing.xs,
        children = { key_cap(first), k.body("+", theme.font.sm, { align_v = "center" }), key_cap(second) },
    }
end

local PAGES = { "Start", "Get around", "Make it yours" }

-- `page` is where a step sits, `aside` a remark at the end of its line. `shown` leaves a step out where the machine lacks it; `done` is the tick.
local STEPS = {
    {
        key = "online", page = 1, title = "Get online", text = "Pick your Wi-Fi and type its password.",
        button = "Choose Wi-Fi", go = function() settings.open("wifi") end,
        done = mantle.network:map(function(n) return n.connected end, false),
    },
    {
        key = "menu", page = 1, title = "Open the menu", aside = "shut down is there too", text = "shows every app.", keys = { "Windows", "Space" },
        button = "Show me where", go = point("menu"),
        done = saved.menu,
    },
    {
        key = "language", page = 1, title = "Change the typing language", text = "to switch, again to go back.", keys = { "Alt", "Shift" },
        text_away = "once more to go back.",
        button = "Show me where", go = point("language"),
        shown = mantle.keyboard:map(function(s) return (s.layout_count or 0) >= 2 end, false),
        done = saved.language,
    },
    {
        key = "help", page = 1, title = "Get help from someone", text = "They see your screen only once you accept.",
        button = "Open RustDesk", go = function() apps.launch(HELP_APP) end,
        shown = mantle.applications:map(function(a) return apps.by_id(a, HELP_APP) ~= nil end, false),
        done = store.app_usage:map(function(usage) return (usage or {})[HELP_APP] ~= nil end),
    },
    -- The second page only needs reading: turning away from it is its tick.
    { key = "around", page = 2, done = saved.around },
    {
        key = "background", page = 3, title = "Pick a background", text = "Click a picture to use it.",
        button = "Choose one", go = function() settings.open("appearance", 2) end,
        done = computed({ wallpaper.path_of(), saved.background }, function(path, picked)
            return picked or path ~= wallpaper.DEFAULT
        end),
    },
}

ui_state.active_modal:on_change(function(kind)
    if kind ~= "startmenu" then return end
    saved:set("menu", true)
    if pointing:get() == "menu" then pointing:set("") end
end)
wallpaper.picked:on_change(function(picked)
    if picked then saved:set("background", true) end
end)
-- Done once they are back in the language they started from, so nobody is left typing the wrong letters.
local home, last
mantle.keyboard:map(function(s) return s.active_layout_index end, -1):on_change(function(now, before)
    -- A password prompt switches by itself, then back.
    if prompting:get() then return end
    before, last = last or before, now
    -- The first push only says which layout the session starts in.
    if before == -1 or now == before then return end
    home = home or before
    away:set(now ~= home)
    if now ~= home then return end
    saved:set("language", true)
    if pointing:get() == "language" then pointing:set("") end
end)

-- One string per change, so a page rebuilds only when a step ticks, opens or goes: "menu:0 help:1".
-- Empty until every source has reported, or 5 s have passed: a step whose app list is still loading
-- would be left out, and the rest could count as finished.
local late = state("welcome.late", false)
timer(5000, function() late:set(true) end)
local sources = { mantle.storage, mantle.network, mantle.keyboard, mantle.applications }
local reported = {}
for i, source in ipairs(sources) do reported[i] = source:map(function(v) return v ~= nil end, false) end
local ready = computed({ late, table.unpack(reported) }, function(waited, ...)
    if waited then return true end
    for _, here in ipairs { ... } do
        if not here then return false end
    end
    return true
end, false)

local inputs = { ready }
for i, step in ipairs(STEPS) do
    inputs[2 * i], inputs[2 * i + 1] = step.shown or true, step.done
end
local progress = computed(inputs, function(...)
    local v, out = { ... }, {}
    if not v[1] then return "" end
    for i, step in ipairs(STEPS) do
        if v[2 * i] then out[#out + 1] = step.key .. ":" .. (v[2 * i + 1] and 1 or 0) end
    end
    return table.concat(out, " ")
end, "")

local function parse(text)
    local list, left = {}, 0
    for key, done in text:gmatch("(%w+):(%d)") do
        local step = util.find(STEPS, function(s) return s.key == key end)
        list[#list + 1] = { step = step, done = done == "1" }
        if done == "0" then left = left + 1 end
    end
    return list, left
end

-- Finishing switches it off, and keeps the last page up until it is put away.
progress:on_change(function(text)
    local list, left = parse(text)
    local open = util.find(list, function(e) return e.step.key == chosen:get() end)
    if not open or open.done then chosen:set("") end
    if #list > 0 and left == 0 and not saved.off:get() then
        finished:set(true)
        saved:set("off", true)
    end
end)

function M.open()
    turned:set(0)
    saved:set("around", false)
    pointing:set("")
    chosen:set("")
    finished:set(false)
    undo:set(false)
    later:set(false)
    saved:set("menu", false)
    saved:set("language", false)
    wallpaper.picked:set(false)
    saved:set("background", false)
    saved:set("off", false)
end

local undo_timer
local function switch_off()
    if undo_timer then undo_timer:cancel() end
    pointing:set("")
    saved:set("off", true)
    undo:set(true)
    undo_timer = timer(8000, function()
        undo_timer = nil
        undo:set(false)
    end)
end

-- The page's three faces, else "".
local face = computed({ saved.off, later, finished, undo, progress }, function(off, not_now, done, can_undo, text)
    if not_now then return "" end
    if done then return "done" end
    if off then return can_undo and "undo" or "" end
    return text ~= "" and "list" or ""
end, "")

local function step_row(entry, open)
    local step = entry.step
    local slot = "welcome.step." .. step.key
    local hovered = hover(slot)
    local children = {
        row {
            width = "fill",
            height = T.pitch,
            spacing = theme.spacing.md,
            hover = hovered,
            focus_visible = focus_visible(slot),
            accessible_name = step.title .. (entry.done and ", done" or ""),
            cursor = "pointer",
            -- On the open step, the same as its button: people try to tick the box.
            on_click = open and step.go or function()
                pointing:set("")
                chosen:set(step.key)
            end,
            children = {
                k.checkbox(theme.control.check, entry.done),
                rect {
                    align_v = "center",
                    children = {
                        rect {
                            width = "fill", height = "70%", align_v = "center", background = theme.HIGHLIGHT, blend = "multiply",
                            shape = k.tape_shape(nil, nil, #step.title),
                            opacity = util.choose(hovered, 1, 0),
                            animate = { opacity = { duration = 120 } },
                        },
                        k.body(step.title, theme.font.lg, {
                            foreground = entry.done and theme.INK_SOFT or theme.INK, font_weight = open and theme.BOLD or nil,
                        }),
                    },
                },
                rect { width = "fill" },
                step.aside and k.body(step.aside, T.text, { align_v = "center", foreground = theme.INK_SOFT }) or nil,
            },
        },
    }
    local text = k.body(step.text_away and away:get() and step.text_away or step.text, T.text, { align_v = "center" })
    -- Always there and folded shut, so one step grows as the other shrinks. Three pitches, so every
    -- line stays on a rule.
    children[2] = column {
        width = "fill",
        height = open and T.pitch * 3 or 0,
        clip = "box",
        padding = { left = theme.control.check + theme.spacing.md },
        spacing = theme.spacing.sm,
        opacity = open and 1 or 0,
        animate = { height = { duration = MS, easing = "out_cubic" }, opacity = { duration = MS, easing = "out_cubic" } },
        children = {
            row {
                height = T.pitch,
                spacing = theme.spacing.md,
                children = step.keys and { rect { align_v = "center", children = { keys(step.keys[1], step.keys[2]) } }, text } or { text },
            },
            controls.button { id = "welcome." .. step.key, label = step.button, kind = not entry.done and "primary" or nil, on_click = step.go },
        },
    }
    return column { width = "fill", children = children }
end

local function meter(done, total)
    return rect {
        width = "fill",
        height = theme.spacing.xxs,
        children = {
            rect { width = "fill", height = "fill", background = theme.INK_FAINT },
            rect { width = math.floor(100 * done / total) .. "%", height = "fill", background = theme.BLUE, animate = { width = { duration = 2 * MS, easing = "out_cubic" } } },
        },
    }
end

-- As tall as it takes for every row under it to sit on a rule.
local function header(text, under)
    return column {
        width = "fill",
        height = T.header_h,
        margin = { bottom = theme.spacing.sm },
        children = { k.hand(text, theme.font.section, { font_weight = theme.BOLD }), rect { height = "fill" }, under },
    }
end

-- One ruled line: `left` at its start, `right` at its end.
local function line(left, right, shown)
    return row { width = "fill", height = T.pitch, spacing = theme.spacing.sm, visible = shown, children = util.concat(left, { rect { width = "fill" }, rect { align_v = "center", children = { right } } }) }
end

local function words(text, props) return k.body(text, theme.font.lg, util.with(props or {}, "align_v", "center")) end
local function small(text) return k.body(text, T.text, { align_v = "center", foreground = theme.INK_SOFT }) end

local AROUND = {
    { "Back to an app", "its icon on the bar" },
    { "Close an app", "the × at its top right" },
    { "Wi-Fi, sound, battery", "bottom right corner" },
    { "Messages, calendar", "click the clock" },
}

local function clock_time(m) return (nightlight.format_time(m):gsub(":00", "")) end
local night_hours = computed({ nightlight.store.enabled, nightlight.store.schedule, nightlight.store.from, nightlight.store.to },
    function(on, schedule, from, to)
        return on and schedule ~= "times" and "all day" or clock_time(from) .. " to " .. clock_time(to)
    end, "")
local lock_after = computed({ idle.settings, idle.active_profile }, function(s, profile)
    local p = s[profile]
    return p.lock_on and p.lock_sec // 60 .. " min" or ""
end, "")

local function set_night(on)
    -- Switched on from here it keeps the hours the line shows.
    if on then nightlight.store:set("schedule", "times") end
    nightlight.store:set("enabled", on)
end

local function set_idle(on) idle.write({ enabled = on }) end

local function switches()
    return {
        line({ words("Night light"), small(night_hours) }, controls.toggle {
            id = "welcome.night", value = nightlight.store.enabled, on_toggle = set_night,
        }, nightlight.installed:map(function(here) return here == true end)),
        line({ words("Lock and sleep when away"), small(lock_after) }, controls.toggle {
            id = "welcome.idle", value = idle.settings:map(function(s) return s.enabled end), on_toggle = set_idle,
        }),
        line({ words("Picture of the screen") }, key_cap("Print")),
    }
end

-- The page to show: the one turned to, else the first with something left.
local function page_of(list, tab)
    if tab > 0 then return tab end
    local entry = util.find(list, function(e) return not e.done end)
    return entry and entry.step.page or 1
end

local function turn_to(from, to)
    pointing:set("")
    chosen:set("")
    turned:set(to)
    if from == 2 then saved:set("around", true) end
end

local function list_page(text, picked, tab)
    local list, left = parse(text)
    local current = page_of(list, tab)
    local steps = {}
    for _, entry in ipairs(list) do
        if entry.step.page == current and entry.step.title then steps[#steps + 1] = entry end
    end
    local open = util.find(steps, function(e) return e.step.key == picked end) or util.find(steps, function(e) return not e.done end)
    local lines = {}
    for i, entry in ipairs(steps) do lines[i] = step_row(entry, entry == open) end
    if current == 2 then
        for i, fact in ipairs(AROUND) do lines[i] = line({ words(fact[1]) }, small(fact[2])) end
    elseif current == 3 then
        lines = util.concat(lines, switches())
    end
    local next_page = current % #PAGES + 1
    local children = {
        header(PAGES[current], meter(#list - left, #list)),
        -- As tall on every page as four lines with one unfolded, so nothing under it moves.
        rect {
            width = "fill",
            height = T.pitch * 7,
            children = {
                column {
                    id = "welcome.lines." .. current,
                    width = "fill",
                    opacity = 1,
                    animate = { opacity = { duration = MS, easing = "out_cubic", from = 0 } },
                    children = lines,
                },
            },
        },
        line({}, controls.link {
            id = "welcome.turn", label = next_page == 1 and "Back to the start" or "Turn the page",
            on_click = function() turn_to(current, next_page) end,
        }),
    }
    children[#children + 1] = row {
        width = "fill",
        height = T.pitch,
        margin = { top = T.pitch },
        children = {
            controls.toggle { id = "welcome.off", label = "Don't show this again", value = saved.off, on_toggle = switch_off },
            rect { width = "fill" },
            rect { translate = { y = -theme.spacing.hairline }, children = { controls.link { id = "welcome.later", label = "Not now", on_click = function()
                pointing:set("")
                later:set(true)
            end } } },
        },
    }
    return children, current
end

-- `controls.tab_shape`, drawn for a left edge, turned round.
local function right_tab(seed)
    local shape = controls.tab_shape(T.tab_w, T.tab_h, seed)
    for _, c in ipairs(shape.commands) do
        if c.points[1] then c.points[1] = T.tab_w - c.points[1] end
    end
    return shape
end

-- An index tab sticking out from under the page's right edge; the open page's is cut from its paper.
local function side_tab(i, current)
    local hovered = hover("welcome.tab." .. i)
    local open = i == current
    return rect {
        width = T.tab_w,
        height = T.tab_h,
        hover = hovered,
        accessible_name = PAGES[i],
        cursor = "pointer",
        on_click = function() turn_to(current, i) end,
        translate = hovered:map(function(over) return { x = (over or open) and theme.spacing.xs or 0 } end),
        animate = { translate = { spring = { stiffness = 320, damping = 22 } } },
        children = {
            rect {
                width = "fill",
                height = "fill",
                shape = right_tab(70 + i),
                background = open and theme.PAPER or notebook_tab.tint(i + 1),
                shadows = k.lift(hovered),
                effect = k.paper_fx { rim = 0 },
            },
            k.hand(PAGES[i], theme.font.lg, {
                align_v = "center",
                padding = { left = T.tab_tuck + theme.spacing.md },
                font_weight = open and theme.BOLD or theme.REGULAR,
                foreground = open and theme.INK or theme.INK_SOFT,
            }),
        },
    }
end

local function done_page()
    return {
        header("All set!"),
        k.body("You know your way around. To see this page again, open Settings, then About.", theme.font.lg, {
            width = "fill", wrap = "word", line_height = T.pitch / theme.font.lg,
        }),
        rect { height = T.pitch / 2 },
        controls.button { id = "welcome.done", label = "Put it away", kind = "primary", on_click = function() finished:set(false) end },
        rect { height = theme.spacing.md },
    }
end

local function undo_page()
    return {
        row {
            width = "fill",
            height = T.pitch,
            children = {
                k.body("Hidden. It's in Settings, under About.", T.text, { align_v = "center" }),
                rect { width = "fill" },
                rect { translate = { y = theme.spacing.xxs }, children = { controls.link { id = "welcome.undo", label = "Undo", on_click = function()
                    saved:set("off", false)
                    -- A moment later: the engine measures a returning link only on the next change, and it needs its
                    -- width to draw the underline.
                    timer(50, function() undo:set(false) end)
                end } } },
            },
        },
    }
end

-- The sheet fills whatever the rows need: its torn edge and rules are cut in percents of its box.
local function page(kind, children, current)
    local tabs = {}
    if current then
        for i in ipairs(PAGES) do tabs[i] = side_tab(i, current) end
    end
    return rect {
        -- A new node per face, so each one fades in.
        id = "welcome.page." .. kind,
        width = T.width + T.tab_w - T.tab_tuck,
        opacity = 1,
        animate = {
            opacity = { duration = MS, easing = "out_cubic", from = 0 },
            exit = { duration = MS, easing = "out_cubic", opacity = 0 },
        },
        children = {
            column { padding = { left = T.width - T.tab_tuck, top = T.tabs_y }, spacing = theme.spacing.xs, children = tabs },
            rect {
                width = T.width,
                height = "fill",
                padding = { top = T.top },
                children = {
                    rect {
                        width = "fill",
                        height = "fill",
                        shape = k.deckled(77),
                        background = theme.PAPER,
                        shadows = theme.SHADOW.card,
                        effect = k.paper_fx { rim = 2.2 },
                    },
                    rect {
                        width = "fill",
                        height = "fill",
                        clip = "box",
                        children = { rect { height = 0, children = controls.ruled(T.width, T.pitch * 20, { top = T.rule_top, pitch = T.pitch, margin = T.margin }) } },
                    },
                },
            },
            column {
                width = T.width,
                padding = { left = T.pad_left, right = T.pad_right, top = T.top + T.pad_top, bottom = theme.spacing.lg },
                children = children,
            },
            binding(T.width, T.top),
        },
    }
end

function M.node(output)
    return rect {
        padding = { left = theme.spacing.xxxl, top = theme.spacing.lg },
        children = computed({ face, progress, chosen, mantle.screens, turned, away }, function(kind, text, picked, screens, tab)
            if kind == "" or not screens or not screens[1] or screens[1].name ~= output then return {} end
            if kind == "list" then return { page(kind, list_page(text, picked, tab)) } end
            return { page(kind, kind == "done" and done_page() or undo_page()) }
        end, {}),
    }
end

-- What setup turned on, explained the first time it happens ----------------------------------------

local function explain(key, icon_name, title, body, off)
    if not saved[key]:get() then return end
    saved:set(key, false)
    process.capture("notify-send", {
        "-a", "Paper", "-i", icon_name, "-t", "0", "-A", "keep=Keep it", "-A", "off=Turn it off", title, body,
    }, function(answer)
        if util.trim(answer or "") == "off" then off(false) end
    end)
end

computed({ ready, nightlight.active, nightlight.installed, saved.explain_night }, function(here, warm, tool, due)
    return here and warm and tool == true and due
end, false):on_change(function(now)
    if now then
        explain("explain_night", "night-light-symbolic", "Night light is on", "The screen turns warmer in the evening, to rest your eyes.", set_night)
    end
end)
mantle.lock:map(function(l) return l.active end, false):on_change(function(locked)
    if locked or not idle.auto_locked:get() then return end
    idle.auto_locked:set(false)
    explain("explain_lock", "system-lock-screen", "It locked by itself", "That happens when you're away. Films and calls keep the screen on.", set_idle)
end)

-- The note over the bar --------------------------------------------------------------------------

local NOTES = { menu = "Click this blue button.", language = "Click these letters twice.", away = "Click once more." }
local PAD_LEFT, PAD_RIGHT = theme.spacing.md, theme.spacing.xl

local function first_screen(screens) return screens and screens[1] or { name = "", width = 0 } end

-- The laid-out box of the bar button being pointed at.
local function target_box(target, screens)
    local slot = target == "language" and "taskbar.layout.slot." or "taskbar.start.slot."
    local r = geometry(slot .. first_screen(screens).name):get()
    return r and r.width > 0 and r or { x = 0, y = 0, width = 1, height = 1 }
end

-- A pencil arrow over the button's middle, wherever the screen's edge has pushed the note.
local function arrow(target, screens)
    local box, w = target_box(target, screens), PAD_LEFT + T.note_w + PAD_RIGHT
    local middle = box.x + box.width / 2
    local left = math.max(0, math.min(middle - w / 2, first_screen(screens).width - w))
    local x, h, head = math.floor(middle - left - PAD_LEFT), T.arrow_h, T.arrow_head
    return path {
        width = "fill", height = h, hittable = false,
        stroke = theme.DEEP_BLUE, stroke_width = 2.4, stroke_cap = "round", stroke_join = "round",
        commands = {
            { op = "M", points = { x - 2, 1 } }, { op = "Q", points = { x + 3, h / 2, x, h - 2 } },
            { op = "M", points = { x - head, h - head - 2 } }, { op = "L", points = { x, h - 2 } }, { op = "L", points = { x + head, h - head - 3 } },
        },
    }
end

local noted = computed({ pointing, face }, function(target, kind) return target ~= "" and kind == "list" end)
-- The last target stays while the note fades out.
local aimed = computed({ pointing, delay(pointing, MS) }, function(now, was) return now ~= "" and now or was end)

M.surfaces = {
    popup {
        id = "paper-welcome-note",
        parent = "paper-taskbar",
        grab = false,
        visible = util.linger(noted, MS),
        anchor_rect = computed({ aimed, mantle.screens }, target_box),
        anchor = "top",
        gravity = "top",
        constraint_adjustment = { "slide_x" },
        child = rect {
            padding = { left = PAD_LEFT, top = theme.spacing.md, right = PAD_RIGHT, bottom = theme.spacing.xxl },
            opacity = util.choose(noted, 1, 0),
            translate = noted:map(function(on) return { y = on and 0 or -theme.spacing.sm } end),
            animate = {
                opacity = { duration = MS, easing = "out_cubic", from = 0 },
                translate = { duration = MS, easing = "out_cubic", from = { y = -theme.spacing.sm } },
            },
            children = {
                controls.sticky {
                    width = T.note_w,
                    seed = 5,
                    rotate = -1,
                    child = column {
                        width = "fill",
                        padding = { top = theme.spacing.lg, bottom = theme.spacing.xs },
                        children = computed({ aimed, mantle.screens, away }, function(target, screens, abroad)
                            return {
                                k.body(NOTES[target == "language" and abroad and "away" or target] or "", theme.font.lg, { margin = { left = theme.spacing.lg, right = theme.spacing.lg } }),
                                arrow(target, screens),
                            }
                        end),
                    },
                },
            },
        },
    },
}

return M

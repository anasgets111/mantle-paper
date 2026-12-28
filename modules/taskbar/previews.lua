-- Window previews: hovering a task for 400 ms opens a sticky note above it holding one polaroid per
-- window, a live capture over an icon-and-title fallback, with a close disc. The note stays while
-- the pointer is on the icon or the note, and for 250 ms after it leaves both.
local theme = require("theme")
local k = require("lib.paper")
local util = require("lib.util")
local controls = require("components.controls")
local tasks = require("modules.taskbar.tasks")
local menus = require("modules.taskbar.menus")
local icons = require("modules.taskbar.icons")
local tooltip = require("components.tooltip")

local M = {}

local SHOT_W, SHOT_H, FRAME = theme.previews.shot_w, theme.previews.shot_h, theme.previews.frame
local CARD_W, CARD_H = SHOT_W + 2 * FRAME, SHOT_H + FRAME + theme.previews.label_area_h
-- ponytail: at most 8 photos, fewer where the narrowest screen ends first; more windows of one app show
-- as "+N". Upgrade: rows.
local MAX_CARDS = 8
for _, screen in ipairs(mantle.screens:get() or {}) do
    local room = screen.width - theme.previews.note_extra_w - theme.previews.overflow_w - theme.spacing.lg - theme.spacing.wide
    MAX_CARDS = math.max(1, math.min(MAX_CARDS, room // (CARD_W + theme.previews.card_gap)))
end

-- Tips for the note's own controls: they hang off the note, so they need it as their parent.
local note_tips = tooltip.new { id = "paper-taskbar-preview-tip", parent = "paper-taskbar-previews", side = "top" }
M.tip_surface = note_tips.surface

local hovered = state("taskbar.preview.hovered", "") -- the hovered slot's hover name
local settled = delay(hovered, 400)
local note_hovered = hover("taskbar.preview")
local shown = state("taskbar.preview.shown", "")
local anchor = state("taskbar.preview.anchor", { x = 0, y = 0, width = 1, height = 1 })

-- Slot hover name -> its item, refreshed each time the task list builds the slot.
local items = {}

function M.register(name, item)
    items[name] = item
end

function M.on_hover(name)
    return util.track_hover(hovered, name)
end

-- A click hides the note and keeps it away until the pointer leaves that icon.
local suppressed

function M.hide()
    suppressed = hovered:get()
    shown:set("")
end

hovered:on_change(function(name)
    if name ~= suppressed then suppressed = nil end
end)

-- Hovered and unchanged for 400 ms.
local target = computed({ hovered, settled }, function(h, s) return (h ~= "" and h == s) and h or "" end)
target:on_change(function(name)
    local item = items[name]
    if name == "" or name == suppressed or not item or #item.wins == 0 or menus.is_open:get() then return end
    local r = hover_rect(name):get()
    anchor:set({ x = r.x, y = r.y, width = math.max(1, r.width), height = math.max(1, r.height) })
    shown:set(name)
end)

local keep = computed({ hovered, note_hovered }, function(h, n) return h ~= "" or n end)
local held = delay(keep, 250)
local visible = computed({ shown, keep, held }, function(s, now, was) return s ~= "" and (now or was) end)
visible:on_change(function(v)
    if not v then shown:set("") end
end)

-- The shared paper-disc close control, nudged onto the photo's top-right corner.
local function close_disc(win)
    local id = "taskbar.preview.close." .. win.id
    local disc = controls.disc_button {
        id = id,
        icon = "window-close-symbolic",
        size = theme.control.knob,
        seed = #win.id + 3,
        tooltip = "Close window",
        on_click = function() mantle.windows:close(win.id) end,
    }
    return rect {
        align_h = "end",
        align_v = "start",
        translate = { x = theme.previews.close_offset, y = -theme.previews.close_offset },
        children = { note_tips.wrap(disc, "paper.disc." .. id, "Close window") },
    }
end

local function polaroid(win, item, i)
    local slot = "taskbar.preview.card." .. win.id
    local h = hover(slot)
    -- The full title, since the caption elides.
    return note_tips.wrap(rect {
        hover = h,
        accessible_name = win.title,
        cursor = "pointer",
        rotate = h:map(function(v) return v and -1.5 or (i % 2 == 0 and 0.8 or -0.6) end),
        translate = h:map(function(v) return { y = v and -3 or 0 } end),
        animate = {
            rotate = { spring = { stiffness = 300, damping = 16 } },
            translate = { duration = 140, easing = "out_cubic" },
        },
        on_click = function()
            M.hide()
            mantle.windows:focus(win.id)
        end,
        children = {
            k.sheet {
                width = CARD_W,
                height = CARD_H,
                seed = i * 17 + #win.id,
                depth = theme.paper.light_tear,
                color = theme.CARD_LIGHT,
                shadows = k.lift(h),
                animate = { shadows = { duration = 160, easing = "out_cubic" } },
                fx = { rim = 0, grain = 0.08 },
                child = column {
                    padding = { top = FRAME, left = FRAME, right = FRAME },
                    spacing = theme.spacing.xs,
                    children = {
                        rect {
                            width = SHOT_W,
                            height = SHOT_H,
                            background = theme.PREVIEW_WASH,
                            border_width = 1,
                            border_color = theme.INK_FAINT,
                            children = {
                                -- A failed capture draws nothing, so the fallback sits underneath.
                                column {
                                    align_h = "center",
                                    align_v = "center",
                                    spacing = theme.spacing.xs,
                                    children = {
                                        icons.app(item.icon, theme.icon.xxl),
                                        k.body(item.name, theme.font.xs, { foreground = theme.INK_SOFT, align_h = "center" }),
                                    },
                                },
                                capture { window = win.id, live = 4, width = SHOT_W, height = SHOT_H, fit = "contain" },
                            },
                        },
                        row {
                            width = SHOT_W,
                            spacing = theme.spacing.xs,
                            children = {
                                icons.app(item.icon, theme.icon.sm),
                                k.body(win.title ~= "" and win.title or item.name, theme.font.sm, {
                                    width = "fill", elide = "end", align_v = "center",
                                    foreground = win.focused and theme.DEEP_BLUE or theme.INK,
                                }),
                            },
                        },
                    },
                },
            },
            close_disc(win),
        },
    }, slot, win.title ~= "" and win.title or item.name)
end

local function note(name, windows)
    local item = items[name]
    if not item then return rect { width = 1, height = 1 } end
    local cards = {}
    local wins = tasks.windows_of(item.wins, windows)
    for i = 1, math.min(#wins, MAX_CARDS) do cards[i] = polaroid(wins[i], item, i) end
    if #cards == 0 then return rect { width = 1, height = 1 } end
    local w = #cards * (CARD_W + theme.previews.card_gap) + theme.previews.note_extra_w
    if #wins > MAX_CARDS then
        cards[#cards + 1] = k.hand("+" .. (#wins - MAX_CARDS), theme.font.banner, { font_weight = theme.BOLD, align_v = "center" })
        w = w + theme.previews.overflow_w
    end
    return rect {
        -- The sticky's shadow needs 21 px below it; its tilt swings a wide note's ends a few px more.
        padding = { left = theme.spacing.lg, right = theme.spacing.wide, top = theme.spacing.sm, bottom = theme.spacing.tab },
        hover = note_hovered,
        animate = {
            opacity = { duration = 140, easing = "out_cubic", from = 0 },
            translate = { duration = 160, easing = "out_cubic", from = { y = theme.spacing.sm } },
        },
        children = {
            controls.sticky {
                width = w,
                height = CARD_H + theme.control.disc,
                seed = #name,
                rotate = -0.6,
                child = row {
                    padding = { left = theme.spacing.lg, top = theme.spacing.wide },
                    spacing = theme.spacing.inset,
                    children = cards,
                },
            },
        },
    }
end

M.surface = popup {
    id = "paper-taskbar-previews",
    -- ponytail: `parent` is static and an unarmed (grab = false) popup takes the panel's first
    -- instance (renderer/src/wayland/xdg_shell/popup.rs, parent_instance_index), so on a second
    -- monitor the note opens on the first one. Upgrade: a popup `output`, then one popup per output.
    parent = "paper-taskbar",
    grab = false,
    visible = visible,
    anchor_rect = anchor,
    anchor = "top",
    gravity = "top",
    constraint_adjustment = { "slide_x", "flip_y" },
    child = computed({ shown, mantle.windows }, note),
}

return M

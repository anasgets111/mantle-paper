-- The settings notebook: a ruled page under a wire coil binding, card-stock index tabs down its
-- left edge, and the open page's rows on a cream index card that fits them, so a short page leaves
-- a margin of notebook paper. The chosen tab is cut from the card's stock and joins it.
-- Every page is built once; switching pages only flips `visible`.
-- o = { pages = { { key, title, build, on_open?, on_close? } ... }, page = state of the open key }
local theme = require("theme")
local k = require("lib.paper")
local util = require("lib.util")
local c = require("components.controls")
local notebook_tab = require("components.notebook_tab")
local rows = require("modules.settings.rows")
local icons = require("modules.settings.icons")

local PAGE_W, PAGE_H = theme.settings.page_w, theme.settings.page_h
local TOP = theme.settings.top
-- Every tab tucks 22 px under the page; the chosen one reaches across the margin to its card.
local PAGE_X = theme.settings.page_x
-- Eleven 48 px tabs 4 px apart end 16 px above the page's foot. At the tuck, a 222 px tab keeps
-- "Notifications", the longest title, 10 px clear of the page's torn edge.
local TABS_W, TAB_H, TAB_GAP, TABS_Y = theme.settings.tabs_w, theme.settings.tab_h, theme.settings.tab_gap, TOP + theme.settings.tabs_offset_y
local CARD_X, CARD_Y = theme.settings.card_x, theme.settings.card_y
local CARD_PAD = theme.settings.card_pad
local CARD_MAX_H = PAGE_H - CARD_Y - theme.settings.card_bottom
-- The last 24 px of a scrolling card fade out, and every page ends in that much blank card. The
-- top 10 px fade too, inside the blank pitch above the first heading, so a scrolled row never cuts hard.
local FADE, FADE_TOP = theme.settings.fade, theme.settings.fade_top

local function icon_of(key)
    return function(size, color) return icons.glyph(key, size, color) end
end

-- Up and Down on a focused tab open the page above or below and carry the focus with it.
local function step(pages, page, from, by)
    local to = pages[(from - 1 + by) % #pages + 1]
    page:set(to.key)
    focus_target("settings.tab." .. to.key):request()
    return true
end

-- A tab behind the page. The chosen one stays in place, covered by its card-stock twin, so the
-- column keeps its slots; keyboard focus stays on it and its twin draws the pencil loop.
local function tab(p, i, page, pages)
    local hovered = hover("settings.tab." .. p.key)
    local keyed = focus_visible("settings.tab." .. p.key)
    return rect {
        width = TABS_W,
        height = TAB_H,
        hover = hovered,
        accessible_name = p.title,
        cursor = "pointer",
        on_click = function() page:set(p.key) end,
        focus_target = focus_target("settings.tab." .. p.key),
        focus_visible = keyed,
        focus_ring = false,
        on_key = function(key)
            if key.name == "Down" then return step(pages, page, i, 1) end
            if key.name == "Up" then return step(pages, page, i, -1) end
        end,
        children = {
            rect {
                translate = hovered:map(function(over) return { x = over and theme.spacing.xs or theme.spacing.lg } end),
                animate = { translate = { spring = { stiffness = 320, damping = 22 } } },
                children = {
                    notebook_tab.tab {
                        width = TABS_W,
                        height = TAB_H,
                        seed = 70 + i,
                        background = notebook_tab.tint(i),
                        shadows = k.lift(hovered),
                        icon = icon_of(p.key),
                        title = p.title,
                        focus = keyed,
                        loop_width = TABS_W - theme.settings.tab_idle_inset,
                        loop_x = theme.settings.tab_loop_nudge,
                    },
                },
            },
        },
    }
end

-- The chosen tab, over the page and under its card: one strip of card stock from the edge to the card.
local function chosen_tab(pages, page)
    local w = PAGE_X + CARD_X + theme.settings.tab_edge_inset
    local function index(key)
        for i, p in ipairs(pages) do
            if p.key == key then return i, p end
        end
    end
    return rect {
        padding = page:map(function(key)
            return { top = TABS_Y + ((index(key) or 1) - 1) * (TAB_H + TAB_GAP) }
        end),
        children = page:map(function(key)
            local i, p = index(key)
            if not i then return {} end
            return {
                notebook_tab.tab {
                    width = w,
                    height = TAB_H,
                    seed = 70 + i,
                    background = theme.CARD,
                    shadows = theme.SHADOW.rest,
                    icon = icon_of(p.key),
                    title = p.title,
                    chosen = true,
                    focus = focus_visible("settings.tab." .. p.key),
                    loop_width = TABS_W - theme.settings.tab_active_inset,
                    loop_x = theme.settings.tab_loop_extra,
                },
            }
        end),
    }
end

-- A marker squiggle as a filled band whose points are percents, so it spans whatever box holds it:
-- one wave per letter keeps the pitch near the original 14 px squiggle at any title length.
local function underline(waves)
    local function x(f) return string.format("%d%%", math.floor(f * 100 + 0.5)) end
    local cmds = { { op = "M", points = { 0, theme.settings.heading_underline_inset } } }
    for i = 1, waves do
        cmds[#cmds + 1] = { op = "Q", points = { x((i - 0.5) / waves), i % 2 == 1 and 0 or theme.settings.heading_underline_h, x(i / waves), theme.settings.heading_underline_inset } }
    end
    cmds[#cmds + 1] = { op = "L", points = { "100%", theme.settings.heading_underline_left } }
    for i = waves, 1, -1 do
        cmds[#cmds + 1] = { op = "Q", points = { x((i - 0.5) / waves), i % 2 == 1 and theme.settings.heading_underline_bend or theme.settings.heading_underline_right, x((i - 1) / waves), theme.settings.heading_underline_left } }
    end
    cmds[#cmds + 1] = { op = "Z", points = {} }
    return { commands = cmds }
end

-- A deckled outline that follows its box: whole percents along each edge, bitten inward.
local function card_shape(seed)
    local r = k.rng(seed)
    local function pc(i, n) return string.format("%d%%", math.floor(i * 100 / n)) end
    local cmds = { { op = "M", points = { 0, 0 } } }
    for i = 1, 25 do cmds[#cmds + 1] = { op = "L", points = { pc(i, 25), k.bite(r, 3) } } end
    for i = 1, 10 do cmds[#cmds + 1] = { op = "L", points = { { from = "right", px = -k.bite(r, 3) }, pc(i, 10) } } end
    for i = 24, 0, -1 do cmds[#cmds + 1] = { op = "L", points = { pc(i, 25), { from = "bottom", px = -k.bite(r, 3) } } } end
    for i = 9, 1, -1 do cmds[#cmds + 1] = { op = "L", points = { k.bite(r, 3), pc(i, 10) } } end
    cmds[#cmds + 1] = { op = "Z", points = {} }
    return { commands = cmds }
end

-- ponytail: rules stop at 60 pitches (2040 px); a longer page goes unruled past that.
local RULE_COUNT = 60
local RULES = {}
for y = rows.PITCH, rows.PITCH * RULE_COUNT, rows.PITCH do
    RULES[#RULES + 1] = { op = "M", points = { 0, y } }
    RULES[#RULES + 1] = { op = "L", points = { rows.WIDTH, y } }
end

local function fade_mask(h)
    return {
        gradient = "linear",
        angle = 180,
        stops = {
            { 0, "#00000000" }, { FADE_TOP / h, "#000000" },
            { 1 - FADE / h, "#000000" }, { 1, "#00000000" },
        },
    }
end

-- A page that opens with an in-page tab strip (`rows.tabs`) keeps it pinned above the rows that
-- scroll, and the scrolling part is that much shorter. A page with `cover` (a builder) and `covered`
-- (a signal) lays that node over the middle of the card while `covered`: the rows fade and take no
-- pointer until it is answered, wherever they are scrolled.
local function card(p, page)
    local body = p.build()
    local header = rows.strips[body[1]] and table.remove(body, 1)
    body[#body + 1] = rect { height = FADE }
    local viewport = CARD_MAX_H - 2 * CARD_PAD - (header and rows.PITCH * 2 or 0)
    local scroller = column {
        width = rows.WIDTH,
        max_height = viewport,
        scroll = scroll("settings.scroll." .. p.key),
        mask = fade_mask(viewport),
        opacity = p.covered and p.covered:map(function(on) return on and 0.35 or 1 end) or nil,
        animate = p.covered and { opacity = { duration = 160, easing = "out_cubic" } } or nil,
        children = {
            -- Index-card rules behind the rows, scrolling with them: every row is a
            -- whole number of pitches, so each sits on one.
            rect {
                width = "fill",
                clip = "box",
                children = {
                    -- A "fill" height would make the scroll content as tall as the viewport,
                    -- so the rules hang from a zero-height box and the wrapper clips them.
                    rect {
                        height = 0,
                        children = {
                            path {
                                width = rows.WIDTH, height = rows.PITCH * RULE_COUNT,
                                stroke = theme.NOTEBOOK_RULE, stroke_width = 1, commands = RULES,
                            },
                        },
                    },
                    -- Right-aligned controls keep clear of the torn edge, and controls at the left
                    -- edge keep room for their 5 px focus loop, which the viewport would clip.
                    column { width = "fill", padding = { left = theme.spacing.xs, right = theme.spacing.md }, children = body },
                },
            },
        },
    }
    return rect {
        visible = page:map(function(key) return key == p.key end),
        children = {
            rect {
                width = "fill",
                height = "fill",
                shape = card_shape(500 + #p.key),
                background = theme.CARD,
                shadows = theme.SHADOW.card,
                effect = k.paper_fx { rim = 1.6 },
            },
            column {
                width = rows.WIDTH,
                margin = { left = CARD_PAD, right = CARD_PAD, top = CARD_PAD - theme.spacing.sm, bottom = CARD_PAD },
                children = header and { header, scroller } or { scroller },
            },
            k.tape { width = theme.settings.card_tape_w, height = theme.control.check, align_h = "start", translate = { x = theme.spacing.section, y = -theme.settings.card_tape_lift }, rotate = -3, seed = #p.key },
            k.tape { width = theme.settings.card_tape_w, height = theme.control.check, align_h = "end", translate = { x = -theme.spacing.section, y = -theme.settings.card_tape_lift }, rotate = 2.5, seed = #p.key + 9 },
            p.cover and rect {
                visible = p.covered,
                width = "fill",
                height = "fill",
                cursor = "default",
                on_click = function() end,
                on_wheel = function() end,
                children = { rect { align_h = "center", align_v = "center", children = { p.cover() } } },
            } or nil,
        },
    }
end

-- The wire binding: a punched hole and a coil that loops over the top edge, every 32 px.
local function binding()
    local holes, wire, shine = {}, {}, {}
    for x = theme.settings.binding_pitch, PAGE_W - theme.settings.binding_end, theme.settings.binding_hole_x do
        holes[#holes + 1] = { op = "M", points = { x + theme.settings.binding_hole_inset, TOP + theme.settings.binding_wire_bend } }
        holes[#holes + 1] = { op = "A", points = { x, TOP + theme.settings.binding_wire_bend, theme.settings.binding_hole_inset, 0, 360 } }
        wire[#wire + 1] = { op = "M", points = { x - 1, TOP + theme.settings.binding_hole_y } }
        wire[#wire + 1] = { op = "C", points = { x - 4, TOP - theme.settings.binding_wire_inset, x + theme.settings.binding_wire_start, TOP - theme.settings.binding_wire_overhang, x + theme.settings.binding_wire_h, TOP - 2 } }
        shine[#shine + 1] = { op = "M", points = { x - 1.6, TOP + theme.settings.binding_wire_inset } }
        shine[#shine + 1] = { op = "C", points = { x - 2, TOP - theme.settings.binding_wire_inset, x + theme.settings.binding_wire_inset, TOP - theme.settings.binding_wire_h, x + theme.settings.binding_wire_start, TOP - theme.settings.binding_shine_h } }
    end
    local function layer(commands, props)
        props.width, props.height, props.commands = PAGE_W, TOP + theme.settings.binding_w, commands
        props.stroke_cap = "round"
        return path(props)
    end
    return rect {
        padding = { left = PAGE_X },
        children = {
            layer(holes, { fill = theme.BINDING_HOLE }),
            layer(wire, {
                stroke = theme.BINDING_WIRE, stroke_width = theme.settings.binding_stroke,
                shadows = theme.SHADOW.bookmark,
            }),
            layer(shine, { stroke = theme.BINDING_SHINE, stroke_width = 1.1 }),
        },
    }
end

return function(o)
    local tabs, cards = {}, {}
    for i, p in ipairs(o.pages) do
        tabs[i] = tab(p, i, o.page, o.pages)
        cards[i] = card(p, o.page)
    end
    local title = o.page:map(function(key)
        for _, p in ipairs(o.pages) do
            if p.key == key then return p.title end
        end
        return ""
    end)
    local page_sheet = k.sheet {
        width = PAGE_W,
        height = PAGE_H,
        seed = 4242,
        depth = theme.paper.bar_tear,
        fx = { rim = 2.2 },
        child = rect {
            width = PAGE_W,
            height = PAGE_H,
            children = c.ruled(PAGE_W, PAGE_H, { top = CARD_Y - theme.spacing.snug, pitch = rows.PITCH, margin = theme.settings.page_rule_margin }),
        },
    }
    -- The column is as wide as the title, and the underline fills it, less Caveat's ink padding.
    local header = column {
        padding = { left = PAGE_X + CARD_X + CARD_PAD, top = TOP + theme.spacing.roomy },
        children = title:map(function(t)
            return {
                k.hand(t, theme.settings.header_font, { font_weight = theme.BOLD }),
                rect {
                    width = "fill",
                    height = theme.settings.header_rule_h,
                    margin = { right = theme.spacing.sm },
                    translate = { x = 2, y = -theme.spacing.sm },
                    background = theme.BLUE,
                    shape = underline(math.max(4, utf8.len(t) or #t)),
                },
            }
        end),
    }
    return rect {
        width = PAGE_X + PAGE_W + theme.settings.page_bleed,
        height = TOP + PAGE_H + theme.settings.page_bleed,
        children = {
            column { padding = { top = TABS_Y }, spacing = TAB_GAP, children = tabs },
            -- The layers below are placed by left padding, so their boxes start at x = 0 and cover the
            -- tab column; they pass the pointer through, and only the cards take it back.
            rect { hittable = false, padding = { left = PAGE_X, top = TOP }, children = { page_sheet } },
            util.with(header, "hittable", false),
            util.with(chosen_tab(o.pages, o.page), "hittable", false),
            rect {
                hittable = false,
                padding = { left = PAGE_X + CARD_X, top = TOP + CARD_Y },
                children = { rect { hittable = true, children = cards } },
            },
            util.with(binding(), "hittable", false),
        },
    }
end

-- The lock and login screens' content for one output: a closed notebook lying on the desk. Blue
-- card-stock cover bound with cloth tape, a red ribbon bookmark, the time written large, and a label
-- sticker holding the owner's name and the password line. `modules/lock/init.lua` and
-- `login/shell.lua` fill it in. The login runs as an account with no home, so nothing here or below
-- may require `lib.store`, `lib.wallpaper` or `lib.identity`.
local theme = require("theme")
local k = require("lib.paper")
local icons = require("components.icons")
local util = require("lib.util")
local controls = require("components.controls")
local password = require("modules.lock.password")
local G = require("modules.lock.glyphs")

local CW, CH = theme.lock.cover_w, theme.lock.cover_h
local LABEL_W, LABEL_H = theme.lock.label_w, theme.lock.label_h

local now = mantle.clock:map(function(c) return c.time end, os.time())

local function ribbon()
    local w, h = theme.lock.bookmark_w, theme.lock.bookmark_h
    -- Cloth: the paper grain reads as weave at this size. The tail is cut in a deep V.
    return rect {
        width = w,
        height = h,
        align_h = "end",
        align_v = "end",
        translate = { x = -theme.lock.bookmark_x, y = theme.lock.bookmark_y },
        rotate = 4,
        background = theme.LOCK_BOOKMARK,
        shadows = theme.SHADOW.pin,
        effect = k.paper_fx { grain = 0.3, mottle = 0.18, rim = 0 },
        shape = { commands = {
            { op = "M", points = { 0, 0 } }, { op = "L", points = { w, 0 } }, { op = "L", points = { w, h } },
            { op = "L", points = { w / 2, h - theme.lock.bookmark_notch } }, { op = "L", points = { 0, h } }, { op = "Z", points = {} },
        } },
    }
end

local function status_line(extra)
    local battery = row {
        spacing = theme.spacing.xs,
        visible = mantle.battery:map(function(b) return b.present end, false),
        children = {
            icons.doodle(mantle.battery:map(icons.battery_name, G.battery), theme.icon.md, theme.DEEP_BLUE),
            k.body(mantle.battery:map(function(b) return b.percent .. "%" end, ""), theme.font.md, {
                foreground = theme.DEEP_BLUE, align_v = "center",
            }),
        },
    }
    local layout = row {
        spacing = theme.spacing.xs,
        visible = mantle.keyboard:map(function(kb) return kb.active_layout ~= "" end, false),
        children = {
            icons.doodle(G.keyboard, theme.icon.md, theme.DEEP_BLUE),
            k.body(mantle.keyboard:map(function(kb) return kb.active_layout end, ""), theme.font.md, {
                foreground = theme.DEEP_BLUE, align_v = "center",
            }),
        },
    }
    return row { align_h = "center", spacing = theme.spacing.tab, children = { battery, layout, extra } }
end

local function label(opts)
    local field = password(util.with(opts.password, "width", LABEL_W - theme.lock.password_inset))
    return k.card {
        width = LABEL_W,
        height = LABEL_H,
        seed = 917,
        rotate = -1,
        align_h = "center",
        color = theme.CARD_LIGHT,
        fx = { rim = 1.6 },
        tapes = { { width = theme.lock.label_tape_w, height = theme.control.xs, rotate = 2.5, seed = 31, color = theme.LOCK_TAPE } },
        child = rect {
            width = "fill",
            height = "fill",
            padding = { left = theme.spacing.binding, right = theme.spacing.page, top = theme.spacing.page, bottom = theme.spacing.xl },
            children = {
                column {
                    width = "fill",
                    spacing = theme.spacing.xxs,
                    children = {
                        row {
                            width = "fill",
                            spacing = theme.spacing.md,
                            children = {
                                k.body("Name", theme.font.sm, { foreground = theme.INK_SOFT, align_v = "end", padding = { bottom = theme.spacing.snug } }),
                                rect {
                                    width = "fill",
                                    children = {
                                        k.hand(opts.name, theme.font.name, { font_weight = theme.BOLD, elide = "end", width = "fill" }),
                                        rect { align_v = "end", children = { controls.divider(LABEL_W - theme.lock.label_rule_inset, false, 3) } },
                                    },
                                },
                                opts.name_button,
                            },
                        },
                        row {
                            spacing = theme.spacing.xs,
                            padding = { left = theme.lock.account_x, bottom = theme.spacing.roomy },
                            children = {
                                icons.doodle(G.user, theme.icon.sm, theme.INK_SOFT),
                                k.body(opts.account, theme.font.caption, { foreground = theme.INK_SOFT, width = LABEL_W - theme.lock.account_inset, elide = "end" }),
                            },
                        },
                        field,
                    },
                },
            },
        },
    }
end

-- opts = { up (false fades the cover out), name, account, name_button? (after the name),
--          password (its opts), scrap? (below the label), status? (ends the bottom
--          line), picture, fit }
return function(opts)
    local up = opts.up

    local cover = rect {
        width = CW,
        height = CH,
        align_h = "center",
        align_v = "center",
        rotate = 0.8,
        opacity = util.choose(up, 1, 0),
        translate = util.lift(up, function(on) return { y = on and 0 or theme.spacing.xxl } end),
        animate = { opacity = { duration = 240, easing = "out_cubic", from = 0 },
            translate = { duration = 300, easing = "out_cubic", from = { y = theme.spacing.xxl } } },
        children = {
            ribbon(),
            k.sheet {
                width = CW,
                height = CH,
                seed = 4242,
                depth = theme.paper.control_tear,
                color = theme.STOCK.primary[1],
                fx = { rim = 1.2, grain = 0.16 },
                shadows = theme.SHADOW.lock,
            },
            -- Cloth binding tape down the spine.
            rect {
                width = theme.lock.binding_w,
                height = CH + theme.spacing.sm,
                translate = { x = -theme.spacing.xs, y = -4 },
                background = theme.LOCK_BINDING,
                shape = k.tape_shape(theme.lock.binding_w, CH + theme.spacing.sm, 5),
                shadows = theme.SHADOW.tape,
                effect = k.paper_fx { grain = 0.4, mottle = 0.25, rim = 0 },
            },
            column {
                width = "fill",
                height = "fill",
                align_h = "center",
                padding = { left = theme.lock.binding_w, top = theme.lock.content_top, bottom = theme.spacing.section },
                spacing = theme.spacing.snug,
                children = {
                    util.with(icons.doodle(G.lock, theme.icon.task, theme.DEEP_BLUE), "align_h", "center"),
                    k.hand(now:map(function(t) return (os.date("%I:%M", t):gsub("^0", "")) end), theme.font.clock_large, {
                        foreground = theme.DEEP_BLUE, align_h = "center", line_height = 1.0,
                    }),
                    k.body(now:map(function(t)
                        return os.date("%A, ", t) .. os.date("*t", t).day .. os.date(" %B", t)
                    end), theme.font.heading, { foreground = theme.DEEP_BLUE, align_h = "center" }),
                    rect { height = theme.control.wide },
                    label(opts),
                    rect { height = theme.lock.password_gap },
                    opts.scrap or rect {},
                    rect { height = "fill" },
                    status_line(opts.status),
                },
            },
        },
    }

    return rect {
        width = "fill",
        height = "fill",
        background = theme.LOCK_BACKDROP,
        children = {
            -- The dark ground shows in "contain"'s bars.
            image { source = opts.picture, fit = opts.fit, width = "fill", height = "fill", async = true },
            cover,
        },
    }
end

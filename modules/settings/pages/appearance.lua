-- Appearance page under two tabs: light or dark for apps, and the desktop background
-- (`pages/background.lua`).
-- `lib/scheme.lua` switches apps' light/dark pair (GTK, libadwaita, Qt, the portal). The paper shell
-- stays light.
local theme = require("theme")
local k = require("lib.paper")
local c = require("components.controls")
local rows = require("modules.settings.rows")
local scheme = require("lib.scheme")
local util = require("lib.util")
local icons = require("components.icons")
local background = require("modules.settings.pages.background")

local SCHEMES = {
    { "light", "Light", theme.CARD, theme.INK },
    { "dark", "Dark", theme.SWATCH_DARK, theme.SWATCH_LIGHT },
}

local current = scheme.current
local choose = scheme.set

-- A small sheet showing a window in that scheme: a title bar and a few lines of text.
local function swatch(s, i)
    local key, name, paper, ink = s[1], s[2], s[3], s[4]
    local hovered = hover("settings.appearance." .. key)
    local keyed = focus_visible("settings.appearance." .. key)
    local lines = {}
    for n = 0, 3 do
        lines[#lines + 1] = { op = "M", points = { theme.settings.swatch_line_x, theme.settings.swatch_lines_top + n * theme.settings.swatch_line_pitch } }
        lines[#lines + 1] = { op = "L", points = { theme.settings.swatch_line_x + (n % 2 == 0 and theme.settings.swatch_line_long or theme.settings.swatch_line_short), theme.settings.swatch_lines_top + n * theme.settings.swatch_line_pitch } }
    end
    return rect {
        hover = hovered,
        focus_visible = keyed,
        focus_ring = false,
        accessible_name = name,
        cursor = "pointer",
        on_click = function() choose(key) end,
        padding = theme.spacing.snug,
        translate = hovered:map(function(v) return { y = v and -3 or 0 } end),
        animate = { translate = { duration = 140, easing = "out_cubic" } },
        children = {
            rect {
                rotate = i == 1 and -1.2 or 1,
                children = {
                    k.sheet {
                        width = theme.settings.swatch_w,
                        height = theme.settings.swatch_h,
                        seed = 60 + i,
                        depth = theme.paper.control_tear,
                        color = paper,
                        shadows = k.lift(hovered),
                        child = rect {
                            children = {
                                k.stroke_path(theme.settings.swatch_w, theme.settings.swatch_h, {
                                    { op = "M", points = { theme.settings.swatch_rule_end_inset, theme.settings.swatch_first_rule } }, { op = "L", points = { theme.settings.swatch_rule_end, theme.settings.swatch_first_rule } },
                                }, ink, 1.3),
                                k.stroke_path(theme.settings.swatch_w, theme.settings.swatch_h, lines, ink, 2),
                                rect { padding = { left = theme.spacing.md, top = theme.settings.swatch_title_top }, children = { k.hand(name, theme.font.xl, { foreground = ink }) } },
                            },
                        },
                    },
                },
            },
            -- The chosen scheme wears a punched tick, as the chosen wallpaper does; the keyboard's one
            -- gets the pencil loop, 12 px round the 170 x 112 sheet that sits 10 px inside this box.
            rect {
                visible = current:map(function(v) return v == key end),
                align_h = "end",
                translate = { x = 4, y = -4 },
                children = {
                    k.sheet {
                        width = theme.settings.swatch_first_rule,
                        height = theme.control.knob,
                        shape = k.torn_circle(theme.settings.swatch_first_rule, i),
                        color = theme.CARD,
                        shadows = theme.SHADOW.rest,
                        child = util.with(icons.doodle("check", theme.icon.label, theme.BLUE), "align_h", "center"),
                    },
                },
            },
            rect {
                visible = keyed,
                translate = { x = -theme.spacing.md, y = -theme.spacing.md },
                children = { c.pencil_loop(theme.settings.swatch_loop_w, theme.settings.swatch_loop_h, 20 + i) },
            },
        },
    }
end

return {
    key = "appearance",
    title = "Appearance",
    build = function()
        local options = {}
        for i, s in ipairs(SCHEMES) do options[i] = { s[1], s[2] } end
        local strip, tab = rows.tabs("appearance", { "Style", "Background" })
        local style = {
            rows.heading("Style for apps"),
            row { height = rows.PITCH * 5, spacing = theme.spacing.section, padding = { top = theme.spacing.snug, left = theme.spacing.xs }, children = { swatch(SCHEMES[1], 1), swatch(SCHEMES[2], 2) } },
            rows.line({
                c.radio_group {
                    id = "settings.appearance.scheme",
                    options = options,
                    value = current,
                    on_select = choose,
                },
            }),
            rows.note("GTK and libadwaita apps follow this through the desktop portal. The paper shell keeps "
                .. "its light pages for now.", 2),
        }
        return { strip, rows.pane(tab, 1, style), rows.pane(tab, 2, background()) }
    end,
}

-- Quick settings (GNOME system menu): a card-stock sheet that pops up from the taskbar's status
-- icons. Interface the taskbar relies on:
--   surfaces      list of popups to add to the shell
--   open(rect, section, output)  toggle the quick-settings popup anchored to the clicked status icons;
--                         section "privacy" circles the "In use" strip (the privacy stickers)
local theme = require("theme")
local k = require("lib.paper")
local util = require("lib.util")
local icons = require("components.icons")
local controls = require("components.controls")
local ui_state = require("lib.ui_state")
local tiles = require("modules.quick.tiles")
local privacy = require("modules.quick.privacy")
local pages = require("modules.quick.pages")
local G = require("modules.quick.glyphs")
local tooltip = require("components.tooltip")
local recorder = require("modules.recorder")

local M = {}

local W = theme.quick.width
local MAX_VOLUME = 150
local POPUP_PAD, PAD, GAP = theme.quick.popup_pad, theme.quick.pad, theme.quick.gap
local sheet_scroll = scroll("quick.sheet")
local anchor_output = state("quick.output", "")

local open = state("quick.open", false)
-- True while the popup is shown, so the notification toasts can stay clear of it.
M.is_open = open
local anchor = state("quick.anchor", { x = 0, y = 0, width = 1, height = 1 })
-- The section the opener asked for; "" for none.
local section = state("quick.section", "")
local page = pages.page

function M.open(r, wanted, output)
    if open:get() then
        open:set(false)
        return
    end
    section:set(wanted or "")
    anchor_output:set(output or "")
    -- One surface at a time: a modal left open would sit under the sheet holding the keyboard.
    ui_state.active_modal:set("")
    anchor:set({ x = r.x or 0, y = r.y or 0, width = math.max(1, r.width or 1), height = math.max(1, r.height or 1) })
    open:set(true)
end

local function close() open:set(false) end

local tips = tooltip.new { id = "paper-quick-tip", parent = "paper-quick", side = "top" }
-- A page swaps out the node a tooltip was showing for, so its leave never comes.
page:on_change(function() tips.hide() end)

local function default_of(audio, kind)
    for _, device in ipairs(audio and audio[kind] or {}) do
        if device.active then return device end
    end
end

local function sink_of(audio) return default_of(audio, "sinks") end
local function source_of(audio) return default_of(audio, "sources") end

-- One wheel notch is 5%, as on the taskbar's volume icon. A source tops out at 100%.
local function nudge(kind, ceiling)
    return function(_, steps)
        local d = default_of(mantle.audio:get(), kind)
        if d then mantle.audio:set_volume(d.id, math.max(0, math.min(ceiling, (d.volume or 0) + steps * 5))) end
    end
end
local nudge_volume, nudge_mic = nudge("sinks", MAX_VOLUME), nudge("sources", 100)
-- The taskbar's speaker wheel, so both stop at the same ceiling.
M.nudge_volume = nudge_volume

local function nudge_brightness(_, steps)
    local b = mantle.brightness:get()
    if b then mantle.brightness:set(math.max(1, math.min(100, b.percent + steps * 5))) end
end

-- Header ----------------------------------------------------------------------------------------

local function battery_icon(b)
    local level = math.floor((b.percent + 5) / 10) * 10
    local charging = b.state == "charging" or b.state == "fully_charged" or b.state == "pending_charge"
    return string.format("battery-level-%d%s-symbolic", level, charging and "-charging" or "")
end

local function battery_line(b)
    if not b.present then return "Plugged in" end
    local s = b.percent .. "%"
    local left = b.state == "discharging" and b.time_to_empty or b.state == "charging" and b.time_to_full
    if left and left > 0 then
        s = s .. string.format(" · %d:%02d %s", left // 3600, left // 60 % 60,
            b.state == "charging" and "to full" or "left")
    end
    return s
end

local function action_disc(id, icon_name, tooltip, fn)
    return tips.wrap(controls.disc_button {
        id = "quick." .. id, icon = icon_name, size = theme.control.button, tooltip = tooltip,
        on_click = function()
            close()
            fn()
        end,
    }, "paper.disc.quick." .. id, tooltip)
end

local header = row {
    width = "fill",
    spacing = theme.spacing.md,
    children = {
        icons.doodle_for(mantle.battery:map(function(b) return b.present and battery_icon(b) or G.ac end, G.ac), theme.icon.control),
        k.body(mantle.battery:map(battery_line, ""), theme.font.control, { align_v = "center", width = "fill" }),
        action_disc("settings", G.settings, "Settings", function() ui_state.toggle_modal("settings") end),
        action_disc("lock", G.lock, "Lock", function() mantle.lock:lock() end),
        -- Opens the Power page in place, so the disc keeps the sheet open.
        tips.wrap(controls.disc_button {
            id = "quick.power", icon = G.power, size = theme.control.button, tooltip = "Power",
            on_click = function() page:set(page:get() == "power" and "" or "power") end,
        }, "paper.disc.quick.power", "Power"),
    },
}

-- Sliders ---------------------------------------------------------------------------------------

local function percent_label(value)
    return k.body(value, theme.font.md, { align_v = "center", width = theme.quick.percent_w })
end

local SLIDER_W = theme.quick.slider_w

-- The device under a slider, named in blue: a click opens its page to pick another.
local function device_link(kind)
    local hovered = hover("quick.device_link." .. kind)
    local name = mantle.audio:map(function(a)
        local d = default_of(a, kind)
        return d and d.name or ""
    end, "")
    return rect {
        height = theme.quick.device_link_h,
        padding = { left = theme.control.option + theme.spacing.md },
        hover = hovered,
        cursor = "pointer",
        accessible_name = kind == "sinks" and "Output device" or "Input device",
        on_click = function() page:set(kind) end,
        children = {
            rect {
                width = "fill",
                height = "60%",
                align_v = "end",
                background = theme.HIGHLIGHT,
                blend = "multiply",
                opacity = util.choose(hovered, 1, 0),
                animate = { opacity = { duration = 140 } },
            },
            row {
                spacing = theme.spacing.xs,
                children = {
                    k.body(name, theme.font.caption, { foreground = theme.DEEP_BLUE, elide = "end", max_width = SLIDER_W, align_v = "center" }),
                    icons.doodle("chevron-right", theme.icon.sm, theme.DEEP_BLUE),
                },
            },
        },
    }
end

-- A slider row with its device named under it.
local function with_device(slider_row, kind)
    return column {
        width = "fill",
        visible = slider_row.visible,
        children = { slider_row, device_link(kind) },
    }
end

local volume = row {
    width = "fill",
    spacing = theme.spacing.md,
    visible = mantle.audio:map(function(a) return sink_of(a) ~= nil end, false),
    children = {
        util.with(tips.wrap(controls.disc_button {
            id = "quick.mute",
            seed = 61,
            size = theme.control.option,
            tooltip = "Mute",
            icon = mantle.audio:map(function(a)
                local s = sink_of(a)
                if not s or s.muted or (s.volume or 0) <= 0 then return G.volume_muted end
                return s.volume < 50 and G.volume_low or G.volume_high
            end, G.volume_high),
            on_click = function()
                local s = sink_of(mantle.audio:get())
                if s then mantle.audio:toggle_mute(s.id) end
            end,
        }, "paper.disc.quick.mute", function()
            local s = sink_of(mantle.audio:get())
            return s and s.muted and "Unmute" or "Mute"
        end), "on_wheel", nudge_volume),
        -- The bar spans the sink's whole range, 0 to 150%, so a boosted volume still has a place on it.
        controls.slider {
            id = "quick.volume",
            width = SLIDER_W,
            show_value = false,
            value = mantle.audio:map(function(a)
                local s = sink_of(a)
                return s and (s.volume or 0) / MAX_VOLUME or 0
            end, 0),
            on_change = function(v)
                local s = sink_of(mantle.audio:get())
                if s then mantle.audio:set_volume(s.id, math.floor(v * MAX_VOLUME + 0.5)) end
            end,
            on_wheel = nudge_volume,
        },
        percent_label(mantle.audio:map(function(a)
            local s = sink_of(a)
            return s and s.muted and "muted" or string.format("%d%%", math.floor((s and s.volume or 0) + 0.5))
        end, "")),
    },
}

local has_source = mantle.audio:map(function(a) return source_of(a) ~= nil end, false)

local mic = row {
    width = "fill",
    spacing = theme.spacing.md,
    visible = has_source,
    children = {
        util.with(tips.wrap(controls.disc_button {
            id = "quick.mic",
            seed = 65,
            size = theme.control.option,
            tooltip = "Mute microphone",
            icon = mantle.audio:map(function(a)
                local s = source_of(a)
                return (s and s.muted) and G.mic_off or G.mic
            end, G.mic),
            on_click = function()
                local s = source_of(mantle.audio:get())
                if s then mantle.audio:toggle_mute(s.id) end
            end,
        }, "paper.disc.quick.mic", function()
            local s = source_of(mantle.audio:get())
            return s and s.muted and "Unmute microphone" or "Mute microphone"
        end), "on_wheel", nudge_mic),
        controls.slider {
            id = "quick.mic",
            accessible_name = "Microphone volume",
            width = SLIDER_W,
            show_value = false,
            value = mantle.audio:map(function(a)
                local s = source_of(a)
                return s and (s.volume or 0) / 100 or 0
            end, 0),
            on_change = function(v)
                local s = source_of(mantle.audio:get())
                if s then mantle.audio:set_volume(s.id, math.floor(v * 100 + 0.5)) end
            end,
            on_wheel = nudge_mic,
        },
        percent_label(mantle.audio:map(function(a)
            local s = source_of(a)
            return s and s.muted and "muted" or string.format("%d%%", math.floor((s and s.volume or 0) + 0.5))
        end, "")),
    },
}

local brightness = row {
    width = "fill",
    spacing = theme.spacing.md,
    visible = mantle.brightness:map(function(b) return b ~= nil end, false),
    children = {
        rect { width = theme.control.option, height = theme.control.option, children = { icons.doodle(G.brightness, theme.icon.md) } },
        controls.slider {
            id = "quick.brightness",
            width = SLIDER_W,
            show_value = false,
            value = mantle.brightness:map(function(b) return b.percent / 100 end, 0),
            -- Never fully dark from a slider: 1% keeps the screen readable enough to drag back.
            on_change = function(v) mantle.brightness:set(math.max(1, math.floor(v * 100 + 0.5))) end,
            on_wheel = nudge_brightness,
        },
        percent_label(mantle.brightness:map(function(b) return b.percent .. "%" end, "")),
    },
}

-- The sheet -------------------------------------------------------------------------------------

local has_brightness = mantle.brightness:map(function(b) return b ~= nil end, false)

-- The torn edge is cut for a fixed size, so the sheet is rebuilt when a tile or slider comes or goes.
local flagged = section:map(function(s) return s == "privacy" end)

local function record() close(); recorder.open(anchor:get()) end

local function build_sheet(count, lit, in_use, mic_shown, output)
    local rows = (count + 1) // 2
    local strip = privacy.height(#in_use)
    local audio_row = theme.control.option + theme.quick.device_link_h + GAP
    local tiles_h = rows * tiles.HEIGHT + (rows - 1) * theme.spacing.snug
    local main_h = audio_row + (mic_shown and audio_row or 0) + (lit and theme.control.option + GAP or 0) + tiles_h
    -- Room for a page's heading, four lines and its settings link, on a sheet with few tiles.
    local page_h = theme.quick.page_head_h + theme.quick.page_foot_h + 2 * GAP + 4 * theme.quick.device_row_h
        + 2 * theme.quick.device_pad
    local body_h = math.max(main_h, page_h)
    local height = 2 * PAD + theme.control.button + GAP + theme.controls.divider_thickness + GAP
        + (strip > 0 and strip + GAP or 0) + body_h
    local max_height = math.max(1, ui_state.screen_height(output) - ui_state.BAR_H - ui_state.BAR_HEADROOM
        - 2 * (POPUP_PAD + theme.paper.card_pad))
    local main = column {
        width = "fill",
        spacing = GAP,
        children = {
            with_device(volume, "sinks"),
            with_device(mic, "sources"),
            brightness,
            row { width = "fill", wrap = true, spacing = theme.spacing.sm, line_spacing = theme.spacing.snug, children = tiles.build(tips, record) },
        },
    }
    local detail = pages.view(W - 2 * PAD, body_h, tips, close)
    local body = { header }
    if #in_use > 0 then body[#body + 1] = privacy.build(in_use, W - 2 * PAD, tips, flagged) end
    body[#body + 1] = controls.divider(W - 2 * PAD, false, 7)
    body[#body + 1] = rect {
        width = "fill",
        height = body_h,
        children = page:map(function(p) return { p == "" and main or detail } end),
    }
    return k.card {
        width = W,
        height = math.min(height, max_height),
        seed = 811,
        rotate = 0.4,
        color = theme.STOCK.plain[1],
        tapes = { { width = theme.quick.tape_w, height = theme.control.check, translate = { y = -theme.spacing.snug }, rotate = -3, seed = 23, color = theme.QUICK_TAPE } },
        child = column {
            width = "fill",
            height = "fill",
            spacing = GAP,
            padding = PAD,
            scroll = height > max_height and sheet_scroll or nil,
            children = body,
        },
    }
end

local sheet = computed({ tiles.count, has_brightness, privacy.in_use, has_source, anchor_output }, build_sheet)

M.surfaces = {
    popup {
        id = "paper-quick",
        parent = "paper-taskbar",
        visible = open,
        anchor_rect = anchor,
        anchor = "top_right",
        gravity = "top_left",
        offset = { y = -theme.spacing.xs },
        constraint_adjustment = { "slide_x", "flip_y" },
        grab = true,
        -- Escape leaves a page first, then the sheet.
        on_escape = function()
            if page:get() ~= "" then page:set("") else close() end
        end,
        reset_on_close = { section, sheet_scroll, tiles.turning, table.unpack(pages.reset) },
        on_dismiss = close,
        child = rect {
            padding = POPUP_PAD,
            children = sheet:map(function(card) return { card } end),
        },
    },
    tips.surface,
}

return M

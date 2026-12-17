-- Quick Settings' Phone tile and page, laid out like GNOME's GSConnect: a card per linked phone
-- (name, signal, state, battery and a meter) with a row of round action buttons, a sticky note
-- per pairing request, then the phones nearby to pair. Pairing settings and sync features live on
-- Settings > Bluetooth > Phone (`modules/settings/pages/phone.lua`).
local theme = require("theme")
local k = require("lib.paper")
local controls = require("components.controls")
local icons = require("components.icons")
local phone = require("modules.phone.service")

local M = {}

local INK_SOFT = theme.INK_SOFT
local DISC = theme.control.button
local call = phone.call

M.ICON = "phone"
M.available = phone.available

-- The tile: the first linked phone and its battery, or the waiting request.
M.on = phone.first:map(function(d) return d ~= false end)
M.status = computed({ phone.first, phone.requests }, function(d, req)
    if #req > 0 then return req[1].name .. " wants to pair" end
    if not d then return "Not connected" end
    return d.name .. (d.battery and string.format(" \u{00B7} %d%%", d.battery) or "")
end, "")

-- What the page draws, as a key: it is rebuilt only when that changes.
M.key = computed({ phone.state, phone.flash, phone.sshfs }, function(s, flash, sshfs)
    local parts = { tostring(s.available), tostring(s.transfer_progress), flash, tostring(sshfs) }
    for _, d in ipairs(s.devices) do
        parts[#parts + 1] = table.concat({ d.id, d.name, tostring(d.paired), tostring(d.reachable),
            tostring(d.reconnecting), tostring(d.pairing_requested), tostring(d.pairing_sent), tostring(d.battery),
            tostring(d.charging), tostring(d.signal_strength), tostring(d.mounted), d.browse_error or "",
            table.concat(d.disabled_plugins or {}, ",") }, "|")
    end
    return table.concat(parts, "\n")
end, "")

-- A computer or TV that runs KDE Connect too shows as a screen.
local function device_icon(d)
    local t = d.device_type
    return (t == "desktop" or t == "laptop" or t == "tv") and "display" or "phone"
end

local function body(text, size, props)
    return k.body(text, size or theme.font.caption, props or { foreground = INK_SOFT })
end

local function button(id, label, kind, fn)
    return controls.button { id = "quick.phone." .. id, label = label, kind = kind, height = theme.control.sm, size = theme.font.md, on_click = fn }
end

local function state_line(d)
    return d.reconnecting and "Reconnecting to apply a change"
        or d.browse_error and "Files: " .. d.browse_error
        or d.mounted and "Files open"
        or d.charging and "Charging"
        or d.battery and d.battery <= 20 and "Battery low"
        or "Connected"
end

-- A round action with its word under it, as GSConnect's buttons; `busy` swaps both for feedback.
local function action(tips, id, icon, label, fn)
    return column {
        spacing = theme.spacing.hairline,
        children = {
            tips.wrap(controls.disc_button { id = "quick.phone." .. id, icon = icon, size = DISC, tooltip = label, on_click = fn },
                "paper.disc.quick.phone." .. id, label),
            body(label, theme.font.xs, { foreground = INK_SOFT, align_h = "center" }),
        },
    }
end

-- A switched-off feature takes its button with it, since the daemon refuses the action.
local function actions(d, tips)
    local id, flash = d.id, phone.flash:get()
    local function is(verb) return flash == id .. ":" .. verb end
    local out = {}
    if phone.enabled(d, "findmyphone") then
        out[#out + 1] = action(tips, id .. ".ring", is("ring") and "check" or "bell", is("ring") and "Ringing" or "Ring", function()
            phone.flash_for(id .. ":ring", 3000)
            call("ring", id)
        end)
    end
    if phone.enabled(d, "clipboard") then
        out[#out + 1] = action(tips, id .. ".clip", is("clip") and "check" or "clipboard", is("clip") and "Sent" or "Clipboard", function()
            phone.flash_for(id .. ":clip", 2000)
            call("share_clipboard", id)
        end)
    end
    if phone.enabled(d, "sftp") and phone.sshfs:get() then
        if d.mounted then
            out[#out + 1] = action(tips, id .. ".unmount", "eject", "Unmount", function() call("unmount", id) end)
        else
            out[#out + 1] = action(tips, id .. ".files", "folder", is("browse") and "Opening…" or "Files", function()
                phone.flash_for(id .. ":browse", 15000)
                call("browse", id)
            end)
        end
    end
    return out
end

local function meter(width, level, charging)
    return rect {
        width = width,
        height = theme.spacing.sm,
        radius = theme.spacing.xs,
        background = theme.GROOVE,
        children = {
            rect {
                width = math.max(1, width * level / 100),
                height = "fill",
                radius = theme.spacing.xs,
                background = charging and theme.BLUE or level <= 20 and theme.RED or theme.DEEP_BLUE,
            },
        },
    }
end

local function card(d, i, width, tips)
    local inner = width - 2 * theme.spacing.md
    local status = state_line(d)
    if d.signal_strength then status = string.format("signal %d/4 \u{00B7} %s", d.signal_strength, status) end
    local list = {
        row {
            width = "fill",
            spacing = theme.spacing.snug,
            children = {
                icons.doodle(device_icon(d), theme.icon.badge, theme.DEEP_BLUE),
                column {
                    width = "fill",
                    align_v = "center",
                    children = {
                        k.hand(d.name, theme.font.heading, { font_weight = theme.BOLD, foreground = theme.DEEP_BLUE, elide = "end", width = "fill" }),
                        body(status, theme.font.caption, {
                            foreground = d.browse_error and theme.DEEP_RED or INK_SOFT, elide = "end", width = "fill",
                        }),
                    },
                },
                d.battery and k.hand(d.battery .. "%", theme.font.title, { font_weight = theme.BOLD, foreground = theme.DEEP_BLUE, align_v = "center" }) or nil,
            },
        },
    }
    if d.battery then list[#list + 1] = meter(inner, d.battery, d.charging) end
    if not d.reconnecting then
        list[#list + 1] = row { spacing = theme.spacing.lg, children = actions(d, tips) }
    end
    -- Card stock that fits its content: the backing fills whatever the column measures.
    return rect {
        width = width,
        rotate = (i % 2 == 0) and 0.4 or -0.4,
        children = {
            rect {
                width = "fill", height = "fill", background = theme.CARD_LIGHT, shadows = theme.SHADOW.rest,
                effect = k.paper_fx { rim = 0, grain = 0.18 },
            },
            column { width = "fill", spacing = theme.spacing.sm, padding = theme.spacing.md, children = list },
        },
    }
end

local function request(d, i, width)
    return controls.sticky {
        width = width,
        seed = 50 + i,
        rotate = -0.8,
        tape = false,
        child = row {
            width = "fill",
            spacing = theme.spacing.snug,
            padding = { left = theme.spacing.md, right = theme.spacing.lg, top = theme.spacing.sm, bottom = theme.spacing.sm },
            children = {
                column {
                    width = "fill",
                    align_v = "center",
                    children = {
                        k.hand(d.name, theme.font.xl, { font_weight = theme.BOLD, elide = "end", width = "fill" }),
                        body("wants to pair with this computer"),
                    },
                },
                button(d.id .. ".decline", "Decline", "plain", function() call("reject_pairing", d.id) end),
                button(d.id .. ".accept", "Accept", "primary", function() call("accept_pairing", d.id) end),
            },
        },
    }
end

-- A nearby phone to pair; while a request this PC sent waits, `unpair` withdraws it.
local function nearby(d)
    local right = d.pairing_sent and {
        body("accept on the phone…", theme.font.caption, { foreground = INK_SOFT, align_v = "center" }),
        button(d.id .. ".cancel", "Cancel", "plain", function() call("unpair", d.id) end),
    } or { button(d.id .. ".pair", "Pair", "plain", function() call("pair", d.id) end) }
    local children = { icons.doodle(device_icon(d), theme.icon.md, theme.INK), k.body(d.name, theme.font.label, { width = "fill", elide = "end", align_v = "center" }) }
    for _, node in ipairs(right) do children[#children + 1] = node end
    return row { width = "fill", height = theme.quick.device_row_h, spacing = theme.spacing.snug, children = children }
end

--- The page body, `width` wide: status, cards, requests, nearby phones, or a search button.
function M.body(width, tips)
    local s = phone.state:get()
    local out = {}
    -- The card names a linked phone; the line is for no phone, or a file on its way.
    if not s.available or s.transfer_progress or #phone.in_group(s, "linked") == 0 then
        out[1] = body(phone.summary(s), theme.font.caption)
    end
    if not s.available then return out end
    for i, d in ipairs(phone.in_group(s, "request")) do out[#out + 1] = request(d, i, width) end
    for i, d in ipairs(phone.in_group(s, "linked")) do out[#out + 1] = card(d, i, width, tips) end
    local near = phone.in_group(s, "available")
    if #near > 0 then
        out[#out + 1] = k.hand("Nearby", theme.font.xl, { font_weight = theme.BOLD, foreground = theme.BLUE })
        for _, d in ipairs(near) do out[#out + 1] = nearby(d) end
    end
    local shown = #phone.in_group(s, "request") + #phone.in_group(s, "linked") + #near
    if shown == 0 then
        out[#out + 1] = body("No phones nearby. Open KDE Connect on the phone, on the same Wi-Fi.", theme.font.sm,
            { foreground = INK_SOFT, wrap = "word", width = "fill" })
        local searching = phone.flash:get() == "search"
        out[#out + 1] = button("search", searching and "Searching…" or "Search again", "plain", function()
            phone.flash_for("search", 3000)
            call("broadcast")
        end)
    end
    return out
end

return M

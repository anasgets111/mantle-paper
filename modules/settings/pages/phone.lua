-- The Phone tab of the Bluetooth page: per paired phone, the clipboard mode, the sync features and
-- Unpair; pairing requests; and the phones nearby to pair. Like GSConnect's device settings.
-- Everyday actions (ring, clipboard, files) are on Quick Settings > Phone.
local c = require("components.controls")
local rows = require("modules.settings.rows")
local phone = require("modules.phone.service")
local quick_phone = require("modules.quick.phone")

local call = phone.call

-- KDE Connect plugin ids under plain names. Clipboard is the radio above them.
local FEATURES = {
    { "notification", "Show phone notifications" },
    { "mpris", "Media controls" },
    { "telephony", "Calls" },
    { "findmyphone", "Find my phone" },
    { "sftp", "Browse files" },
    { "share", "Receive files" },
}
local CLIPBOARD = { { "off", "Off" }, { "manual", "When I press Send" }, { "auto", "Always" } }

local function current(id)
    for _, d in ipairs(phone.state:get().devices) do
        if d.id == id then return d end
    end
end

local function set_clipboard(id, mode)
    local d = current(id)
    if not d then return end
    if phone.enabled(d, "clipboard") ~= (mode ~= "off") then call("set_plugin_enabled", id, "clipboard", mode ~= "off") end
    if mode ~= "off" then call("set_clipboard_auto_share", id, mode == "auto") end
end

local function device_rows(d, out)
    local reachable = d.reachable or d.reconnecting
    out[#out + 1] = rows.heading(d.name, { rows.caption(d.reconnecting and "reconnecting…" or reachable and "connected" or "not nearby") })
    if reachable then
        out[#out + 1] = rows.line({ rows.label("Clipboard") })
        out[#out + 1] = rows.line({
            c.radio_group {
                id = "settings.phone.clip." .. d.id, options = CLIPBOARD, value = phone.clipboard_mode(d),
                on_select = function(mode) set_clipboard(d.id, mode) end,
            },
        })
        for _, f in ipairs(FEATURES) do
            out[#out + 1] = rows.line({ rows.label(f[2]) }, {
                c.toggle {
                    id = "settings.phone." .. f[1] .. "." .. d.id, value = phone.enabled(d, f[1]),
                    on_toggle = function(on) call("set_plugin_enabled", d.id, f[1], on) end,
                },
            })
        end
        out[#out + 1] = rows.note("Changing a feature reconnects the phone for a moment.")
    end
    out[#out + 1] = rows.line({}, { rows.button("phone.unpair." .. d.id, "Unpair", "danger", function() call("unpair", d.id) end) })
end

local function build()
    local s = phone.state:get()
    if not s.available then
        return { rows.heading("Phone"), rows.note("The phone link service (kdeconnect-service) isn't running.") }
    end
    local out = {}
    for _, d in ipairs(phone.in_group(s, "request")) do
        out[#out + 1] = rows.heading(d.name .. " wants to pair")
        out[#out + 1] = rows.line({ rows.caption("Accept only a phone you are pairing right now.") }, {
            rows.button("phone.decline." .. d.id, "Decline", "plain", function() call("reject_pairing", d.id) end),
            rows.button("phone.accept." .. d.id, "Accept", "primary", function() call("accept_pairing", d.id) end),
        })
    end
    for _, d in ipairs(phone.in_group(s, "linked")) do device_rows(d, out) end
    for _, d in ipairs(phone.in_group(s, "paired")) do device_rows(d, out) end
    local searching = phone.flash:get() == "search"
    out[#out + 1] = rows.heading("Pair a new phone", {
        rows.button("phone.search", searching and "Looking…" or "Search", "plain", function()
            phone.flash_for("search", 3000)
            call("broadcast")
        end),
    })
    local near = phone.in_group(s, "available")
    for _, d in ipairs(near) do
        out[#out + 1] = rows.line({ rows.label(d.name) }, d.pairing_sent and {
            rows.caption("accept on the phone…"),
            rows.action("phone.cancel." .. d.id, "Cancel", function() call("unpair", d.id) end),
        } or { rows.action("phone.pair." .. d.id, "Pair", function() call("pair", d.id) end) })
    end
    if #near == 0 then
        out[#out + 1] = rows.note("Open KDE Connect on the phone, on the same Wi-Fi, then press Search.", 2)
    end
    return out
end

--- The tab's rows, rebuilt when a phone, a feature or the clipboard mode changes.
return function()
    return column { width = "fill", children = quick_phone.key:map(function() return build() end) }
end

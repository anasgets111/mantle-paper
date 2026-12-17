-- Phone link (KDE Connect through kdeconnect-service), laid out like GNOME's GSConnect: a quick
-- settings tile with the phone's name and battery, and a detail page with one line per phone and
-- round action buttons on it. A pairing request arrives as a notification with Accept and Decline.
local theme = require("theme")
local k = require("lib.paper")
local controls = require("components.controls")
local devices = require("modules.quick.devices")

local M = {}

local android = mantle.android_connect
local DISC = theme.control.sm
M.ICON = "phone-symbolic"

-- Browsing mounts the phone over SFTP, which needs sshfs; without it the button would only fail.
local has_sshfs = state("quick.phone.sshfs", false)
M.sshfs = has_sshfs
process.capture("sh", { "-c", "command -v sshfs" }, function(out) has_sshfs:set((out or "") ~= "") end)

local function linked(d) return d.paired and (d.reachable or d.reconnecting) end

-- Requests first, then linked phones, then the rest, each by name. An unpaired phone out of reach
-- has nothing to offer and is left out.
local function sorted(a)
    local list = {}
    for _, d in ipairs(a and a.devices or {}) do
        if d.pairing_requested or d.paired or d.reachable then list[#list + 1] = d end
    end
    local function rank(d) return d.pairing_requested and 0 or linked(d) and 1 or d.paired and 3 or 2 end
    table.sort(list, function(x, y)
        if rank(x) ~= rank(y) then return rank(x) < rank(y) end
        return x.name < y.name
    end)
    return list
end

local function battery(d)
    if not d.battery then return "" end
    return string.format(" \u{00B7} %d%%%s", d.battery, d.charging and " charging" or "")
end

--- The first linked phone, for the tile.
M.first = android:map(function(a)
    for _, d in ipairs(sorted(a)) do
        if linked(d) then return d end
    end
    return nil
end)

M.available = android:map(function(a) return a.available end, false)

M.status = android:map(function(a)
    local list = sorted(a)
    if list[1] and list[1].pairing_requested then return list[1].name .. " wants to pair" end
    for _, d in ipairs(list) do
        if linked(d) then return d.name .. battery(d) end
    end
    return "Not connected"
end, "")

--- What the page shows, as a key: it is rebuilt only when that changes.
function M.key(a)
    local parts = { tostring(has_sshfs:get()) }
    for _, d in ipairs(sorted(a)) do
        parts[#parts + 1] = table.concat({ d.id, d.name, tostring(d.paired), tostring(d.reachable),
            tostring(d.reconnecting), tostring(d.pairing_requested), tostring(d.pairing_sent),
            tostring(d.battery), tostring(d.charging), tostring(d.mounted), d.browse_error or "" }, "|")
    end
    return table.concat(parts, "\n")
end

local function caption(text)
    return k.body(text, theme.font.caption, { foreground = theme.INK_SOFT, align_v = "center" })
end

local function disc(tips, id, icon, tooltip, fn)
    return tips.wrap(controls.disc_button { id = "quick.phone." .. id, icon = icon, size = DISC, tooltip = tooltip, on_click = fn },
        "paper.disc.quick.phone." .. id, tooltip)
end

local function discs(children) return row { spacing = theme.spacing.xs, align_v = "center", children = children } end

local function line(d, i, width, tips)
    local o = { slot = "quick.phone." .. d.id, width = width, index = i, tips = tips, label = d.name }
    if d.pairing_requested then
        o.label = d.name .. " wants to pair"
        o.trail = discs {
            disc(tips, d.id .. ".decline", "close", "Decline", function() android:reject_pairing(d.id) end),
            disc(tips, d.id .. ".accept", "check", "Accept", function() android:accept_pairing(d.id) end),
        }
    elseif linked(d) then
        o.ticked = true
        o.label = d.name .. battery(d)
        local actions = {
            disc(tips, d.id .. ".ring", "bell", "Ring phone", function() android:ring(d.id) end),
            disc(tips, d.id .. ".clip", "edit-paste-symbolic", "Send clipboard", function() android:share_clipboard(d.id) end),
        }
        if has_sshfs:get() then
            actions[#actions + 1] = disc(tips, d.id .. ".files", "folder", d.mounted and "Open files" or "Browse files",
                function() android:browse(d.id) end)
        end
        o.trail = discs(actions)
    elseif d.paired then
        o.label = d.name .. " \u{00B7} not nearby"
        o.trail = discs { disc(tips, d.id .. ".forget", "trash", "Unpair", function() android:unpair(d.id) end) }
    elseif d.pairing_sent then
        o.trail = caption("accept on the phone…")
    else
        o.trail = caption("pair")
        o.on_click = function() android:pair(d.id) end
    end
    return devices.line(o)
end

--- The page's lines and its note.
function M.lines(width, tips)
    local a = android:get()
    if not (a and a.available) then return {}, "The phone link service isn't running" end
    local lines = {}
    for i, d in ipairs(sorted(a)) do lines[i] = line(d, i, width, tips) end
    local note = #lines == 0 and "No phones nearby. Open KDE Connect on the phone, on the same Wi-Fi." or nil
    for _, d in ipairs(sorted(a)) do
        if d.browse_error and linked(d) then note = "Files: " .. d.browse_error end
    end
    return lines, note
end

-- A request is asked once, as a notification. `notify-send -A` waits and prints the chosen action;
-- the daemon drops the request after 30 s, so the notification goes then too.
local asked = {}
android:on_change(function(a)
    for _, d in ipairs(a and a.devices or {}) do
        if d.pairing_requested and not asked[d.id] then
            asked[d.id] = true
            process.capture("notify-send", {
                "-a", "Phone", "-i", M.ICON, "-t", "30000",
                "-A", "accept=Accept", "-A", "reject=Decline",
                "Pair with " .. d.name .. "?", "Your phone asks to link with this computer.",
            }, function(out)
                local choice = (out or ""):match("%a+")
                if choice == "accept" then android:accept_pairing(d.id) elseif choice == "reject" then android:reject_pairing(d.id) end
            end)
        elseif not d.pairing_requested then
            asked[d.id] = nil
        end
    end
end)

return M

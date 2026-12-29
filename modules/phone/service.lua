-- The phone link's data and side effects, shared by the taskbar glyph, the Quick Settings page and
-- the Settings tab: KDE Connect through kdeconnect-service (`mantle.android_connect`).
--
-- TEST-ONLY: `mantle set phone.fake '{"available":true,"devices":[...]}'` replaces the payload, and
-- every action is a no-op while it is set. `mantle set phone.fake '{}'` ends it.
local util = require("lib.util")

local M = {}

local android = mantle.android_connect
local fake = state("phone.fake", {})

function M.faking() return next(fake:get() or {}) ~= nil end

M.state = computed({ android, fake }, function(real, f)
    if next(f or {}) ~= nil then
        return { available = f.available ~= false, devices = f.devices or {}, commands = {}, transfer_progress = f.transfer_progress }
    end
    return real or { available = false, devices = {}, commands = {} }
end, { available = false, devices = {}, commands = {} })

--- `android:<method>(...)`, refused while the fake payload is up.
function M.call(method, ...)
    if M.faking() then return end
    android[method](android, ...)
end

-- Browsing mounts the phone over SFTP, which needs sshfs; without it the button would only fail.
M.sshfs = state("phone.sshfs", false)
process.capture("sh", { "-c", "command -v sshfs" }, function(out) M.sshfs:set((out or "") ~= "") end)

--- "request", "linked", "paired" (out of reach), "available", or nil: an unpaired phone out of
--- reach has nothing to offer.
function M.group(d)
    if d.pairing_requested then return "request" end
    if d.paired then return (d.reachable or d.reconnecting) and "linked" or "paired" end
    return d.reachable and "available" or nil
end

local function by_name(a, b)
    local x, y = a.name:lower(), b.name:lower()
    if x ~= y then return x < y end
    return a.id < b.id
end

--- The devices in `group`, by name.
function M.in_group(s, group)
    local out = {}
    for _, d in ipairs(s and s.devices or {}) do
        if M.group(d) == group then out[#out + 1] = d end
    end
    table.sort(out, by_name)
    return out
end

function M.enabled(d, plugin)
    return util.index_of(d.disabled_plugins or {}, plugin) == nil
end

function M.clipboard_mode(d)
    return not M.enabled(d, "clipboard") and "off" or d.clipboard_auto_share and "auto" or "manual"
end

M.linked = M.state:map(function(s) return M.in_group(s, "linked") end)
M.first = M.linked:map(function(list) return list[1] or false end)
M.requests = M.state:map(function(s) return M.in_group(s, "request") end)
M.available = M.state:map(function(s) return s.available end)

--- "<name> connected", "2 phones connected", "Sending file · 40%"…
function M.summary(s)
    if not s.available then return "The phone link isn't running" end
    if s.transfer_progress then return string.format("Sending file \u{00B7} %d%%", s.transfer_progress) end
    local list = M.in_group(s, "linked")
    if #list == 0 then return "No phone connected" end
    return #list > 1 and string.format("%d phones connected", #list) or list[1].name .. " connected"
end

-- Ring and clipboard never report back, so a press shows for a moment; a mount shows until
-- `mounted` or `browse_error` arrives, or 15 s. One at a time: `"<id>:<verb>"`, or "search".
M.flash = state("phone.flash", "")
local flash_timer
function M.flash_for(key, ms)
    if flash_timer then flash_timer:cancel() end
    M.flash:set(key)
    flash_timer = timer(ms, function()
        flash_timer = nil
        M.flash:set("")
    end)
end

local LOW, CRITICAL = 20, 10

-- A downward crossing while draining, as modules/osd/power.lua warns for the laptop.
local function crossed(d, was, percent)
    return was ~= nil and was.battery ~= nil and d.battery ~= nil and not d.charging
        and d.battery <= percent and (was.battery > percent or was.charging == true)
end

-- The daemon posts nothing for an incoming request, which lapses in 30 s, so the shell does. `-p`
-- prints the popup's id before the chosen action, so an answer given elsewhere withdraws it.
local popups = {}
android:on_change(function(s, previous)
    local before = {}
    for _, d in ipairs(previous and previous.devices or {}) do before[d.id] = d end
    local requested = {}
    for _, d in ipairs(s and s.devices or {}) do
        local was = before[d.id]
        local critical = crossed(d, was, CRITICAL)
        if critical or crossed(d, was, LOW) then
            process.detach("notify-send", {
                "-a", "Phone", "-i", "phone", "-u", critical and "critical" or "normal", "--",
                d.name .. (critical and " battery critical" or " battery low"), string.format("%d%% left", d.battery),
            })
        end
        if (d.mounted or d.browse_error) and M.flash:get() == d.id .. ":browse" then M.flash:set("") end
        if d.pairing_requested then
            requested[d.id] = true
            if popups[d.id] == nil then
                local id = d.id
                popups[id] = true
                process.run("notify-send", {
                    "-a", "Phone", "-i", "phone", "-t", "30000", "-p",
                    -- `--`: the device picks its name, which could otherwise pass options and relabel Accept.
                    "-A", "accept=Accept", "-A", "reject=Decline", "--",
                    d.name .. " wants to pair", "Accept only a phone you are pairing right now.",
                }, function(line)
                    if tonumber(line) then
                        popups[id] = tonumber(line)
                    elseif line == "accept" then
                        android:accept_pairing(id)
                    elseif line == "reject" then
                        android:reject_pairing(id)
                    end
                end, function() end)
            end
        end
    end
    for id, popup in pairs(popups) do
        if not requested[id] then
            popups[id] = nil
            if popup ~= true then mantle.notifications:dismiss(popup) end
        end
    end
end)

return M

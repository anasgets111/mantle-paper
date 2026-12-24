-- Night light: warms the screen with hyprsunset on Hyprland and gammastep elsewhere. On is the user's switch; the schedule either keeps
-- it warm whenever on ("manual") or only between two fixed times ("times", sunset to sunrise by
-- default). The tool runs as a session process, so a reload keeps the screen as it was; a new warmth
-- goes over hyprsunset's IPC socket, while gammastep has none and restarts. Without the binary,
-- everything says "Install <tool>"; without a compositor the tile and controls are hidden.
local paths = require("lib.paths")
local nightlight = {}

local MIN_K, MAX_K = 2500, 6000
nightlight.MIN_K, nightlight.MAX_K = MIN_K, MAX_K

local store = persistent_table {
    path = paths.state("state-nightlight.json"),
    -- `from`/`to`: minutes after midnight.
    defaults = { enabled = false, temperature = 4000, schedule = "manual", from = 20 * 60, to = 7 * 60 },
}
nightlight.store = store

--- The program that warms the screen on this compositor; "" until `workspaces` answers.
nightlight.tool = mantle.workspaces:map(function(w)
    return w.compositor == "hyprland" and "hyprsunset" or w.compositor and "gammastep" or ""
end, "")

--- Whether there is a tool for this compositor.
nightlight.supported = nightlight.tool:map(function(tool) return tool ~= "" end, false)

--- `nil` until checked, then whether the tool is on PATH.
nightlight.installed = state("nightlight.installed", nil)

function nightlight.recheck()
    local tool = nightlight.tool:get()
    if tool == "" then return end
    process.capture("sh", { "-c", "command -v " .. tool }, function(out, code)
        nightlight.installed:set(code == 0 and out ~= nil and out ~= "")
    end)
end
nightlight.recheck()
nightlight.tool:on_change(nightlight.recheck)
-- ponytail: polls PATH once a minute while the tool is missing, so installing it needs no
-- reload; a pacman hook or inotify on /usr/bin would replace the poll.
interval(60000, function()
    if nightlight.supported:get() and nightlight.installed:get() == false then nightlight.recheck() end
end)

local sunset = session_process { name = "nightlight" }

local minute = mantle.clock:map(function(c)
    local t = os.date("*t", c.time)
    return t.hour * 60 + t.min
end, 0)

local function in_window(m, from, to)
    if from == to then return true end
    if from < to then return m >= from and m < to end
    return m >= from or m < to
end

--- "8:00 PM".
function nightlight.format_time(m)
    local h = m // 60 % 24
    return string.format("%d:%02d %s", (h + 11) % 12 + 1, m % 60, h < 12 and "AM" or "PM")
end

--- Whether the screen should be warm right now.
nightlight.active = computed({ store.enabled, store.schedule, store.from, store.to, minute },
    function(on, schedule, from, to, m)
        return on == true and (schedule ~= "times" or in_window(m, from, to))
    end)

--- The quick-settings tile's line and the settings caption.
nightlight.status = computed({ nightlight.tool, nightlight.installed, store.enabled, store.schedule, store.from, store.to,
    store.temperature, nightlight.active, sunset.start_error }, function(tool, installed, on, schedule, from, to, kelvin, active, err)
    if tool == "" then return "Off" end
    if installed == false then return "Install " .. tool end
    if err and err ~= "" then return tool .. " failed" end
    if not on then return "Off" end
    if schedule ~= "times" then return kelvin .. " K" end
    if active then return kelvin .. " K until " .. nightlight.format_time(to) end
    return "From " .. nightlight.format_time(from)
end, "Off")

-- The temperature the running tool was last given, 0 for none, so a slider drag sends only changes.
local sent = state("nightlight.sent", 0)
-- Restarting gammastep shows the plain screen for a moment, so it waits for a drag to rest.
local settle
local restarting = false

local sync
local function restart()
    settle = nil
    if not sunset.running:get() then return sync() end
    restarting = true
    sunset:stop()
end

local function args_of(tool, kelvin)
    if tool == "hyprsunset" then return { "-t", tostring(kelvin) } end
    -- The same warmth day and night at a made-up place, as paper keeps the schedule. Its fixed mode (-O)
    -- would leave a screen plugged in later cold; this one looks again every 5 s.
    return { "-c", "/dev/null", "-m", "wayland", "-l", "0:0", "-t", kelvin .. ":" .. kelvin, "-r" }
end

function sync()
    local want = nightlight.active:get() and nightlight.supported:get() and nightlight.installed:get() == true
    local kelvin = math.floor(store.temperature:get() or 4000)
    if not want then
        if settle then settle:cancel() end
        settle, restarting = nil, false
        if sunset.running:get() then sunset:stop() end
        sent:set(0)
        return
    end
    local tool = nightlight.tool:get()
    if not sunset.running:get() then
        sunset:start(tool, args_of(tool, kelvin))
        sent:set(kelvin)
    elseif tool ~= "hyprsunset" then
        if settle then settle:cancel() end
        settle = sent:get() ~= kelvin and timer(400, restart) or nil
    elseif sent:get() ~= kelvin then
        sent:set(kelvin)
        process.capture("hyprctl", { "hyprsunset", "temperature", tostring(kelvin) }, function() end)
    end
end

nightlight.active:on_change(sync)
nightlight.installed:on_change(sync)
nightlight.supported:on_change(sync)
store.temperature:on_change(sync)
-- A restart's second half. A run that ends on its own (killed outside the shell, or a second gamma client refused) is not
-- restarted, so a failing start cannot loop; the next switch or schedule edge starts it again.
sunset.running:on_change(function(running)
    if running ~= false then return end
    sent:set(0)
    if restarting then
        restarting = false
        sync()
    end
end)

function nightlight.set_enabled(on) store:set("enabled", on == true) end

function nightlight.set_temperature(kelvin)
    store:set("temperature", math.floor(math.max(MIN_K, math.min(MAX_K, kelvin)) / 50 + 0.5) * 50)
end

--- 0 (coolest) to 1 (warmest), for a slider that warms to the right.
nightlight.warmth = store.temperature:map(function(kelvin)
    return (MAX_K - (kelvin or 4000)) / (MAX_K - MIN_K)
end)

function nightlight.set_warmth(v)
    nightlight.set_temperature(MAX_K - v * (MAX_K - MIN_K))
end

return nightlight

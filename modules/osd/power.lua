-- Battery events with no surface of their own: charger cards on the OSD, per-source brightness and
-- power profile, low and critical notes, and a suspend before the battery dies.
local osd = require("modules.osd.service")
local paths = require("lib.paths")
local store = require("lib.store")
local util = require("lib.util")

-- Brightness: what was in use on the source being left is what it gets back next time, so a
-- hand-picked level sticks per source; the first time on battery dims to 40 % (never brightens).
-- Profile: battery is always power-saver; AC gets back the one it had when unplugged (balanced the
-- first time). `side` is the source last seen, so a charger plugged in while the laptop was off counts.
local function switch_source()
    local power, battery, files = mantle.power:get(), mantle.battery:get(), mantle.storage:get()
    -- A write before the file has loaded would replace what it holds.
    if not (files and files.contents[paths.state("state.json")]) then return end
    if not (power and power.on_battery ~= nil and battery and battery.present) then return end
    local side, saved = power.on_battery and "battery" or "ac", store.power_source:get() or {}
    if saved.side == side then return end
    local known = saved.side ~= nil
    saved = util.with(saved, "side", side)
    -- Once: before `side`, a start on the charger could save power-saver as the charger's own mode.
    if not known and (saved.ac or {}).profile == "power-saver" then saved.ac = nil end
    if not known and side == "ac" and power.active_profile == "power-saver" and store.power_source_adapt:get() then
        mantle.power:set_profile("balanced")
    end
    if not known or not store.power_source_adapt:get() then return store:set("power_source", saved) end
    local backlight = mantle.brightness and mantle.brightness:get()
    local percent = backlight and backlight.percent
    local left = power.on_battery and "ac" or "battery"
    store:set("power_source", util.with(saved, left, { brightness = percent, profile = power.active_profile }))
    local back = saved[power.on_battery and "battery" or "ac"] or {}
    local brightness = back.brightness
    if brightness == nil and power.on_battery then brightness = percent and math.min(percent, 40) end
    local profile = power.on_battery and "power-saver" or back.profile or "balanced"
    if brightness and percent and brightness ~= percent then mantle.brightness:set(math.max(1, brightness)) end
    -- Without power-profiles-daemon `profiles` is nil and nothing is set.
    if profile ~= power.active_profile and util.index_of(power.profiles or {}, profile) then
        mantle.power:set_profile(profile)
    end
end

-- Late enough for the brightness and the stored file to be in. A reload finds the same side.
timer(3000, switch_source)

local LOW, CRITICAL, SUSPEND = 20, 10, 5
-- A held battery drifts a percent and the firmware tops it up, ending each top-up in the same
-- `charging` to `pending_charge` step as reaching the limit, so the pause shows once per plug-in.
local pause_shown = state("osd.battery_pause_shown", false)

local function draining_at_most(battery, percent)
    return battery ~= nil and battery.present and battery.percent <= percent
        and (battery.state == "discharging" or battery.state == "empty")
end

local function notify(summary, body, critical)
    process.detach("notify-send", {
        "-a", "Battery", "-i", critical and "battery-caution" or "battery-low",
        "-u", critical and "critical" or "normal", summary, body,
    })
end

-- Mains state is `mantle.power` (UPower's `OnBattery`), not the battery's own state.
mantle.power:on_change(function(power, previous)
    if previous == nil or power.on_battery == nil or previous.on_battery == nil
        or power.on_battery == previous.on_battery then
        return
    end
    local battery = mantle.battery:get()
    if not (battery and battery.present) then return end
    pause_shown:set(false)
    switch_source()
    osd.show("battery", {
        icon = power.on_battery and "battery-" .. math.max(0, math.min(4, math.floor((battery.percent + 12) / 25)))
            or "battery-charging",
        text = power.on_battery and "Charger unplugged" or "Charging",
    })
end)

mantle.battery:on_change(function(battery, previous)
    if not battery.present then return end
    -- Leaving `charging` for `pending_charge` proves only that charging stopped (limit, weak charger,
    -- heat), so the card says what, not why. Plugging in already at the limit never leaves `charging`.
    local was = previous and previous.state
    if battery.state == "pending_charge" and was == "charging" and not pause_shown:get() then
        pause_shown:set(true)
        osd.show("battery", { icon = "battery-charging", text = "Charging paused" })
    elseif was == "charging" and battery.state == "fully_charged" then
        osd.show("battery", { icon = "battery-4", text = "Fully charged" })
    end
    local function crossed(percent)
        return draining_at_most(battery, percent) and not draining_at_most(previous, percent)
    end
    -- Starting already low warns but never sleeps: they have only just logged in.
    if previous and crossed(SUSPEND) then
        -- Locked first: with idle off nothing else locks before the lid opens again.
        mantle.lock:lock()
        process.detach("systemctl", { "suspend" })
    elseif crossed(CRITICAL) or draining_at_most(battery, SUSPEND) and battery.percent < previous.percent then
        -- Woken after that sleep and still unplugged, each percent warns again.
        notify("Battery critical", battery.percent > SUSPEND
            and string.format("Plug in now: the laptop sleeps at %d%%", SUSPEND)
            or string.format("Plug in now: %d%% left", battery.percent), true)
    elseif crossed(LOW) then
        notify("Battery low", string.format("%d%% left", battery.percent), false)
    end
end)

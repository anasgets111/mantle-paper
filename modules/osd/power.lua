-- Battery events with no surface of their own: charger cards on the OSD, per-source brightness and
-- power profile, low and critical notes, and a suspend before the battery dies. Each acts on a
-- crossing; the first push is not one, so a start or reload never moves the brightness.
local osd = require("modules.osd.service")
local store = require("lib.store")
local util = require("lib.util")

-- First time on a source: battery dims to 40 % (never brightens) and saves power; AC goes back to
-- balanced and keeps the brightness.
local function first_time(on_battery, percent)
    if on_battery then return { brightness = percent and math.min(percent, 40), profile = "power-saver" } end
    return { profile = "balanced" }
end

-- What was in use on the source being left is what it gets back next time, so a hand-picked level
-- or profile sticks per source without watching every change.
local function switch_source(power)
    if not store.power_source_adapt:get() then return end
    local saved = store.power_source:get() or {}
    local backlight = mantle.brightness and mantle.brightness:get()
    local percent = backlight and backlight.percent
    local left = power.on_battery and "ac" or "battery"
    store:set("power_source", util.with(saved, left, { brightness = percent, profile = power.active_profile }))
    local want = saved[power.on_battery and "battery" or "ac"] or first_time(power.on_battery, percent)
    if want.brightness and percent and want.brightness ~= percent then
        mantle.brightness:set(math.max(1, want.brightness))
    end
    -- Without power-profiles-daemon `profiles` is nil and nothing is set.
    if want.profile and want.profile ~= power.active_profile and util.index_of(power.profiles or {}, want.profile) then
        mantle.power:set_profile(want.profile)
    end
end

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
    switch_source(power)
    osd.show("battery", {
        icon = power.on_battery and "battery-" .. math.max(0, math.min(4, math.floor((battery.percent + 12) / 25)))
            or "battery-charging",
        text = power.on_battery and "Charger unplugged" or "Charging",
    })
end)

mantle.battery:on_change(function(battery, previous)
    if previous == nil or not battery.present then return end
    -- Leaving `charging` for `pending_charge` proves only that charging stopped (limit, weak charger,
    -- heat), so the card says what, not why. Plugging in already at the limit never leaves `charging`.
    if battery.state == "pending_charge" and previous.state == "charging" and not pause_shown:get() then
        pause_shown:set(true)
        osd.show("battery", { icon = "battery-charging", text = "Charging paused" })
    elseif previous.state == "charging" and battery.state == "fully_charged" then
        osd.show("battery", { icon = "battery-4", text = "Fully charged" })
    end
    local function crossed(percent)
        return draining_at_most(battery, percent) and not draining_at_most(previous, percent)
    end
    if crossed(SUSPEND) then
        -- Locked first: with idle off nothing else locks before the lid opens again.
        mantle.lock:lock()
        process.detach("systemctl", { "suspend" })
    elseif crossed(CRITICAL) then
        notify("Battery critical", string.format("Plug in now: the laptop sleeps at %d%%", SUSPEND), true)
    elseif crossed(LOW) then
        notify("Battery low", string.format("%d%% left", battery.percent), false)
    end
end)

-- What a battery reading means.
local M = {}

--- Draining, at or under `percent`.
function M.at_most(battery, percent)
    return battery ~= nil and battery.present and battery.percent <= percent
        and (battery.state == "discharging" or battery.state == "empty")
end

--- Seconds until charging stops and the percent it stops at, or nil when it isn't charging or UPower doesn't know
--- yet. UPower counts to 100%; a charge limit above the present level ends it sooner.
function M.charge_left(battery)
    local seconds = battery.state == "charging" and battery.time_to_full
    if not seconds then return nil end
    local limit = battery.charge_threshold
    local stop = limit and limit.supported and limit.enabled and limit["end"] or 100
    if stop <= battery.percent or stop >= 100 then return seconds, 100 end
    return math.ceil(seconds * (stop - battery.percent) / (100 - battery.percent)), stop
end

return M

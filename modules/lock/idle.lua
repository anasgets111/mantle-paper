-- Idle settings, stages and the keep-awake hold, ported from ~/.config/mantle/lib/idle.lua.
-- Loading this fires nothing; `modules/lock/idle_run.lua` runs the stages while "Automatic actions"
-- is on.
--
-- Each action's seconds count from the last input, so the order is whichever comes first. The plan
-- turns them into a chain: a stage arms once its predecessor reports `done`, after the gap between
-- their times. Dim is no timer of its own: a warning 5 s before the screen goes off. Profiles: `ac`
-- and `battery`.
local paths = require("lib.paths")
local util = require("lib.util")
local apps = require("lib.apps")
local G = require("modules.lock.glyphs")

local idle = {}

idle.TICK = 1

local store = persistent_table {
    path = paths.state("state-lock.json"),
    defaults = { idle = {} },
}

--- Whether the screen is dimmed / the displays are off because a stage did it.
idle.dimmed = state("lock.idle.dimmed", false)
idle.blanked = state("lock.idle.blanked", false)
--- Whether the last lock came from the timer.
idle.auto_locked = state("lock.idle.auto_locked", false)

local STAGES = {
    {
        key = "dim", title = "Dim the screen",
        done = function() return idle.dimmed:get() end,
    },
    {
        key = "lock", title = "Lock the screen", icon = G.lock,
        options = { 60, 120, 180, 300, 600, 900, 1800, 3600 },
        done = function()
            local lock = mantle.lock:get()
            return lock ~= nil and lock.active
        end,
    },
    {
        key = "dpms", title = "Turn the screen off", icon = G.display,
        options = { 60, 120, 180, 300, 600, 900, 1800, 3600 },
        done = function() return idle.blanked:get() end,
    },
    -- Terminal: no `done`, so nothing waits behind it.
    {
        key = "suspend", title = "Suspend", icon = G.suspend,
        options = { 300, 600, 900, 1200, 1800, 3600, 7200 },
    },
}

function idle.stage(key)
    return util.find(STAGES, function(stage) return stage.key == key end)
end

--- The timed actions, in the order equal times run: lock before the screen goes dark.
idle.ACTIONS = { "lock", "dpms", "suspend" }

-- Seconds from the last input. The screen locks as it goes off; only a laptop on battery sleeps.
local DEFAULTS = {
    ac = {
        dim_on = true, lock_on = true, lock_sec = 300,
        dpms_on = true, dpms_sec = 300, suspend_on = false, suspend_sec = 1800,
    },
    battery = {
        dim_on = true, lock_on = true, lock_sec = 120,
        dpms_on = true, dpms_sec = 120, suspend_on = true, suspend_sec = 900,
    },
}

-- How long before the screen goes off it dims: 5 s, or half the wait when that is shorter.
local DIM_LEAD = 5

-- Files before `v = 2` held each step's seconds counted from the step before, in a dragged order:
-- add them up once, in that order, so the old timings carry over.
local function from_chained(old)
    local stored = {}
    for key, value in pairs(old) do stored[key] = value end
    local order = type(stored.order) == "table" and stored.order or { "dim", "lock", "dpms", "suspend" }
    for name in pairs(DEFAULTS) do
        local held = type(stored[name]) == "table" and stored[name] or nil
        if held then
            local at, out = 0, { dim_on = held.dim_on }
            for _, key in ipairs(order) do
                local sec = type(held[key .. "_sec"]) == "number" and held[key .. "_sec"] or nil
                if sec and key ~= "dim" then
                    out[key .. "_on"] = held[key .. "_on"]
                    -- Whole minutes: a sum like 2m 30s reads as noise on the page.
                    out[key .. "_sec"] = math.max(60, math.floor((at + sec) / 60 + 0.5) * 60)
                end
                if sec and held[key .. "_on"] then at = at + sec end
            end
            stored[name] = out
        end
    end
    return stored
end

--- Every key filled: a hand-edited or older file may lack some.
function idle.read(stored)
    stored = type(stored) == "table" and stored or {}
    if stored.v ~= 2 then stored = from_chained(stored) end
    ---@type table<string, any>
    local out = {
        v = 2,
        enabled = stored.enabled == true,
        privacy_auto_inhibit = stored.privacy_auto_inhibit ~= false,
        sleep_holds_keep_awake = stored.sleep_holds_keep_awake ~= false,
    }
    for name, fallback in pairs(DEFAULTS) do
        local held = type(stored[name]) == "table" and stored[name] or {}
        local profile = {}
        for key, default in pairs(fallback) do
            local value = held[key]
            -- Not `and value or default`: a stored `false` must survive.
            if type(value) == type(default) then profile[key] = value else profile[key] = default end
        end
        out[name] = profile
    end
    return out
end

idle.settings = store.idle:map(idle.read)

function idle.write(patch)
    local current = idle.read(store.idle:get())
    for key, value in pairs(patch) do current[key] = value end
    store:set("idle", current)
end

--- Patch one profile's fields, keeping the rest.
function idle.write_profile(profile, patch)
    local held = idle.read(store.idle:get())[profile]
    for key, value in pairs(patch) do held[key] = value end
    idle.write({ [profile] = held })
end

--- "Never", "45s", "5m", "1m 30s", "2h".
function idle.format(sec)
    if sec == nil or sec <= 0 then return "Never" end
    if sec < 60 then return string.format("%ds", sec) end
    if sec % 3600 == 0 then return string.format("%dh", sec // 3600) end
    if sec % 60 == 0 then return string.format("%dm", sec // 60) end
    return string.format("%dm %ds", sec // 60, sec % 60)
end

function idle.profile_of(power)
    return (power ~= nil and power.on_battery == true) and "battery" or "ac"
end

--- No UPower means AC: a machine that cannot say it is on battery is plugged in.
idle.active_profile = mantle.power:map(idle.profile_of, "ac")

--- Runnable stages in time order: `at` is seconds from the last input, `delay` the gap from the
--- stage before, which is what the runner waits.
function idle.plan(settings, profile)
    local numbers = settings[profile]
    local list = {}
    for rank, key in ipairs(idle.ACTIONS) do
        local sec = numbers[key .. "_sec"]
        if numbers[key .. "_on"] and sec > 0 then
            list[#list + 1] = { key = key, at = sec, rank = rank }
        end
    end
    local off = util.find(list, function(entry) return entry.key == "dpms" end)
    if numbers.dim_on and off then
        -- Ranked between lock and screen off, so a lock at the same second still comes first.
        list[#list + 1] = { key = "dim", at = off.at - math.min(DIM_LEAD, off.at // 2), rank = 1.5 }
    end
    table.sort(list, function(x, y)
        if x.at ~= y.at then return x.at < y.at end
        return x.rank < y.rank
    end)
    local from = 0
    for _, entry in ipairs(list) do
        entry.delay = entry.at - from
        from = entry.at
    end
    return { list = list }
end

--- The first stage of `plan` not yet `done`; a stage without `done` ends the chain.
function idle.armed(plan)
    for _, entry in ipairs(plan.list) do
        local stage = idle.stage(entry.key)
        if not (stage and stage.done and stage.done() == true) then return entry end
    end
end

-- Keep-awake ------------------------------------------------------------------------------------

--- The page's own "keep awake now" hold.
idle.manual = state("lock.idle.manual", false)
-- Whether a logind hold is out in our name. Calls are counted, so a wrong count leaks one.
local holding = state("lock.idle.holding", false)

local PRIVACY = { { "camera_users", "camera" }, { "microphone_users", "microphone" }, { "screencast_users", "screen capture" } }

-- Reasons this config would hold the session awake for. Camera/mic/screen holds are automatic
-- actions, so they wait for "Automatic actions"; the manual hold is a direct request and does not.
local function own_reasons(privacy, settings, manual)
    local reasons = manual and { "you asked" } or {}
    if settings.enabled and settings.privacy_auto_inhibit then
        for _, source in ipairs(PRIVACY) do
            if #((privacy or {})[source[1]] or {}) > 0 then reasons[#reasons + 1] = source[2] end
        end
    end
    return reasons
end

--- Whether a foreign logind `sleep` hold should keep the session awake under `settings`.
function idle.sleep_held(settings, foreign)
    return settings.sleep_holds_keep_awake and foreign ~= nil and foreign.sleep_inhibited == true
end

-- Other apps' holders by name, once each, appended to `reasons`.
local function foreign_reasons(reasons, settings, foreign, applications)
    local seen = {}
    for _, name in ipairs(reasons) do seen[name] = true end
    local function add(list)
        for _, holder in ipairs(list or {}) do
            local who = apps.label(applications, holder.who)
            local name = who ~= "" and who or holder.why ~= "" and holder.why or "another app"
            if not seen[name] then
                seen[name] = true
                reasons[#reasons + 1] = name
            end
        end
    end
    add(foreign and foreign.inhibitors)
    if settings.sleep_holds_keep_awake then add(foreign and foreign.sleep_inhibitors) end
    return reasons
end

--- Everything named as holding the session awake, ours and other apps'.
idle.reasons = computed({ mantle.privacy, idle.settings, idle.manual, mantle.idle, mantle.applications }, function(privacy, settings, manual, foreign, applications)
    return foreign_reasons(own_reasons(privacy, settings, manual), settings, foreign, applications)
end, {})

--- Every hold but the manual one: automatic camera/mic/screen holds and other apps, by name.
idle.others = computed({ mantle.privacy, idle.settings, mantle.idle, mantle.applications }, function(privacy, settings, foreign, applications)
    return foreign_reasons(own_reasons(privacy, settings, false), settings, foreign, applications)
end, {})

--- Make our logind hold match our reasons. The one writer, so the take/release count stays right.
function idle.sync_inhibit()
    local want = #own_reasons(mantle.privacy:get(), idle.read(store.idle:get()), idle.manual:get()) > 0
    if want == holding:get() then return end
    holding:set(want)
    if want then
        mantle.idle:inhibit("paper shell: keep awake")
    else
        mantle.idle:release_inhibit()
    end
end

function idle.set_manual(on)
    idle.manual:set(on)
    idle.sync_inhibit()
end

mantle.privacy:on_change(idle.sync_inhibit)
store.idle:on_change(idle.sync_inhibit)

return idle

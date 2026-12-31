-- The default output's and input's level, for every slider and wheel that sets it.
local util = require("lib.util")

local M = {}

-- PipeWire answers a notch late, so the next one counts from what the last one asked for.
local ANSWER_SECONDS = 0.5

--- A sink goes to 150% (boost), a source to 100%.
function M.ceiling(kind) return kind == "sinks" and 150 or 100 end

local function default(kind)
    return util.active((mantle.audio:get() or {})[kind])
end

--- Sets the default device of `kind`, in percent. A muted output is heard again; a muted microphone stays muted.
function M.set(kind, percent)
    local d = default(kind)
    if not d then return end
    mantle.audio:set_volume(d.id, math.max(0, math.min(M.ceiling(kind), math.floor(percent + 0.5))))
    -- After the level, so it is never heard at the old one.
    if d.muted and kind == "sinks" then mantle.audio:set_muted(d.id, false) end
end

--- An `on_wheel` for the default device of `kind`: 5% a notch.
function M.wheel(kind)
    local id, asked, at = nil, 0, -1
    return util.by_hand(util.notches(function(n)
        local d = default(kind)
        if not d then return end
        local now = mantle.clock:now()
        local from = d.id == id and now - at < ANSWER_SECONDS and asked or d.volume or 0
        id, asked, at = d.id, math.max(0, math.min(M.ceiling(kind), from + n * 5)), now
        M.set(kind, asked)
    end))
end

return M

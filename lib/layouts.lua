-- Keyboard layouts from `mantle.keyboard` alone, so they work on any compositor Mantle reads them from.
local L = {}

local kbd = mantle.keyboard

--- The configured layouts as `{ name, active }`, in order. A layout with no name reads "Layout N".
function L.list()
    local s, out = kbd:get(), {}
    if not s then return out end
    local named = s.layouts or {}
    for i = 0, s.layout_count - 1 do
        local active = s.active_layout_index == i
        local l = named[i + 1]
        local name = l and l.name ~= "" and l.name or active and s.active_layout ~= "" and s.active_layout
        out[i + 1] = { name = name or ("Layout " .. (i + 1)), active = active }
    end
    return out
end

return L

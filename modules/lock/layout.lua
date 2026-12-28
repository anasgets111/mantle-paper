-- Passwords are typed in the first layout: a lock or permission prompt switches to it, and the last
-- one to close brings the other back. Not for the login screen: reading `mantle.polkit` registers the agent.
-- Returns whether a prompt is up.
local before = state("lock.layout_before", 0)

local prompting = computed({
    mantle.polkit:map(function(p) return p.active end, false),
    mantle.lock:map(function(l) return l.active end, false),
}, function(asking, locked) return asking or locked end, false)

-- niri can keep a layout per window. Then the switch back can land on the closing prompt, so it is
-- checked again once focus is back.
local SETTLE_MS = 400
local settling = nil

prompting:on_change(function(up)
    if settling then settling:cancel() end
    settling = nil
    local keyboard = mantle.keyboard:get()
    local index = up and keyboard and keyboard.active_layout_index or 0
    local back = not up and before:get() or 0
    if index > 0 then
        mantle.keyboard:switch_layout(0)
    elseif back > 0 then
        mantle.keyboard:switch_layout(back)
        settling = timer(SETTLE_MS, function()
            settling = nil
            if mantle.keyboard:get().active_layout_index ~= back then mantle.keyboard:switch_layout(back) end
        end)
    end
    before:set(index)
end)

return prompting

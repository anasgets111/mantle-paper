-- A desktop entry's menu tab, from the freedesktop main categories in its `Categories=`; an entry
-- with none of them lands in "Other".
local M = {}

M.NAMES = { "Internet", "Development", "Graphics", "Media", "Office", "System", "Utilities", "Other" }

-- Checked in this order, not the entry's: Zed lists `Utility` before `Development`.
local RULES = {
    { "Development", { "Development" } },
    { "Internet", { "Network" } },
    { "Graphics", { "Graphics" } },
    { "Media", { "AudioVideo", "Audio", "Video" } },
    { "Office", { "Office" } },
    { "System", { "System", "Settings" } },
    { "Utilities", { "Utility" } },
}

--- @param app AppSummary
--- @return string
function M.of(app)
    local has = {}
    for _, c in ipairs(app.categories) do has[c] = true end
    for _, rule in ipairs(RULES) do
        for _, c in ipairs(rule[2]) do
            if has[c] then return rule[1] end
        end
    end
    return "Other"
end

return M

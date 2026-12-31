-- The popup stack: up to four sticky notes at the bottom-right, above the taskbar, newest at the
-- bottom where the eye already is. One surface for the stack, sized to the screen's height so a new
-- note never resizes the buffer; its empty part takes no input.
local theme = require("theme")
local util = require("lib.util")
local feed = require("modules.notifications.feed")
local st = require("modules.notifications.state")
local card = require("modules.notifications.card")
local tips = require("modules.notifications.tips")
local quick = require("modules.quick")

local MAX_NOTES = 4
-- The engine never expires a critical note. After this long it retires to the date menu's urgent
-- section instead of holding the corner.
local CRITICAL_POPUP_SECONDS = 60
local EXIT_MS = 260

local HOVER = hover("notifications.stack")

-- The quick-settings sheet opens in this corner; the stack steps aside and waits while it is up.
local quick_open = quick.is_open

-- Expiry waits while the stack is read, answered or hidden behind quick settings.
computed({ HOVER, quick_open, st.reply_pending }, function(hovered, covered, pending) return hovered or covered or pending end)
    :on_change(function(hold) mantle.notifications:hold_expiry(hold and 300 or 0) end)

-- The notes shown when the pointer came in or a reply began, as { [id] = slot }: they keep their places, and what
-- arrives goes on top, away from the pointer. Empty while nothing is held.
local held = state("notifications.held", {})
-- Taken only on a push: a reload starts with none.
held:set({})

-- The newest unseen notes, oldest first so the newest lands at the bottom.
local notes = computed({ mantle.notifications, st.seen, st.center_open, st.locked, st.sharing, quick_open, st.muted, held },
    function(inbox, seen, center_open, locked, sharing, covered, muted, places)
        -- The date menu shows them all; over the lock screen they would be readable without a password.
        if center_open or locked or covered then return {} end
        local dnd = inbox.dnd or sharing
        local silenced = {}
        for _, app in ipairs(muted or {}) do silenced[app] = true end
        local shown = {}
        for _, n in ipairs(inbox.feed) do
            local quiet = dnd and n.urgency ~= "critical" or silenced[feed.app_key(n)]
            if not n.expired and not quiet and not seen[feed.key(n)] then shown[#shown + 1] = n end
        end
        return feed.stack(shown, places, MAX_NOTES)
    end, {})

computed({ HOVER, st.reply_pending }, function(hovered, pending) return hovered or pending end)
    :on_change(function(hold)
        local places = {}
        for _, item in ipairs(hold and notes:get() or {}) do places[tostring(item.n.id)] = item.slot end
        held:set(places)
    end)

-- A note's field takes its text along when the note leaves; a kept draft would hold the keyboard.
notes:on_change(function(shown)
    local key = st.draft:get().key
    if key ~= "" and not util.find(shown, function(item) return feed.key(item.n) == key end) then
        st.draft:set({ key = "", text = "" })
    end
end)

-- Seconds each critical note has been on screen, not since it arrived: it may have come while locked.
local on_screen = {}
-- Once a second. A hovered stack is being read, so it waits as the expiry hold does.
mantle.clock:on_change(function()
    if HOVER:get() then return end
    local counted = {}
    for _, item in ipairs(notes:get()) do
        if item.n.urgency == "critical" then
            local key = feed.key(item.n)
            counted[key] = (on_screen[key] or 0) + 1
            if counted[key] >= CRITICAL_POPUP_SECONDS then st.hide(item.n) end
        end
    end
    on_screen = counted
end)

return panel {
    id = tips.POPUPS_ID,
    -- Not `mantle-*`: Hyprland frosts that namespace's popups, and paper is opaque.
    namespace = "paper-notifications",
    output = "active",
    layer = "overlay",
    anchor = { top = true, bottom = true, right = true },
    -- No right margin: a note swiped right slides off the screen edge, not into a cut 10 px short of it.
    margin = { top = theme.spacing.md, bottom = theme.spacing.xs },
    width = card.WIDTH + theme.notifications.toast_shadow_w,
    height = "fill",
    visible = util.linger(notes:map(function(shown) return #shown > 0 end), EXIT_MS),
    -- Bound, not constant: an `on_demand` surface can take the keyboard at map, which would steal it
    -- on every notification. Hover arms it for the reply field; a typed draft holds it after.
    keyboard_interactivity = computed({ HOVER, st.reply_pending }, function(hovered, pending)
        return (hovered or pending) and "on_demand" or "none"
    end),
    child = column {
        width = "fill",
        height = "fill",
        -- Too many to fit: the oldest runs off the top, never the newest off the bottom.
        align_v = "end",
        children = {
            column {
                width = "fill",
                padding = { left = theme.spacing.page, right = theme.spacing.section, top = theme.spacing.xxl, bottom = theme.spacing.section },
                hover = HOVER,
                children = {
                    list {
                        width = "fill",
                        spacing = theme.spacing.inset,
                        items = notes,
                        limit = 2 * MAX_NOTES,
                        key = function(item) return feed.key(item.n) end,
                        each = function(item) return card.build(item.n, item.slot) end,
                    },
                },
            },
        },
    },
}

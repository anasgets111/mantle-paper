-- Lock screen, polkit dialog and idle. Returns { surfaces }.
--
-- `mantle toggle lock.preview` shows the lock cover in an overlay without locking (its password
-- line is a picture, not a secure field); `mantle set lock.preview_state '{...}'` feeds it a fake
-- `mantle.lock` payload to see errors and messages.
local theme = require("theme")
local k = require("lib.paper")
local util = require("lib.util")
local cover = require("modules.lock.cover")
local polkit = require("modules.lock.polkit")
require("modules.lock.layout")
local dim = require("modules.lock.idle_run")
local idle_page = require("modules.lock.idle_page")
local identity = require("lib.identity")
local media = require("modules.lock.media")
local wallpaper = require("lib.wallpaper")

-- Keep the lock up while the cover fades out after a correct password.
mantle.lock:set_unlock_animation(260)

-- "Locking…" while the compositor has not confirmed, "Opening…" once PAM said yes.
local function lock_status(s)
    if s == nil or not s.active then return "locking\u{2026}" end
    return s.unlocking and "opening\u{2026}" or nil
end

local function wrong_tries(source)
    local tries = k.body(source:map(function(s)
        return (s.attempts or 0) > 0 and string.format("%d wrong %s", s.attempts, s.attempts == 1 and "try" or "tries") or ""
    end, ""), theme.font.md, { foreground = theme.DEEP_RED, align_v = "center" })
    -- Hidden when empty, so its share of the spacing does not pull the row off centre.
    tries.visible = source:map(function(s) return (s.attempts or 0) > 0 end, false)
    return tries
end

-- `preview` draws the same cover with a picture of the field, so it can be looked at without locking.
local function lock_cover(output, source, preview, player)
    return cover {
        up = preview or source:map(function(s) return s.active and not s.unlocking end, false),
        name = identity.full_name,
        account = identity.account,
        password = {
            id = "lock.password." .. output,
            capability = "lock",
            source = source,
            preview = preview,
            idle = "press Enter to unlock",
            status = not preview and lock_status or nil,
        },
        scrap = media.card(player),
        status = wrong_tries(source),
        picture = wallpaper.path_of(output),
        fit = wallpaper.fit_of(output),
    }
end

-- Declared, not open: nothing maps until `mantle.lock:lock()`, then one surface per output.
local lock_screen = lock {
    id = "paper-lock",
    child = function(output)
        return rect { width = "fill", height = "fill", children = { lock_cover(output, mantle.lock), dim.shade() } }
    end,
}

local preview = state("lock.preview", false)
local preview_state = state("lock.preview_state", {
    active = true, authenticating = false, unlocking = false, attempts = 0, error = "", messages = {},
})

-- `mantle set lock.preview_player '{...}'` shows a fake `PlayerState` on the preview; `{}` shows the real one.
local preview_player = state("lock.preview_player", {})
local shown_player = computed({ preview_player, media.player }, function(fake, real)
    return fake.id and fake or real
end)

local preview_panel = panel {
    id = "paper-lock-preview",
    namespace = "paper-lock-preview",
    output = "active",
    layer = "overlay",
    anchor = { top = true, bottom = true, left = true, right = true },
    exclusive_zone = "ignore",
    width = "fill",
    height = "fill",
    visible = preview,
    on_escape = function() preview:set(false) end,
    -- `on_escape` needs the keyboard; the preview takes it while shown.
    keyboard_interactivity = util.choose(preview, "exclusive", "none"),
    child = util.lift(preview, function(on)
        return on and lock_cover("preview", preview_state, true, shown_player) or rect {}
    end),
}

return { surfaces = { lock_screen, polkit, preview_panel, dim.panel, idle_page.surface } }

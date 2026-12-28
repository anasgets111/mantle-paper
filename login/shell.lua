-- The login screen for greetd: the lock screen's notebook, with who logs in and which desktop starts.
-- `setup.sh` installs a root-owned copy; nothing here runs in the desktop shell. It runs as an account
-- with no home of yours, so it may not require `lib.store`, `lib.wallpaper` or `lib.identity`.
fonts { "Kalam", "Noto Sans", "Noto Naskh Arabic UI", "Noto Color Emoji" }

local theme = require("theme")
local k = require("lib.paper")
local util = require("lib.util")
local icons = require("components.icons")
local controls = require("components.controls")
local cover = require("modules.lock.cover")
local synced = require("synced")

local LABEL_TRIM = theme.lock.password_inset - theme.spacing.binding - theme.spacing.page
local greeter = mantle.greeter
-- The one directory the greeter's account can write to.
local saved = persistent_table { path = "~/state/login-screen.json", defaults = { user = "", session = "" } }

-- Who logs in -----------------------------------------------------------------------------------

local people = state("login.people", {}) -- `{ user, name }` each
local shown = state("login.shown", "")
local host = state("login.host", "")

-- Starts nothing by itself: PAM starts at the first submit, so switching never counts as a failure.
local function choose(user)
    shown:set(user)
    greeter:login(user)
end

process.capture("getent", { "passwd" }, function(out)
    local found = {}
    for line in (out or ""):gmatch("[^\n]+") do
        local user, uid, gecos = line:match("^([^:]*):[^:]*:(%d+):[^:]*:([^,:]*)")
        uid = tonumber(uid)
        if uid and uid >= 1000 and uid < 60000 then
            found[#found + 1] = { user = user, name = gecos ~= "" and gecos or user }
        end
    end
    people:set(found)
    local last = util.find(found, function(p) return p.user == saved.user:get() end) or found[1]
    if last and shown:get() == "" then choose(last.user) end
end)
process.capture("uname", { "-n" }, function(out) host:set(util.trim(out)) end)

local function next_person()
    local all = people:get()
    local at = util.index_of(util.map(all, function(p) return p.user end), shown:get()) or 0
    choose((all[at + 1] or all[1]).user)
end

local name = computed({ people, shown }, function(all, user)
    local person = util.find(all, function(p) return p.user == user end)
    return person and person.name or user
end, "")

local function next_button(output)
    local disc = controls.disc_button {
        id = "login.next." .. output,
        icon = "user",
        size = theme.control.md,
        seed = 23,
        tooltip = "Next person",
        on_click = next_person,
    }
    disc.visible = people:map(function(all) return #all > 1 end)
    -- In line with the submit disc below.
    disc.margin = { right = LABEL_TRIM }
    -- Pointer-only, as is the desktop's name: a press on a named control would stop typing reaching the
    -- password and make Enter press it again (`modules/lock/media.lua`).
    disc.accessible_name = ""
    return disc
end

-- Which desktop starts --------------------------------------------------------------------------

-- The remembered session while it is still installed, else the first.
local function chosen(sessions)
    return util.find(sessions, function(s) return s.id == saved.session:get() end) or sessions[1]
end

greeter:on_change(function(login)
    local session = chosen(login.sessions)
    if login.authenticated and not login.starting and login.error == "" and session then
        saved:set("user", login.user)
        saved:set("session", session.id)
        greeter:start_session(session.id)
    end
end)

local current = computed({ greeter, saved.session }, function(login)
    return login and chosen(login.sessions) or { id = "", name = "No desktop" }
end, { id = "", name = "" })
local choosing = state("login.choosing", false)

local function desktop_button(output)
    local many = greeter:map(function(login) return #login.sessions > 1 end, false)
    local hovered = hover("login.desktop." .. output)
    return row {
        spacing = theme.spacing.xs,
        hover = hovered,
        translate = computed({ many, hovered }, function(m, h) return { y = m and h and -2 or 0 } end),
        animate = { translate = { duration = 140, easing = "out_cubic" } },
        cursor = util.choose(many, "pointer", "default"),
        on_click = function() choosing:set(many:get() and not choosing:get()) end,
        children = {
            icons.doodle("display", theme.icon.md, theme.DEEP_BLUE),
            k.body(current:map(function(s) return s.name end), theme.font.md, { foreground = theme.DEEP_BLUE, align_v = "center" }),
            rect { visible = many, align_v = "center", children = { icons.doodle("chevron-up", theme.icon.sm, theme.DEEP_BLUE) } },
        },
    }
end

-- A sticky note over the cover's foot. It fills the screen, so a click anywhere else closes it.
local function desktop_note(output)
    return rect {
        width = "fill",
        height = "fill",
        visible = choosing,
        on_click = function() choosing:set(false) end,
        cursor = "default",
        children = { rect {
            height = theme.lock.cover_h - 4 * theme.lock.content_top,
            align_h = "center",
            align_v = "center",
            children = { rect {
                align_v = "end",
                on_click = function() end, -- a press on the note itself does not reach the closer
                cursor = "default",
                children = { controls.sticky {
                    width = theme.lock.password_w,
                    seed = 47,
                    rotate = 1,
                    child = column {
                        width = "fill",
                        spacing = theme.spacing.md,
                        padding = theme.spacing.page,
                        children = {
                            k.hand("Start with", theme.font.title, { font_weight = theme.BOLD }),
                            rect { children = greeter:map(function(login)
                                return { controls.radio_group {
                                    id = "login.desktop." .. output,
                                    vertical = true,
                                    options = util.map(login.sessions, function(s) return { s.id, s.name } end),
                                    value = current:map(function(s) return s.id end),
                                    on_select = function(id)
                                        saved:set("session", id)
                                        choosing:set(false)
                                    end,
                                } }
                            end, {}) },
                        },
                    },
                } },
            } },
        } },
    }
end

local function login_status(login)
    if login == nil then return nil end
    if login.starting then return "starting\u{2026}" end
    return #login.sessions == 0 and "no desktop is installed" or nil
end

-- Nobody at the login screen: the screen goes off, as it does on the desktop. Any input lights it.
mantle.idle:register_threshold(300, function() mantle.outputs:power_all(false) end,
    function() mantle.outputs:power_all(true) end)

return {
    panel {
        id = "login",
        layer = "top",
        anchor = { top = true, bottom = true, left = true, right = true },
        exclusive_zone = "ignore",
        keyboard_interactivity = "exclusive",
        background = theme.LOCK_BACKDROP,
        child = function(output)
            return rect {
                width = "fill",
                height = "fill",
                children = {
                    cover {
                        up = greeter:map(function(login) return not login.starting end, true),
                        name = name,
                        account = computed({ shown, host }, function(user, on) return user .. "@" .. on end, ""),
                        name_button = next_button(output),
                        password = {
                            id = "login.password." .. output,
                            capability = "greeter",
                            source = greeter,
                            idle = "press Enter to log in",
                            status = login_status,
                            submit_label = "Log in",
                        },
                        status = desktop_button(output),
                        picture = synced.picture,
                        fit = synced.fit,
                    },
                    desktop_note(output),
                },
            }
        end,
    },
}

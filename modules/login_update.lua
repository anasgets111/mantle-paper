-- A note when this computer's login screen has a lower number than `login/version.lua`, which the daily update
-- brings. It never takes the keyboard; the password note follows its button. "Not now" lasts until the next login.
local theme = require("theme")
local k = require("lib.paper")
local controls = require("components.controls")
local floating = require("modules.displays.pending").floating
local wanted = require("login.version")

local W = theme.prompt.width
-- The installed number: 0 for a Paper login screen from before the numbers, nothing without one or with it switched off.
local INSTALLED = [[
[ "$(readlink -f /etc/systemd/system/display-manager.service)" = /usr/lib/systemd/system/greetd.service ] || exit
case $(cat /etc/greetd/config.toml) in
    *paper-login/current/start*) cat /usr/local/lib/paper-login/current/mantle/version.lua ;;
    */etc/greetd/start*) [ ! -e /etc/greetd/mantle/lib/paper.lua ] || echo return 0 ;;
esac
]]

-- -1 until read, and on a computer that should not be asked.
local have = state("login_update.have", -1)
-- What was put off for this login: a phase and its number.
local later = state("login_update.later", "")
local tried = state("login_update.tried", -1)
-- Not `process.run`: a daily update meanwhile reloads the shell, which would kill it.
local runner = session_process { name = "paper-login-update" }

local function read()
    have:set(-1) -- so a run's end shows nothing until the new number is in
    process.capture("sh", { "-c", INSTALLED }, function(out)
        have:set(tonumber((out or ""):match("return (%d+)")) or -1)
    end)
end

local function start()
    tried:set(wanted)
    runner:start("pkexec", { mantle.config_dir .. "/login/setup.sh", "install" })
end

runner.running:on_change(function(now) if now == false then read() end end)
read()

local phase = computed({ have, tried, later, runner.running, runner.exit_code }, function(has, last, put_off, running, code)
    if running then return "running" end
    if has < 0 then return "" end
    local name = "ask"
    if has >= wanted then
        name = last == wanted and "done" or ""
    elseif last == wanted and code and code ~= 126 then -- 126: the password note was cancelled
        name = "failed"
    end
    return put_off == name .. wanted and "" or name
end, "")

local COPY = {
    ask = { "A new login screen", "Paper has a new screen for logging in. It needs your password once and starts at the next restart.", "Update it", start },
    running = { "Updating the login screen", "Once your password is in, it goes on by itself. You can keep working." },
    failed = { "The login screen did not change", "The one you have still works. Install any updates, then try again.", "Try again", start },
    done = { "The new login screen is ready", "It starts the next time you restart the computer.", "OK" },
}

local function note(name)
    local copy = COPY[name]
    if not copy then return {} end
    local children = {
        k.hand(copy[1], theme.font.title, { font_weight = theme.BOLD }),
        k.body(copy[2], theme.font.md, { width = "fill", wrap = "word", max_lines = 4 }),
    }
    if copy[3] then
        local bw = (W - theme.prompt.pad - theme.spacing.lg - theme.spacing.roomy) / 2
        local function close() later:set(name .. wanted) end
        children[3] = row {
            spacing = theme.spacing.roomy,
            children = {
                controls.button { id = "login_update.go", label = copy[3], kind = "primary", width = bw, on_click = copy[4] or close },
                copy[4] and controls.button { id = "login_update.later", label = "Not now", width = bw, on_click = close } or nil,
            },
        }
    end
    return { controls.sticky {
        width = W,
        seed = 37,
        rotate = -1,
        child = column {
            width = "fill",
            spacing = theme.spacing.snug,
            padding = { left = theme.prompt.pad, right = theme.spacing.lg, top = theme.spacing.tab, bottom = theme.spacing.lg },
            children = children,
        },
    } }
end

return panel {
    id = "paper-login-update",
    namespace = "paper-login-update",
    output = "active",
    layer = "overlay",
    anchor = { top = true },
    margin = { top = theme.spacing.xl },
    -- The screens' note stands in the same place and can't wait.
    visible = computed({ phase, floating }, function(name, screens) return name ~= "" and not screens end, false),
    child = rect { padding = theme.spacing.wide, children = phase:map(note) }, -- room for the shadow
}

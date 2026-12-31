-- Suspend, restart and shut down through logind, with what stood in the way put into words.
local apps = require("lib.apps")

local M = {}

local LABELS = { suspend = "Suspend", reboot = "Restart", poweroff = "Shut down" }

-- pacman dies at once on a shutdown, leaving the system half replaced. Only while it holds its lock:
-- a download or build that hangs must not keep the computer on.
local ASK = [[if [ "$2" = yes ] && [ -e /var/lib/pacman/db.lck ]; then echo updating; exit 1; fi
exec env LC_ALL=C systemctl --check-inhibitors=yes "$1" 2>&1]]

-- `notify-send` waits for the button. Detached, so a reload can't take the button's use away.
local OFFER = [[[ "$(notify-send -a Power -u critical -A "anyway=$2" "$3" "$4")" = anyway ] &&
exec systemctl --check-inhibitors=no "$1"]]

--- Why `systemctl` refused `verb`, from what it `said`: { title, detail, anyway? }, where `anyway` means it can
--- still be forced.
function M.problem(verb, said, applications)
    if said:find("^updating") then
        return { title = "An update is installing", detail = "Try again when it is done." }
    end
    local names = {}
    for who in said:gmatch('inhibited by "(.-)" %(PID') do names[#names + 1] = apps.label(applications, who) end
    local user = said:match("User (.-) is logged in")
    if names[1] or user then
        local what = verb == "suspend" and "keeping the computer awake" or "asking the computer to stay on"
        return {
            title = not names[1] and user .. " is logged in too"
                or #names > 1 and string.format("%s and %d more are %s", names[1], #names - 1, what)
                or names[1] .. " is " .. what,
            detail = "Finish there first, or go ahead anyway.",
            anyway = true,
        }
    end
    return {
        title = "Couldn't " .. LABELS[verb]:lower(),
        detail = said:match("failed: ([^\n]+)") or said:match("([^\n]+)") or "The system did not say why.",
    }
end

--- Runs `verb` ("suspend", "reboot" or "poweroff"); `done` gets the problem when it was refused, else nil.
function M.run(verb, done)
    local u = mantle.updates:get()
    local writing = verb ~= "suspend" and u and u.installing and u.install_current_step > 0
    process.capture("sh", { "-c", ASK, "sh", verb, writing and "yes" or "no" }, function(said, code)
        -- A reload cut it short.
        if not code then return end
        done(code ~= 0 and M.problem(verb, said or "", mantle.applications:get()) or nil)
    end)
end

--- `run` for a button: a refusal is a notification, with a way past it where there is one.
function M.ask(verb)
    M.run(verb, function(problem)
        if not problem then return end
        if problem.anyway then
            process.detach("sh", { "-c", OFFER, "sh", verb, LABELS[verb] .. " anyway", problem.title, problem.detail })
        else
            process.detach("notify-send", { "-a", "Power", "-u", "critical", problem.title, problem.detail })
        end
    end)
end

return M

-- Session commands the two compositors spell differently. `systemctl reboot`/`poweroff`/`suspend`
-- are not here: logind answers to both, so they need no branch.
--
-- Hyprland 0.56 parses its command socket as Lua, so a dispatcher is `hl.dsp.<name>(...)` and the
-- pre-0.56 `dispatch exit` dies in that parser.
local COMMANDS = {
    niri = {
        logout = { cmd = "niri", args = { "msg", "action", "quit", "--skip-confirmation" } },
    },
    hyprland = {
        logout = { cmd = "hyprctl", args = { "dispatch", "hl.dsp.exit()" } },
    },
}

local compositor = {}

--- Detach `verb` for the running compositor.
---
--- `false` means nothing ran: no implementor, or `workspaces` has not answered yet. A caller
--- must not record the verb as done on `false`.
--- @param verb "logout"
--- @return boolean ran
function compositor.detach(verb)
    local workspaces = mantle.workspaces:get()
    local name = workspaces and workspaces.compositor
    local command = name and COMMANDS[name] and COMMANDS[name][verb]
    if command == nil then
        log.warn(("no `%s` command for compositor %s; nothing ran"):format(verb, tostring(name)))
        return false
    end
    process.detach(command.cmd, command.args)
    return true
end

return compositor

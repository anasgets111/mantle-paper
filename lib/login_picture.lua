-- Keeps the login screen (`login/`) on the first screen's wallpaper. It gets data, never code. Root
-- creates the folder where that login screen is set up; without it nothing is copied.
local wallpaper = require("lib.wallpaper")

local STORE = require("lib.paths").state("state.json")
local FOLDER = "/var/lib/paper-login"
-- The picture lands before the file that names it, and each through a rename, so a login never reads half.
local COPY = [[
[ -O "$1" ] || exit 0
new="$1/.new.$$"; trap 'rm -f -- "$new"' EXIT
cmp -s -- "$2" "$1/$3" || { cp -- "$2" "$new" && chmod 644 -- "$new" && mv -- "$new" "$1/$3"; } || exit 1
printf %s "$4" > "$new" && chmod 644 -- "$new" && mv -- "$new" "$1/picture.json" || exit 1
find "$1" -maxdepth 1 -name 'picture.*' ! -name "$3" ! -name picture.json -delete
]]

local first = mantle.screens:map(function(screens) return screens and screens[1] and screens[1].name or "" end, "")
local shown = wallpaper.shown(first)

local last
local function sync()
    local now = shown:get()
    -- Before the stored choice loads, `shown` is the paper default.
    local files = mantle.storage:get()
    if not (files and files.contents[STORE]) or now == last then return end
    last = now
    local path, fit = now:match("^(.*)\n(.-)$")
    local name = "picture." .. (path:match("%.(%w+)$") or "png"):lower()
    process.run("sh", { "-c", COPY, "sh", FOLDER, path, name, json.encode({ picture = name, fit = fit }) },
        function(line) log.warn("login picture:", line) end, function() end)
end

shown:on_change(sync)
mantle.storage:on_change(sync)
sync()

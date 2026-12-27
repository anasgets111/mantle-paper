-- The desktop picture `lib/login_picture.lua` last copied to `/var/lib/paper-login`, handed over in the
-- environment by `system/start`. Someone else's data: anything missing or malformed falls back to
-- the picture root installed.
local ok, found = pcall(json.decode, os.getenv("PAPER_LOGIN") or "")
found = ok and type(found) == "table" and found or {}

local function text(value, pattern)
    return type(value) == "string" and value:match(pattern) or nil
end

local file = text(found.picture, "^picture%.%w+$")
return {
    picture = file and "/var/lib/paper-login/" .. file or mantle.config_dir .. "/img/wallpaper.jpg",
    fit = text(found.fit, "^contain$") or text(found.fit, "^stretch$") or "cover",
}

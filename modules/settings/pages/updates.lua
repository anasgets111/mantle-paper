-- Updates page: the updates module draws its own rows (`modules/updates/page.lua`).
return {
    key = "updates",
    title = "Updates",
    build = require("modules.updates").page,
}

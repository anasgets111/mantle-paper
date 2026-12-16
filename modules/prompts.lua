-- Every secret the shell is asked for, on one sticky note wherever you are: a Wi-Fi key, a VPN
-- secret or a Bluetooth pairing question. Answers go to the engine through `secure_submit`, so Lua
-- never sees them; a click off the note or Escape refuses.
local theme = require("theme")
local k = require("lib.paper")
local controls = require("components.controls")
local catcher = require("components.catcher")

local net, bt = mantle.network, mantle.bluetooth
local W, PAD = theme.prompt.width, theme.prompt.pad
local INNER = W - 2 * PAD

local PAIRING = {
    confirm = "Does %s show %s?",
    authorize = "%s wants to pair",
    service = "%s wants to connect",
    display = "Type %s on %s, then Enter",
    pin_entry = "PIN for %s",
    passkey_entry = "Passkey for %s",
}

-- The question showing, as a key: Bluetooth first (it times out), then a VPN, then a Wi-Fi key.
local asked = computed({ net, bt }, function(n, b)
    local r = b and b.pairing_request
    if r then return "bt#" .. r.id .. "#" .. r.kind end
    local s = n and n.vpn_secret
    if s then return "vpn#" .. s.id .. "#" .. table.concat(s.fields, ",") .. (s.retry and "#retry" or "") end
    if n and n.password_ssid then
        -- A rejected key asks again for the same network, so the error is part of the key.
        local e = n.connect_error
        return "wifi#" .. n.password_ssid .. "#" .. (e and e.ssid == n.password_ssid and e.message or "")
    end
    return ""
end, "")

local function refuse()
    local kind = asked:get():match("^(%a+)#")
    if kind == "bt" then
        local r = bt:get().pairing_request
        if r then bt:answer_pairing(r.mac, false) end
    elseif kind == "vpn" then
        net:cancel_vpn_secret()
    elseif kind == "wifi" then
        net:cancel_connect()
    end
end

local function title(text)
    return k.hand(text, theme.font.title, { font_weight = theme.BOLD, width = "fill", wrap = "word" })
end

local function field(id, placeholder, submit, autofocus)
    return controls.field {
        id = "prompt." .. id, width = INNER, size = theme.font.xl, placeholder = placeholder,
        autofocus = autofocus, secure_submit = submit, on_cancel = refuse,
    }
end

local function buttons(list)
    return row { align_h = "end", spacing = theme.spacing.roomy, padding = { top = theme.spacing.sm }, children = list }
end

local function cancel_button(label)
    return controls.button { id = "prompt.cancel", label = label or "Cancel", on_click = refuse }
end

local function wifi_note(n)
    local ssid = n.password_ssid
    local e = n.connect_error
    local list = { title("Key for " .. ssid) }
    if e and e.ssid == ssid then
        list[#list + 1] = k.body("That key didn't work: " .. e.message, theme.font.md, { foreground = theme.DEEP_RED, width = "fill", wrap = "word" })
    end
    list[#list + 1] = field("wifi", "Password, then Enter", { capability = "network", action = "connect" }, true)
    list[#list + 1] = buttons({ cancel_button() })
    return list
end

-- NetworkManager asks for one secret per field; each field answers through its own secure line.
local function vpn_note(s)
    local list = { title((s.retry and "Try again: " or "") .. s.vpn_id .. " needs a secret") }
    for i, name in ipairs(s.fields) do
        list[#list + 1] = k.body(name, theme.font.label, { foreground = theme.INK_SOFT })
        list[#list + 1] = field("vpn." .. name, "Then Enter",
            { capability = "network", action = "vpn_secret", name = s.id .. "/" .. name }, i == 1)
    end
    list[#list + 1] = buttons({ cancel_button() })
    return list
end

local function pairing_note(r)
    local who = r.name ~= "" and (r.name .. " (" .. r.mac .. ")") or r.mac
    local question = r.kind == "display" and string.format(PAIRING.display, r.code or "", who)
        or r.kind == "confirm" and string.format(PAIRING.confirm, who, r.code or "")
        or string.format(PAIRING[r.kind] or "%s", who)
    local list = { title(question) }
    if r.kind == "pin_entry" or r.kind == "passkey_entry" then
        list[#list + 1] = field("pin", r.kind == "pin_entry" and "PIN" or "Passkey",
            { capability = "bluetooth", action = "pair", name = r.id .. "/" .. r.mac }, true)
        list[#list + 1] = buttons({ cancel_button() })
    elseif r.kind == "display" then
        list[#list + 1] = buttons({ cancel_button() })
    else
        list[#list + 1] = buttons({
            controls.button { id = "prompt.refuse", label = "Refuse", kind = "danger", on_click = refuse },
            controls.button {
                id = "prompt.accept", label = r.kind == "confirm" and "It matches" or "Allow", kind = "primary",
                on_click = function() bt:answer_pairing(r.mac, true) end,
            },
        })
    end
    return list
end

local function note()
    return controls.sticky {
        width = W,
        seed = 71,
        rotate = -1,
        child = column {
            width = "fill",
            spacing = theme.spacing.snug,
            padding = { left = PAD, right = PAD, top = theme.spacing.tab, bottom = theme.spacing.tab },
            children = asked:map(function(key)
                local kind = key:match("^(%a+)#")
                if kind == "bt" then return pairing_note(bt:get().pairing_request) end
                if kind == "vpn" then return vpn_note(net:get().vpn_secret) end
                if kind == "wifi" then return wifi_note(net:get()) end
                return {}
            end),
        },
    }
end

return {
    surfaces = {
        catcher {
            id = "paper-prompts",
            visible = asked:map(function(key) return key ~= "" end),
            close = refuse,
            card = note,
        },
    },
}

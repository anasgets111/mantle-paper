-- Wi-Fi page: radio power, the joined network's details and saved settings, wired link, visible
-- networks (join, disconnect, forget), a hidden network, and VPN profiles. Keys and VPN secrets
-- are asked on modules/prompts.lua's note.
local theme = require("theme")
local c = require("components.controls")
local rows = require("modules.settings.rows")
local tips = require("modules.settings.tips")
local icons = require("modules.settings.icons")
local ui_state = require("lib.ui_state")
local util = require("lib.util")
local networks = require("modules.quick.networks")

local net = mantle.network

-- NetworkManager's activation steps, including the ones it starts itself (auto-connect, roaming).
local CONNECTING = { prepare = true, config = true, need_auth = true, ip_config = true, ip_check = true, secondaries = true }

local function wifi_device(n)
    return n and n.wifi_devices and n.wifi_devices[1]
end

local function status(n)
    if not n then return "" end
    if not n.wifi_present then return "" end
    if not n.wifi_enabled then return "Off" end
    local dev = wifi_device(n)
    if n.connecting_ssid then return "Joining " .. n.connecting_ssid .. "…" end
    if dev and CONNECTING[dev.state] then return "Connecting" .. (dev.ssid and (" to " .. dev.ssid) or "") .. "…" end
    if dev and dev.ssid then
        return "Connected to " .. dev.ssid .. (dev.wifi_ip and ("  ·  " .. dev.wifi_ip) or "")
    end
    return dev and dev.scanning and "Looking for networks…" or "Not connected"
end

local function radio_rows()
    return {
        rows.heading("Wireless", {
            tips.wrap(c.disc_button {
                id = "settings.wifi.scan", icon = "restart", size = theme.control.row, tooltip = "Scan for networks",
                on_click = function() net:scan() end,
            }, "paper.disc.settings.wifi.scan", "Scan for networks"),
        }),
        rows.line({
            rows.label("Wi-Fi"),
        }, {
            rows.caption(net:map(status, "")),
            -- NetworkManager reports Wi-Fi enabled with no adapter at all: no switch to flip then.
            util.with(c.toggle {
                id = "settings.wifi.power",
                value = net:map(function(n) return n.wifi_enabled end, false),
                on_toggle = function(on) net:set_wifi_enabled(on) end,
            }, "visible", net:map(function(n) return n.wifi_present end, false)),
        }),
    }
end

local profiles = mantle.network_profiles

-- The saved profile behind the joined network, or nil.
local function current_profile(n, p)
    local dev = wifi_device(n)
    if not (dev and dev.ssid and p) then return nil end
    for _, pr in ipairs(p.profiles) do
        if pr.kind == "wifi" and pr.active and pr.ssid == dev.ssid then return pr end
    end
    return nil
end

-- "1.1.1.1, 2606:4700::1111" into IPv4 and IPv6 lists; a colon marks IPv6.
local function split_dns(text)
    local v4, v6 = {}, {}
    for entry in text:gmatch("[^%s,;]+") do
        if entry:find(":", 1, true) then v6[#v6 + 1] = entry else v4[#v4 + 1] = entry end
    end
    return v4, v6
end

-- Custom DNS for `pr`: empty goes back to the servers DHCP hands out. The device takes the new
-- servers at once, without reconnecting.
local function set_dns(pr, text)
    local v4, v6 = split_dns(text)
    local custom = #v4 + #v6 > 0
    local edit = { ipv4 = { dns = v4, ignore_auto_dns = custom } }
    if pr.ipv6 then edit.ipv6 = { dns = v6, ignore_auto_dns = custom } end
    local ok, err = pcall(net.update_profile, net, pr.uuid, edit)
    if not ok then return tostring(err):gsub("^.-:%d+: ", "") end
    net:reapply_profile(pr.uuid)
    return ""
end

-- Address, DNS and the joined network's saved settings: joining on its own, metered, custom DNS.
local function details_rows()
    local current = computed({ net, profiles }, current_profile)
    local dns_error = state("settings.wifi.dns_error", "")
    local function from_device(fn)
        return net:map(function(n)
            local dev = wifi_device(n)
            return dev and dev.connected and fn(dev) or ""
        end, "")
    end
    -- The saved custom servers, "" while DHCP's are used.
    local custom = current:map(function(pr)
        local list = {}
        for _, ip in ipairs({ pr and pr.ipv4, pr and pr.ipv6 }) do
            if ip and ip.ignore_auto_dns then table.move(ip.dns, 1, #ip.dns, #list + 1, list) end
        end
        return table.concat(list, ", ")
    end)
    -- Rebuilt per network, not on every push.
    return column {
        width = "fill",
        children = current:map(function(pr) return pr and pr.uuid or "" end):map(function(uuid)
            local pr = current:get()
            if uuid == "" or not pr then return {} end
            local list = {
                rows.heading("This network"),
                rows.line({ rows.label("Address") }, { rows.caption(from_device(function(d) return d.wifi_ip or "getting one…" end)) }),
                rows.line({ rows.label("DNS servers") }, {
                    rows.caption(from_device(function(d) return #d.dns > 0 and table.concat(d.dns, ", ") or "none" end)),
                }),
                rows.line({ rows.label("Join automatically") }, {
                    c.toggle {
                        id = "settings.wifi.autoconnect",
                        value = current:map(function(p) return p ~= nil and p.autoconnect end),
                        on_toggle = function(on) net:update_profile(uuid, { autoconnect = on }) end,
                    },
                }),
                rows.line({ rows.label("Metered"), rows.caption("apps hold back large downloads") }, {
                    c.toggle {
                        id = "settings.wifi.metered",
                        value = current:map(function(p) return p ~= nil and p.metered == "yes" end),
                        on_toggle = function(on)
                            -- Off hands it back to NetworkManager, which guesses (a phone hotspot reads as metered).
                            net:update_profile(uuid, { metered = on and "yes" or "unknown" })
                            net:reapply_profile(uuid)
                        end,
                    },
                }),
                rows.line({
                    rows.label("Custom DNS", { width = theme.settings.wifi_hidden_label_w }),
                    c.field {
                        id = "settings.wifi.dns",
                        width = theme.settings.wifi_ssid_w,
                        size = theme.font.lg,
                        placeholder = custom:map(function(list) return list ~= "" and list or "Automatic" end),
                        on_submit = function(text) dns_error:set(set_dns(pr, text)) end,
                    },
                }, {
                    util.with(rows.action("wifi.dns.auto", "Automatic", function() dns_error:set(set_dns(pr, "")) end),
                        "visible", custom:map(function(list) return list ~= "" end)),
                }),
            }
            local problem = computed({ dns_error, profiles }, function(e, p)
                if e ~= "" then return e end
                local pe = p and p.error
                return pe and pe.uuid == uuid and ("Couldn't save: " .. pe.message) or ""
            end, "")
            list[#list + 1] = column {
                width = "fill",
                visible = problem:map(function(m) return m ~= "" end),
                children = { rows.line({ rows.caption(problem, { foreground = theme.DEEP_RED }) }) },
            }
            return list
        end),
    }
end

local function ethernet_rows()
    return column {
        width = "fill",
        visible = net:map(function(n) return n.ethernet_present end, false),
        children = {
            rows.line({
                rows.label("Wired"),
            }, {
                rows.caption(net:map(function(n)
                    if not n.ethernet_enabled then return "Off" end
                    local speed = n.ethernet_speed and ("  ·  " .. n.ethernet_speed .. " Mb/s") or ""
                    return (n.ethernet_ip or "No address") .. speed
                end, "")),
                c.toggle {
                    id = "settings.wifi.ethernet",
                    value = net:map(function(n) return n.ethernet_enabled end, false),
                    on_toggle = function(on) net:set_ethernet_enabled(on) end,
                },
            }),
        },
    }
end

-- The last failed join, until NetworkManager gets onto that network by itself.
local function failure(n)
    local e, dev = n.connect_error, wifi_device(n)
    return e and not (dev and dev.connected and dev.ssid == e.ssid) and e or nil
end

local function error_row()
    return column {
        width = "fill",
        visible = net:map(function(n) return failure(n) ~= nil end, false),
        children = {
            rows.line({
                icons.glyph("warning", theme.icon.md, theme.DEEP_RED),
                rows.label(net:map(function(n)
                    local e = failure(n)
                    return e and string.format("Couldn't join %s: %s", e.ssid, networks.join_error(e)) or ""
                end, ""), { foreground = theme.DEEP_RED }),
            }),
        },
    }
end

local function network_row(ap, busy)
    local right = {}
    if busy == ap.ssid then
        right[#right + 1] = rows.caption("joining…")
    elseif ap.active then
        right[#right + 1] = rows.action("wifi.off." .. ap.ssid, "Disconnect", function() net:disconnect_wifi() end)
    else
        right[#right + 1] = rows.action("wifi.join." .. ap.ssid, "Connect", function()
            net:connect(ap.ssid, false)
        end)
    end
    if ap.saved then
        right[#right + 1] = rows.action("wifi.forget." .. ap.ssid, "Forget", function() net:forget(ap.ssid) end)
    end
    local left = {
        rows.bars(net:map(function(n)
            local dev = wifi_device(n)
            for _, a in ipairs(dev and dev.available_networks or {}) do
                if a.ssid == ap.ssid then return a.strength end
            end
            return 0
        end, ap.strength), "wifi.bars." .. ap.ssid),
        rows.label(ap.ssid, { font_weight = ap.active and theme.BOLD or theme.REGULAR, tip = "wifi.ssid." .. ap.ssid }),
        -- Fixed slots keep the lock and band in columns down the list.
        ap.secure and icons.glyph("secure", theme.icon.sm, theme.INK_SOFT) or rect { width = theme.settings.wifi_lock_slot_w },
        rows.caption(ap.band, { width = theme.settings.wifi_strength_w, text_align = "end" }),
        ap.saved and c.chip("saved", theme.TAB_BLUE, #ap.ssid) or false,
    }
    return rows.line(left, right)
end

-- The first networks shown; the rest, and the hidden-network line, fold under "Other networks".
local SHOWN = 5

-- Rebuilt only when the list's shape changes; strength follows each row's own map. `rest` lists
-- the networks past the first SHOWN (the connected one always counts among those).
local function network_list(rest)
    local shape = net:map(function(n)
        local dev = wifi_device(n)
        if not n.wifi_present then return "absent" end
        if not (n.wifi_enabled and dev) then return "off" end
        return (n.connecting_ssid or "") .. "#" .. rows.key(dev.available_networks, { "ssid", "active", "saved", "secure", "band" })
    end, "")
    return column {
        width = "fill",
        children = shape:map(function(key)
            local n = net:get()
            local dev = wifi_device(n)
            if key == "absent" or key == "off" or key == "" or not (n and dev) then
                if rest then return {} end
                local note = key == "absent" and "No Wi-Fi adapter found." or key == "off" and "Wi-Fi is off."
                return { rows.note(note or "No networks in range.") }
            end
            local named, first, others = {}, {}, {}
            for _, ap in ipairs(dev.available_networks) do
                if ap.ssid ~= "" then named[#named + 1] = ap end
            end
            for _, ap in ipairs(named) do
                if ap.active then first[#first + 1] = ap end
            end
            for _, ap in ipairs(named) do
                if not ap.active then
                    local into = #first < SHOWN and first or others
                    into[#into + 1] = ap
                end
            end
            local list = {}
            for _, ap in ipairs(rest and others or first) do list[#list + 1] = network_row(ap, n.connecting_ssid) end
            if #list == 0 and not rest then list[1] = rows.note("No networks in range.") end
            return list
        end),
    }
end

local function hidden_row()
    return rows.line({
        rows.label("Hidden network", { width = theme.settings.wifi_hidden_label_w }),
        c.field {
            id = "settings.wifi.hidden",
            width = theme.settings.wifi_ssid_w,
            size = theme.font.lg,
            placeholder = "Network name, then Enter",
            on_submit = function(ssid)
                if ssid ~= "" then net:connect(ssid, true) end
            end,
        },
    })
end

local function vpn_rows()
    local shape = net:map(function(n) return rows.key(n.vpns, { "uuid", "id", "kind" }) end, "")
    return column {
        width = "fill",
        children = shape:map(function()
            local n = net:get()
            local list = {}
            for _, vpn in ipairs(n and n.vpns or {}) do
                list[#list + 1] = rows.line({
                    icons.glyph("vpn", theme.icon.md),
                    rows.label(vpn.id, { tip = "wifi.vpn." .. vpn.uuid }),
                    rows.caption(vpn.kind),
                }, {
                    rows.caption(net:map(function(now)
                        for _, v in ipairs(now.vpns or {}) do
                            if v.uuid == vpn.uuid then return v.activating and "connecting…" or "" end
                        end
                        return ""
                    end, "")),
                    c.toggle {
                        id = "settings.vpn." .. vpn.uuid,
                        value = net:map(function(now)
                            for _, v in ipairs(now.vpns or {}) do
                                if v.uuid == vpn.uuid then return v.active or v.activating end
                            end
                            return false
                        end, false),
                        on_toggle = function(on)
                            if on then net:connect_vpn(vpn.uuid) else net:disconnect_vpn(vpn.uuid) end
                        end,
                    },
                })
            end
            return list
        end),
    }
end

local function vpn_error_row()
    return column {
        width = "fill",
        visible = net:map(function(n) return n.vpn_error ~= nil end, false),
        children = {
            rows.line({
                icons.glyph("warning", theme.icon.md, theme.DEEP_RED),
                rows.label(net:map(function(n)
                    return n.vpn_error and ("VPN failed: " .. n.vpn_error.message) or ""
                end, ""), { foreground = theme.DEEP_RED }),
            }),
        },
    }
end

return {
    key = "wifi",
    title = "Wi-Fi",
    on_open = function() net:scan() end,
    build = function()
        local list = radio_rows()
        list[#list + 1] = details_rows()
        list[#list + 1] = ethernet_rows()
        list[#list + 1] = error_row()
        list[#list + 1] = rows.heading("Visible networks")
        list[#list + 1] = network_list(false)
        local more, more_open = rows.more("wifi", "Other networks", { network_list(true), hidden_row() }, "Fewer networks")
        list[#list + 1] = more
        ui_state.modal_showing("settings"):on_change(function(open)
            if open then more_open:set(false) end
        end)
        list[#list + 1] = column {
            width = "fill",
            visible = net:map(function(n) return #(n.vpns or {}) > 0 end, false),
            children = { rows.heading("VPN"), vpn_error_row(), vpn_rows() },
        }
        return list
    end,
}

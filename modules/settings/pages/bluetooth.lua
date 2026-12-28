-- Bluetooth page, under two tabs. Bluetooth: adapter power and visibility, connected and paired
-- devices, and a search for new ones; pairing questions are asked on modules/prompts.lua's note.
-- Phone: the KDE Connect phone link (`modules/settings/pages/phone.lua`), here because the notebook
-- has no room for a twelfth tab. A search this page starts stops when the notebook closes.
local theme = require("theme")
local c = require("components.controls")
local rows = require("modules.settings.rows")
local ui_state = require("lib.ui_state")
local icons = require("modules.settings.icons")
local phone_tab = require("modules.settings.pages.phone")
local phone = require("modules.phone.service")
local networks = require("modules.quick.networks")

local bt = mantle.bluetooth

local BUSY = { pairing = "pairing…", connecting = "connecting…", disconnecting = "disconnecting…" }

local searching = state("settings.bluetooth.searching", false)

-- The close hook is edge-triggered, and a reload can land between a search and the close: a search
-- this page started must not outlive the notebook.
if searching:get() and ui_state.active_modal:get() ~= "settings" then
    searching:set(false)
    bt:stop_discovery()
end

local function name_of(d)
    return d.name ~= "" and d.name or d.mac
end

local function device_row(d, actions, detail)
    local left = {
        icons.glyph(d.category or "generic", theme.icon.md),
        rows.label(name_of(d), { tip = "bluetooth.name." .. d.mac }),
        detail and rows.caption(detail) or false,
    }
    if d.busy then return rows.line(left, { rows.caption(BUSY[d.busy] or d.busy) }) end
    return rows.line(left, actions)
end

local function section(title, field, build)
    local shape = bt:map(function(b)
        if not b.enabled then return "" end
        return rows.key(b[field], { "mac", "name", "busy", "battery", "blocked" })
    end, "")
    return column {
        width = "fill",
        visible = shape:map(function(key) return key ~= "" end),
        children = shape:map(function(key)
            if key == "" then return {} end
            local list = { rows.heading(title) }
            local devices = table.move(bt:get()[field], 1, #bt:get()[field], 1, {})
            table.sort(devices, function(a, b) return name_of(a):lower() < name_of(b):lower() end)
            for _, d in ipairs(devices) do list[#list + 1] = build(d) end
            return list
        end),
    }
end

local function search_rows()
    local found = bt:map(function(b)
        if not b.enabled then return "" end
        return rows.key(b.discovered_devices, { "mac", "name", "busy", "blocked" })
    end, "")
    return column {
        width = "fill",
        visible = bt:map(function(b) return b.enabled end, false),
        children = {
            rows.heading("Other devices", {
                rect {
                    children = bt:map(function(b) return b.discovering end, false):map(function(on)
                        return {
                            rows.button("bt.search", on and "Stop" or "Search", "plain", function()
                                searching:set(not on)
                                if on then bt:stop_discovery() else bt:start_discovery() end
                            end),
                        }
                    end),
                },
            }),
            column {
                width = "fill",
                children = found:map(function()
                    local b = bt:get()
                    local list = {}
                    for _, d in ipairs(b and b.discovered_devices or {}) do
                        -- An address-only advert is noise in a list people read; BlueZ names those
                        -- after the address, dashed.
                        if d.name ~= "" and not d.name:match("^%x%x%-%x%x%-%x%x%-") then
                            list[#list + 1] = device_row(d, d.blocked and { rows.caption("blocked") } or {
                                rows.action("bt.pair." .. d.mac, "Pair", function() bt:pair(d.mac) end),
                            })
                        end
                    end
                    if #list == 0 then
                        list[1] = rows.note(b and b.discovering and "Looking…" or "Press Search to look for devices nearby.")
                    end
                    return list
                end),
            },
        },
    }
end

local function bluetooth_rows()
    return {
        rows.heading("Adapter"),
        column {
            width = "fill",
            visible = bt:map(function(b) return not b.available end, true),
            children = { rows.note("No Bluetooth adapter, or bluetoothd isn't running.") },
        },
        column {
            width = "fill",
            visible = bt:map(function(b) return b.available end, false),
            children = {
                rows.line({ rows.label("Bluetooth") }, {
                    c.toggle {
                        id = "settings.bluetooth.power",
                        value = bt:map(function(b) return b.enabled end, false),
                        on_toggle = networks.set_bluetooth,
                    },
                }),
                rows.line({
                    c.checkbox_row {
                        id = "settings.bluetooth.visible",
                        label = "Visible to other devices",
                        value = bt:map(function(b) return b.discoverable end, false),
                        on_toggle = function(on) bt:set_discoverable(on) end,
                    },
                }),
            },
        },
        section("Connected", "connected_devices", function(d)
            return device_row(d, {
                rows.action("bt.off." .. d.mac, "Disconnect", function() bt:disconnect(d.mac) end),
            }, d.battery and (d.battery .. "%") or nil)
        end),
        section("Paired", "paired_devices", function(d)
            -- A blocked device cannot connect; Forget is its way out, since nothing here unblocks.
            return device_row(d, {
                d.blocked and rows.caption("blocked")
                    or rows.action("bt.on." .. d.mac, "Connect", function() bt:connect(d.mac) end),
                rows.action("bt.forget." .. d.mac, "Forget", function() bt:forget(d.mac) end),
            })
        end),
        search_rows(),
    }
end

return {
    key = "bluetooth",
    title = "Bluetooth",
    on_close = function()
        if searching:get() then
            searching:set(false)
            bt:stop_discovery()
        end
    end,
    build = function()
        local strip, tab = rows.tabs("bluetooth", { "Bluetooth", "Phone" }, nil, phone.available)
        return { strip, rows.pane(tab, 1, bluetooth_rows()), rows.pane(tab, 2, { phone_tab() }) }
    end,
}

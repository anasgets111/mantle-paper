-- What the OSD shows, from capability pushes: volume, output device, mic mute, brightness, keyboard
-- backlight, caps/num lock, layout, Wi-Fi, Bluetooth and do not disturb; battery cards come from
-- `power.lua`. Ported from ~/.config/mantle/modules/osd/service.lua. A less important entry is
-- dropped while a more important one shows, so a held volume key cannot swallow caps lock.
local osd = {}

-- Every icon the OSD draws: doodle names, or a theme name where no doodle exists.
local G = {
    muted = "volume-muted",
    low = "volume-low",
    medium = "volume-medium",
    high = "volume-high",
    mic = "mic",
    mic_off = "mic-off",
    brightness = "brightness",
    keyboard = "keyboard",
    backlight = "keyboard-brightness-symbolic",
    wifi = "wifi",
    wifi_off = "wifi-off",
    bluetooth = "bluetooth",
    bluetooth_off = "bluetooth-off",
    bell = "bell",
    bell_off = "bell-off",
}

-- Lower is more important; toggles a key press asked for outrank levels. Unlisted kinds are last.
local PRIORITY = {
    mic = 1, locks = 2, layout = 2, wifi = 2, bluetooth = 2, dnd = 2, battery = 2, output = 2,
    volume = 3, brightness = 3, backlight = 3,
}

-- A sink's ceiling: `set_volume` clamps there, so 150 fills the bar.
local MAX_VOLUME = 150

osd.entry = state("osd.entry", { kind = "", icon = "", text = "" })
-- `state:set` compares tables by value, so a repeated card (volume held at its ceiling) would not
-- restart the timer: the count does. Starts false: an entry up at reload hides with no timer.
local seq = state("osd.seq", 0)
osd.visible = pulse(seq, 2000)

-- `entry` = { icon, text, level? (0..100), mark? (0..1, a tick on the bar), off? }: `level`
-- selects the bar layout, `off` dims the icon and the fill.
function osd.show(kind, entry)
    local current = osd.entry:get()
    if osd.visible:get() and current.kind ~= kind and (PRIORITY[kind] or 9) > (PRIORITY[current.kind] or 9) then
        return
    end
    entry.kind = kind
    osd.entry:set(entry)
    seq:set(seq:get() + 1)
end

local function active(devices)
    for _, device in ipairs(devices or {}) do
        if device.active then return device end
    end
end

local function volume_icon(sink)
    if sink.muted or (sink.volume or 0) <= 0 then return G.muted end
    if sink.volume < 34 then return G.low end
    if sink.volume < 67 then return G.medium end
    return G.high
end

local function toggle(kind, on, what, icon, icon_off)
    osd.show(kind, { icon = on and icon or (icon_off or icon), text = what .. (on and " on" or " off"), off = not on })
end

-- Every handler skips the first push (`previous == nil`): it reports learned state, not a change.

mantle.audio:on_change(function(audio, previous)
    if previous == nil then return end
    local sink, was = active(audio.sinks), active(previous.sinks)
    if sink and was and sink.id == was.id and sink.volume and was.volume then
        local percent, before = math.floor(sink.volume + 0.5), math.floor(was.volume + 0.5)
        if percent ~= before or sink.muted ~= was.muted then
            -- Muted keeps the level and dims it: the volume is still set, only silenced.
            osd.show("volume", {
                icon = volume_icon(sink),
                text = sink.muted and "Muted" or percent .. "%",
                level = math.min(100, percent / MAX_VOLUME * 100),
                -- Past 100% the sink is boosted: a pencil tick shows where 100% sits on the bar.
                mark = percent > 100 and 100 / MAX_VOLUME or nil,
                off = sink.muted,
            })
        end
    end
    -- A new default output (headphones plugged in, a headset connected) says where sound now goes.
    if sink and was and sink.id ~= was.id then
        osd.show("output", { icon = volume_icon(sink), text = sink.name })
    end
    -- No event exists for the mic-mute key, so the source's mute flag is diffed instead.
    local source, source_was = active(audio.sources), active(previous.sources)
    if source and source_was and source.id == source_was.id and source.muted ~= source_was.muted then
        osd.show("mic", {
            icon = source.muted and G.mic_off or G.mic,
            text = source.muted and "Mic muted" or "Mic on",
            off = source.muted,
        })
    end
end)

mantle.brightness:on_change(function(brightness, previous)
    if previous and brightness.percent ~= previous.percent then
        osd.show("brightness", {
            icon = G.brightness, text = brightness.percent .. "%", level = brightness.percent,
        })
    end
end)

mantle.keyboard:on_change(function(keyboard, previous)
    if previous == nil then return end
    if keyboard.active_layout ~= previous.active_layout and keyboard.active_layout ~= "" then
        osd.show("layout", { icon = G.keyboard, text = keyboard.active_layout })
    end
    if keyboard.caps_lock ~= previous.caps_lock then
        toggle("locks", keyboard.caps_lock, "Caps lock", G.keyboard)
    end
    if keyboard.num_lock ~= previous.num_lock then
        toggle("locks", keyboard.num_lock, "Num lock", G.keyboard)
    end
    if keyboard.backlight_percent and keyboard.backlight_percent ~= previous.backlight_percent then
        osd.show("backlight", {
            icon = G.backlight,
            text = keyboard.backlight_percent .. "%",
            level = keyboard.backlight_percent,
        })
    end
end)

mantle.network:on_change(function(network, previous)
    if previous and network.wifi_present and previous.wifi_present and network.wifi_enabled ~= previous.wifi_enabled then
        toggle("wifi", network.wifi_enabled, "Wi-Fi", G.wifi, G.wifi_off)
    end
end)

mantle.bluetooth:on_change(function(bluetooth, previous)
    if previous and bluetooth.available and previous.available and bluetooth.enabled ~= previous.enabled then
        toggle("bluetooth", bluetooth.enabled, "Bluetooth", G.bluetooth, G.bluetooth_off)
    end
end)

mantle.notifications:on_change(function(inbox, previous)
    if previous and inbox.dnd ~= previous.dnd then
        -- On means quiet: the crossed-out bell, not dimmed.
        osd.show("dnd", {
            icon = inbox.dnd and G.bell_off or G.bell,
            text = "Do not disturb" .. (inbox.dnd and " on" or " off"),
        })
    end
end)

return osd

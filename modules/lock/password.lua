-- A password written on a ruled line, for the lock and login covers and the polkit note. Ported from
-- ~/.config/mantle/components/password_prompt.lua: the keys go to `secure_submit` and never reach
-- Lua, and each one draws a joined-up pencil scribble through `mask_slots`; a failure shakes the
-- line and writes the error in red marker.
--
-- opts = { id, capability = "lock"|"polkit"|"greeter", source? (signal, default mantle[capability]),
--          preview? (no secure field: a picture of one), width?, idle?, status? fn(state) -> text?,
--          on_cancel?, submit_label? (the disc's name, "Unlock"), submit_disc? (false: the caller has its own labelled submit) }
local theme = require("theme")
local k = require("lib.paper")
local icons = require("components.icons")
local util = require("lib.util")
local controls = require("components.controls")
local G = require("modules.lock.glyphs")

-- Damped left-right wobble, one keyframe per 60 ms.
local SHAKE = {
    duration = 60,
    easing = "in_out_quad",
    keyframes = { { x = 0 }, { x = -theme.spacing.md }, { x = theme.lock.password_shake_right }, { x = -theme.lock.password_shake_left }, { x = theme.spacing.xs }, { x = -2 }, { x = 0 } },
}
local ERROR_TEXT = {
    ["authentication failed"] = "Wrong password, try again",
    ["too many attempts"] = "Too many tries, wait a little",
}

-- One letter of cursive scribble per slot: a loop of varying height and lean whose tails meet the
-- next slot's at the same height, so a typed password reads as one joined-up pencil word.
local SW, SH = theme.lock.scribble_w, theme.lock.scribble_h
local function scribble(index)
    local r = k.rng(index * 7919 + 104729)
    r()
    local base, join = SH - 1, SH - 5
    -- Mostly low "e" loops, now and then a tall "l".
    local top = r() < 0.3 and 2 + r() * 3 or SH * 0.4 + r() * SH * 0.15
    local lean, wide = (r() - 0.5) * SW * 0.3, 0.8 + r() * 0.3
    return k.stroke_path(SW, SH, {
        { op = "M", points = { 0, join } },
        { op = "C", points = { SW * 0.4, join, SW * wide + lean, top + 4, SW * 0.55 + lean, top } },
        { op = "C", points = { SW * (1.05 - wide) + lean, top + 2, SW * 0.2, base, SW * 0.55, base } },
        { op = "Q", points = { SW * 0.8, base, SW, join } },
    }, theme.INK, 1.5)
end

-- The caret: a short blue pencil tick, slanted like the writing, blinking.
local function caret()
    local tick = k.stroke_path(SW, SH, {
        { op = "M", points = { SW * 0.4, SH - 1 } },
        { op = "L", points = { SW * 0.6, 3 } },
    }, theme.BLUE, 2)
    tick.animate = { opacity = { duration = 1000, keyframes = { 1, 1, { value = 0.15, duration = 0 }, 0.15 }, loops = "infinite" } }
    return tick
end

-- Reading a field a capability does not have raises: only `mantle.lock` has `unlocking`, and
-- `mantle.greeter`, whose screen always shows, has no `active`.
local function unlocking(s, capability) return capability == "lock" and s.unlocking == true end
local function shown(s, capability) return capability == "greeter" or s.active end

-- Failures per source, counted where an attempt ends with an error. The count is the shake's
-- `run`: a new value replays the keyframes. It drops to 0 when the prompt closes, so a field built
-- for the next lock or polkit prompt does not shake on arrival. (A `pulse` built inside the
-- preview's `util.lift` callback was seen not to fire, so the edge is caught with `on_change`.)
local failures = {}
local function failure_count(source, key, capability)
    if failures[key] == nil then
        local count = state("lock.failures." .. key, 0)
        source:on_change(function(now, before)
            if not shown(now, capability) then
                count:set(0)
            elseif before and before.authenticating and not now.authenticating and (now.error or "") ~= "" then
                count:set(count:get() + 1)
            end
        end)
        failures[key] = count
    end
    return failures[key]
end

return function(opts)
    local source = opts.source or mantle[opts.capability]
    local W = opts.width or theme.lock.password_w
    local busy = source:map(function(s) return s ~= nil and (s.authenticating or unlocking(s, opts.capability)) end, false)
    local failed = source:map(function(s)
        return s ~= nil and shown(s, opts.capability) and not s.authenticating and not unlocking(s, opts.capability) and (s.error or "") ~= ""
    end, false)
    local fails = failure_count(source, (opts.preview and "preview." or "") .. opts.capability, opts.capability)

    -- PAM's own question when it is not the usual "Password:", e.g. a verification code. The scribbles
    -- leave no placeholder, so it goes on the line under the field.
    local function asked(s)
        local text = s and s.prompt and util.trim(s.prompt.text):gsub(":$", "") or ""
        return (text == "" or text:lower() == "password") and "" or text:lower()
    end

    local feedback = source:map(function(s)
        local status = opts.status and opts.status(s)
        if status then return status end
        local err = s and s.error or ""
        -- PAM's own lines, such as a lockout and its minutes: its verdict alone reads as a typing
        -- mistake. A retry sends them again.
        local said = {}
        for _, note in ipairs(s and s.messages or {}) do
            local text = util.trim(note.text)
            if text ~= "" and not util.index_of(said, text) then said[#said + 1] = text end
        end
        local question = asked(s)
        if #said > 0 then
            if err ~= "" and not ERROR_TEXT[err] then said[#said + 1] = err end
            if question ~= "" then said[#said + 1] = question end
            return table.concat(said, " ")
        end
        if s and s.authenticating then return "checking\u{2026}" end
        if err ~= "" then return ERROR_TEXT[err] or err end
        return question ~= "" and question or opts.idle or ""
    end, opts.idle or "")

    -- Room for the submit disc beside it, when there is one.
    local FW = opts.submit_disc == false and W or W - theme.lock.password_submit_inset
    local field = controls.field {
        id = opts.id,
        width = FW,
        size = theme.font.banner,
        accessible_name = source:map(function(s) return asked(s) ~= "" and asked(s) or "Password" end, "Password"),
        on_cancel = opts.on_cancel,
        secure_submit = not opts.preview and { capability = opts.capability, action = "authenticate" } or nil,
        mask_slots = not opts.preview and {
            max = math.floor(FW / SW),
            layout = row { height = "fill", align_v = "end", translate = { y = theme.spacing.xs } },
            fade = 120,
            empty = function() return rect { width = SW, height = SH } end,
            filled = scribble,
            cursor = caret,
        } or nil,
        masked = source:map(function(s) return not (s and s.prompt and s.prompt.echo) end, true),
    }
    if opts.preview then
        -- No secure field to type into: a picture of a few letters written.
        local word = {}
        for i = 1, 7 do word[i] = scribble(i) end
        table.insert(field.children, row { align_v = "end", padding = { bottom = theme.spacing.roomy }, children = word })
    end

    local submit = controls.disc_button {
        id = opts.id .. ".go",
        icon = G.submit,
        size = theme.control.md,
        seed = 77,
        tooltip = opts.submit_label or "Unlock",
    }
    submit.submits_secure = busy:map(function(b) return not b and not opts.preview end, not opts.preview)
    submit.opacity = util.choose(busy, 0.5, 1)
    submit.align_v = "center"
    -- Pointer-only, as in `media.lua`: a press would stop typing reaching the password after a wrong one.
    submit.accessible_name = ""
    -- A chevron's weight sits left of its box; nudge it to the disc's optical centre.
    submit.children[2].translate = { x = 1.5 }

    local caps = rect {
        visible = mantle.keyboard:map(function(kb) return kb.caps_lock end, false),
        align_v = "center",
        children = { controls.chip("Caps lock", theme.CARD_PINK, 2) },
    }

    local lines = {
        row {
            width = W,
            spacing = theme.spacing.md,
            translate = { x = 0, y = 0 },
            animate = fails:map(function(n)
                return n > 0 and { translate = util.with(SHAKE, "run", n) } or {}
            end),
            children = opts.submit_disc == false and { field } or { field, submit },
        },
        row {
            width = W,
            spacing = theme.spacing.snug,
            children = {
                -- Deep red: bright red is kept for marks, not words.
                k.hand(feedback, theme.font.heading, {
                    font_weight = theme.BOLD,
                    width = "fill",
                    wrap = "word",
                    -- A lockout says how long it lasts at the end.
                    max_lines = 4,
                    foreground = util.choose(failed, theme.DEEP_RED, theme.INK_SOFT),
                }),
                caps,
            },
        },
    }

    if opts.capability == "lock" then
        -- pam_fprintd's lines ("Place your finger", "Failed to match") while its conversation runs.
        lines[#lines + 1] = row {
            spacing = theme.spacing.sm,
            visible = source:map(function(s) return s.fingerprint ~= nil and #s.fingerprint.messages > 0 end, false),
            children = {
                icons.doodle(G.fingerprint, theme.icon.md, theme.INK_SOFT),
                k.body(source:map(function(s)
                    local notes = s.fingerprint and s.fingerprint.messages or {}
                    return #notes > 0 and notes[#notes].text or ""
                end, ""), theme.font.label, { foreground = theme.INK_SOFT, align_v = "center", width = W - theme.lock.message_inset, elide = "end" }),
            },
        }
    end

    return column { spacing = theme.spacing.xs, children = lines }
end

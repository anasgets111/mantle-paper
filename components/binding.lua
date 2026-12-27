-- A notebook's wire binding: a punched hole and a coil that loops over the page's top edge, every
-- 32 px. `width` is the page's, `top` how far down the page starts in the node's box.
local theme = require("theme")
local S = theme.settings

return function(width, top)
    local holes, wire, shine = {}, {}, {}
    for x = S.binding_pitch, width - S.binding_end, S.binding_hole_x do
        holes[#holes + 1] = { op = "M", points = { x + S.binding_hole_inset, top + S.binding_wire_bend } }
        holes[#holes + 1] = { op = "A", points = { x, top + S.binding_wire_bend, S.binding_hole_inset, 0, 360 } }
        wire[#wire + 1] = { op = "M", points = { x - 1, top + S.binding_hole_y } }
        wire[#wire + 1] = { op = "C", points = { x - 4, top - S.binding_wire_inset, x + S.binding_wire_start, top - S.binding_wire_overhang, x + S.binding_wire_h, top - 2 } }
        shine[#shine + 1] = { op = "M", points = { x - 1.6, top + S.binding_wire_inset } }
        shine[#shine + 1] = { op = "C", points = { x - 2, top - S.binding_wire_inset, x + S.binding_wire_inset, top - S.binding_wire_h, x + S.binding_wire_start, top - S.binding_shine_h } }
    end
    local function layer(commands, props)
        props.width, props.height, props.commands = width, top + S.binding_w, commands
        props.stroke_cap = "round"
        return path(props)
    end
    return rect {
        hittable = false,
        children = {
            layer(holes, { fill = theme.BINDING_HOLE }),
            layer(wire, { stroke = theme.BINDING_WIRE, stroke_width = S.binding_stroke, shadows = theme.SHADOW.bookmark }),
            layer(shine, { stroke = theme.BINDING_SHINE, stroke_width = 1.1 }),
        },
    }
end

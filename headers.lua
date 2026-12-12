-- Window headers from the mockup: title on the left, position on the right.
-- Uses Lua custom decorations (hl.decoration.register + the hyprtoolkit
-- Lua module). Those landed in Hyprland git on 8 Dec 2026, after 0.57.2, so
-- released builds up to 0.57.x have neither: setup() then skips headers and
-- returns a reason instead of failing the whole config.
-- Set CHAACUX_NO_HEADERS=1 to skip headers on purpose.
local palette = require("palette")
local workspaces = require("workspaces")

local M = {}
local HEIGHT = 30
local ht -- the hyprtoolkit module, loaded in setup()

local function fill()
    return ht.dynamic_size(ht.HT_SIZE_PERCENT, ht.HT_SIZE_PERCENT, 1, 1)
end

-- Right-hand label, as in the mockup: "LEFT · COL 1" or "CENTER · FOCUS".
-- On the scrolling layout, Hyprland 0.57 exposes window.layout.column.index
-- (0-based). Otherwise the column comes from the x position (window.at.x)
-- of tiled windows on the workspace. If neither works the label falls back
-- to the plane name.
local function xpos(w)
    local p = w.at
    if type(p) == "table" then return p.x end
end

local function column_index(w)
    local ok, layout = pcall(function() return w.layout end)
    local col = ok and type(layout) == "table" and layout.column
    if type(col) == "table" and type(col.index) == "number" then return col.index end
end

local function column_of(window)
    local ws = window.workspace
    if not ws or not hl.get_workspace_windows then return nil end
    local ok, wins = pcall(hl.get_workspace_windows, ws)
    if not ok or type(wins) ~= "table" then return nil end

    local mine_idx = column_index(window)
    if mine_idx then
        local last = mine_idx
        for _, w in ipairs(wins) do
            local i = column_index(w)
            if i and i > last then last = i end
        end
        return mine_idx + 1, last + 1
    end

    local xs, seen = {}, {}
    for _, w in ipairs(wins) do
        local x = xpos(w)
        if x and not w.floating and not seen[x] then seen[x] = true; xs[#xs + 1] = x end
    end
    table.sort(xs)
    local mine = xpos(window)
    for i, x in ipairs(xs) do
        if x == mine then return i, #xs end
    end
end

local ZONES = { "LEFT", "CENTER", "RIGHT" }

local function label_for(window, focused)
    local col, cols = column_of(window)
    if col then
        local zone = ZONES[((col - 1) * 3) // cols + 1]
        return zone .. " \u{00B7} " .. (focused and "FOCUS" or ("COL " .. col))
    end
    local ws = window.workspace
    local plane = ws and workspaces.by_id(ws.id)
    local where = plane and plane.name:upper() or "UNPLACED"
    return where .. " \u{00B7} " .. (focused and "FOCUS" or "REST")
end

-- Returns nil when headers are on, or a short reason why they are off.
function M.setup()
    if os.getenv("CHAACUX_NO_HEADERS") == "1" then return "headers off (CHAACUX_NO_HEADERS=1)" end
    if not (hl.decoration and hl.decoration.register) then
        return "window headers need Lua custom decorations (Hyprland newer than 0.57.2)"
    end
    local ok, mod = pcall(require, "hyprtoolkit")
    if not ok then
        return "window headers need the hyprtoolkit Lua module, which this Hyprland does not provide"
    end
    ht = mod

    hl.decoration.register("chaacux_header", {
        edge = "top",
        size = HEIGHT,
        priority = 10001, -- inside the border, like a classic title bar

        create = function(deco)
            local window = deco.window

            local bg = ht.RectangleBuilder.begin()
                :color(ht.color(palette.slate))
                :size(fill())
                :commence()

            local row = ht.RowLayoutBuilder.begin()
                :gap(8)
                :size(fill())
                :commence()

            local left = ht.NullBuilder.begin():commence()
            left:set_grow(true)
            left:set_receives_mouse(true)
            left:set_mouse_button(function(button, pressed)
                if pressed and button == ht.MOUSE_BUTTON_LEFT then
                    hl.dispatch(hl.dsp.focus({ window = window }))
                end
            end)

            local title = ht.TextBuilder.begin()
                :text(window.title)
                :color(ht.color(palette.limestone))
                :commence()
            title:set_position_flag(ht.HT_POSITION_FLAG_VCENTER, true)
            left:add_child(title)

            local where = ht.TextBuilder.begin()
                :text(label_for(window, false))
                :color(ht.color(palette.copper))
                :commence()
            where:set_position_flag(ht.HT_POSITION_FLAG_VCENTER, true)

            row:add_child(left)
            row:add_child(where)
            bg:add_child(row)
            deco.root:add_child(bg)

            deco:on("window.title", function(w)
                if w == window then title:set_text(w.title) end
            end)
            deco:on("window.active", function(w)
                local focused = (w == window)
                -- Text color is fixed at build time; hyprtoolkit-lua documents
                -- set_text on text elements but no color setter.
                where:set_text(label_for(window, focused))
            end)
            -- Columns shift when windows open, close or move: relabel every header.
            local function relabel()
                local active = hl.get_active_window()
                where:set_text(label_for(window, active == window))
            end
            deco:on("window.open", relabel)
            deco:on("window.destroy", relabel)
            deco:on("window.move_to_workspace", relabel)
        end,
    })

    -- Skip apps that draw their own title bar.
    hl.window_rule({ name = "chaacux-headers", match = { csd = false }, decorations = "chaacux_header" })
end

return M

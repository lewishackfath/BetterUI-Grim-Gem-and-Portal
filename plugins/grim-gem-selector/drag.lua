-- Let RuneScape move the actual dialog. Its two layout guides can still
-- carry the default list dimensions when the expanded grid is being drawn.
local Drag = {}

-- Client builds may return a resolved object or an ID at either lookup.
-- Resolve both forms before checking that this is our shared modal.
local function draggedFrame(api)
    local key = var.VarClient.TOPLEVEL_V2_WINDOW_BEING_DRAGGED.value
    if key == nil or key < 0 then return end
    local definition = config.Enum.TOPLEVEL_V2_WINDOW_ID_TO_DATA:GetOutputValue(key)
    if type(definition) == "number" then
        if definition < 0 then return end
        definition = config.Struct.FromID(definition)
    end
    if not definition then return end
    local node = definition:GetParamValue(config.Param.TOPLEVEL_V2_WINDOW_LAYER)
    if type(node) == "number" then
        if node < 0 then return end
        node = api.Interfaces:GetComponent(node)
    end
    return node
end

local function savedSize(node)
    local s = node.size
    return {s.width, s.height, s.widthParentPc, s.heightParentPc}
end

local function savedPos(node)
    local p = node.position
    return {p.x, p.y, p.xParentPc, p.yParentPc, p.xSelfPc, p.ySelfPc}
end

-- Restore only our own last writes. If the client has replaced a value,
-- that newer layout belongs to the client.
function Drag.restore(changes)
    for _, edit in pairs(changes.guides or {}) do
        pcall(function()
            local node = edit.node
            if node.isRestricted ~= false then return end
            if edit.oldPos and node.x == edit.x and node.y == edit.y then
                node:SetPos(table.unpack(edit.oldPos))
            end
            if edit.oldSize and node.width == edit.w and node.height == edit.h then
                node:SetSize(table.unpack(edit.oldSize))
            end
        end)
    end
    changes.guides, changes.dragging = nil, nil
end

local function fitGuide(api, changes, tag, moving)
    if not tag then return end
    local node = api.Interfaces:GetComponent(tag)
    if not node or node.isRestricted ~= false or not node.visibleGlobal
        or node.interfaceID ~= changes.frame.interfaceID then return end
    local window = changes.root
    local edit = changes.guides[tag]
    if not edit then
        edit = {node = node}
        changes.guides[tag] = edit
    end
    if node.width ~= window.width or node.height ~= window.height then
        edit.oldSize = savedSize(node)
        edit.w, edit.h = window.width, window.height
        node:SetSize(edit.w, edit.h)
    end
    -- The origin stays where the player grabbed the window. Only the
    -- moving outline follows its current on-screen rectangle.
    if moving and node.parent then
        local origin, parent = window.xyGlobal, node.parent.xyGlobal
        local x, y = math.floor(origin.x - parent.x), math.floor(origin.y - parent.y)
        if node.x ~= x or node.y ~= y then
            if node.x ~= edit.x or node.y ~= edit.y then edit.oldPos = savedPos(node) end
            edit.x, edit.y = x, y
            node:SetPos(x, y)
        end
    end
end

-- Only adjust the two drag guides while the shared HUD modal owns the drag.
-- The first frame after release restores both guides.
function Drag.draw(api, ids, changes, constrain)
    if not var or not config or not ids.Component then return end
    local node = draggedFrame(api)
    if not node or node.interfaceID ~= 1477 or node.staticID ~= 778 or node.isRestricted ~= false
        or not node.visibleGlobal or not api.Interfaces:GetInterface(changes.interfaceID)
        or not changes.root.visibleGlobal then
        if changes.dragging then Drag.restore(changes) end
        return
    end
    if not changes.dragging then
        changes.dragging, changes.guides = true, {}
    end
    constrain(changes, changes.frame, changes.frame.parent)
    fitGuide(api, changes, ids.Component.TOPLEVEL_V2__LAYOUT_GUIDE, true)
    fitGuide(api, changes, ids.Component.TOPLEVEL_V2__LAYOUT_GUIDE_2, false)
end

return Drag
